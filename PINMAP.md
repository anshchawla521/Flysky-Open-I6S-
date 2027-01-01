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

> **Resolved later the same day.** PB6 and PB7 are the `TX`/`RX` firmware-update
> pads -- see *"CORRECTED 2026-12-28: the TX pad is PB6"* below. The guess at a
> two-colour indicator in this section was wrong; the section is kept because
> the disassembly of what the stock firmware does with the pins still stands.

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

### Two further UART-capable pins the firmware defines but does not use

> **These are not the `TX`/`RX` pads.** That was the guess when this section was
> written; the pads were later counted to pins 92/93 and are PB6/PB7. PC10 and
> PC11 remain genuinely idle and UART-capable, so the table is kept, but it
> describes spare pins, not the labelled pads.

Both are declared in `hal.h` for features that are **switched off in this
build**, so both pins are idle:

| Pad | Pin | Peripheral | Declared for | Compiled? |
| --- | --- | --- | --- | --- |
| TX | **PC10** | USART3_TX, AF1 | `AUX3_SERIAL` — DFPlayer audio | **no** (`DFPLAYER` absent) |
| RX | **PC11** | USART4_RX, AF0 | `AUX4_SERIAL` — FlySky digital gimbals | **no** (`FLYSKY_GIMBAL` absent) |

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
| PC10, PC11 | `DFPLAYER` and `FLYSKY_GIMBAL` both off | USART3_TX and USART4_RX — two different USARTs, not a pair. No known pad |
| PB6, PB7 | never referenced for `PCBI6S` | **USART1_TX / USART1_RX at AF0** — and these are the `TX`/`RX` update pads, pins 92/93. The best home for CRSF |
| PC1–PC5 | never referenced | ADC_IN11–15, free analogue channels |
| PC6–PC8, PD12–PD15 | i6X key matrix; `keysInit()` returns before it under `#if defined(PCBI6S)` | not scanned at all on this board |

Firmware silence is not evidence a pin is free on the PCB. `tools/12-pin-probe.ps1`
settles it by toggling the MCU's internal pull and watching whether the pin
follows.


## CORRECTED 2026-12-28: the TX pad is PB6 = USART1_TX. Wiring is CROSSED.

> **This section's original conclusion was backwards and is corrected below.**
> It claimed `TX` pad = PB7 and that wiring was label-to-label. A working ELRS
> link on 2026-12-28 proved the opposite. Read the correction at the end of
> this section before wiring anything.

Counted on the package by hand against a full pinout drawing. The pins carrying
these pads are `PB6` and `PB7` -- that part held up. **Which pad is which did
not.**

This file guessed these pads wrong three times before the count -- PC10/PC11,
then PA9/PA10, then PF9/PF10 -- each time by reasoning from what *ought* to be
true rather than from a measurement. Every one of those arguments was
internally consistent, and all three were wrong. The superseded sections have
been corrected in place where they were misleading; the pins are PB6/PB7.

From DS9826 Rev 6, Table 16, *Alternate functions selected through GPIOB_AFR
registers for port B*, verbatim:

| Pin | AF0 | AF1 | AF2 | AF3 | AF4 |
| --- | --- | --- | --- | --- | --- |
| PB6 | **USART1_TX** | I2C1_SCL | TIM16_CH1N | TSC_G5_IO3 | - |
| PB7 | **USART1_RX** | I2C1_SDA | TIM17_CH1N | TSC_G5_IO4 | USART4_CTS |

The original text here then claimed that the pad silkscreened `TX` lands on the
MCU's **receive** pin, reasoning that the pads must be labelled from the point
of view of the cable you plug in. **That was wrong**, and the reasoning was the
same kind that had already failed three times above.

### What a working link actually showed (2026-12-28)

Two independent measurements, both on hardware:

1. **Scope.** With the radio transmitting CRSF, the burst appears on the pad
   silkscreened **`TX`** -- a ~620 us frame every 4 ms, idle high at 3.3 V,
   clean square edges. The pad marked `RX` sat flat. Only `USART1_TX` = PB6
   generates that waveform.
2. **A link that works.** Wiring module `TX` -> pad `TX` and module `RX` ->
   pad `RX` gave *zero* bytes into the USART. **Crossing the two wires brought
   the link straight up**: `14-usart-probe.ps1` then read `isELRS = 1`,
   `major = 3`, `queryCompleted = 1`, with the circular RX DMA pointer running
   and `0xEA` (`CSRF_ADDRESS_RADIO`) frames in the FIFO.

So the pads are named from the **radio's own** point of view, like almost every
other board:

> **`TX` pad = PB6 = USART1_TX -- the radio TRANSMITS here**
> **`RX` pad = PB7 = USART1_RX -- the radio RECEIVES here**
>
> **Wire it CROSSED, the ordinary way:**
> module `TX` -> pad **`RX`**, module `RX` -> pad **`TX`**, plus common ground.

By the datasheet ordering that puts the `TX` pad at pin 92 and the `RX` pad at
pin 93, swapping the pin numbers claimed above. The pin *identities* (PB6 and
PB7, USART1 at AF0) were right throughout; only which pad sits on which was
inverted.

**No firmware change follows from this.** `TELEMETRY_TX_GPIO_PIN = GPIO_Pin_6`
in `hal.h` is correct and always was -- PB6 genuinely is `USART1_TX`. The error
was confined to prose describing which silkscreen label that pin reaches, so
every released binary is unaffected.

### This closes the "antiphase pair" question above

The section *"PB6 and PB7: an antiphase pair, purpose still unnamed"* earlier in
this file recorded that the stock firmware drives both as GPIO outputs, started
in antiphase and toggled slowly, and speculated about a two-colour indicator.
That speculation was unnecessary and is now withdrawn: **PB6 and PB7 are the
firmware-update pads.** Whatever the stock code does on them belongs to
FlySky's own updater and handshake, not to an indicator.

It also explains why the radio is completely unaffected when this port leaves
both pins alone: nothing on the board depends on them.

### There is a free hardware UART after all

The prediction that pads labelled `TX`/`RX` must be a real serial port was
right, and the earlier conclusion in this file that "there is no free hardware
UART" was wrong. **USART1 is available on PB6/PB7 at AF0, in full duplex, and
this firmware claims neither pin.**

That is worth more than it first appears, because it unpicks the compromise
documented in the README:

| | Today | With USART1 moved to PB6/PB7 |
| --- | --- | --- |
| CRSF signal | PA9, half duplex, one wire | PB6 + PB7, full duplex |
| Cost | rear button `SF` is disabled | **no button lost** |
| Where you solder | a button contact, found by continuity | a labelled pad |
| PA9/PA10 afterwards | consumed by CRSF | **free** -- and they are the ROM bootloader's UART |

The last row is the one that matters most. Moving CRSF off PA9/PA10 leaves the
mask-ROM bootloader's own UART unoccupied, so the radio keeps a cheap recovery
path (USB-TTL adapter, `BOOT0` high at reset) *and* gains ELRS, instead of
trading one for the other.

#### Sketch of the change

`hal.h` already selects the telemetry pins with `#if defined(CRSF_PIN_SWD)` /
`CRSF_PIN_PA10`. A third branch would follow the same shape. Note that
`TELEMETRY_GPIO` and `TELEMETRY_RCC_AHB1Periph` are currently hard-wired to
port A and would have to move with it, and that the alternate function number
differs -- PA9/PA10 are AF1, **PB6/PB7 are AF0**:

    #define TELEMETRY_RCC_AHB1Periph  (RCC_AHBPeriph_GPIOB | RCC_AHBPeriph_DMA1)
    #define TELEMETRY_GPIO            GPIOB
    #define TELEMETRY_TX_GPIO_PIN     GPIO_Pin_6      // PB6, USART1_TX
    #define TELEMETRY_RX_GPIO         GPIOB
    #define TELEMETRY_RX_GPIO_PIN     GPIO_Pin_7      // PB7, USART1_RX
    #define TELEMETRY_TX_GPIO_AF      GPIO_AF_0
    #define TELEMETRY_RX_GPIO_AF      GPIO_AF_0

The USART and both DMA channels are unchanged, because it is still USART1.
`keys_driver.cpp` would no longer need its `if (pin == GPIO_Pin_9) pressed =
false;` special case.

#### Implemented as `CRSF_PIN_PB67` (built, not yet tested on hardware)

The option exists and compiles:

    cmake ... -DCRSF_PIN_SWD=OFF -DCRSF_PIN_PB67=YES

It implies `CRSF_FULLDUPLEX`, and CMake says so, because PB6 and PB7 are two
separate pins and full duplex also suppresses the signal inversion the
half-duplex path applies -- which a standard ELRS receiver does not want.
Setting it while `CRSF_PIN_SWD` is still on (it defaults **ON** upstream)
overrides `CRSF_PIN_SWD` with a message rather than silently losing to it in
`hal.h`.

What was verified after building:

| Check | Result |
| --- | --- |
| Build | OK, **124,624 B flash (95%)**, RAM unchanged at 15,476 B |
| vs the PA9 half-duplex build | **1,612 bytes smaller** -- full duplex drops the direction-switching and inversion code |
| `-DCRSF_PIN_PB67`, `-DCRSF_FULLDUPLEX` in `flags.make` | both present; `-DCRSF_PIN_SWD` absent |
| Preprocessed `telemetryPortInit` | GPIO base `0x48000400` = **GPIOB**; `GPIO_PinAFConfig` pin sources **6** and **7**, both **AF0** |
| Inversion / half duplex | no `USART_InvPinCmd`, no `USART_CR3_HDSEL` |
| Preprocessed `keys_driver` | **no `pressed = false`** anywhere -- both rear buttons stay live |
| Default PA9 build after the change | still builds, 126,236 B, byte-identical size to before |
| `RCC_AHB1_LIST` / `RCC_APB2_LIST` expansion | identical in both builds: AHBENR `0x007E0041`, APB2ENR `0x00075A01`, USART1 bit 14 set |

The last row matters because `TELEMETRY_RCC_AHB1Periph` *is* consumed on this
target, through `RCC_AHB1_LIST` in `boardInit()`. Moving it from GPIOA to GPIOB
turns out not to change the mask at all: `ADC_RCC_AHB1Periph` already enables
both ports unconditionally, and USART1's clock comes from
`AUX_SERIAL_RCC_APB2Periph`, which is always in the APB2 list.

One ordering trap worth knowing: `keys_driver.cpp` disables **both** rear
buttons under plain `CRSF_FULLDUPLEX`, on the assumption that full duplex means
PA9 + PA10. The `CRSF_PIN_PB67` test therefore has to come **first** in that
`#if` chain, or enabling the option would silently kill `SE` and `SF` -- the
exact thing it exists to prevent.

#### Flashed and verified on hardware (2026-12-27)

Written to the radio and read back: 124,624 bytes, device SHA-256
`44c35878...2a9cf157`, identical to the built image. Target healthy throughout
(3.2907 V, device id `0x20016448`, RDP unlocked, `FLASH_WRPR 0xFFFFFFFF`).

**Both rear buttons work**, confirmed three independent ways:

| Evidence | Result |
| --- | --- |
| On screen | `SE` and `SF` boxes both respond on the main-screen Inputs page |
| Raw pins, polled over SWD without halting | 19 clean transitions on `GPIOA->IDR`: PA10 (SE) and PA9 (SF) each 1 -> 0 -> 1, and `0xE000` with both pressed |
| Firmware switch layer, `switchesPos` at `0x20000410` | `0x9249` = bits 0, 3, 6, 9, **12**, **15** = SA0, SB0, SC0, SD0, **SE0**, **SF0** -- all six switches reporting |

So the `#if` ordering in `keys_driver.cpp` is right: `CRSF_PIN_PB67` does not
cost a rear button, which was the entire point of the option.

One thing to know if you probe this yourself: `switchesPos` reads **0** until
the mixer has run once. Straight after a reflash the radio sits in a startup
state where it is still zero while `g_tmr10ms` is already advancing, which
looks like a fault and is not one.

**CRSF LINK CONFIRMED WORKING 2026-12-28.** An ExpressLRS receiver flashed as a
full-duplex internal TX module, wired to these pads, brought the link up:
`14-usart-probe.ps1` read `isELRS = 1`, `major = 3`, `queryCompleted = 1`, with
the RX DMA pointer advancing and `0xEA` frames in the FIFO, at 400,000 baud and
with no framing errors.

**Wire it CROSSED:** module `TX` -> pad **`RX`**, module `RX` -> pad **`TX`**,
plus common ground. The pads are named from the radio's own point of view, so
the ordinary crossover applies. An earlier version of this file said the exact
opposite -- see the correction near *"the TX pad is PB6"* above, and do not
trust any older copy of this paragraph.

The pad measurements that did hold up: continuity from pad to pin reads
**0 ohms**, so there is no series resistor. A shunt ESD capacitor reads open on
a resistance range and `tools/12-pin-probe.ps1` has still not been run -- but
the scope capture of the radio's own output shows clean square edges with no
visible rounding, so there is no significant capacitance on the `TX` pad at
least.

Two further notes from bringing it up:

- **The module auto-detects the handset baud.** With the radio temporarily
  forced to 115,200 by writing `BRR` over SWD, the link still worked, and it
  recovered on its own when the radio was put back to 400,000. So the
  420k-versus-400k worry recorded elsewhere is not the obstacle it looks like
  on an ELRS 3.x module.
- **A wrong-way link is silent, not noisy.** Output-to-output and
  input-to-input produced zero bytes *and* zero framing errors. If you see
  bytes arriving with `FE` set, that is a baud problem; if you see nothing at
  all with clean flags, suspect the wiring direction first.

### What the ROM bootloader actually offers

Correcting this file a second time, from the datasheet rather than from
recollection. DS9826 section 3.3, *Boot modes*, verbatim:

> The boot loader is located in System Memory. It is used to reprogram the Flash
> memory by using USART on pins PA14/PA15, or PA9/PA10 or I2C on pins PB6/PB7 or
> through the USB DFU interface.

The earlier claim here that the bootloader's second USART is PA2/PA3 was
therefore **wrong** -- it is PA14/PA15. In full:

| Bootloader interface | Pins | What they are on this board |
| --- | --- | --- |
| USART1 | PA9 / PA10 | the `KEY1`/`KEY2` pads -- rear buttons `SF`/`SE` |
| USART2 | PA14 / PA15 | PA14 is SWCLK; PA15 is the touch panel reset |
| I2C1 | PB6 / PB7 | **unclaimed by this firmware** |
| USB DFU | PA11 / PA12 | the existing USB socket |

### BOOT0 is a dedicated pin, number 94

Worth recording, because the note further down this file says the `BOOT0` pad
is "not yet located". On the 100-pin package `BOOT0` is **not** multiplexed
with a GPIO -- it has a pin to itself, and its neighbours are interesting:

| LQFP100 pin | Name |
| --- | --- |
| 92 | PB6 |
| 93 | PB7 |
| 94 | **BOOT0** |
| 95 | PB8 |

Pins 92, 93 and 94 are adjacent, on the edge opposite the pin-1 edge. All three
matter together: PB6/PB7 are the only pins this firmware leaves unclaimed, and
they are also the bootloader's I2C pins. A recovery harness tapping 92/93/94
would need no firmware support whatsoever.

Whether any of the three reaches a pad, via or test point is **not yet
measured**.

### The pin count, and the tool that would have avoided three wrong guesses

For the record, the edge map the count was made against. Numbering runs
counter-clockwise from the pin-1 dot, viewed from the top:

| Edge from the dot | Pins | Contents in order |
| --- | --- | --- |
| first | 1-25 | PE2, PE3, PE4, PE5, PE6, VBAT, PC13, PC14, PC15, PF9, PF10, PF0, PF1, NRST, PC0, PC1, PC2, PC3, PF2, VSSA, VDDA, PF3, PA0, PA1, PA2 |
| second | 26-50 | PA3, VSS, VDD, PA4, PA5, PA6, PA7, PC4, PC5, PB0, PB1, PB2, PE7-PE15, PB10, PB11, VSS, VDD |
| third | 51-75 | PB12-PB15, PD8-PD15, PC6, PC7, PC8, PC9, PA8, PA9, PA10, PA11, PA12, PA13, PF6, VSS, VDDIO2 |
| fourth | 76-100 | PA14, PA15, PC10, PC11, PC12, PD0-PD7, PB3, PB4, PB5, **PB6**, **PB7**, **BOOT0**, PB8, PB9, PE0, PE1, VSS, VDD |

#### Testing switches on this build: there is no diagnostics menu

Worth recording, because the obvious route does not exist here. OpenTX's
keys-and-switches diagnostic page sits behind **`MENU_DIAG_ANAS_KEYS`**, and
that define is not set in this configuration -- not in `flags.make`, not in any
header. `radio_diagkeys.cpp` is compiled, but the Debug row on Radio Settings
-> Hardware that would reach it is `#if`'d out, so nothing navigates there.

Use the **main screen's Inputs page** instead -- the one with the stick and pot
graphics. `view_main.cpp` has a `PCBI6X` branch that draws all six switch boxes
at fixed positions:

| | Left column | Right column |
| --- | --- | --- |
| row 1 | SA | SC |
| row 2 | SB | SD |
| row 3 | **SE** | **SF** |

It is a real test rather than a proxy: `getValue()` for a switch source calls
`switchState()` directly (`mixer.cpp:343`) instead of reading any cached value,
so the boxes show the live pin read.

#### Identifying a pad electrically

`tools/13-pad-identify.ps1` answers the same question electrically, with no
counting: it sets every candidate pin to input with its internal pull-up and
reports which one is dragged low when the pad is tied to ground through 1k.
Both pads have since been counted -- 93 and 92 -- so the script is no longer
needed to identify them. It is still worth a run to check neither pad is a
shared net.

### Jumping to DFU: BUILT, and confirmed on hardware 2027-01-01

**USB DFU flashing works on this radio. Plug in the cable, pick `Bootloader`
from the USB pop-up, and the radio re-enters the chip's ROM bootloader; it
enumerates on the PC as `USB\VID_0483&PID_DF11` ("STM32  BOOTLOADER") and
STM32CubeProgrammer writes to `0x08000000` over USB with no ST-Link attached.
Verified end to end: a build flashed this way came up running.**

The screen freezes and the LEDs go dark while it sits there. That is correct —
the ROM bootloader drives neither, and the power latch is released, so the
radio is running on USB bus power alone. Do not pull the cable mid-write.

How it is built, in two pieces:

- `radio/src/main.cpp` — the `Bootloader` item in `onUSBConnectMenu()` writes
  the magic `0xB007DF11` to the fixed address `0x20003FF0` (the top 16 bytes of
  SRAM, just under the initial MSP at `0x20004000`) and calls
  `NVIC_SystemReset()`.
- `radio/src/targets/flysky/startup_stm32f072.s` — `Reset_Handler` tests that
  word before anything else is initialised. On a match it **clears the flag
  first**, enables the SYSCFG clock, sets `MEM_MODE` to system flash, loads SP
  and PC from `0x1FFFC800`, and branches. Clearing before jumping means any
  mishap recovers on the next power cycle.

That is route 3 below, with a fixed SRAM address in place of a linker-placed
`.noinit` variable. `SystemBootloaderJump()` in `board.cpp` is *not* the path
that runs — it is still only reachable from the `BOOTLOADER_KEYS` trim
combination in `boardInit()`, and a jump from a running radio still fails for
the reason this section originally gave:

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
   running yet at reset, so the bootloader is free to sit there. `BOOT0` is
   LQFP100 **pin 94**, a dedicated pin between PB7 (93) and PB8 (95); whether
   it reaches a pad is still unmeasured, and the `T2`/`T3`/`T4`/`T6` test
   points are candidates worth metering.
2. **Option bytes.** The F072 has `nSWBOOT0`/`nBOOT0`: clearing `nSWBOOT0` takes
   BOOT0 from the option bit instead of the pin, so the chip can be made to boot
   into the ROM bootloader with no pin at all. Invasive — get it wrong and the
   radio never runs its firmware again until the option bytes are put back.
3. **Jump early, before the watchdog starts.** The cleanest. Set a magic value
   in a `.noinit` variable, soft-reset, and have early boot code — ahead of
   `WDG_ENABLE` — see the flag, clear it, and jump. The IWDG is then never
   started, so DFU over the existing USB socket runs indefinitely. Clearing the
   flag *before* jumping means any mishap recovers on the next power cycle.

**Route 3 is implemented and proven — see the top of this section.** Routes 1
and 2 remain untried and are no longer needed; `BOOT0` (pin 94) has still never
been traced to a pad, and the option bytes have not been touched.

**Lesson, and it cost a wrong answer on 2027-01-01.** This section said "Not
implemented" long after `main.cpp` and `startup_stm32f072.s` said otherwise. I
read the prose, told the user USB flashing was impossible, and was corrected by
the radio — which was already sitting in DFU. The repo's own rule is *measure
before believing*, and the code is the measurement: a doc that describes what
the firmware does is a claim about code, so check the code before repeating it.
When a section proposes routes and says none is built, grep for the thing it
proposes before trusting the verdict.

