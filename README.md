# OpenI6S 2.3.0.3 — V3.0 / genuine STM32 variant

OpenI6S is an OpenTX-based firmware for the **FlySky FS-i6S** touch-screen
transmitter. It adds ELRS/CRSF support, glowing power-button LEDs, USB joystick
and USB backup.

**This fork is adapted for a board revision V3.0 carrying a genuine
STMicroelectronics STM32F072 — not the APM32F072 of the upstream project.**

Not affiliated with FlySky. Flash at your own risk.

---

## ⚠️ Read this first: there are two different i6S boards

The upstream OpenI6S project was developed on a **V3.2** board with a **Geehy
APM32F072** clone. This fork targets a **V3.0** board with the **original ST
chip**, and the two are *not* wired the same.

| | Upstream OpenI6S | **This fork** |
|---|---|---|
| PCB revision | **FS_I6S_V3.2** | **FS_I6S_V3.0** |
| Manufacturing date | 2018/10/15 | 2016/03/16 |
| Microcontroller | **APM32F072VBT6** (Geehy clone) | **STM32F072VB** (genuine ST) |
| USB DFU VID:PID | `314b:0106` | `0483:df11` |

> Photos of both boards will be added to [`docs/photos/`](docs/photos/).

**Check your board label before flashing anything from here.** If it reads
FS_I6S_V3.2, use [upstream](https://github.com/Rakish123/Flysky-Open-I6S-)
instead — or set `TP_I2C_IS_I2C2` to `0` in
[`radio/src/targets/flysky/touch_driver.cpp`](radio/src/targets/flysky/touch_driver.cpp)
and rebuild.

### What actually had to change

The APM32 is pin- and register-compatible with the STM32, so the *chip* was
never the problem. The **board wiring** is. Verified by halting this radio's own
stock FlySky firmware over SWD and reading its live peripheral registers:

| | Upstream (V3.2) | **This board (V3.0), measured** |
|---|---|---|
| Touch panel bus | I2C**1** | **I2C2** |
| SCL / SDA | PB8 / PB9 | **PB10 / PB11** |
| I2C1 | in use | **unused — every register reads `0x00000000`** |
| PB8 / PB9 | I2C1 alternate function | **plain GPIO outputs, driven high** |

Flashing the upstream build on a V3.0 board therefore leaves the **touchscreen
completely dead**, with no error and no crash. Since the i6S has no menu keys
and this firmware navigates entirely by touch gestures, that bricks the user
interface rather than merely degrading it. (Upstream's troubleshooting table
blames a "wrong build" for dead touch — on a V3.0 board the real cause is this
bus difference.)

A second, subtler difference: on the STM32F0, **I2C1 can be clocked from the
8 MHz HSI, but I2C2 is always clocked from PCLK.** This firmware runs
SYSCLK = PCLK = 48 MHz, so upstream's bus timing — computed for 8 MHz — would
have been six times too slow even after moving the pins. This fork uses the
timing the stock firmware itself programs (`0x10950C27`, ~400 kHz at 48 MHz),
which is known-good on this board and on a bus it shares with the onboard I2C
EEPROM at address `0x50`.

**Touch and the EEPROM share one bus on this board.** The port's `hal.h` already
placed the 24Cxx EEPROM on I2C2 at `PB10`/`PB11`, address `0xA0` (`0x50 << 1`) —
independently confirming the measurement, and showing the touch driver was the
only thing pointed at the wrong bus. Because the two now share a peripheral
(they did not on V3.2), `i2c_driver.cpp` is the single owner of the pins, timing
and error recovery, and the touch driver defers to it. Without that, a touch
poll every 10 ms could reset the peripheral underneath a model or settings
write.

**ELRS has also been moved off the SWD pins.** Upstream puts CRSF on PA14
(SWCLK) and PA15 — but PA15 is the touch panel's reset line, and PA14 is the
only debug route back if a flash goes wrong. This fork builds with
`CRSF_PIN_SWD=OFF`, putting telemetry on **USART1 (PA9/PA10)** instead.

A complete, measured pin map for this board is in **[`PINMAP.md`](PINMAP.md)**,
with supporting register evidence in [`HARDWARE.md`](HARDWARE.md) and the raw
probe log in [`evidence/`](evidence/).

---

## Status on this board

| Item | State |
|---|---|
| Stock firmware backup | **Done** — two independent dumps, matching SHA-256 |
| Restore to stock | **Done and verified** — radio boots normally afterwards |
| V3.0 pin map | **Measured** from the running stock firmware |
| Touch on I2C2 | **Ported**, builds clean — **not yet tested on hardware** |
| ELRS off the SWD pins | **Done** |
| LCD / key / ADC pin map | Matches upstream (verified against measurements) |

Build size — **RAM, not flash, is the binding constraint**:

| | Used | Free |
|---|---|---|
| Flash | 122,492 / 131,072 (93%) | 8,580 B |
| RAM | 15,364 / 16,384 (93%) | **1,020 B** |

---

## What works

- Boot, touch UI, EEPROM model storage, sticks and switches, internal FlySky
  module binding
- ELRS/CRSF on USART1 (PA9/PA10)
- Power-button LEDs glow (PD10/PD11); Hardware menu option "Thr centr" for a
  spring-centred left stick (off by default)
- USB joystick and USB mass-storage backup
- Update from the touch menu (Bootloader item) over DFU
- Flight modes (5 modes, per-mode trims, switch selectable)
- "Save settings" in the main-screen pop-up
- INAV Lite telemetry screen for INAV flight controllers over CRSF/ELRS
- Not included: Lua, GVARS, AFHDS 1 (the internal module speaks AFHDS 2A only)

---

## Before you start

1. **Check the board label reads FS_I6S_V3.0.** See the warning above.
2. **Back up the stock firmware first.** `tools/` does this over SWD and refuses
   to accept a dump unless two independent reads hash identically.
3. **Dump your own.** FlySky's stock firmware is proprietary and is *not*
   committed here. [`backup/sha256.txt`](backup/) records the hashes measured
   from a V3.0 board, so you can confirm your own dump matches — but the image
   itself is yours to make, not ours to redistribute.

### Readout protection

This V3.0 board shipped with **RDP off**, so its stock firmware was readable:

    FLASH_OBR  = 0xffffff00   (RDP bits clear)
    FLASH_WRPR = 0xffffffff   (no write protection)
    RDP byte   = 0xAA         (level 0)

Newer units ship read-protected. Clearing RDP **mass-erases the flash**, so on
those the stock firmware is lost the moment you unlock the chip — there is no
way to back it up first.

---

## Flashing with an ST-Link

The i6S exposes no test points for the MCU, so the ST-Link is soldered directly
to the chip.

| ST-Link V2 | Radio |
|---|---|
| SWDIO | PA13 |
| SWCLK | PA14 |
| GND | board ground |
| Pin 1 — VAPP | MCU 3.3 V rail (sense only) |

**Check the reported target voltage before trusting a session** — it should read
~3.3 V. On this board a failing pin-1 joint read 2.3–2.7 V while *intermittently
working*, which produced far more confusing failures than a clean break would
have.

Run from `tools/`. Scripts 01–03 and 05–06 are read-only; **04 is the only one
that writes to flash.**

```powershell
.\01-identify.ps1        # chip ID, flash size, readout protection, read test
.\02-backup.ps1          # two independent dumps, refuses unless hashes match
python -I .\03-check-dump.py ..\backup\fsi6s-v3.0-stock-flash.bin
.\05-probe-hardware.ps1  # read live peripheral config from stock firmware
python -I .\06-decode-probe.py ..\evidence\probe-v30-stock-peripherals.log
.\04-restore.ps1         # WRITES: restore the stock dump, then verify
```

Because this board has a genuine ST chip, plain OpenOCD works and
STM32CubeProgrammer is not required. (Upstream recommends CubeProgrammer because
the ST-LINK Utility's mass erase fails on the APM32.)

### If the radio freezes

A halted core leaves the radio stuck on whatever was on screen, and **the power
button will not switch it off**, because the i6S holds its own power in
software. Disconnect and reconnect the battery. Every script here resumes the
core before exiting, so this should not happen — if it does, something exited
abnormally.

---

## Building

This repository holds **only the changed files**; they are applied over upstream
OpenI6X commit `80bed13`. `tools/build-i6s.sh` reproduces the whole thing, and
`.github/workflows/build-i6s.yml` does the same in CI.

Note for Windows: OpenI6X emits its linker flag as `-T${...}` unquoted, so a
project path containing a space fails with *"cannot open linker script file"*.
The build script patches this.

---

## Touch navigation

The FS-i6S has no menu keys, so the touch screen replaces them. Gestures work
anywhere on the screen.

| Gesture | Action |
| --- | --- |
| Tap the top strip, or swipe up | Up |
| Tap the bottom strip, or swipe down | Down |
| Tap the left strip, swipe left, or touch with two fingers | Back / exit |
| Tap the right strip, or swipe right | Right (next page, or open an item) |
| Tap the centre (in menus) | Enter / select / edit a value |
| Double-tap the centre of the main screen | Pop-up: Save settings, Reset, Statistics |
| Hold the centre (about 0.25 s) | Long Enter: model menu from the main screen |
| Hold the right strip | Radio settings from the main screen |
| Hold the top or bottom strip on the main screen | Statistics / telemetry screens |
| Hold a strip in a menu | Key repeat (for fast value changes) |

Screen layout for taps: top and bottom quarters are the Up and Down strips; the
left third is Back; the right quarter is Right; the area in between is Enter.

**Editing values:** tap the centre to edit, then Up/Down to change, then tap the
centre again to confirm. **Editing names:** an on-screen keyboard appears.

**Touch trims:** the trim bars run along the screen edges. To avoid accidental
changes, **hold a trim bar for about 2 seconds** until it beeps and its marker
turns solid black; for 3 seconds after your last touch you can then tap to
adjust. Enable under Radio Setup > "Touch trims".

---

## Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| **Touch dead after flashing** | On a V3.0 board, an upstream (V3.2) build drives I2C1; this board's panel is on I2C2. Use this fork |
| Black screen with jumper fitted | The DFU loader is running; remove the jumper |
| "Flash complete" but old firmware | Erase was refused (read protection) |
| Radio stuck on a screen, won't power off | Core left halted by a debugger; disconnect the battery |
| ST-Link reads 2.3–2.7 V | Failing VAPP solder joint — reflow it before writing anything |
| ST-Link cannot connect | Try connect-under-reset; check GND; try a slower SWD speed |

---

## Credits and licence

Based on OpenTX and [OpenI6X](https://github.com/OpenI6X/opentx), released under
**GPLv2**.

The i6S port, including the FT6236 touch driver and the gesture-to-key mapping
that makes this radio usable without menu keys, is the work of
[Rakish123/Flysky-Open-I6S-](https://github.com/Rakish123/Flysky-Open-I6S-).
This fork only adapts it to the V3.0 / genuine-STM32 board and adds the SWD
backup, restore and hardware-probing tooling.
