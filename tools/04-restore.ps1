<#
    04-restore.ps1  --  Write a firmware image back to the FS-i6S.

    Use this to put the stock firmware back, or to flash an OpenI6X build.
    It erases flash. Run 02-backup.ps1 and keep the result off-machine first.

    The image is verified against the device after writing. If verification
    fails the radio is left halted rather than released, so you can retry
    without the stock bootloader scribbling over a half-written image.

    Usage:
        .\04-restore.ps1 -Image .\out\backup-20261226-120000\flash.bin
        .\04-restore.ps1 -Image .\build\opentx.bin -UnderReset
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Image,
    [switch] $UnderReset,
    [int]    $SpeedKHz = 480,
    [switch] $Hla,
    [switch] $Force
)

. (Join-Path $PSScriptRoot '_common.ps1')

if (-not (Test-Path $Image)) { throw "Image not found: $Image" }
$img = (Resolve-Path $Image).Path
$len = (Get-Item $img).Length

if ($len -gt 0x20000) {
    throw "Image is $len bytes, larger than the 128 KiB flash on an STM32F072VB."
}

$hash = (Get-FileHash $img -Algorithm SHA256).Hash

Write-Host ''
Write-Host 'About to ERASE and REWRITE the radio''s internal flash.' -ForegroundColor Yellow
Write-Host "  image  : $img"
Write-Host "  size   : $len bytes ($([math]::Round($len/1024,1)) KiB of 128 KiB)"
Write-Host "  sha256 : $hash"
Write-Host ''

if (-not $Force) {
    $ans = Read-Host 'Type FLASH to proceed'
    if ($ans -cne 'FLASH') { Write-Host 'Aborted.' -ForegroundColor DarkGray; exit 1 }
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$outDir = Join-Path $PSScriptRoot 'out'
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$log = Join-Path $outDir "restore-$stamp.log"

Assert-StLinkPresent

# Write, verify, then RESUME. OpenOCD aborts the script on a failed command,
# so 'reset run' after verify_image runs only when the verify passed. On
# failure the target is left halted on purpose, which is what you want for a
# half-written flash -- but on success the core MUST be resumed, or the radio
# is left frozen on its last screen with an unresponsive power button and the
# battery has to be pulled.
$imgOcd = ConvertTo-OcdPath $img
$cmds = @(
    'init'
    'reset halt'
    'echo "--- erasing and writing ---"'
    "flash write_image erase {$imgOcd} $($REG.FLASH_BASE)"
    'echo "--- verifying against device ---"'
    "verify_image {$imgOcd} $($REG.FLASH_BASE)"
    'echo "--- verified ---"'
    'reset run'
    'shutdown'
)

$code = Invoke-OpenOcd -Commands $cmds -LogFile $log -UnderReset:$UnderReset -SpeedKHz $SpeedKHz -Hla:$Hla

Write-Host ''
Write-Host "Log: $log" -ForegroundColor DarkGray

if ($code -ne 0) {
    # Distinguish "never connected" from "died mid-write". These need opposite
    # reactions, and conflating them caused a false alarm: a failure at init
    # leaves flash completely untouched, but the old message claimed the radio
    # was left half-written.
    $logText = if (Test-Path $log) { Get-Content $log -Raw } else { '' }
    $writeStarted = $logText -match 'erasing and writing'

    Write-Host ''
    if (-not $writeStarted) {
        Write-Host 'FAILED BEFORE WRITING. Flash was NOT touched.' -ForegroundColor Yellow
        Write-Host 'OpenOCD never attached, so no erase was issued. The radio is as it was.' -ForegroundColor Green
        Write-Host ''
        if ($logText -match 'Target voltage:\s*([0-9.]+)') {
            Write-Host "  Target voltage reported: $($Matches[1]) V" -ForegroundColor DarkGray
        }
        Write-Host '  Most likely the radio is not powered, or is frozen from an earlier run' -ForegroundColor Cyan
        Write-Host '  that left the core halted. A frozen i6S shows a stuck screen and its' -ForegroundColor Cyan
        Write-Host '  power button does nothing, because the firmware that reads the button' -ForegroundColor Cyan
        Write-Host '  is not executing. Recovery is to disconnect and reconnect the battery.' -ForegroundColor Cyan
        Write-Host '  A healthy setup reports ~3.3 V. The reading is accurate, so anything' -ForegroundColor Cyan
        Write-Host '  lower is a real fault: ~2.4 V = battery out or pin 1 marginal,' -ForegroundColor Cyan
        Write-Host '  ~2.7 V = pin 1 joint failing (connects, then drops out later),' -ForegroundColor Cyan
        Write-Host '  ~1.37 V = pin 1 floating. Fix the joint before writing anything.' -ForegroundColor Cyan
    } else {
        Write-Host 'WRITE OR VERIFY FAILED PART-WAY. Flash may be incomplete.' -ForegroundColor Red
        Write-Host 'Do not assume the radio will boot. Re-run this script to finish the write.' -ForegroundColor Yellow
        Write-Host 'If flash is write-protected, FLASH_WRPR in 01-identify will show it.' -ForegroundColor Yellow
    }
    exit $code
}

Write-Host ''
Write-Host 'Write verified against the device, and the core was resumed.' -ForegroundColor Green
Write-Host 'The radio should be running its firmware now - check the screen.' -ForegroundColor Cyan
Write-Host 'Done.' -ForegroundColor Green
