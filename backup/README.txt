Stock FlySky firmware backup
============================

The firmware IMAGES ARE DELIBERATELY NOT COMMITTED. FlySky's stock firmware is
proprietary, this repository is public, and redistributing it is not ours to do.
Dump your own with tools/02-backup.ps1 before you flash anything.

What is committed here is sha256.txt, the hashes measured from a V3.0 board on
2026-12-27. If your own dump matches them, you have an identical board and
firmware revision -- a useful cross-check, and harmless to publish.

  flash   131072 bytes at 0x08000000
  options     16 bytes at 0x1FFFF800

02-backup.ps1 takes two independent dumps in separate debug sessions and
refuses to accept the result unless both hash identically, so a half-read dump
cannot quietly become your only way back.
