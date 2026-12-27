# OpenI6S for the FS-i6S V3.0 (genuine STM32F072) — v1.0.0-v30

A prebuilt firmware image for the **FlySky FS-i6S**, so you can flash it with an
ST-Link and STM32CubeProgrammer without setting up a build environment.

**Download:** `openi6s-v30.bin` (125,688 bytes)
**SHA-256:** `e1358e5340edeee277684ea68dee035dbd539b6824d3fcc6ec631cd5ea6704f3`

This is the exact image running on the board it was tested on — the file is
byte-identical to the build that was flashed and verified.

---

## Read this first: which board do you have?

Open the radio and read the silkscreen on the main board.

| Your board | This image |
| --- | --- |
| `FS_I6S_V3.0`, MCU marked **STM32F072 with the ST logo** | **What this was built and tested on.** |
| `V3.2` (2018 or later), MCU marked **APM32F072** (Geehy) | **Untested.** See below. |

The APM32 is a clone of the STM32F072 and is widely reported to run the same
code, so this image will very likely work — but **nobody has tried it on that
board**, and the pin mapping here was measured on a V3.0 only. If you have a
V3.2, you are the first. Take the backup step seriously.

---

## Back up your own firmware first. This is not optional.

Flashing erases FlySky's firmware, and **it is not downloadable anywhere** — it
is proprietary and is deliberately not distributed with this project. If you
flash without a dump of your own, there is no way back to stock.

With the ST-Link connected and the radio on:

```
openocd -f interface/stlink.cfg -f target/stm32f0x.cfg \
  -c "init; halt; dump_image stock-flash.bin 0x08000000 0x20000; reset run; shutdown"
```

Take **two** dumps and check they have the same SHA-256 before trusting either.
A partly bad SWD connection can produce a plausible-looking but wrong image. The
repository's `tools/02-backup.ps1` does this and refuses to proceed unless two
independent dumps match.

To go back to stock later, write that file to `0x08000000` the same way you
write this one.

---

## Flashing

You need an **ST-Link V2** (the cheap blue clones are fine) and four wires:
`SWDIO`, `SWCLK`, `GND`, `3.3V`.

The V3.0 board has **labelled pads** — `WCLK` and `TRST` are printed on the
silkscreen near the left edge, so you do not have to solder to the MCU legs.
Confirm each pad with a multimeter before soldering; do not take a photograph on
the internet as a pinout.

**With STM32CubeProgrammer (easiest):**

1. Connect the ST-Link, switch the radio on, pick **ST-LINK** and press
   **Connect**. The target voltage should read about **3.3 V**. A reading of
   2.3–2.7 V means a bad joint, not a quirk — fix it before continuing, because
   it causes failures that look like software problems.
2. Take your backup (above) before writing anything.
3. **Erasing → Full chip erase**, then **Open file** → `openi6s-v30.bin`,
   set the start address to **`0x08000000`**, and **Download**.
4. Tick *Verify* if offered, then disconnect and power-cycle the radio.

**With OpenOCD:**

```
openocd -f interface/stlink.cfg -f target/stm32f0x.cfg \
  -c "init; halt; program openi6s-v30.bin verify 0x08000000; reset run; shutdown"
```

Note the `reset run` before `shutdown`. OpenOCD does **not** resume the core on
exit, and a halted i6S looks frozen and cannot be switched off with its own
button, because the radio holds its own power in software. If that happens,
disconnect the battery.

---

## What is verified working

All of this was confirmed on real hardware, not merely compiled:

- Touchscreen, including gestures and the on-screen keyboard
- USB mass storage (a small `OTxVIRT` volume with `FIRMWAR.BIN` and `EEPROM.BIN`)
- USB joystick (enumerates as a generic gamepad)
- The A7105 radio, binding to a receiver, and telemetry coming back
- Full backup and restore to stock

## What does not work

Not bugs — consequences of a 128 KiB / 16 KiB Cortex-M0 with no SD card. The
build sits at **95% of flash and 94% of RAM**.

- **No Lua, no voice or sound files, no logging, no model images.** There is no
  card slot. Alerts are buzzer tones only.
- Disabled to fit: global variables, heli mixer, virtual inputs, templates,
  S.BUS trainer, USB serial, Companion.
- The ExpressLRS configurator and the iNav Lite screen **are** included. Both are
  compiled-in C, not scripts, under **Radio Settings → TOOLS**.

See the README for the full list.

## Navigating a radio with no menu keys

The touchscreen replaces them. Tap the top/bottom strips for Up/Down, the left
third for Back, the right strip for Right, the centre for Enter. **Hold the
centre** for the model menu and **hold the right strip** for Radio Settings. To
leave a TOOLS screen you must **hold** the left third — a tap will not do it
there. The README has the full table.

---

**No warranty.** You are overwriting the firmware of your own transmitter with a
community build. Keep your backup.
