# CLAUDE.md — working notes for this repo

Guidance for Claude Code sessions in this repository. Read this before touching
the radio or the build.

## What this project is

A port of **OpenI6X** (an OpenTX 2.3 fork trimmed for STM32F0) to the **FlySky
FS-i6S**, specifically to a **board revision V3.0 with a genuine STMicro
STM32F072VB**. It starts from a community i6S port written for a **V3.2 board
with a Geehy APM32F072**, and corrects it where the two boards differ.

EdgeTX itself is **not a target and cannot be one** — see "Hard limits".

## Hard limits (do not try to design around these)

- **STM32F072VB: 128 KiB flash, 16 KiB SRAM, Cortex-M0.** The build currently
  sits at ~93% of both. RAM, not flash, is the binding constraint.
- **EdgeTX needs STM32F2/F4 with ≥512 KiB flash**, and colour radios need an
  F429/F439 with ≥8 MiB SDRAM. This chip is 4× short on flash and 8× on RAM,
  with the wrong core (no FPU, no bit-banding). EdgeTX also has **no i6S board
  support at all**, so even a successful MCU swap would leave the whole port to
  write.
- **No external memory can relieve either ceiling.** The STM32F0 has no FSMC/FMC
  and no QUADSPI/OCTOSPI, so nothing can be memory-mapped and there is no
  execute-in-place. External storage can hold *data* only.
- **No larger USB-capable STM32F0 exists.** The F04x/F070x6/F072/F078 are all
  capped at 128 KiB; the roomier F091 has no USB peripheral.

If more headroom is genuinely needed, the answer is different firmware, not
different hardware — see "Alternatives" below.

## Safety rules when working with the radio over SWD

1. **Never leave the core halted.** OpenOCD's `shutdown` does *not* resume the
   target. A halted i6S looks frozen and cannot be switched off with its own
   button, because the radio holds its own power in software. Every script here
   ends with `reset run` or `resume` before `shutdown`. Keep it that way.
2. **Use `halt`, not `reset halt`, when reading live configuration.** A reset
   returns every peripheral register to its default and destroys exactly the
   information worth reading.
3. **Check the target voltage** in the log before trusting any session. It
   should read ~3.3 V. This board has a history of an intermittent pin-1 VAPP
   joint that read 2.3–2.7 V while *partly* working, which produced confusing
   failures. A low reading is a wiring fault, not a quirk.
4. **The stock firmware backup in `backup/` is the only way back.** It is
   verified by two independent dumps with matching SHA-256, and a full
   restore has been performed and re-verified. Do not overwrite it.

## Build

This repository is an **overlay**, not a full firmware tree. `radio/` holds only
the files that differ from upstream OpenI6X; the build copies them over a pinned
upstream checkout:

    upstream OpenI6X (pinned commit)
      -> this repository's radio/ overlay

`tools/build-i6s.sh` reproduces that, and `.github/workflows/build-i6s.yml` does
the same in CI. Pinned upstream commit:
`80bed13c7d8046fb58a779294bb117bce511b395`.

Key configure flags (the rest default):

    -DPCB=I6X -DI6S=YES -DPCBI6X_ELRS=YES -DPCBI6X_INAV=YES
    -DCRSF_PIN_SWD=OFF -DDISABLE_COMPANION=YES
    -DGVARS=NO -DHELI=NO -DLUA=NO -DMULTIMODULE=NO

`CRSF_PIN_SWD` must stay **OFF**: it puts USART2 on PA14/PA15, but PA15 is the
touch panel's reset line and PA14 is SWCLK, which we need for recovery. With it
off, telemetry uses USART1 on PA9/PA10 instead.

### Build gotchas on Windows

- **A space in the project path breaks the link step.** OpenI6X builds the
  linker flag as `-T${...}` unquoted, so a path like `Claude Projects` arrives
  truncated at the space (`cannot open linker script file .../Claude`). The fix
  is to quote it in `radio/src/CMakeLists.txt`; `tools/build-i6s.sh` applies it.
- **`option(X ... YES)` plus `if(X STREQUAL YES)` is a trap, and the flysky
  target contains one.** `option()` normalises a `YES` default to the string
  `ON`, so the `STREQUAL YES` test is FALSE and the define is silently dropped
  unless the builder passes `-DX=YES` by hand. This disabled `USB_MSD` in a
  local build: the USB menu offers Mass Storage unconditionally on the i6S, so
  choosing it set no mode and the menu simply reopened, with no error anywhere.
  `USB_MSD` was the only option in that file defaulting to `YES`, hence the only
  one affected; it now tests truthiness. When a feature is mysteriously absent,
  check the define reached the compiler before reading any C code:

      grep -o "\-DUSB_MSD" build/radio/src/CMakeFiles/firmware.dir/flags.make

- **CMake caches absolute paths.** Moving the build tree requires reconfiguring
  from scratch, not just re-running `make`.
- `cmake_policy(SET CMP0023 OLD)` is rejected by CMake 4.x and is patched out.
  It only guarded companion/simu, both disabled here.
- The top-level `project()` wants a host compiler, which may not be installed.
  Configure with `-DCMAKE_SYSTEM_NAME=Generic` and
  `-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY` to skip that.
- The toolchain is often not on the Bash tool's PATH even when it is installed.
  Check `CMakeCache.txt` for the paths a previous build used.

### The build is not bit-reproducible

The firmware embeds a build timestamp (a `DATE: YYYY-MM-DD HH:MM:SS` string near
the end of the image). Two builds of identical source therefore differ by a
handful of bytes inside that string and nowhere else. When comparing images,
compare the differing offsets rather than concluding the source changed:

    cmp -l a.bin b.bin | wc -l     # a few bytes near the DATE string is expected

## Conventions

- **Do not edit `bld/src/`** — it is a derived tree, staged by the build script
  and regenerated from scratch each time. Source changes belong in `radio/`,
  mirroring the upstream directory layout.
- **Keep board differences switchable.** Where V3.0 and V3.2 diverge, select the
  behaviour with a `#define` carrying the measured evidence in a comment (see
  `TP_I2C_IS_I2C2` in `touch_driver.cpp`) rather than silently hard-coding this
  board. The upstream project serves V3.2 users.
- **Measure before believing the reference port** — and then check what the
  measurement actually proves. `tools/05-probe-hardware.ps1` reads the real
  configuration out of the running stock firmware. Record what you measure in
  `HARDWARE.md` with the register values that justify it.
- **An unused peripheral says nothing about what is wired to its pins.** This
  cost real time here: I2C1 reads as completely unused on this board, and
  PB8/PB9 read as plain GPIO outputs, which looked like proof that the touch
  panel had moved to I2C2. It had not — the stock firmware simply bit-bangs the
  panel on PB8/PB9 in software. Before concluding that a peripheral's pins are
  free, probe the pins themselves: `tools/08-touch-locate.ps1` does exactly
  that, and settled it in one run.
- **A silkscreen label tells you a pad's purpose, never its pin.** The `TX`/`RX`
  pads were identified three times from sound reasoning and were wrong three
  times: first PC10/PC11 (the only idle UART pins in `hal.h`), then PA9/PA10
  (the only UART the ROM bootloader speaks on), then PF9/PF10 (the trainer
  pins, which the pads were assumed to reach). They are PB6/PB7, established in
  one step by counting pins against the datasheet pinout. When a question is
  "which physical pin is this", no amount of reasoning about function settles
  it — count it, or use `tools/13-pad-identify.ps1`, which pulls every
  candidate high and reports which one the pad drags low.
- **The pin count was wrong too, and a plausible story hid it (2026-12-28).**
  The count above put the `TX` pad on PB7 and the `RX` pad on PB6, and that was
  *inverted*. What made it stick for a day was the explanation built on top:
  "the pads must be labelled from the cable's point of view", which is a real
  convention, fits the wrong data perfectly, and was written into `PINMAP.md`,
  the README and `hal.h` as settled fact. **A measurement plus a satisfying
  explanation feels like two pieces of evidence and is one.** This is the same
  failure as the I2C2 touch inference, one layer up: there the peripheral state
  was read correctly and interpreted wrongly; here the pad was counted wrongly
  and the interpretation made it look right. The settling test was a stimulus,
  not an argument — change `BRR` over SWD and watch which pad's bit width moves
  on a scope, because only `USART1_TX` can respond to that. Pads are now: **`TX`
  pad = PB6 = USART1_TX, `RX` pad = PB7 = USART1_RX, wiring CROSSED.**
- **A backwards UART is silent, not noisy.** Output-to-output and
  input-to-input gave zero received bytes *and* zero error flags — identical to
  an unconnected wire. Resist reading "no `FE`" as "the wiring must be fine":
  error flags only mean something once edges are arriving at all. Check
  direction before chasing baud.
- **ELRS 3.x auto-detects the handset baud.** Measured: with the radio forced
  to 115,200 by writing `BRR` over SWD, the module stayed linked, and it
  re-synchronised by itself when the radio returned to 400,000. The 420k
  default is therefore not the obstacle the arithmetic suggests, and a module
  reflash is the wrong first move for a dead CRSF link.

- **Use a positive control in any bus scan.** The EEPROM at 0x50 is a known-good
  device on I2C2. Without it, a silent reset mid-scan is indistinguishable from
  "no devices present" — which happened twice before the watchdog was frozen.
- **A failed RF init is silent.** `A7105_Reset()` tests for the chip
  (`PLL_II == 0x9E`) and returns the result, but `AFHDS2A_init()` discards it:
  `A7105_Reset();` with no check. A dead or miswired A7105 therefore yields a
  radio that looks entirely normal and simply never binds. `tools/10-rf-probe.ps1`
  fills that gap from outside, reading back the ID that `A7105_Init()` wrote.
- **SPI1 is only enabled when a model selects the internal module.**
  `intmodule_pulses_driver.cpp` sets `SPI_CR1_SPE` and calls `AFHDS2A_init()`,
  and that driver only runs when `g_model.moduleData[INTERNAL_MODULE].type ==
  MODULE_TYPE_AFHDS2A_SPI`. A new model defaults to `MODULE_TYPE_NONE = 0`, so
  on a freshly flashed radio `SPI1_CR1` reads 0 and the A7105 is untouched.
  That is the expected state, not a fault -- set the internal module first, then
  probe.
- **In a PowerShell array literal, parenthesise concatenated elements.**
  `@( 'a' + $x + 'b', ... )` does NOT produce one string: it fragments into
  separate elements, so a generated Tcl config silently becomes garbage lines.
  Write `( 'a' + $x + 'b' )`. This bit `10-rf-probe.ps1`; the earlier probe
  scripts build their lines differently and are unaffected.
- **Cutting `MAX_TELEMETRY_SENSORS` is not free.** It is the obvious RAM lever
  (32 sensors x ~40 B), but `tools/inav.cpp`'s `inavRun()` loops to that
  constant to find its sensors by label. Reducing it to 12 would silently hide
  any sensor past index 12 from the INAV Lite screen. Verify that screen after
  touching it.
- PowerShell: avoid single-letter helper function names. A built-in alias (`r`
  = `Invoke-History`, and others) silently wins over a same-named function.
- **`\"` is not an escape in PowerShell.** Writing `"echo \"name [rdw $addr]\""`
  to build a Tcl line emits the backslashes literally and Tcl mis-parses the
  result. The escape is a backtick (`` `" ``). The safer habit for these
  generated configs is a single-quoted format string with the quotes already
  literal: `('echo "name [rdw {0}]"' -f $addr)`. Caught in
  `14-usart-probe.ps1` before it ever ran.
- **`{0:N0}` follows the machine's locale.** On an Indian-locale host 400000
  renders as `4,00,000`, which reads as a different number in a diagnostic.
  Format fixed-meaning numbers with
  `$v.ToString('N0', [cultureinfo]::InvariantCulture)`.
- **The USART error flags are cumulative here, which makes them useful.**
  `telemetry_driver.cpp`'s USART interrupt handler services only `TC`, and
  `OVRDIS` is not set in `CR3`, so nothing ever clears `FE`, `NF` or `ORE`.
  A set `FE` bit is therefore durable evidence that at least one byte since
  power-on failed to frame — the signature of a wrong baud rate — rather than a
  transient to be re-sampled. `tools/14-usart-probe.ps1` leans on this.
- **A baud mismatch looks like traffic, not silence.** Bytes still arrive and
  the circular RX DMA pointer still advances; they are simply garbage. Deciding
  "is the link alive" from pointer movement alone is therefore wrong. Pair it
  with the error flags and with a search for a valid CRSF address byte
  (`0xEA`/`0xEE`/`0xEC`) in the FIFO.
- **On the i6S a drawn label IS the touch target, so where it sits is
  behaviour, not decoration.** `touch_driver.cpp` maps fixed screen zones to
  keys: `col < 40` is `KEY_EXIT`, `40..87` is `KEY_ENTER`, `col >= 88` is
  `KEY_RIGHT`, and all three only for rows `16..47`. Upstream's
  `STR_POPUPS_ENTER_EXIT` expands on PCBI6X to `"[OK]" "\010" "[CANCEL]"`,
  landing `[OK]` at x=12 inside the EXIT zone and `[CANCEL]` at x=60 inside the
  ENTER zone -- exactly inverted. On a radio with keys that string is a legend;
  here it is the button. The order cannot be swapped in the translation because
  `STR_EXIT` is `(STR_POPUPS_ENTER_EXIT + OFS_EXIT)`, a pointer into the same
  packed string, so all three pop-ups now call `i6sDrawPopupHints()` in
  `gui/common/stdlcd/widgets.cpp`. When porting any key-driven OpenTX screen,
  treat every string that names a key as a control and check where it lands.
- **Bump `I6_VERS_STR` in `radio/src/stamp.cpp` before every public build, and
  put that number in the release title.** It is the only version the radio
  itself shows (Radio Settings -> VERSION, the `VERS` line); the `vX.Y.Z-v30`
  git tag never reaches the firmware. Missing the bump went unnoticed twice:
  v1.0.0 and v1.0.1 both report `2.3.0.3`, and v1.0.2 and v1.0.3 both report
  `2.3.0.4`, so two pairs of different firmwares are indistinguishable on the
  radio. Published binaries cannot be corrected. Read the number out of the
  image rather than trusting any doc:
  `python -I -c "import re,sys;print(re.findall(rb'2\.3\.0[0-9.]*',open(sys.argv[1],'rb').read())[:4])" fw.bin`
- **A doc in this repo is a claim about the code, not evidence (2027-01-01).**
  `PINMAP.md` carried a section ending "Not implemented. Route 3 is the one
  worth building" about the jump to USB DFU. Route 3 *was* built — it is in
  `main.cpp` and `startup_stm32f072.s`. Reading the prose and not the code led
  to telling the user that flashing over USB was impossible while his radio was
  already sitting in DFU, enumerated as `VID_0483&PID_DF11`. Same class of
  error as the I2C2 inference and the pad count, with the repo's own notes as
  the false witness this time. **Before repeating any "not implemented" or
  "does not work" claim from a doc, grep for the thing it says is missing.**
- **The build's `DATE:` string does not regenerate on an incremental `make`.**
  `stamp.cpp` is only rebuilt by a fresh configure, so a relinked image carries
  the previous build's timestamp and the VERSION screen lies about its age. The
  binary is still current; for a release, configure from scratch.
- **A dead button and an inverted button look identical from one test.** The
  report was only that Cancel did nothing. In fact `[OK]` was sending EXIT and
  cancelling -- that looked like "OK works" because the pop-up closed, so *both*
  buttons were wrong and only one was visibly wrong. Reading the other button
  is what turned a cosmetic annoyance into the real finding: `popups.cpp` draws
  the same string, and there ENTER sets `warningResult`, so a tap on `[CANCEL]`
  over DELETE MODEL would have deleted the model. That last step is read from
  the code and was never observed -- the fix landed before any model was risked
  on it. When one button misbehaves, test the other before deciding the fault
  is local.

## Alternatives worth knowing about

Two maintained projects already target this exact radio and were designed for
its memory budget rather than against it:

- **ferrox** (`ferrox-rc/ferrox`) — Rust, `no_std`, no heap. Lists the FS-i6S as
  verified. Its lineage reports roughly 9 KB of RAM margin, against our ~1 KB.
- **CoreTX** (`wimalopaan/CoreTx`) — C++26, bare metal, aiming to bring the
  EdgeTX 3.x kernel to small microcontrollers including the i6S. Experimental,
  and uses its own model format.

Neither replaces this repo's value: the stock backup, the restore path, and the
measured V3.0 pin map apply whatever firmware ends up on the radio.
