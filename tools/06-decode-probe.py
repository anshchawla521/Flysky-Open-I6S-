#!/usr/bin/env python3
"""
Decode 05-probe-hardware.ps1's log into a real pin map for THIS board.

Reads the register dump taken from the running stock firmware and prints,
per pin, what FlySky actually configured: input / output / alternate
function (with AF number) / analog, plus pull and output type.

Then checks the specific claims the V3.2 reference port makes, so we can see
which of them hold on our V3.0 hardware.

Usage:
    python -I 06-decode-probe.py out/probe-<stamp>.log
"""

import re
import sys
from collections import OrderedDict

GPIO_BASE = OrderedDict([
    (0x48000000, 'A'), (0x48000400, 'B'), (0x48000800, 'C'),
    (0x48000C00, 'D'), (0x48001000, 'E'), (0x48001400, 'F'),
])

MODE = {0: 'in', 1: 'OUT', 2: 'AF', 3: 'analog'}
PULL = {0: '', 1: 'pu', 2: 'pd', 3: '?'}

RCC = 0x40021000
AHBENR, APB2ENR, APB1ENR = RCC + 0x14, RCC + 0x18, RCC + 0x1C

AHB_BITS = {0: 'DMA1', 1: 'DMA2', 2: 'SRAM', 4: 'FLITF', 6: 'CRC',
            17: 'GPIOA', 18: 'GPIOB', 19: 'GPIOC', 20: 'GPIOD',
            21: 'GPIOE', 22: 'GPIOF', 24: 'TSC'}
APB2_BITS = {0: 'SYSCFG', 5: 'USART6', 9: 'ADC', 11: 'TIM1', 12: 'SPI1',
             14: 'USART1', 16: 'TIM15', 17: 'TIM16', 18: 'TIM17', 22: 'DBGMCU'}
APB1_BITS = {0: 'TIM2', 1: 'TIM3', 4: 'TIM6', 5: 'TIM7', 8: 'TIM14',
             11: 'WWDG', 14: 'SPI2', 17: 'USART2', 18: 'USART3', 19: 'USART4',
             21: 'I2C1', 22: 'I2C2', 23: 'USB', 25: 'CAN', 28: 'PWR',
             29: 'DAC', 30: 'CEC'}

# What the V3.2 reference port asserts, from touch_driver.cpp / hal.h
CLAIMS = [
    ('PB8',  'AF1', 'touch I2C1 SCL'),
    ('PB9',  'AF1', 'touch I2C1 SDA'),
    ('PA15', None,  'touch RST (also claimed as USART2 RX by CRSF_PIN_SWD)'),
    ('PC12', None,  'touch INT'),
    ('PA13', None,  'SWDIO'),
    ('PA14', None,  'SWCLK (also claimed as USART2 TX by CRSF_PIN_SWD)'),
    ('PB14', None,  'power latch'),
    ('PB15', None,  'power latch'),
]


def parse(path):
    """Return {address: value} for every word in the log."""
    words = {}
    pat = re.compile(r'^0x([0-9a-fA-F]{8}):\s+((?:[0-9a-fA-F]+\s*)+)$')
    with open(path, 'r', errors='replace') as fh:
        for line in fh:
            m = pat.match(line.strip())
            if not m:
                continue
            addr = int(m.group(1), 16)
            for i, tok in enumerate(m.group(2).split()):
                words[addr + 4 * i] = int(tok, 16)
    return words


def bits(val, table):
    return [name for bit, name in sorted(table.items()) if val >> bit & 1]


def decode_port(letter, base, w):
    """Yield (pin_name, mode, af, otype, pull) for a configured port."""
    need = [base + o for o in (0x00, 0x04, 0x0C, 0x20, 0x24)]
    if not all(a in w for a in need):
        return
    moder = w[base + 0x00]
    otyper = w[base + 0x04]
    pupdr = w[base + 0x0C]
    afrl, afrh = w[base + 0x20], w[base + 0x24]
    idr = w.get(base + 0x10)
    odr = w.get(base + 0x14)

    for pin in range(16):
        mode = moder >> (pin * 2) & 3
        if mode == 0 and (pupdr >> (pin * 2) & 3) == 0:
            # plain floating input and no pull: almost certainly unused
            continue
        af = None
        if mode == 2:
            af = (afrl if pin < 8 else afrh) >> ((pin % 8) * 4) & 0xF
        yield (
            f'P{letter}{pin}',
            MODE[mode],
            af,
            'od' if (otyper >> pin & 1) else 'pp',
            PULL[pupdr >> (pin * 2) & 3],
            (idr >> pin & 1) if idr is not None else None,
            (odr >> pin & 1) if odr is not None else None,
        )


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    w = parse(sys.argv[1])
    if not w:
        print('No register values found in that log.')
        return 1
    print(f'parsed {len(w)} register words\n')

    # ---- clocks ----
    print('=' * 68)
    print('PERIPHERALS STOCK FIRMWARE HAS CLOCKED')
    print('=' * 68)
    for name, addr, table in (('AHBENR', AHBENR, AHB_BITS),
                              ('APB2ENR', APB2ENR, APB2_BITS),
                              ('APB1ENR', APB1ENR, APB1_BITS)):
        if addr in w:
            print(f'{name:9} 0x{w[addr]:08X}  {", ".join(bits(w[addr], table)) or "(none)"}')
    print()

    # ---- pins ----
    pinmap = {}
    print('=' * 68)
    print('CONFIGURED PINS  (floating inputs with no pull are omitted)')
    print('=' * 68)
    print(f'{"pin":<6} {"mode":<7} {"AF":<4} {"type":<5} {"pull":<5} {"in":<3} {"out"}')
    print('-' * 68)
    for base, letter in GPIO_BASE.items():
        rows = list(decode_port(letter, base, w))
        if not rows:
            continue
        for name, mode, af, otype, pull, idr, odr in rows:
            pinmap[name] = (mode, af)
            afs = f'AF{af}' if af is not None else ''
            i = '' if idr is None else str(idr)
            o = '' if odr is None else str(odr)
            print(f'{name:<6} {mode:<7} {afs:<4} {otype:<5} {pull:<5} {i:<3} {o}')
        print()

    # ---- check the reference port's claims ----
    print('=' * 68)
    print("V3.2 REFERENCE PORT'S CLAIMS, CHECKED AGAINST OUR V3.0 BOARD")
    print('=' * 68)
    for pin, expect_af, what in CLAIMS:
        got = pinmap.get(pin)
        if got is None:
            verdict = 'NOT CONFIGURED by stock firmware'
        else:
            mode, af = got
            actual = f'{mode}' + (f'/AF{af}' if af is not None else '')
            if expect_af is None:
                verdict = f'configured as {actual}'
            elif af is not None and f'AF{af}' == expect_af:
                verdict = f'MATCHES ({actual})'
            else:
                verdict = f'DIFFERS - expected {expect_af}, got {actual}'
        print(f'  {pin:<6} {what}')
        print(f'         -> {verdict}')
    print()

    i2c1_on = APB1ENR in w and (w[APB1ENR] >> 21 & 1)
    print(f'I2C1 clocked by stock firmware: {"YES" if i2c1_on else "NO"}')
    if i2c1_on and 0x40005400 + 0x10 in w:
        print(f'I2C1 TIMINGR = 0x{w[0x40005400 + 0x10]:08X} '
              '(non-zero means stock firmware really drives this bus)')
    print()
    print('NOTE: this shows which pins stock firmware configured, not what is')
    print('wired to them. A match is strong evidence; it is not a schematic.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
