# FS-i6S V3.0 — STM32F072VB pin map

What every configured pin on **this board** (PCB V3.0, 2016/03/16, genuine
STMicro STM32F072VB, LQFP100) is set up as, and what it drives.

## How this was obtained

The radio's **own stock FlySky firmware** was halted over SWD **without a
reset**, so its live peripheral registers still held the configuration it had
set up. Those registers were read out and decoded
(`tools/05-probe-hardware.ps1` → `tools/06-decode-probe.py`); the raw log is in
[`evidence/probe-v30-stock-peripherals.log`](evidence/probe-v30-stock-peripherals.log).

The **Mode / AF / Pull / Level columns are measured facts.** The **Function
column is interpretation**, and each row carries a confidence marker:

| Marker | Meaning |
|---|---|
| ✅ | Certain — the measured configuration can only be this |
| ✓ | Strong — measured config matches the reference port's own declaration |
| ? | Inferred — plausible, not confirmed |
| ✗ | Unknown |

> **Caveat that applies to the whole file:** this shows what the firmware
> *configured*, not what is physically soldered to the other end of the trace.
> It is evidence from this exact board, but it is not a schematic. A continuity
> check or the PCB photos can upgrade a `?` to a `✓`.

Legend: `OUT` push-pull output · `AF n` alternate function *n* · `analog` ·
`od` open-drain · `pu`/`pd` pull-up/down · **In/Out** = the IDR/ODR bit at the
moment of the capture.

---

## Port A

| Pin | Mode | AF | Pull | In | Out | Function | |
|---|---|---|---|---|---|---|---|
| PA0 | analog | | | 0 | 0 | ADC_IN0 — stick, right vertical | ✓ |
| PA1 | analog | | | 0 | 0 | ADC_IN1 — stick, right horizontal | ✓ |
| PA2 | analog | | | 0 | 0 | ADC_IN2 — stick, left vertical | ✓ |
| PA3 | analog | | | 0 | 0 | ADC_IN3 — stick, left horizontal | ✓ |
| PA4 | analog | | | 0 | 0 | ADC_IN4 — **extra analog input, unused by the port** | ? |
| PA5 | analog | | | 0 | 0 | ADC_IN5 — **extra analog input, unused by the port** | ? |
| PA6 | analog | | | 0 | 0 | ADC_IN6 — potentiometer 1 | ✓ |
| PA7 | analog | | | 0 | 0 | ADC_IN7 — **extra analog input, unused by the port** | ? |
| PA8 | **AF 2** | TIM1_CH1 | | 0 | 0 | Buzzer (PWM via TIM1 channel 1) | ✓ |
| PA13 | **AF 0** | SWDIO | pu | 1 | 0 | **SWD data** — debug access | ✅ |
| PA14 | **AF 0** | SWCLK | pd | 1 | 0 | **SWD clock** — debug access | ✅ |
| PA15 | OUT | | pu | 1 | 1 | **Touch panel reset** (high = de-asserted) | ✓ |

PA9–PA12 are not configured by the stock firmware. PA11/PA12 are the USB D−/D+
pins, which the USB peripheral drives directly without GPIO setup.

## Port B

| Pin | Mode | AF | Pull | In | Out | Function | |
|---|---|---|---|---|---|---|---|
| PB0 | analog | | | 0 | 0 | ADC_IN8 — potentiometer 2 | ✓ |
| PB1 | analog | | | 0 | 0 | ADC_IN9 — **extra analog input, unused by the port** | ? |
| PB3 | OUT | | pu | 1 | 1 | LCD **RS** (register select) | ✓ |
| PB4 | OUT | | pu | 1 | 1 | LCD **RST** (reset) | ✓ |
| PB5 | OUT | | pu | 0 | 0 | LCD **RW** (read/write) | ✓ |
| PB6 | OUT | | pu | 1 | 1 | Power-button LEDs | ? |
| PB7 | OUT | | pu | 0 | 0 | unidentified output, currently low | ✗ |
| PB8 | OUT | | pu | 1 | 1 | **Touch panel SCL** — bit-banged by stock fw, idle high | ✅ |
| PB9 | OUT | | pu | 1 | 1 | **Touch panel SDA** — bit-banged by stock fw, idle high | ✅ |
| PB10 | **AF 1** | I2C2_SCL | | 1 | 0 | **I2C2 clock** — EEPROM only | ✅ |
| PB11 | **AF 1** | I2C2_SDA | | 1 | 0 | **I2C2 data** — EEPROM only | ✅ |
| PB15 | OUT | | pu | 1 | 1 | **Soft power latch** — holds the radio on | ✓ |

Both I2C2 pins are **open-drain**, as the bus requires. PB14 is *not* configured,
although the reference port claims it as part of the power latch.

**PB8/PB9 are a bus too, just a software one.** They are the touch panel's SCL
and SDA, bit-banged by the stock firmware rather than driven by the I2C1
peripheral — which is why that peripheral reads as unused and these read as
plain outputs. A bit-banged scan on these two pins got exactly one ACK, at
`0x38`, the FT6236 address. Upstream drives the same two pins with the real I2C1
peripheral (AF1), which is equally valid.

## Port C

| Pin | Mode | AF | Pull | In | Out | Function | |
|---|---|---|---|---|---|---|---|
| PC0 | analog | | | 0 | 0 | ADC_IN10 — **battery voltage** | ✓ |

Nothing else on port C is configured — notably **not PC12**, which the reference
port claims as the touch interrupt, and **not PC9**, its optional backlight PWM
pin (which its own header says needs a wire mod).

## Port D

| Pin | Mode | AF | Pull | In | Out | Function | |
|---|---|---|---|---|---|---|---|
| PD2 | OUT | | pu | 1 | 1 | LCD **CS** (chip select) | ✓ |
| PD7 | OUT | | pu | 0 | 0 | LCD **RD** (read strobe) | ✓ |
| PD10 | OUT | | pu | 1 | 1 | **Power-button LED** (lit) | ✓ |
| PD11 | OUT | | pu | 1 | 1 | **Power-button LED** (lit) | ✓ |

The i6X key matrix (PD12–PD15 lines, PC6–PC8 columns) is **absent** — expected,
since the i6S has no key matrix and navigates by touch gestures instead.

## Port E — LCD data bus and RF module

This whole port splits cleanly in two: the low byte is the display bus, the high
byte is the A7105 radio.

| Pin | Mode | AF | Pull | In | Out | Function | |
|---|---|---|---|---|---|---|---|
| PE0 | OUT | | pu | 1 | 1 | LCD data **D0** | ✓ |
| PE1 | OUT | | pu | 0 | 0 | LCD data **D1** | ✓ |
| PE2 | OUT | | pu | 0 | 0 | LCD data **D2** | ✓ |
| PE3 | OUT | | pu | 0 | 0 | LCD data **D3** | ✓ |
| PE4 | OUT | | pu | 1 | 1 | LCD data **D4** | ✓ |
| PE5 | OUT | | pu | 1 | 1 | LCD data **D5** | ✓ |
| PE6 | OUT | | pu | 1 | 1 | LCD data **D6** | ✓ |
| PE7 | OUT | | pu | 0 | 0 | LCD data **D7** | ✓ |
| PE8 | OUT | | pu | 0 | 0 | A7105 **RxTx** direction | ✓ |
| PE9 | OUT | | pu | 1 | 1 | A7105 **Tx** enable | ✓ |
| PE10 | OUT | | pu | 1 | 1 | A7105 **RF0** | ✓ |
| PE11 | OUT | | pu | 0 | 0 | A7105 **RF1** | ✓ |
| PE12 | OUT | | | 1 | 1 | A7105 **SCN** (SPI chip select, active low) | ✓ |
| PE13 | **AF 1** | SPI1_SCK | | 0 | 0 | A7105 **SCK** | ✅ |
| PE14 | **AF 1** | SPI1_MISO | | 0 | 0 | A7105 MISO | ✅ |
| PE15 | **AF 1** | SPI1_MOSI | | 1 | 0 | A7105 **SDIO** | ✅ |

**Why SPI1 must be here:** SPI1's other possible pin sets are taken — PA5/PA6/PA7
are analog inputs and PB3/PB4/PB5 are the LCD control lines — so the port E
remap (AF1) is the only one left. SPI1 is clocked and enabled as a master
(`SPI1_CR1 = 0x54`, baud = PCLK/8), and the reference port's own header places
`RF_SCK` on PE13, `RF_SDIO` on PE15 and `RF_SCN` on PE12. Measurement, the
process of elimination, and the existing port all agree.

## Port F

| Pin | Mode | AF | Pull | In | Out | Function | |
|---|---|---|---|---|---|---|---|
| PF3 | OUT | | pu | 0 | 0 | LCD backlight (fixed brightness) | ✓ |
| PF10 | **AF 0** | ? | | 0 | 1 | unidentified alternate function | ✗ |

PF2, which the reference port uses for the bind key, is not configured.

---

## Buses and peripherals in use

Read from the clock-enable registers — a peripheral that is not clocked cannot
be in use.

| Register | Value | Enabled |
|---|---|---|
| `RCC_AHBENR` | `0x007E0015` | DMA1, SRAM, FLITF, **GPIOA–GPIOF** |
| `RCC_APB2ENR` | `0x00051A01` | SYSCFG, **ADC**, **TIM1**, **SPI1**, TIM15, TIM17 |
| `RCC_APB1ENR` | `0x00C00102` | TIM3, TIM14, **I2C2**, **USB** |

**No USART is enabled at all.** The radio link is SPI (A7105), not serial.

### I2C2 — the shared bus

| Register | Value | Meaning |
|---|---|---|
| `I2C2_CR1` | `0x00000001` | peripheral enabled |
| `I2C2_TIMINGR` | `0x10950C27` | ~400 kHz at 48 MHz PCLK |
| `I2C2_CR2` | `0x02F404A0` | last transfer: **244-byte read from address 0x50**, AUTOEND |

Address **0x50** is the standard 24Cxx **EEPROM** address, so the board carries
an external I2C EEPROM holding models and settings. A full `0x08`–`0x77` sweep of
this bus found **0x50 and nothing else**, before and after pulsing the PA15 touch
reset — so the EEPROM has I2C2 to itself.

**The port's own `hal.h` independently confirms this**: it defines
`I2C = I2C2`, `GPIOB` `PB10`/`PB11`, `GPIO_AF_1` and
`I2C_ADDRESS_EEPROM = 0xA0` (= `0x50 << 1`). The measurement and the port's own
header agree, and the scan agrees with both.

`CR2` records only the most recent transaction, but that is not why the touch
controller is missing from this bus — it is simply not on it.

### I2C1 — unused as a peripheral, but its pins carry the touch panel

Every I2C1 register reads `0x00000000` and its clock is off. That is *not*
because the touch panel is elsewhere: the stock firmware simply **bit-bangs** the
panel on PB8/PB9 in software instead of using the peripheral those pins belong
to. Confirmed by scanning both ways, with the EEPROM at 0x50 as a positive
control:

| Bus | Method | Answered |
|---|---|---|
| I2C2 (PB10/PB11) | peripheral sweep `0x08`–`0x77` | `0x50` only |
| I2C2, after a PA15 reset pulse | same | `0x50` only |
| **PB8/PB9** | **bit-banged software master** | **`0x38`** |

So upstream's choice of the I2C1 peripheral on PB8/PB9 is correct for this board.
**An unused peripheral says nothing about what is wired to its pins** — that
inference was made here first, and it was wrong.

---

## Pins the reference port claims that this board does not configure

| Pin | Reference port's claim | Status here |
|---|---|---|
| PB8 / PB9 | touch I2C1 SCL / SDA | GPIO outputs — same pins, but stock bit-bangs them; upstream is **correct** |
| PC12 | touch interrupt | never configured |
| PB14 | power latch (with PB15) | never configured |
| PC9 | backlight PWM | never configured (needs a wire mod) |
| PD12–PD15, PC6–PC8 | key matrix | never configured (no matrix on i6S) |
| PF2 | bind key | never configured |

Not all of these are faults. The touch driver polls rather than using an
interrupt, so PC12 being wrong is harmless; `PWR` handling and the key matrix
are inherited from the i6X and partly disabled for the i6S.

---

## Open questions

1. **PB7 and PF10** — configured by stock but unidentified.
2. **PA4, PA5, PA7, PB1** — four analog inputs the stock firmware reads and the
   port ignores. The i6S has switches and trims the i6X lacks, so these are
   likely those controls. Worth mapping: it may be why some i6S controls do
   nothing under this firmware.
3. ~~Touch controller address~~ — **answered**: it responds at `0x38` on
   PB8/PB9, confirmed by a bit-banged bus scan.
4. **PB6** — the port's `I6S_LED_TEST` option drives PB6 as a "power button
   LEDs test", but its README attributes the glowing LEDs to PD10/PD11. PB6 may
   be a third LED or something else entirely. Untested.

## Corrections and additions (2026-12-27)

### The analog inputs are NOT four-unused-plus-seven-used

An earlier version of this document said the stock firmware read four analog
inputs that the port ignores (PA4, PA5, PA7, PB1). **That was wrong.** It came
from reading only the `ADC_GPIO_PIN_*` / `ADC_CHANNEL_*` defines in `hal.h`,
which name sticks, pots and battery. The flysky ADC driver does not use those
defines at all: `adc_driver.cpp` configures the pins as raw bitmasks and selects
channels as an explicit list, and its own comments spell it out:

    // set up analog inputs ADC0...ADC7(PA0...PA7)
    // set up analog inputs ADC8, ADC9(PB0, PB1)
    // battery voltage is on PC0(ADC10)

All eleven channels are scanned, and DMA writes `NUM_ANALOGS` (11) values. The
four "unused" pins are the four switches and the second knob:

| ADC ch | Pin  | `adcValues[]` | Function              | Confidence |
|--------|------|---------------|-----------------------|------------|
| 0      | PA0  | `[0]`         | Stick 1               | ✅ |
| 1      | PA1  | `[1]`         | Stick 2               | ✅ |
| 2      | PA2  | `[2]`         | Stick 3               | ✅ |
| 3      | PA3  | `[3]`         | Stick 4               | ✅ |
| 4      | PA4  | `[4]`         | **Switch SwA**        | ✅ |
| 5      | PA5  | `[5]`         | **Switch SwB**        | ✅ |
| 6      | PA6  | `[6]`         | Knob POT1 (VrA)       | ✅ |
| 7      | PA7  | `[7]`         | **Knob POT2 (VrB)**   | ✅ |
| 8      | PB0  | `[8]`         | **Switch SwC**        | ✅ |
| 9      | PB1  | `[9]`         | **Switch SwD**        | ✅ |
| 10     | PC0  | `[10]`        | Battery voltage       | ✅ |

The switches are read as analog because each is a resistor ladder giving three
voltage bands; `switchState()` in `keys_driver.cpp` thresholds them against
`KEY_ADC_VAL_1` / `KEY_ADC_VAL_2`. Its index arithmetic confirms the layout:
SwA and SwB are `[4]` and `[5]`, then it adds 2 to "skip the 2 pots" so SwC and
SwD land on `[8]` and `[9]`.

**Stale define, harmless:** `hal.h` declares `ADC_GPIO_PIN_POT2 = GPIO_Pin_0
// PB.00` and `ADC_CHANNEL_POT2 = ADC_Channel_8`, which contradicts the table
above (PB0 is SwC; POT2 is PA7). Those defines are vestigial from the non-S i6X
and are referenced only by `targets/common/arm/stm32/adc_driver.cpp`, the
generic SQR-based driver for larger STM32s, which this build does not compile.
`ADC_GPIO_PIN_POT2` is referenced by no `.cpp` at all. Do not trust them; trust
the enum order in `board.h` and the bitmasks in the flysky driver.

### PF10 identified, plus the rest of port F

| Pin   | Function                                   | Evidence | Confidence |
|-------|--------------------------------------------|----------|------------|
| PF2   | Bind button                                 | `KEYS_BIND_GPIO`/`KEYS_BIND_PIN` | ✓ |
| PF3   | LCD backlight                               | `BACKLIGHT_STD_GPIO_PIN`, and stock drives it | ✅ |
| PF9   | Trainer input                               | `TRAINER_IN_GPIO_PIN` | ✓ |
| PF10  | **External module PPM out / trainer out**   | `EXTMODULE_TX_GPIO_PIN`, `TRAINER_OUT_GPIO_PIN`, TIM15_CH2, `AF0` | ✓ |

PF10 was the pin listed as unknown. It is the external-module / trainer output,
driven by TIM15 channel 2. Whether a physical jack is fitted on this shell is a
separate question this document cannot answer.

### PB6 and PB7: an antiphase pair, purpose still unnamed

These two were the remaining unknowns. Disassembling the stock dump settles what
the firmware *does* with them, though not what they are wired to.

Under stock, `GPIOB_MODER = 0x40a5554f` makes both **outputs**, and the ODR
snapshot `0x8398` caught PB7 high with PB6 low. Two routines in the stock image
explain that:

An initialiser configures both pins, then drives them apart:

    ldr  r4, =0x48000400        ; GPIOB
    movs r2, #9 / movs r1, #6   ; configure pin 6
    movs r2, #9 / movs r1, #7   ; configure pin 7
    ldr  r1, [r4, #24]          ; BSRR
    orrs r1, #64                ; set   PB6 high
    ldr  r0, =0x48000420
    ldrh r1, [r0, #8]           ; BRR
    orrs r1, #128               ; reset PB7 low

and another, behind a counter guard, flips both on each call:

    ldrh r1, [r0, #20]          ; ODR
    eors r1, #64                ; TOGGLE PB6
    ldrh r1, [r0, #20]
    eors r1, #128               ; TOGGLE PB7

So: **a pair of GPIO outputs, started in antiphase and toggled together at a
slow, guarded rate, which keeps them permanently in antiphase.** That pattern
fits a two-colour or two-element indicator alternating, and the slow guarded
rate argues against a charge pump, which would need continuous fast switching.
**This is where the evidence stops — the physical part is not identified**, and
guessing it from the waveform alone would be exactly the mistake this project
already made once with the touch bus.

What can be said with confidence is that **the port drives neither pin and
nothing is visibly missing**: touch, display, USB, RF, binding and telemetry all
verified working with PB6/PB7 left alone. If something is wired there, it is not
required for the radio to function. A look at the board around those pads would
settle it in seconds, which is the sensible next step rather than more
disassembly.

## Serial pads, the trainer port, and where ELRS really goes (2026-12-27)

### The trainer port is PPM, not a UART

| Signal | Pin | Peripheral | Built? |
| --- | --- | --- | --- |
| `TRAINER_IN` | **PF9** | TIM15 capture, AF0 | yes — `trainer_driver.cpp` is compiled |
| `TRAINER_OUT` | **PF10** | TIM15_CH2, AF0 | yes (shared with `EXTMODULE_TX`) |
| `EXTMODULE_PWR` | **PC13** | GPIO | yes |

`init_trainer_ppm()` puts PF10 in AF0 and drives TIM15_CH2; `init_trainer_capture()`
does the same for PF9. Both are **pulse-width**, not asynchronous serial, so a
pad carrying the trainer signal is not a UART pad however it is labelled. The
board silkscreens `PPM` at connector **J15**, next to `OUTUSB`, `DP` and
`USB_DN` — trainer PPM and the USB data pair share that connector.

### The two UART pads the firmware defines but does not use

Both are declared in `hal.h` for features that are **switched off in this
build**, so both pins are idle:

| Pad | Pin | Peripheral | Declared for | Compiled? |
| --- | --- | --- | --- | --- |
| TX | **PC10** | USART3_TX, AF1 | `AUX3_SERIAL` — DFPlayer audio | **no** (`DFPLAYER` absent) |
| RX | **PC11** | USART4_RX, AF0 | `AUX4_SERIAL` — FlySky digital gimbals | **no** (`FLYSKY_GIMBAL` absent) |

A pad pair silkscreened `TX` / `RX` is most likely these two. **Confirm with a
meter before trusting it** — `hal.h` describes what the MCU *can* do, not what
this board routes, and that distinction has already cost this project two
commits (see the I2C2 note).

Note they are two *different* USARTs, one TX-only and one RX-only, not a single
full-duplex port. Using them as a pair means enabling USART3 and USART4
separately.

### ELRS: there is a labelled pad, no need to tap the button

`hal.h` says so outright, in the i6S telemetry block:

    // i6S: single-wire half-duplex on USART1, wired to the KEY1/KEY2 pad
    // (PA9 or PA10 with TX/RX swap)

So **PA9 and PA10 come out at the `KEY1` / `KEY2` pads**, and `KEY2` is
silkscreened on the V3.0 board near the right-hand edge. This supersedes the
earlier advice in the README to locate PA9 by continuity from the `SF` rear
button: the button still shares the net, but there is a proper pad. Use a meter
to establish which of `KEY1` / `KEY2` is PA9, since the port supports a TX/RX
swap and the mapping is not stated.

### Summary of what is genuinely unused by this build

| Pin | Why it is free | Caveat |
| --- | --- | --- |
| PC10, PC11 | `DFPLAYER` and `FLYSKY_GIMBAL` both off | likely the `TX`/`RX` pads |
| PB6, PB7 | never referenced for `PCBI6S` | **USART1 alternate (AF0)** — but stock drove them as an antiphase pair, so something is attached |
| PC1–PC5 | never referenced | ADC_IN11–15, free analogue channels |
| PC6–PC8, PD12–PD15 | i6X key matrix; `keysInit()` returns before it under `#if defined(PCBI6S)` | not scanned at all on this board |

Firmware silence is not evidence a pin is free on the PCB. `tools/12-pin-probe.ps1`
settles it by toggling the MCU's internal pull and watching whether the pin
follows.


## The TX/RX pads are the ROM bootloader's UART (2026-12-27)

The pads silkscreened `TX`/`RX` exist so FlySky's own updater can reflash the
stock firmware. That identifies them, because the STM32F072 has exactly one
UART its mask-ROM bootloader will talk on.

Per ST's **AN2606**, the STM32F071/F072 system bootloader offers USART1, USART2,
I2C1 and **USB DFU**, with:

| Bootloader interface | Pins |
| --- | --- |
| USART1 | **PA9 = TX, PA10 = RX** (8 bits, even parity, 1 stop) |
| USB DFU | **PA11 = DM, PA12 = DP** |

USART2 would be PA2/PA3, which on this board are **gimbal axes** on the ADC, so
they cannot be the update pads. That leaves USART1. The `TX`/`RX` pads are
therefore almost certainly **PA9 and PA10** — the same net as the `KEY1`/`KEY2`
pads, the two rear buttons `SF`/`SE`, and this build's CRSF line.

This supersedes the earlier guess in this file that `TX`/`RX` were PC10/PC11
(the DFPlayer and gimbal pins). That remains possible for some other pad pair,
but it cannot be the *firmware-update* pair, because the ROM bootloader does not
speak on USART3 or USART4.

**Consequence: losing SWD is not fatal.** With `BOOT0` high at reset the ROM
bootloader runs regardless of what is in flash, and accepts firmware on pads
that are already broken out — a USB-TTL adapter plus `stm32flash` or
STM32CubeProgrammer in UART mode. Verify `TX`/`RX` against PA9/PA10 with a meter
first; note the bootloader's TX is the *radio's* TX, so it crosses to the
adapter's RX.

AN2606 also warns that PA10, PA11 and PA12 must sit at a defined level, not
float, during bootloader detection.

### Why the software jump to DFU does not work as it stands

`targets/flysky/board.cpp` contains `SystemBootloaderJump()`, which remaps
memory and jumps to `0x1FFFC800` — the ROM bootloader. **Nothing calls it**, and
there is a good reason:

    board.h:  #define WDG_DURATION  500 /*ms*/
    opentx.cpp:1774:  WDG_ENABLE(WDG_DURATION);

`WATCHDOG_DISABLED` is not defined in this build, so the **IWDG runs with a
500 ms timeout**, and on STM32 the IWDG cannot be stopped by software once
started. The ROM bootloader never reloads it, so a jump from a running radio
would survive about half a second before the watchdog reset bounced it back
into the application. A menu entry that simply calls `SystemBootloaderJump()`
would not work.

Three ways round it, cheapest last:

1. **BOOT0 high at power-on.** Needs no firmware change at all. The IWDG is not
   running yet at reset, so the bootloader is free to sit there. Requires a
   `BOOT0` pad or pin to pull up — not yet located on this board; the `T2`/`T3`/
   `T4`/`T6` test points are candidates worth metering.
2. **Option bytes.** The F072 has `nSWBOOT0`/`nBOOT0`: clearing `nSWBOOT0` takes
   BOOT0 from the option bit instead of the pin, so the chip can be made to boot
   into the ROM bootloader with no pin at all. Invasive — get it wrong and the
   radio never runs its firmware again until the option bytes are put back.
3. **Jump early, before the watchdog starts.** The cleanest. Set a magic value
   in a `.noinit` variable, soft-reset, and have early boot code — ahead of
   `WDG_ENABLE` — see the flag, clear it, and jump. The IWDG is then never
   started, so DFU over the existing USB socket runs indefinitely. Clearing the
   flag *before* jumping means any mishap recovers on the next power cycle.

Not implemented. Route 3 is the one worth building, and it would make the
ST-Link unnecessary for every future update.

