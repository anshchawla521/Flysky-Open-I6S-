<#
    02-backup.ps1  --  Dump the stock FS-i6S firmware over SWD.

    Run 01-identify.ps1 FIRST and confirm flash is readable. If RDP is on,
    this script will happily write you a 128 KiB file full of zeros and you
    will not discover it until the day you need to restore.

    To guard against that, and against flaky reads over flying leads, this
    takes TWO independent dumps in separate OpenOCD sessions and compares
    them. A backup that does not reproduce bit-for-bit is not a backup.

    Produces, under .\out\backup-<timestamp>\ :
        flash-a.bin, flash-b.bin   two full 128 KiB dumps
        flash.bin                  the verified image (only if a == b)
        option-bytes.bin           16 bytes at 0x1FFFF800
        sha256.txt                 hashes of everything
        README.txt                 provenance notes

    Usage:
        .\02-backup.ps1
        .\02-backup.ps1 -UnderReset -SpeedKHz 240
#>
[CmdletBinding()]
param(
    [switch] $UnderReset,
    [int]    $SpeedKHz = 480,
    [switch] $Hla
)

. (Join-Path $PSScriptRoot '_common.ps1')

$FLASH_BYTES  = 0x20000   # 128 KiB
$OPTION_BYTES = 16

$stamp  = Get-Date -Format 'yyyyMMdd-HHmmss'
$outDir = Join-Path $PSScriptRoot "out\backup-$stamp"
New-Item -ItemType Directory -Path $outDir -Force | Out-Null

Assert-StLinkPresent

function Invoke-Dump {
    param([string] $FlashOut, [string] $OptOut, [string] $Log)

    # dump_image is a pure read. No erase, no unlock, no option-byte write.
    $f = ConvertTo-OcdPath $FlashOut
    $o = ConvertTo-OcdPath $OptOut
    $cmds = @(
        'init'
        'reset halt'
        "dump_image {$f} $($REG.FLASH_BASE) $FLASH_BYTES"
        "dump_image {$o} $($REG.OPTION_BASE) $OPTION_BYTES"
        'reset run'   # MUST resume: shutdown alone leaves the radio frozen
        'shutdown'
    )
    return Invoke-OpenOcd -Commands $cmds -LogFile $Log -UnderReset:$UnderReset -SpeedKHz $SpeedKHz -Hla:$Hla
}

$flashA = Join-Path $outDir 'flash-a.bin'
$flashB = Join-Path $outDir 'flash-b.bin'
$optA   = Join-Path $outDir 'option-bytes.bin'
$optB   = Join-Path $outDir 'option-bytes-b.bin'

Write-Host ''
Write-Host 'Pass 1 of 2...' -ForegroundColor Cyan
$c1 = Invoke-Dump -FlashOut $flashA -OptOut $optA -Log (Join-Path $outDir 'dump-a.log')
if ($c1 -ne 0) { Write-Host 'Pass 1 failed. Check wiring and retry.' -ForegroundColor Red; exit $c1 }

Start-Sleep -Milliseconds 500

Write-Host ''
Write-Host 'Pass 2 of 2...' -ForegroundColor Cyan
$c2 = Invoke-Dump -FlashOut $flashB -OptOut $optB -Log (Join-Path $outDir 'dump-b.log')
if ($c2 -ne 0) { Write-Host 'Pass 2 failed. Check wiring and retry.' -ForegroundColor Red; exit $c2 }

# ---- size check ----
foreach ($f in @($flashA, $flashB)) {
    if (-not (Test-Path $f)) { Write-Host "Missing dump: $f" -ForegroundColor Red; exit 1 }
    $len = (Get-Item $f).Length
    if ($len -ne $FLASH_BYTES) {
        Write-Host "Short dump: $f is $len bytes, expected $FLASH_BYTES." -ForegroundColor Red
        exit 1
    }
}

# ---- compare the two passes ----
$hA = (Get-FileHash $flashA -Algorithm SHA256).Hash
$hB = (Get-FileHash $flashB -Algorithm SHA256).Hash

Write-Host ''
Write-Host "pass A sha256: $hA" -ForegroundColor DarkGray
Write-Host "pass B sha256: $hB" -ForegroundColor DarkGray

if ($hA -ne $hB) {
    Write-Host ''
    Write-Host 'THE TWO DUMPS DISAGREE. This is not a usable backup.' -ForegroundColor Red
    Write-Host 'Lower the SWD clock (-SpeedKHz 240), shorten your leads, and retry.' -ForegroundColor Yellow
    exit 1
}

Copy-Item $flashA (Join-Path $outDir 'flash.bin')

# ---- blank / zero check: catches a locked part that read back as filler ----
$bytes = [System.IO.File]::ReadAllBytes($flashA)
$zero = 0; $ff = 0
foreach ($b in $bytes) { if ($b -eq 0x00) { $zero++ } elseif ($b -eq 0xFF) { $ff++ } }
$pZero = [math]::Round(100.0 * $zero / $bytes.Length, 2)
$pFF   = [math]::Round(100.0 * $ff   / $bytes.Length, 2)

Write-Host ''
Write-Host "0x00 bytes: $pZero%   0xFF bytes: $pFF%" -ForegroundColor DarkGray

$suspect = $false
if ($pZero -gt 95) { Write-Host 'Image is almost entirely zeros -> RDP locked, NOT real firmware.' -ForegroundColor Red; $suspect = $true }
if ($pFF   -gt 95) { Write-Host 'Image is almost entirely 0xFF -> flash is erased, NOT real firmware.' -ForegroundColor Red; $suspect = $true }

# ---- vector table sanity ----
$sp  = [BitConverter]::ToUInt32($bytes, 0)
$pc  = [BitConverter]::ToUInt32($bytes, 4)
Write-Host ("initial SP : 0x{0:X8}" -f $sp) -ForegroundColor DarkGray
Write-Host ("reset vec  : 0x{0:X8}" -f $pc) -ForegroundColor DarkGray

# F072VB: 16 KiB SRAM at 0x20000000..0x20004000; 128 KiB flash at 0x08000000
if ($sp -lt 0x20000000 -or $sp -gt 0x20004000) {
    Write-Host 'Initial SP is outside the F072 16 KiB SRAM window -- suspicious.' -ForegroundColor Yellow
    $suspect = $true
}
if ($pc -lt 0x08000000 -or $pc -gt 0x08020000) {
    Write-Host 'Reset vector is outside the 128 KiB flash window -- suspicious.' -ForegroundColor Yellow
    $suspect = $true
}

# ---- record provenance ----
$hashes = Get-ChildItem $outDir -Filter '*.bin' | ForEach-Object {
    "{0}  {1}" -f (Get-FileHash $_.FullName -Algorithm SHA256).Hash, $_.Name
}
$hashes | Set-Content -Path (Join-Path $outDir 'sha256.txt') -Encoding utf8

@(
    "FlySky FS-i6S stock firmware backup"
    "Taken: $(Get-Date -Format o)"
    "Tool: OpenOCD via ST-Link, SWD @ ${SpeedKHz} kHz, UnderReset=$UnderReset"
    "Flash range: 0x08000000 + 0x20000 (128 KiB)"
    "Option bytes: 0x1FFFF800 + 16"
    "Two independent passes compared: $(if ($hA -eq $hB) { 'MATCH' } else { 'MISMATCH' })"
    ("Initial SP: 0x{0:X8}   Reset vector: 0x{1:X8}" -f $sp, $pc)
    "Zero bytes: $pZero%   0xFF bytes: $pFF%"
) | Set-Content -Path (Join-Path $outDir 'README.txt') -Encoding utf8

Write-Host ''
if ($suspect) {
    Write-Host 'BACKUP IS SUSPECT. Do not rely on it. See warnings above.' -ForegroundColor Red
    Write-Host "Files left in: $outDir" -ForegroundColor DarkGray
    exit 1
}

Write-Host 'Backup looks genuine and reproduced bit-for-bit across two passes.' -ForegroundColor Green
Write-Host "Saved to: $outDir" -ForegroundColor Green
Write-Host ''
Write-Host 'Next: copy this folder somewhere off this machine before you flash anything.' -ForegroundColor Cyan
Write-Host 'Then run 03-check-dump.py for a deeper look at the image.' -ForegroundColor Cyan
