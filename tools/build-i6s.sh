#!/usr/bin/env bash
# Reproduce the OpenI6S (FS-i6S) firmware build on Windows, in Git Bash.
#
# Verified working 2026-12-27: builds clean, reports
#   Flash used: 124128 / 131072 (94%), left: 6944
#   RAM used:    15468 /  16384 (94%), left:  916
#
# Layout it creates:
#   $ROOT/upstream   OpenI6X clone, pinned to the commit the fork targets
#   $ROOT/fork       the i6S overlay (untrusted download, never executed)
#   $ROOT/bld/src    upstream + overlay applied
#   $ROOT/bld/build  cmake build dir; firmware.bin lands here
#
# Paths are deliberately short: the default scratch path is ~200 chars and
# OpenTX's own tree pushes git past the Windows path limit mid-clone.

set -euo pipefail

ROOT="${1:-/c/Users/anshc/i6x}"
PINNED_COMMIT=80bed13c7d8046fb58a779294bb117bce511b395

ARM_BIN="/c/Program Files/Arm/GNU Toolchain mingw-w64-x86_64-arm-none-eabi/16.2 rel1/bin"
CMAKE_BIN="/c/Program Files/CMake/bin"
MAKE_BIN="/c/Users/anshc/AppData/Local/Microsoft/WinGet/Packages/ezwinports.make_Microsoft.Winget.Source_8wekyb3d8bbwe/bin"
export PATH="$ARM_BIN:$CMAKE_BIN:$MAKE_BIN:$PATH"

for t in arm-none-eabi-gcc cmake make python; do
  command -v "$t" >/dev/null || { echo "FATAL: $t not on PATH"; exit 1; }
done
python -c 'import PIL' 2>/dev/null || { echo "FATAL: Pillow missing (pip install Pillow)"; exit 1; }

echo "=== toolchain ==="
arm-none-eabi-gcc --version | head -1   # expect 16.2.1 / 16.2.Rel1, matching upstream CI

mkdir -p "$ROOT"

# ---- upstream, pinned ----
if [ ! -d "$ROOT/upstream/.git" ]; then
  git -c core.longpaths=true clone --depth 1 https://github.com/OpenI6X/opentx.git "$ROOT/upstream"
fi
cd "$ROOT/upstream"
git -c core.longpaths=true fetch --depth 1 origin "$PINNED_COMMIT"

# ---- fork overlay, kept in its own directory and never run ----
if [ ! -d "$ROOT/fork/.git" ]; then
  git -c core.longpaths=true clone --depth 1 \
      https://github.com/Rakish123/Flysky-Open-I6S-.git "$ROOT/fork"
fi

# ---- stage: pinned tree + overlay ----
rm -rf "$ROOT/bld"
mkdir -p "$ROOT/bld/src"
cd "$ROOT/upstream"
git archive "$PINNED_COMMIT" | tar -C "$ROOT/bld/src" -xf -
cd "$ROOT/fork"
tar -cf - radio | tar -C "$ROOT/bld/src" -xf -

# ---- layer 3: this repo's V3.0 corrections, applied last so they win ----
# The fork targets a V3.2 / APM32 board; these files fix what differs on a
# V3.0 / genuine-STM32 board (above all, the touch panel is on I2C2 here,
# not I2C1). See PINMAP.md and HARDWARE.md for the measured evidence.
if [ -d "$ROOT/overlay-v30/radio" ]; then
  tar -C "$ROOT/overlay-v30" -cf - radio | tar -C "$ROOT/bld/src" -xf -
  echo "applied overlay-v30"
else
  echo "WARNING: overlay-v30/ not found -- building the UNMODIFIED V3.2 port." >&2
  echo "         On a V3.0 board the touchscreen will not respond." >&2
fi

# CMake 4.x dropped support for CMP0023 OLD. It only ever guarded mixing plain
# and keyword target_link_libraries() in companion/simu, both disabled here.
sed -i 's/^cmake_policy(SET CMP0023 OLD)$/# CMP0023 OLD removed: unsupported in CMake 4.x; affected companion\/simu only/' \
    "$ROOT/bld/src/CMakeLists.txt"

# OpenI6X builds the linker flag as -T${...} with no quoting, so a project path
# containing a space arrives truncated ("cannot open linker script file .../Claude").
sed -i 's|-T${RADIO_SRC_DIRECTORY}/${LINKER_SCRIPT}|-T\\"${RADIO_SRC_DIRECTORY}/${LINKER_SCRIPT}\\"|' \
    "$ROOT/bld/src/radio/src/CMakeLists.txt"

# ---- configure ----
# CMAKE_SYSTEM_NAME=Generic + STATIC_LIBRARY try-compile: the top-level
# project() otherwise demands a host compiler, and this machine has none.
# radio/src/CMakeLists.txt:448 sets the ARM compiler for the firmware target
# itself, and `firmware` is the only add_executable, so no host tools are built.
mkdir -p "$ROOT/bld/build"
cd "$ROOT/bld/build"
cmake -G "Unix Makefiles" \
  -DCMAKE_SYSTEM_NAME=Generic \
  -DCMAKE_C_COMPILER=arm-none-eabi-gcc -DCMAKE_CXX_COMPILER=arm-none-eabi-g++ \
  -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
  -DPCB=I6X -DI6S=YES \
  -DHELI=NO -DDFPLAYER=NO -DPCBI6X_INAV=YES \
  -DMULTIMODULE=NO -DCROSSFIRE=YES \
  -DGVARS=NO -DLUA=NO -DLUA_COMPILER=NO \
  -DDISABLE_COMPANION=YES \
  -DUSB_MSD=YES -DUSB_SERIAL=OFF \
  -DPCBI6X_ELRS=YES -DCRSF_PIN_SWD=OFF \
  `# -DCRSF_PIN_PB67=YES  # CRSF on the TX/RX pads (PB6/PB7); keeps both rear` \
  `#                      # buttons. Compiles and is UNTESTED on hardware.` \
  -DSBUS_TRAINER=NO -DFLIGHT_MODES=OFF \
  -DTIMERS=3 -DPPM_CENTER_ADJUSTABLE=ON \
  -DAUTOSOURCE=ON -DAUTOSWITCH=ON \
  -DSTICK_DEAD_ZONE=ON -DOVERRIDE_CHANNEL_FUNCTION=ON \
  -DTRANSLATIONS=EN -DDEFAULT_TEMPLATE_SETUP=21 \
  "$ROOT/bld/src" > cfg.log 2>&1

echo "=== configured ==="

# ---- build ----
make firmware -j4 > build.log 2>&1 || { echo "BUILD FAILED"; grep -i "error:" build.log | head -20; exit 1; }

echo
echo "=== size ==="
grep -E "Flash used|RAM used" build.log
arm-none-eabi-size -A firmware.elf | grep -E "\.text|\.rodata|\.data|\.bss|_user_heap_stack"
echo
echo "firmware.bin -> $ROOT/bld/build/firmware.bin ($(stat -c %s firmware.bin) bytes)"
echo
echo "Sanity-check it before flashing:"
echo "  python -I 03-check-dump.py $ROOT/bld/build/firmware.bin"
