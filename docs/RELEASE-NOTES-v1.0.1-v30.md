# OpenI6S for the FS-i6S V3.0 (genuine STM32F072) — v1.0.1-v30

A patch release on top of [`v1.0.0-v30`](../README.md). Same radio, same board
revision, same build recipe — three additions and no behaviour removed.

Two images are attached, because one of the additions is not yet proven on the
air and should not be the default.

| Image | Size | SHA-256 |
| --- | --- | --- |
| **`openi6s-v30.bin`** — start here | 126,236 B | `10bccf032ea6d04069ffab9dca4cc775de24b39ae12e0768503448e6ac95b40b` |
| `openi6s-v30-crsf-pb67.bin` — CRSF moved to the update pads | 124,624 B | `44c358784003a4717d94e052c65396faae8f3269c3e01fa7674e870d2a9cf157` |

Both are byte-for-byte reproducible from the tagged source. The second one is
the exact image that was flashed to the test radio and read back off it.

---

## Read this first: which board do you have?

Unchanged from v1.0.0-v30. Open the radio and read the silkscreen on the main
board.

| Your board | These images |
| --- | --- |
| `FS_I6S_V3.0`, MCU marked **STM32F072 with the ST logo** | **What this was built and tested on.** |
| `FS_I6S_V3.2`, MCU marked **APM32F072** (Geehy) | Not tested here. Use the upstream project instead. |

**Dump your own stock firmware before flashing either image.** There is no
bootloader on this radio and no way to recover without a backup and an ST-Link.
`tools/02-backup.ps1` takes the dump, `tools/04-restore.ps1` puts it back; both
have been exercised on real hardware. The stock FlySky image is proprietary and
is not distributed here.

---

## What is new since v1.0.0-v30

### 1. RSSI Model Locator

A native reimplementation of the OpenTX/EdgeTX "Model Locator (by RSSI)" tool,
under **Radio Settings → TOOLS**. It beeps faster as the received signal gets
stronger, so you can walk a crashed model down. It shows the live RSSI, a bar,
and a peak marker; `[ENT]` zeroes the peak and a long press of `EXIT` leaves.

It is not a Lua script — this build has no Lua interpreter and no SD card, so
the upstream `.lua` tool cannot run. It is about 550 bytes of C++.

This has had a quick functional check on the radio and **has not been range
tested**.

### 2. The version screen records what this is a fork of

The information screen now carries the OpenTX base and the fork, so a radio in
the field can say where its firmware came from:

    FW   : opentx-i6x
    VERS : ...
    BASE : OpenTX 2.3.0
    FORK : openi6x
    DATE : ...

### 3. `CRSF_PIN_PB67` — ELRS without giving up a rear button

The pads silkscreened `TX` and `RX` were counted on the package to **LQFP100
pins 93 and 92**, which are **PB7 and PB6** — `USART1_RX` and `USART1_TX` at
AF0. Neither pin is otherwise used by this firmware.

That matters because the default wiring puts CRSF on **PA9, which is the rear
button `SF`**, so enabling ELRS costs you a switch. Moving the same USART to
PB6/PB7 gives full duplex on a labelled pad, costs no button, and leaves
PA9/PA10 free — those being the pins the chip's own mask-ROM bootloader speaks
on, which is the radio's only ST-Link-free recovery route.

`openi6s-v30-crsf-pb67.bin` is that build. It is also 1.6 kB smaller, because
full duplex drops the direction-switching and signal-inversion code.

**What is verified:** the image was flashed and read back byte-identical, and
**both rear buttons still work** — confirmed on screen, by polling PA9/PA10
over SWD (19 clean transitions), and by reading the firmware's own
`switchesPos`, which shows all six switches including `SE0` and `SF0`.

**What is not verified:** the CRSF link itself. Nothing has been wired to those
pads. Continuity from pad to pin reads 0 Ω, so there is no series resistor, but
a shunt ESD capacitor reads open on a meter and would still ruin 420 kbaud
signalling. If you try it, you are the first.

Wiring, when you do: ~~**label to label, not crossed.** The pads are named from
the point of view of the cable you plug in, so the receiver's `TX` goes to the
pad marked `TX`.~~

> **CORRECTION, 2026-12-28 — the sentence above is wrong. Do not follow it.**
> The pads are named from the **radio's** point of view, so the ordinary
> crossover applies: **module `TX` → pad `RX`, module `RX` → pad `TX`**, plus a
> common ground. Wired label-to-label the link is completely dead, and dead
> silently — zero bytes received *and* zero framing errors, which looks like a
> broken wire rather than a mistake. Corrected against a working ELRS 3.x link
> (`isELRS = 1`, `major = 3`, 400,000 baud). The released binaries are
> unaffected: this was only ever an error in prose, never in the build.
> See `PINMAP.md` and the README for the full account.

---

## Flashing

Unchanged from v1.0.0-v30 — ST-Link plus STM32CubeProgrammer, or the scripts in
`tools/`. In CubeProgrammer: connect over SWD, open the `.bin`, set the start
address to `0x08000000`, and program with verification.

There is still **no firmware update over USB**. USB mass storage exposes the
firmware read-only, nothing calls `SystemBootloaderJump()`, and the 500 ms
watchdog would reset the ROM bootloader within half a second of a jump anyway.
`PINMAP.md` sets out the three routes out of that; none is implemented.

---

## Known limitations

Carried over unchanged, and documented in full in the README: no Lua, no SD
card, no audio or voice, no logging, no model images. RAM is the binding
constraint at roughly 94% used, not flash.

## Verifying your download

    certutil -hashfile openi6s-v30.bin SHA256

and compare against the table at the top.
