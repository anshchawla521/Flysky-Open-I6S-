# OpenI6S 2.3.0.5 (release v1.0.4-v30) — FS-i6S V3.0 (genuine STM32F072)

**A version-stamp release. The firmware behaves exactly as
[`v1.0.3-v30`](RELEASE-NOTES-v1.0.3-v30.md) does — nothing was added, removed or
fixed.** Its only purpose is to give this code a version number of its own on
the radio.

| Image | Size | SHA-256 |
| --- | --- | --- |
| **`openi6s-v30.bin`** — start here | 126,276 B | `1bdd2c8ed2ffba335fe0e3d0fc3a8fc489182228a3783e566dc2d660f63d3138` |
| `openi6s-v30-crsf-pb67.bin` — CRSF on the `TX`/`RX` pads | 124,664 B | `02da52e7f9583fff00d5ccf8f95c0c740ef6fd41151847881725553fc342ac4f` |

Sizes are unchanged: flash 126,276 / 124,664, RAM 15,480 with 904 B free.

---

## Why this exists

The `VERS` line on Radio Settings → VERSION is the only version the radio
itself knows. It comes from `I6_VERS_STR` in `radio/src/stamp.cpp`. The
`vX.Y.Z-v30` git tag never reaches the firmware at all.

That constant has to be bumped by hand before each public build, and it was
missed twice. Read out of the published binaries:

| Release | `VERS` on the radio |
| --- | --- |
| v1.0.0-v30 | `2.3.0.3` |
| v1.0.1-v30 | `2.3.0.3` |
| v1.0.2-v30 | `2.3.0.4` |
| v1.0.3-v30 | `2.3.0.4` |
| **v1.0.4-v30** | **`2.3.0.5`** |

So v1.0.0/v1.0.1 and v1.0.2/v1.0.3 are two pairs of genuinely different
firmwares that report the same thing on the radio. Published binaries cannot be
corrected, so those two collisions are permanent. This release ends the run: the
sensor-list and RSSI-gauge fixes from v1.0.3 now have a `VERS` string that
identifies them.

All four earlier GitHub releases have been retitled to lead with the number the
radio actually reports, so you can match a running radio to the file it came
from.

## What changed in the image

Five bytes, verified by comparing against the v1.0.3 build:

    123524  '4' -> '5'        the version digit
    123585-123589             the build timestamp

Nothing else. Same compiler, same flags, same sources.

## Do you need to reflash?

**Only if you want the radio to report a unique version.** If you are already
running v1.0.3-v30 you have this exact firmware; the sole difference is that
your VERSION screen reads `2.3.0.4`, which v1.0.2 also reads.

Flashing is unchanged — USB DFU needs no ST-Link:

1. Plug in and switch on; choose **`Bootloader`** from the USB pop-up.
2. The radio enumerates as `USB\VID_0483&PID_DF11` — "STM32  BOOTLOADER".
3. Write the `.bin` to **`0x08000000`**, then power-cycle.

Do not pull the cable mid-write: in the bootloader the power latch is released
and the radio is running on USB bus power alone.

## Upgrading

Drop-in. The model and radio settings format has not changed since v1.0.0.
