# OpenI6S for the FS-i6S V3.0 (genuine STM32F072) — v1.0.2-v30

A one-bug patch release on top of
[`v1.0.1-v30`](RELEASE-NOTES-v1.0.1-v30.md). No features added, none removed,
same board revision and same build recipe. The version screen now reads
`VERS : 2.3.0.4`.

| Image | Size | SHA-256 |
| --- | --- | --- |
| **`openi6s-v30.bin`** — start here | 126,272 B | `749cbc1514d518150aae91f30a253470c21add415effc0bfda0c5cfadf710f23` |
| `openi6s-v30-crsf-pb67.bin` — CRSF on the update pads | 124,660 B | `c4c8f8df6a64075dedb2fdd322b074302bb9aef1c9f9236baaea186cd32f73b8` |

The second image is the exact file that was flashed to the test radio and read
back off it.

---

## The fix: pop-up buttons sat on the wrong zones

The i6S has no menu keys. `touch_driver.cpp` turns fixed screen regions into key
events, and for rows 16–47 those are:

    col < 40        ->  KEY_EXIT
    40 <= col < 88  ->  KEY_ENTER
    col >= 88       ->  KEY_RIGHT

A pop-up's hint line is drawn inside that band, so on this radio the label is
not a legend for a key — **it is the button**. Upstream's
`STR_POPUPS_ENTER_EXIT` expands for this target to `"[OK]" "\010" "[CANCEL]"`,
which puts `[OK]` at x=12, inside the `KEY_EXIT` zone, and `[CANCEL]` at x=60,
inside the `KEY_ENTER` zone. Exactly inverted.

Two consequences, both fixed here:

- **In the ELRS/iNav tool, Cancel did nothing at all.** While a command is
  running, `runPopupPage()` acts only on a cancel, so tapping `[CANCEL]` — which
  sent `ENTER` — was ignored outright. Tapping `[OK]` sent `EXIT` and cancelled,
  which looked like "OK works" because the pop-up closed. Found with the
  **BLE Joystick** command and confirmed on hardware.
- **In every `POPUP_CONFIRMATION`, the two answers were swapped.** `ENTER` sets
  `warningResult`, so a tap on `[CANCEL]` over **DELETE MODEL** would have
  deleted the model, and a tap on `[OK]` would have spared it. This reading
  comes from `popups.cpp` and the zone map, not from an observed deletion — the
  fix landed before a model was risked on it. It also reached factory reset,
  delete-sensor, templates and the shutdown prompt.

All three pop-up families — the ELRS tool, the generic warning and confirmation
boxes, and the curve preset — now draw through one helper,
`i6sDrawPopupHints()` in `radio/src/gui/common/stdlcd/widgets.cpp`. It places
`CANCEL` over the left strip and `OK` over the centre, and omits `OK` entirely
where it would do nothing. The upstream string is left alone, because `STR_EXIT`
is `(STR_POPUPS_ENTER_EXIT + OFS_EXIT)` — a pointer into that same packed
string, so reordering it would move `STR_EXIT` too.

Cost: **+36 bytes of flash, no RAM**, measured A/B against the v1.0.1 tree.

## Who should update

Anyone running v1.0.x. The confirmation-dialog inversion is not cosmetic.

## What was verified

| Check | Result |
| --- | --- |
| Builds clean, arm-none-eabi 16.2.Rel1 | both images, no new warnings |
| Flash / RAM | 124,660 B and 15,476 B for the PB67 image |
| Written and verified against the device | `verify_image` passed at 3.298 V |
| ELRS **BLE Joystick** pop-up | cancel now works, no dead button |
| `POPUP_CONFIRMATION` buttons | correct side, checked on a spare model |

Still untested on this board, unchanged from v1.0.1: range check, failsafe under
deliberate link loss, trainer in/out on PF9/PF10, EEPROM endurance. The firmware
has never been flown.

## Flashing

Unchanged from [`v1.0.1-v30`](RELEASE-NOTES-v1.0.1-v30.md). **Dump your own
stock firmware first** with `tools/02-backup.ps1` — there is no bootloader on
this radio and no way back without a backup and an ST-Link.

    .\tools\04-restore.ps1 -Image .\openi6s-v30-crsf-pb67.bin

Model data lives in the external I2C EEPROM, not internal flash, so your models
and radio settings survive the write.

## Verifying your download

    certutil -hashfile openi6s-v30.bin SHA256

and compare against the table at the top.
