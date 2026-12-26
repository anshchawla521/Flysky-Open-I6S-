#!/usr/bin/env python3
"""
Sanity-check an FS-i6S flash dump before trusting it as a restore image.

A dump can be the right size, reproduce across two passes, and still be
worthless -- a read-protected part returns consistent filler. This looks for
positive evidence that what we captured is real Cortex-M0 firmware.

Usage:
    python -I 03-check-dump.py out/backup-<stamp>/flash.bin
"""

import sys
import math
import struct
from collections import Counter

FLASH_BASE = 0x08000000
FLASH_SIZE = 0x20000          # 128 KiB on STM32F072VB
SRAM_LO, SRAM_HI = 0x20000000, 0x20004000   # 16 KiB


def entropy(data: bytes) -> float:
    if not data:
        return 0.0
    counts = Counter(data)
    n = len(data)
    return -sum((c / n) * math.log2(c / n) for c in counts.values())


def ascii_strings(data: bytes, minlen: int = 6):
    out, cur, start = [], bytearray(), 0
    for i, b in enumerate(data):
        if 0x20 <= b < 0x7F:
            if not cur:
                start = i
            cur.append(b)
        else:
            if len(cur) >= minlen:
                out.append((start, cur.decode('ascii', 'replace')))
            cur = bytearray()
    if len(cur) >= minlen:
        out.append((start, cur.decode('ascii', 'replace')))
    return out


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2

    path = sys.argv[1]
    with open(path, 'rb') as fh:
        data = fh.read()

    print(f"file : {path}")
    print(f"size : {len(data)} bytes ({len(data)/1024:.1f} KiB)")
    print()

    verdicts = []

    # --- 1. size ---
    if len(data) != FLASH_SIZE:
        verdicts.append(('WARN', f"expected {FLASH_SIZE} bytes, got {len(data)}"))

    # --- 2. filler detection ---
    counts = Counter(data)
    for val, label in ((0x00, 'zeros'), (0xFF, 'erased 0xFF')):
        pct = 100.0 * counts.get(val, 0) / len(data)
        print(f"{label:<12}: {pct:6.2f}%")
        if pct > 95:
            verdicts.append(('FAIL', f"image is {pct:.1f}% {label} -- not real firmware"))

    ent = entropy(data)
    print(f"entropy     : {ent:6.2f} bits/byte  (compiled ARM code typically 3.5-6.5)")
    if ent < 1.0:
        verdicts.append(('FAIL', f"entropy {ent:.2f} is far too low for real code"))
    print()

    # --- 3. vector table ---
    if len(data) >= 8:
        sp, pc = struct.unpack_from('<II', data, 0)
        print(f"initial SP  : 0x{sp:08X}")
        print(f"reset vector: 0x{pc:08X}")

        if not (SRAM_LO <= sp <= SRAM_HI):
            verdicts.append(('FAIL', f"initial SP 0x{sp:08X} is outside the 16 KiB SRAM window"))
        if not (FLASH_BASE <= pc < FLASH_BASE + FLASH_SIZE):
            verdicts.append(('FAIL', f"reset vector 0x{pc:08X} is outside flash"))
        elif not pc & 1:
            # Cortex-M is Thumb-only; vector table entries must have bit0 set.
            verdicts.append(('FAIL', f"reset vector 0x{pc:08X} has Thumb bit clear"))

        # Count plausible handlers in the first 48 vectors.
        nvec = min(48, len(data) // 4)
        plausible = 0
        for i in range(2, nvec):
            (v,) = struct.unpack_from('<I', data, i * 4)
            if v == 0 or v == 0xFFFFFFFF:
                continue
            if FLASH_BASE <= v < FLASH_BASE + FLASH_SIZE and v & 1:
                plausible += 1
        print(f"plausible handlers in first {nvec} vectors: {plausible}")
        if plausible < 3:
            verdicts.append(('WARN', "very few plausible interrupt handlers -- check this is a bootable image"))
    print()

    # --- 4. strings ---
    strings = ascii_strings(data)
    print(f"ASCII strings (>=6 chars): {len(strings)}")
    if len(strings) < 5:
        verdicts.append(('WARN', "almost no printable strings -- unusual for stock firmware"))

    keywords = ('flysky', 'fs-i6', 'i6s', 'afhds', 'ibus', 'sbus',
                'turnigy', 'rssi', 'model', 'mixer', 'trainer')
    hits = []
    for off, s in strings:
        low = s.lower()
        for k in keywords:
            if k in low:
                hits.append((off, s.strip()))
                break
    if hits:
        print("\nInteresting strings:")
        for off, s in hits[:25]:
            print(f"  0x{FLASH_BASE + off:08X}  {s[:70]}")
    else:
        print("  (no FlySky/protocol keywords found -- not fatal, firmware may be stripped)")
    print()

    # --- 5. where does code stop ---
    tail = 0
    for i in range(len(data) - 1, -1, -1):
        if data[i] not in (0x00, 0xFF):
            tail = i + 1
            break
    print(f"last non-filler byte at 0x{FLASH_BASE + tail:08X} "
          f"(~{tail/1024:.1f} KiB used, {(len(data)-tail)/1024:.1f} KiB tail)")
    print()

    # --- verdict ---
    fails = [m for lvl, m in verdicts if lvl == 'FAIL']
    warns = [m for lvl, m in verdicts if lvl == 'WARN']

    for m in fails:
        print(f"FAIL: {m}")
    for m in warns:
        print(f"WARN: {m}")

    print()
    if fails:
        print("VERDICT: this dump is NOT a usable restore image.")
        return 1
    if warns:
        print("VERDICT: probably real firmware, but read the warnings above.")
        return 0
    print("VERDICT: looks like genuine STM32F072 firmware. Keep it somewhere safe.")
    return 0


if __name__ == '__main__':
    sys.exit(main())
