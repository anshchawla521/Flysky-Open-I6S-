<#
    09-touch-health.ps1  --  Is the touch driver actually talking to the panel?

    Reads touchPoll()'s own state out of the RUNNING firmware over SWD, so you
    can tell whether the FT6236 is responding without having to interpret what
    is on the screen.

    Halts WITHOUT a reset (a reset would clear the very counters we want) and
    resumes afterwards.

    What the numbers mean, from touch_driver.cpp:
      warmup      counts up to TP_WARMUP_TICKS (40) after reset, then stays.
                  Stuck at 0 => touchPoll() is not running at all.
      fails       consecutive I2C failures. 0 => the panel is answering.
      backoff     non-zero => the driver has given up for a while after
                  repeated failures, i.e. the panel is NOT responding.
      active      a finger is currently down.
      maxFingers  the most fingers seen in the current touch.
      touchKeyBits / touchTrimBits  virtual keys the gestures have produced.

    Run it once with the screen untouched, then again while holding a finger on
    the screen: active/maxFingers/touchKeyBits changing is proof the whole path
    works, from the I2C bus up to the key mapping.

    Usage:
        .\09-touch-health.ps1
        .\09-touch-health.ps1 -Label "finger held on screen"
#>
[CmdletBinding()]
param(
    [string] $Label    = '',
    [int]    $SpeedKHz = 480,
    [switch] $Hla
)

. (Join-Path $PSScriptRoot '_common.ps1')

$outDir = Join-Path $PSScriptRoot 'out'
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$log   = Join-Path $outDir "touchhealth-$stamp.log"

Assert-StLinkPresent

# Addresses from `arm-none-eabi-nm firmware.elf`. THESE MOVE ON EVERY REBUILD --
# re-read them after changing the firmware, or this reads unrelated memory and
# reports nonsense. Current values are for the USB_MSD build.
$SYM = [ordered]@{
    'warmup'       = @(0x20000D3A, 1)
    'fails'        = @(0x20000D38, 1)
    'backoff'      = @(0x20000D39, 1)
    'active'       = @(0x20000D36, 1)
    'maxFingers'   = @(0x20000D35, 1)
    'releaseCount' = @(0x20000D37, 1)
    'heldTicks'    = @(0x20000D34, 1)
    'touchKeyBits' = @(0x2000129C, 4)
    'touchTrimBits' = @(0x20001290, 4)
}

$cmds = @('init', 'halt', 'echo "===== TOUCH STATE ====="')
foreach ($k in $SYM.Keys) {
    $addr = $SYM[$k][0]; $sz = $SYM[$k][1]
    $cmd = if ($sz -eq 1) { 'mdb' } else { 'mdw' }
    $cmds += "echo `"$k`""
    $cmds += "echo [capture {$cmd 0x$('{0:X8}' -f $addr) 1}]"
}
$cmds += 'echo "===== END ====="'
$cmds += 'resume'
$cmds += 'shutdown'

Write-Host ''
if ($Label) { Write-Host "Reading touch state -- $Label" -ForegroundColor Cyan }
else        { Write-Host 'Reading touch state from the running firmware.' -ForegroundColor Cyan }
Write-Host 'Read-only: no flash access, no reset.' -ForegroundColor Green
Write-Host ''

$code = Invoke-OpenOcd -Commands $cmds -LogFile $log -SpeedKHz $SpeedKHz -Hla:$Hla
if ($code -ne 0) {
    Write-Host 'Could not read the radio. If it is powered off, switch it on first.' -ForegroundColor Yellow
    Write-Host "Log: $log" -ForegroundColor DarkGray
    exit $code
}

# pair each echoed name with the value line that follows it
$lines = Get-Content $log
$vals  = @{}
for ($i = 0; $i -lt $lines.Count; $i++) {
    foreach ($k in $SYM.Keys) {
        if ($lines[$i].TrimEnd() -match "^$k$") {
            for ($j = $i + 1; $j -lt [Math]::Min($i + 4, $lines.Count); $j++) {
                if ($lines[$j] -match ':\s+([0-9a-fA-F]+)\s*$') { $vals[$k] = $Matches[1]; break }
            }
        }
    }
}

Write-Host '--- touchPoll() state ---' -ForegroundColor Cyan
foreach ($k in $SYM.Keys) {
    $v = if ($vals.ContainsKey($k)) { $vals[$k] } else { '??' }
    Write-Host ("  {0,-14} 0x{1}" -f $k, $v)
}
Write-Host ''

function Hex([string]$k) { if ($vals.ContainsKey($k)) { return [Convert]::ToInt64($vals[$k], 16) } return -1 }
$warm = Hex 'warmup'; $f = Hex 'fails'; $b = Hex 'backoff'

Write-Host '--- verdict ---' -ForegroundColor Cyan
if ($warm -eq 0) {
    Write-Host '  touchPoll() does not appear to be running (warmup still 0).' -ForegroundColor Red
    Write-Host '  Either the firmware is not running, or it has not reached the main loop.' -ForegroundColor Red
} elseif ($b -gt 0) {
    Write-Host "  PANEL NOT RESPONDING: the driver has backed off (backoff=$b, fails=$f)." -ForegroundColor Red
    Write-Host '  The I2C transfers to 0x38 are failing.' -ForegroundColor Red
} elseif ($f -gt 0) {
    Write-Host "  Intermittent: $f consecutive failures right now, but not backed off." -ForegroundColor Yellow
} else {
    Write-Host '  HEALTHY: touchPoll() is running and no I2C failures.' -ForegroundColor Green
    Write-Host '  The driver is talking to the panel.' -ForegroundColor Green
}
Write-Host ''
Write-Host "Log: $log" -ForegroundColor DarkGray
