# OpenI6S 2.3.0.3 — V3.0 / genuine STM32 variant

OpenI6S is an OpenTX-based firmware for the **FlySky FS-i6S** touch-screen
transmitter. It adds ELRS/CRSF support, glowing power-button LEDs, USB joystick
and USB backup.

This fork runs it on a **board revision V3.0 with a genuine STMicroelectronics
STM32F072**, rather than the APM32F072 of the upstream project, and adds SWD
tooling for backing up and restoring the original FlySky firmware.

Not affiliated with FlySky. Flash at your own risk.

---

## How the pieces fit

OpenTX was already portable and ExpressLRS was already standard. **Neither end
of this system had to be touched.** The whole of this project is the layer
between them — the code that tells a hardware-independent firmware where this
particular board put its pins, and which features have to go to make the result
fit in 128 KiB.

    ┌─ NOT OURS ───────────────────────────────────────────────────┐
    │ Core firmware   OpenTX 2.3, shared with EdgeTX, OpenI6X      │
    │ Mixers, models, menus, telemetry, the ELRS screens.          │
    │ Written against an abstract radio. Names no pins.            │
    └──────────────────────────────────────────────────────────────┘
                  │  needs to be told where the pins are
    ┌─ OURS — ALL OF IT ───────────────────────────────────────────┐
    │ Adaptation      hal.h pin map, touch / RF / USART drivers,   │
    │                 trims to fit 128 KiB flash and 16 KiB RAM    │
    │ The only layer that had to be written for this board.        │
    ├─ GIVEN ──────────────────────────────────────────────────────┤
    │ FS-i6S V3.0  ·  STM32F072VB  ·  pads TX/RX = PB6/PB7         │
    └──────────────────────────────────────────────────────────────┘

                 ════ CRSF · 400 kBd · full duplex ════
                  a standard both sides already spoke

    ┌─ NOT OURS ───────────────────────────────────────────────────┐
    │ ExpressLRS 3.x  on an ESP32 or an ESP8285                    │
    │ Module silicon and module firmware may both change.          │
    │ What we say to it does not.                                  │
    └──────────────────────────────────────────────────────────────┘

Read it as a chain rather than a hierarchy. The top band is written against an
abstract radio and never names a pin; it is the same code whether it ends up on
an i6S or on a Taranis. The bottom band may be an ESP32 or an ESP8285, may be
any vendor's receiver reflashed as a transmitter, and may replace its firmware
wholesale between releases — and none of that reaches us, because CRSF sits in
between and CRSF does not move.

So the two ends were fixed before this repository existed, and everything that
makes this a *port* lives in the single band in the middle: the pin map in
[`PINMAP.md`](PINMAP.md), the drivers in `radio/src/targets/flysky/`, and the
features listed under "Disabled in this build to fit". When something here is
broken, that band is where it is broken — the question is almost never "is
OpenTX wrong" or "is ExpressLRS wrong".

"Ours" there means the port, not this repository alone: OpenI6X wrote most of
that band, and this fork's share of it is the three items under
[What this fork actually changes](#what-this-fork-actually-changes).

---

## The two i6S boards

| | Upstream OpenI6S | **This fork** |
|---|---|---|
| PCB revision | **FS_I6S_V3.2** | **FS_I6S_V3.0** |
| Manufacturing date | 2018/10/15 | 2016/03/16 |
| Microcontroller | **APM32F072VBT6** (Geehy clone) | **STM32F072VB** (genuine ST) |
| USB DFU VID:PID | `314b:0106` | `0483:df11` |

> Photos of both boards will be added to [`docs/photos/`](docs/photos/).

**The good news, established by measurement: the two boards are wired the
same.** The display, the RF module, the ADC channels, the power latch and — the
one that was in doubt — the touch panel all sit on the same pins. The APM32 is
pin- and register-compatible with the STM32, so upstream's firmware is
fundamentally correct on this board.

A complete, measured pin map is in **[`PINMAP.md`](PINMAP.md)**, with the
supporting register dumps in [`HARDWARE.md`](HARDWARE.md) and the raw logs in
[`evidence/`](evidence/).

### Photographs of this board

Both pictures are of **this project's V3.0 board**. There is no photograph of a
V3.2 / APM32 board here yet, so nothing below should be read as showing one.

![FS-i6S V3.0 main board with a genuine ST STM32F072](assets/v30-mainboard-stm32f072.jpg)

The silkscreen reads **`FS_I6S_V3.0`** and **`2016/03/16`**, and the MCU carries
the ST logo over **`STM32F072`** — the combination this fork is built for. Also
visible: the shielded A7105 RF can with its `ANT1`/`ANT2` pads, the buzzer at top
right, and the blue ST-Link wires added for this work.

Two details worth pointing out, because both cost time earlier in this project:

- **There are SWD pads, and they are labelled.** `WCLK` and `TRST` are printed
  on the silkscreen near the left edge. The initial assumption here was that the
  board had no test points and the ST-Link would have to go directly onto the
  MCU pins. It does not.
- **The silkscreen names many of the signals this port had to rediscover** —
  `LCD-CS`, `LCD-RST`, `LCD-RS`, `LCD-RD`, `LCD-RW`, `BATERY`, `VRA`, `VRB`,
  `SWC`, `SWD`, `PPM`, `USB_DP`/`USB_DN`, `+VBAT`. Anyone repeating the pin
  mapping should read the board before reading the firmware.

![FS-i6S V3.0 interior, whole transmitter](assets/v30-interior-overview.jpg)

The wider view shows both gimbals, the switch sub-boards, and the two knob
daughterboards marked **`FS-I6S-VR-L`** and **`FS-I6S-VR-R`** (dated
`20160628`) — the VrA and VrB potentiometers that land on PA6 and PA7.

### What this fork actually changes

1. **ELRS moved off the SWD pins.** Upstream defaults to `CRSF_PIN_SWD=ON`,
   putting CRSF on PA14 (SWCLK) and PA15. But **PA15 is the touch panel's reset
   line**, and PA14 is the only debug route back if a flash goes wrong. This
   fork builds with `CRSF_PIN_SWD=OFF`, which puts telemetry on **USART1
   (PA9/PA10)** — a full hardware UART with DMA in both directions. Upstream's
   own header calls the PA14 route a "test variant".
2. **The linker script path is quoted** in `radio/src/CMakeLists.txt`. It was
   emitted as `-T${...}` unquoted, so any build whose project directory contains
   a space failed with *"cannot open linker script file"*, truncated at the
   space.
3. **SWD tooling** for identification, verified backup, restore and live
   hardware probing — see below.

That is all. No pin reassignment was needed.

---

## A wrong turn worth recording

If you read the register dump in [`HARDWARE.md`](HARDWARE.md), it looks at first
glance like the touch panel must be on a different bus on V3.0. The stock
firmware shows:

- `RCC_APB1ENR = 0x00C00102` — **I2C2 clocked, I2C1 not clocked**
- every I2C1 register reading `0x00000000`
- **PB8/PB9 as plain GPIO outputs, both idle high** — not I2C alternate function
- I2C2 live on PB10/PB11 (AF1, open-drain) with a real bus timing

Upstream drives the panel with the **I2C1 peripheral on PB8/PB9**, so this reads
as a contradiction, and the obvious conclusion is that V3.0 moved the panel to
I2C2. **That conclusion is wrong**, and this fork briefly shipped it.

A bus scan settled it, with the board's EEPROM as a positive control
(`tools/07-i2c-scan.ps1`, `tools/08-touch-locate.ps1`):

| Bus | Method | Addresses that answered |
|---|---|---|
| I2C2 (PB10/PB11) | peripheral, full `0x08`–`0x77` sweep | **`0x50` only** — the 24Cxx EEPROM |
| I2C2, after pulsing the PA15 reset | same | **`0x50` only** |
| **PB8/PB9** | **bit-banged software master** | **`0x38` — the FT6236** |

The stock firmware **bit-bangs** the touch panel on PB8/PB9 instead of using the
I2C1 peripheral. That is why the peripheral reads as untouched, and why those two
pins are GPIO outputs sitting idle high.

**An unused peripheral tells you nothing about what is wired to its pins.** The
panel is on PB8/PB9 exactly as upstream assumed; driving it with the real I2C1
peripheral (AF1 on those pins) is perfectly valid, and is what both upstream and
this fork do.

I2C2 belongs to the EEPROM alone, which the scan confirms and which `hal.h`
already said: `I2C = I2C2`, `PB10`/`PB11`, `I2C_ADDRESS_EEPROM = 0xA0`
(`0x50 << 1`).

---

## Status on this board

| Item | State |
|---|---|
| Stock firmware backup | **Done** — two independent dumps, matching SHA-256 |
| Restore to stock | **Done and verified** — radio boots normally afterwards |
| V3.0 pin map | **Measured**, and touch confirmed by bus scan |
| Touch controller at 0x38 on PB8/PB9 | **Confirmed on hardware** |
| ELRS off the SWD pins | **Done** |
| **This firmware flashed and running** | **Done** — write verified against the device |
| **Touch working under this firmware** | **Confirmed** — `fails=0`, `backoff=0`, panel reporting fingers |
| **USB mass storage** | **Confirmed on hardware** — the drive mounts |
| **A7105 RF chip present and on SPI1** | **Confirmed** — ID reads back `0x5475C52A` |
| **Binding to a receiver** | **Confirmed on hardware** — bind done, RSSI 99 |
| **Telemetry returning from the receiver** | **Confirmed** — `telemetryStreaming` 99 |
| **USB joystick mode** | **Confirmed** — enumerates as a generic gamepad |
| **CRSF sensor discovery** | **Confirmed on hardware** — ELRS link stats and all sensors discover |
| **Firmware update over USB DFU** | **Confirmed on hardware** — flashed with no ST-Link attached |

Build size — **RAM, not flash, is the binding constraint**. Both released
images, as of v1.0.3-v30:

| | `openi6s-v30.bin` (CRSF on PA9) | `openi6s-v30-crsf-pb67.bin` |
|---|---|---|
| Flash | 126,276 / 131,072 (96%) — 4,796 B free | 124,664 / 131,072 (95%) — 6,408 B free |
| RAM | 15,480 / 16,384 (94%) — **904 B free** | 15,480 / 16,384 (94%) — **904 B free** |

The PB67 image is 1,612 B smaller because full duplex drops the
direction-switching and signal-inversion code. RAM is identical.

The RAM figure already includes the 1 KiB main stack and both RTOS task stacks
(`menusStack` 2,240 B, `mixerStack` 1,600 B), so the free bytes are genuinely
spare rather than stack headroom — `STM32F072VB_FLASH.ld` spends
`_Main_Stack_Size` inside a `._user_heap_stack ... >RAM` section.

If you need RAM, the best single lever is `MAX_TELEMETRY_SENSORS` in
`dataconstants.h`. Measured, on `PCBI6X` it is **40**, and each slot costs
32 B in `telemetryItems` (1,280 B total) plus 14 B in `g_model.telemetrySensors`
(560 B) — 1,840 B between them. Cutting it to 24 frees 736 B, more than
removing the entire internal RF stack would. It is not free: the size of
`ModelData` changes, so the `CHKSIZE(ModelData, 2921)` static assert has to be
updated and saved models become invalid, and `inavRun()` loops to the same
constant to find its sensors by label.

---

## What works

- Boot, touch UI, EEPROM model storage, sticks and switches, internal FlySky
  module binding
- ELRS/CRSF on USART1 (PA9/PA10), with the internal AFHDS2A module and the
  external CRSF module selectable **per model** in Model Setup
- Power-button LEDs glow (PD10/PD11); Hardware menu "Thr centr" for a
  spring-centred left stick (off by default)
- USB joystick and USB mass-storage backup
- Update from the touch menu (Bootloader item) over DFU
- Flight modes (5 modes, per-mode trims, switch selectable)
- INAV Lite telemetry screen over CRSF/ELRS
- Not included: Lua, GVARS, AFHDS 1

---

## What does not work

Nothing here is a bug report — these are deliberate consequences of a 128 KiB /
16 KiB Cortex-M0 with no SD card. The build currently sits at **95–96% of flash
and 94% of RAM (908 bytes free)**, so the list is as much about what there is no
room for as what is unsupported.

### Absent because the hardware has no SD card

The i6S has no card slot at all, and `SDCARD` is not compiled. Everything OpenTX
normally keeps on the card is therefore gone:

- **No Lua scripting** (`LUA`, `LUA_COMPILER` off) — no scripts, no custom
  telemetry screens, no one-time wizards.
- **No voice or sound files** (`AUDIO`, `VOICE` off). Alerts are buzzer tones
  only, through the PA8 piezo. There is no speech, no WAV playback, no custom
  sound packs.
- **No logging.** Flight logs, telemetry logs and debug traces have nowhere to go.
- **No model images, no splash customisation beyond the compiled-in default.**
- **No drag-and-drop firmware update.** USB mass storage exposes `FIRMWAR.BIN`
  read-only: `fat12Write()` ignores writes to it, silently, so copying an image
  onto the volume looks like it worked and changes nothing. Updating over USB
  goes through DFU instead — see below.
- **No USB serial, and no ELRS passthrough flashing.** The CDC/VCP layer exists
  upstream behind `-DUSB_SERIAL`, switched off here. Enabling it was measured at
  **+2,652 B flash and +240 B RAM** — and it only yields a debug console, since
  its receive path feeds `cliRxFifo` inside `#if defined(CLI)` and `CLI` is not
  defined in this build. The passthrough routing on top does not exist. It would
  fit, using about half the remaining flash; the full working is in
  [`docs/USB-ELRS-PASSTHROUGH-EVALUATION.md`](docs/USB-ELRS-PASSTHROUGH-EVALUATION.md).

### Disabled in this build to fit

| Feature | Why |
|---|---|
| `GVARS` — global variables | flash |
| `HELI` — swashplate mixer | flash; use mixers directly |
| `MULTIMODULE` | no such hardware fitted |
| `XJT`, `DSM2`, `R9M` | not applicable to an A7105 radio |
| `SBUS_TRAINER` | flash |
| `DFPLAYER` | no such hardware fitted |
| `VIRTUAL_INPUTS` | flash; mixers are the route instead |
| `TEMPLATES` | flash |
| `USB_SERIAL` | the USB interface is joystick + mass storage |
| Companion / simulator | `DISABLE_COMPANION=YES`; desktop tooling is not built |

`FLIGHT_MODES`, `CROSSFIRE`, `VARIO`, `CURVES`, `BATTGRAPH`, `THRTRACE`,
`PCBI6X_INAV` and the ELRS configuration tool **are** compiled in.

### Constrained rather than absent

- **Telemetry sensors are capped at `MAX_TELEMETRY_SENSORS = 32`**, and each
  costs about 40 bytes of RAM. With 916 bytes free this is the single largest
  reclaimable block: cutting it to 12 frees roughly 800 bytes. Not yet done.
- **Headroom for new features is essentially nil.** 5,384 bytes of flash and 916
  of RAM. Enabling any sizeable option above means disabling another.
- **`CRSF_PIN_SWD` must stay `OFF`.** With it on, USART2 moves to PA14/PA15 —
  PA14 is SWCLK, needed for recovery, and PA15 is the touch panel reset. CRSF
  telemetry runs on USART1 (PA9/PA10) instead.

### The ELRS and iNav tools are not Lua

Worth stating plainly, because the names suggest otherwise: **Lua is disabled in
this build and neither tool is a script.** Both are compiled-in C.

**Both live in a `TOOLS` menu**, built by `menuRadioTools()` in
`radio_tools.cpp`: open **Radio Settings** (hold the right strip on the main
screen) and page across to **TOOLS**. The entries are literally "ExpressLRS" and
"INAV Lite". **To leave either one, HOLD the left third of the screen** — a
plain tap is not enough here. The tools consume short events themselves, so the
ordinary tap-to-go-back does not reach the menu underneath; the longer press
does. (Confirmed on hardware.)

- **ExpressLRS configuration** (`PCBI6X_ELRS`) is a native port of ExpressLRS's
  `ELRSV2/V3.lua`. Upstream puts it this way: "Configurator built-in (no need for
  LUA)". It runs as a "cTool" (`globalData.cToolRunning`), not a script
  interpreter. It is only useful with an actual ELRS module wired to the serial
  pins; see the note about PF9/PF10 below, which is untested on this shell.
- **iNav Lite** (`PCBI6X_INAV`) is a compiled-in radar/telemetry screen. Besides
  the Tools menu it also appears as a telemetry view when a telemetry screen's
  type is set to **Script** (`TELEMETRY_SCREEN_TYPE_SCRIPT`), which is why it can
  show up while cycling telemetry screens.

### RSSI Model Locator

Under Radio Settings → TOOLS, alongside ExpressLRS and INAV Lite. It beeps
faster as the signal gets stronger, so you can walk a field and find a downed
model by ear without watching the screen.

**It is not a Lua script, and it cannot be.** This firmware has no Lua
interpreter and no SD card — `LUA`, `LUA_COMPILER` and `SDCARD` are all off, and
there is nowhere to put a `.lua` file even if there were. The behaviour of the
OpenTX/EdgeTX *Model Locator (by RSSI)* tool is reimplemented in C++ instead, in
`radio/src/targets/flysky/tools/locator.cpp`.

The cadence is taken from the upstream scripts, which both gate on:

    nextPlayTime = getTime() + delayMillis - signalPercent   -- delayMillis = 100

`getTime()` counts 10 ms ticks, so the gap between beeps is `(100 - RSSI%)`
ticks — one second apart at 0%, continuous at 100%. The pitch is fixed in both
scripts; only the **rate** carries information. That is reproduced exactly.

Three deliberate departures, all for field use:

| Upstream | Here | Why |
| --- | --- | --- |
| interval reaches 0 at 100% | floor of 60 ms | zero ticks on a piezo is one continuous tone, not a countable beep |
| plays "telemetry lost" every 8 s with no signal | **silent**, shows `NO SIGNAL` | on a locator a beep with no link is actively misleading — the one thing you are listening for is whether a beep exists at all |
| no peak hold | peak value, bar marker, `[ENT]` to zero | sweeping for the strongest direction is how the tool is used; holding the peak means not having to watch the screen while turning |

Audio goes through `playTone()` rather than `audioEvent()`. `audioEvent()` is
gated on `g_eeGeneral.beepMode`, so a radio set to silent would give a mute
locator — the one situation where silence is useless. Volume still follows
`g_eeGeneral.beepVolume`, so turn that up before you need it.

**Controls:** `[ENT]` long-press zeroes the peak. Long-press `EXIT` leaves, as
with the other tools.

**Cost:** 548 bytes of flash, 8 bytes of RAM. The build is now at 96% flash
(4,836 bytes free) and 94% RAM (908 free).

### Version screen

Radio Settings → VERSION now records what this is derived from:

    FW   : OpenI6S
    VERS : 2.3.0.3
    BASE : OpenTX 2.3.0
    FORK : openi6x
    DATE : <build date and time>

`BASE` is the upstream OpenTX release the whole tree descends from, taken from
the top-level `CMakeLists.txt` so it cannot drift from the actual source. `FORK`
names the intermediate project. OpenI6X is itself a trimmed fork of OpenTX 2.3
for the STM32F0; this radio is a further port of that.

### Wiring an ExpressLRS module: which pin?

**In this build the CRSF signal is `PA9`.** One data wire, plus ground, plus
power for the module. CRSF to a transmitter module is single-wire half-duplex by
design, so `PA9` alone carries both directions.

That comes from `hal.h` with the flags this firmware is actually built with
(`CROSSFIRE` on; `CRSF_FULLDUPLEX`, `CRSF_PIN_SWD` and `CRSF_PIN_PA10` all off):

    TELEMETRY_USART        USART1
    TELEMETRY_TX_GPIO_PIN  GPIO_Pin_9    -> PA9,  AF1
    TELEMETRY_RX_GPIO_PIN  GPIO_Pin_10   -> PA10, AF1 (full-duplex builds only)

**The catch, and it is a real one: `PA9` is the rear button `SF`.** On the i6S
those two rear buttons are plain GPIO inputs — `SE` on `PA10`, `SF` on `PA9`.
Using `PA9` for CRSF means giving up `SF`. The port already knows this and
disables that button rather than letting a driven pad read as a stuck press:

    #else
        if (pin == GPIO_Pin_9) pressed = false;  // pad used by Crossfire/ELRS

`SE` on `PA10` keeps working in this configuration.

**Finding the pad:** do not go by a photograph, including the ones in this
README. `PA9` runs to the `SF` rear button, so the reliable way to locate it is a
continuity test from that button's own contacts back to a pad or connector pin.
Solder there rather than to the MCU leg — the leg is a 0.5 mm pitch LQFP100 pin
and there is no reason to risk it.

**The pads silkscreened `TX` and `RX` are a better home for this, and this
build does not use them yet.** They were counted on the package to **pins 93
and 92 — `PB7` and `PB6`**, which are `USART1_RX` and `USART1_TX` at AF0. So
the same USART this build already uses for CRSF is available there in full
duplex, on a labelled pad, **without giving up a rear button**, and it would
leave PA9/PA10 free for the mask-ROM bootloader. Both pins were counted on the
package, so neither is a guess.

**The option exists now** — build with `-DCRSF_PIN_SWD=OFF -DCRSF_PIN_PB67=YES`
and CRSF moves to PB6/PB7 in full duplex, 1.6 kB smaller than the half-duplex
PA9 build, with both rear buttons left working. It has been **flashed and verified on the radio**: both rear
buttons still work, confirmed on screen, by polling PA9/PA10 over SWD, and by
reading the firmware's own `switchesPos` (`0x9249` — all six switches
reporting, `SE0` and `SF0` included).

**The CRSF link is confirmed working on hardware (2026-12-28).** An ExpressLRS
receiver flashed as a full-duplex internal TX module, wired **crossed** to these
pads, brought it up: `tools/14-usart-probe.ps1` reads `isELRS = 1`, `major = 3`,
`queryCompleted = 1` at 400,000 baud with no framing errors. Pad to pin measures
0 Ω, so there is no series resistor, and a scope on the radio's own output shows
clean square edges, so there is no meaningful ESD capacitance either —
`tools/12-pin-probe.ps1` would still be the way to measure that properly, and
has not been run.

To test switches on this build, use the **main screen's Inputs page** — `SE` is
the bottom-left box and `SF` the bottom-right. There is no keys diagnostics
menu; `MENU_DIAG_ANAS_KEYS` is not defined in this configuration.

**Wire it CROSSED — module `TX` to the pad marked `RX`, module `RX` to the pad
marked `TX`, plus a common ground.** The pads are named from the radio's own
point of view, so the ordinary crossover applies.

Earlier versions of this file and of `PINMAP.md` said the opposite
("label to label"), on the strength of a hand pin-count that turned out to have
the two pads swapped. Wiring it that way is output-to-output and
input-to-input: the link is completely dead, and — the misleading part — it is
dead *silently*, with no framing errors to hint at a problem. Corrected
2026-12-28 against a working link.

`PINMAP.md` has the measurement, the datasheet tables and everything that was
verified about the build.

**Then, in the radio:** Model Setup → **External** module → type **CRSF**
(`MODULE_TYPE_CROSSFIRE` sits under the external-module switch, not the
internal one). The ExpressLRS configurator under Radio Settings → TOOLS becomes
useful only once that is set.

**The module side** depends on your hardware, so follow ExpressLRS's own
documentation for it — particularly if you are repurposing a receiver as a
transmitter, where which pad carries CRSF differs by model. Check your module's
input voltage before connecting it to anything; the board has a `+VBAT` pad, but
whether that suits your module is yours to verify.

#### Which module: the choice does not reach this firmware

CRSF is the whole of the interface, so the module's microcontroller is invisible
from this side — see **How the pieces fit** at the top of this file. ESP32 and
ESP8285 are both first-class in current ExpressLRS: they build from the same
unified TX sources (`src/targets/esp32-tx.ini` and `src/targets/esp8285-tx.ini`),
speak the same CRSF, and bind to the same receivers. The ESP8285 gives up
screens, I2C, thermal and fan control, a g-sensor and dual-radio support — none
of which a receiver reflashed as a transmitter has to begin with.

The one place the choice reaches back into this repository is diagnostics. An
ESP8285 has a single usable UART, so CRSF shares the pins the boot ROM prints
on. That burst arrives at 400 kBd as garbage and sets `FE`, which
`telemetry_driver.cpp` never clears, so `tools/14-usart-probe.ps1` will report a
framing error from the first power-up onwards. On an ESP8285 module, judge the
link by the CRSF address byte and the DMA pointer instead — the error flags stop
carrying information.

#### Two alternatives, both needing a rebuild

| Option | Pins | Cost |
| --- | --- | --- |
| Default (this build) | `PA9` only | loses rear button `SF` |
| `CRSF_FULLDUPLEX` | `PA9` + `PA10` | loses **both** rear buttons; better telemetry throughput |
| `CRSF_PIN_SWD` | `PA14` + `PA15` | keeps both buttons — **but do not** |

`CRSF_PIN_SWD` looks attractive and is a trap on this board. `PA14` is **SWCLK**,
the recovery path if a flash goes wrong, and `PA15` is the **touch panel reset**.
This project keeps it `OFF` for exactly those reasons.

#### The configurator opens but stays empty

The ExpressLRS screen titled `External TX...` with no rows under it is not a
crash. `lcd_title()` draws exactly that until a `DEVICE_INFO` frame has been
parsed, so an empty screen means *the radio pinged and nothing answered*. The
causes are quite different from each other, and `tools/14-usart-probe.ps1`
separates them by reading USART1 out of the running firmware rather than
guessing from the UI.

Check these first, in order; all four are free:

0. **Are the wires crossed?** Module `TX` → pad `RX`, module `RX` → pad `TX`.
   This was the real fault the first time this screen came up empty here, and
   it is listed first because a wrong-way link produces **no error flags at
   all** — it looks exactly like a dead wire, not like a mistake.
1. **Model Setup → EXTERNAL module → CRSF.** Not the internal one — that is the
   A7105. `telemetry.cpp` only calls `telemetryPortInit()` under
   `PROTOCOL_TELEMETRY_CROSSFIRE`, so until this is set the port is never
   opened and PB6/PB7 never leave GPIO.
2. **Signal ground.** If the module is powered from anywhere other than the
   radio, the two need a common ground or the UART cannot work — while the
   module's own LEDs carry on looking healthy.
3. **Baud.** Radio Settings → Hardware → `MAX BAUD` should read `400k`.

**The baud trap is worth stating on its own.** ExpressLRS targets commonly
default the handset link to **420000**, and the flasher offers 400000 only as an
option you have to select. `CROSSFIRE_BAUDRATES` in `telemetry/crossfire.h` has
**no 420k entry** — the choices are 400k, 115k, 921k, 1.87M, 3.75M, 5.25M — so
the radio cannot be set to meet a 420k module. That leaves a 5% mismatch, and
this driver sets `USART_CR1_OVER8`, which halves oversampling to 8× and
therefore *tightens* the tolerable clock error (roughly 2.5%) instead of
relaxing it. 5% is outside spec, not borderline.

The symptom of that mismatch is **not silence**. Bytes still arrive, the DMA
write pointer still advances, and the FIFO still fills — with garbage that never
contains a valid CRSF address byte. Nothing in `telemetry_driver.cpp` ever
clears `FE`, `NF` or `ORE` (the USART interrupt handler services only `TC`, and
`OVRDIS` is not set), so those flags accumulate from power-on and a set `FE` is
durable evidence rather than a transient. That is what makes the probe
conclusive: *bytes moving plus `FE` set* is a baud fault, while *pointer frozen
and FIFO all zero* is a wiring fault.

Fix it on the module side by reflashing it with the 400000 option selected.

**In practice this mattered less than expected.** Measured here on 2026-12-28:
with the radio's `BRR` forced to 115,200 over SWD, an ELRS 3.x module stayed
linked, and it re-synchronised on its own when the radio went back to 400,000.
So the module auto-detects the handset baud and the 420k default is not the
blocker it appears to be. Keep the arithmetic above for the case where
auto-detection is off or unsupported, but **check the wiring direction before
reflashing anything over baud** — the symptom that actually looks like a baud
problem here was a crossover problem.

### Will iNav Lite work with INAV 8?

Most likely yes, and for a specific reason: **it matches sensors by label, not by
sensor ID.** `inav.cpp` compares `sensor.label` against `ZSTR_ALT`, `ZSTR_GSPD`,
`ZSTR_SATELLITES`, `ZSTR_HDG` and friends with `strstr()`, and the single
ID-based test it ever had (`sensor.id == TEMP2_ID`) is commented out.

INAV 8's documented breaking telemetry change is that **SmartPort sensor IDs for
Modes and GNSS changed**, with the release notes warning that third-party widgets
reading SmartPort telemetry may be affected. This screen reads **CRSF or
AFHDS2A/iBus**, not SmartPort, and does not key off IDs — so that change should
pass it by. No iBus telemetry changes are listed for INAV 8.

Two conditions apply, and neither is about INAV's version:

- **On AFHDS2A (the internal module and a FlySky receiver), INAV must be told to
  send the right iBus set:** `set ibus_telemetry_type = 7` (or `8`) in the INAV
  CLI. The file's own header says so. Without it the screen stays empty, which
  looks like an incompatibility but is not one.
- **Labels must still match.** If INAV renames a sensor, that one field blanks
  out rather than the screen breaking. The author already handles INAV's
  unnamed-sensor case for distance by matching the literal `"0420"`.

Both `AFHDS2A` and `CROSSFIRE` are defined in this build, so **both telemetry
branches are compiled** — the screen works with the internal module as well as
with an external CRSF/ELRS one.

This is reasoned from the implementation and INAV's release notes, **not from a
flight test.**

> **Trap for the planned RAM work:** `inavRun()` loops to
> `MAX_TELEMETRY_SENSORS`. Cutting that constant from 32 to 12 to reclaim RAM
> would stop the screen seeing any sensor that lands beyond index 12. Check this
> screen after making that change.

Because there is no SD card and no Lua, the usual route of dropping a `.lua`
into `/SCRIPTS/TELEMETRY/` does not exist and never will on this radio. Anything
script-shaped has to be compiled in.

### Untested on this board

Verified working: backup and restore, flashing, touch, USB mass storage, the
A7105, binding and returning telemetry. Not yet exercised here:

- **The external module / trainer output on PF10**, and the trainer input on
  PF9. The pins and TIM15 setup are there; whether a jack is fitted on this
  shell is unknown.
- **Range-check mode**, and failsafe behaviour under a deliberate link loss.
- **Long-term EEPROM behaviour.** The settings EEPROM is a real 24Cxx on I2C2 and
  reads and writes fine, but no endurance or corruption testing has been done.

### Known unknowns in the hardware map

- **PB6 and PB7.** Stock drives them as an antiphase output pair, toggled slowly
  (see `PINMAP.md`). The physical part is not identified. The port leaves both
  alone and nothing is visibly missing.
- Earlier drafts of `PINMAP.md` claimed four analog inputs were unused by the
  port. **That was wrong** — all eleven ADC channels are used; those four are
  switches SwA/SwB/SwD and the VrB knob. Corrected in `PINMAP.md`.

## Before you start

1. **Check the board label.** This fork is built and documented for
   **FS_I6S_V3.0**; upstream targets V3.2. The pin map is the same either way,
   so both builds should run on both boards — but only V3.0 has been measured
   here.
2. **Back up the stock firmware first.** `tools/02-backup.ps1` takes two
   independent dumps in separate debug sessions and refuses to accept the result
   unless both hash identically, so a half-read dump cannot quietly become your
   only way back.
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
those the stock firmware is gone the moment you unlock the chip — there is no
way to back it up first.

---

## Flashing

### Prebuilt images

If you only want to flash, the
[Releases](https://github.com/anshchawla521/Flysky-Open-I6S-/releases) page
carries ready-built images, so you do not need a build environment. The latest
is **v1.0.3-v30**, with two:

| Image | Size | CRSF/ELRS pin | Rear buttons |
| --- | --- | --- | --- |
| **`openi6s-v30.bin`** — start here | 126,276 B | PA9, half duplex | `SF` is consumed |
| `openi6s-v30-crsf-pb67.bin` | 124,664 B | PB6/PB7, full duplex | both keep working |

Take the first unless you want CRSF on the labelled `TX`/`RX` pads in full
duplex, which is what the second does — wiring is under
"[Wiring an ExpressLRS module](#wiring-an-expresslrs-module-which-pin)" below.

Verify what you downloaded before flashing it:

```powershell
certutil -hashfile openi6s-v30.bin SHA256
```

**Dump your own stock firmware first.** If an update leaves the radio unable to
reach its own USB pop-up, the only way back is a backup and an ST-Link.

### Over USB DFU — no ST-Link needed

**Confirmed on hardware 2027-01-01.** Once this firmware is on the radio,
updating it needs nothing but the USB cable:

1. Plug the radio into the PC and switch it on. The USB pop-up appears.
2. Choose **`Bootloader`**. The radio resets into the STM32F072's own ROM
   bootloader and enumerates as `USB\VID_0483&PID_DF11` — "STM32  BOOTLOADER".
3. Flash the `.bin` to **`0x08000000`** with STM32CubeProgrammer (USB target)
   or `dfu-util`. Power-cycle when it finishes.

The screen freezes and the LEDs go dark while it sits in the bootloader. That
is correct, not a crash: the ROM bootloader drives neither, and the power latch
is released, so the radio runs on USB bus power alone — **do not pull the cable
mid-write.**

How it works is in
[`PINMAP.md`](PINMAP.md#jumping-to-dfu-built-and-confirmed-on-hardware-2027-01-01):
the menu item leaves a magic word at the top of SRAM and soft-resets, and
`Reset_Handler` jumps to `0x1FFFC800` before the 500 ms watchdog is ever
started. Note that `SystemBootloaderJump()` in `board.cpp` is *not* this path
and would not work on its own.

### With an ST-Link: wiring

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
working*, which caused far more confusing failures than a clean break would have.

Run from `tools/`. Everything except `04-restore.ps1` leaves flash untouched;
**04 is the only script that writes to flash.**

```powershell
.\01-identify.ps1        # chip ID, flash size, readout protection, read test
.\02-backup.ps1          # two independent dumps, refuses unless hashes match
python -I .\03-check-dump.py ..\backup\fsi6s-v3.0-stock-flash.bin
.\05-probe-hardware.ps1  # read live peripheral config from stock firmware
python -I .\06-decode-probe.py ..\evidence\probe-v30-stock-peripherals.log
.\07-i2c-scan.ps1        # scan I2C2 for devices (EEPROM as positive control)
.\08-touch-locate.ps1    # locate the touch controller, incl. bit-banged buses
.\09-touch-health.ps1    # is the running firmware talking to the panel?
.\10-rf-probe.ps1       # is the A7105 RF chip present and responding?
.\11-link-check.ps1     # did the bind take, and is the link live?
.\12-pin-probe.ps1      # is a pin actually free on the BOARD, and is it capacitive?
.\13-pad-identify.ps1   # which MCU pin is this pad bonded to?
.\14-usart-probe.ps1    # is the ELRS module answering, and at the right baud?
.\04-restore.ps1         # WRITES: restore the stock dump, or any .bin, then verify
```

Scripts 07 and 08 drive peripheral and GPIO registers. That state is not
persistent, but it does interrupt the running firmware — **power-cycle the radio
after running them.**

Because this board has a genuine ST chip, plain OpenOCD works and
STM32CubeProgrammer is not required. (Upstream recommends CubeProgrammer because
the ST-LINK Utility's mass erase fails on the APM32.)

### Two debugging traps on this chip

- **The watchdog keeps counting while the core is halted.** Anything slower than
  a second or so gets cut short by a reset, which silently invalidates whatever
  you were measuring. Freeze it with `DBGMCU_APB1_FZ` bits 11 and 12.
- **DBGMCU has its own clock gate, and the stock firmware leaves it off**
  (`RCC_APB2ENR` bit 22). Until you enable that, every write to a DBGMCU
  register is silently discarded — including the watchdog freeze above.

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
| Hold the right strip | **Radio settings (the "system" menu) from the main screen** |
| Hold the top or bottom strip on the main screen | Statistics / telemetry screens |
| Hold a strip in a menu | Key repeat (for fast value changes) |
| **Hold the left third** | **Exit the ELRS / iNav Lite tool screens** (a tap will not do it there) |

Screen layout for taps: top and bottom quarters are the Up and Down strips; the
left third is Back; the right quarter is Right; the area in between is Enter.

**Pop-up buttons sit on their own zones, so tap the word itself:** `CANCEL` on
the left strip, `OK` in the centre.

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
| Touch dead after flashing | Confirm the panel answers at `0x38` with `tools/08-touch-locate.ps1` before suspecting the build |
| Black screen with jumper fitted | The DFU loader is running; remove the jumper |
| "Flash complete" but old firmware | Erase was refused (read protection) |
| Radio stuck on a screen, won't power off | Core left halted by a debugger; disconnect the battery |
| ST-Link reads 2.3–2.7 V | Failing VAPP solder joint — reflow it before writing anything |
| Chip resets during a long debug session | The watchdog; freeze it via `DBGMCU_APB1_FZ` after enabling the DBGMCU clock |
| ST-Link cannot connect | Try connect-under-reset; check GND; try a slower SWD speed |

---

## Credits and licence

Based on OpenTX and [OpenI6X](https://github.com/OpenI6X/opentx), released under
**GPLv2**.

The i6S port itself — including the FT6236 touch driver and the gesture-to-key
mapping that makes this radio usable without menu keys — is the work of
[Rakish123/Flysky-Open-I6S-](https://github.com/Rakish123/Flysky-Open-I6S-).
This fork adds the SWD backup, restore and probing tooling, a measured pin map,
and the two build fixes listed above.
