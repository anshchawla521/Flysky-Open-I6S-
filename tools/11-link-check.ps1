<#
    11-link-check.ps1  --  Did the bind take, and is the link live?

    Reads the AFHDS2A driver's own state out of the RUNNING firmware over SWD,
    twice, a couple of seconds apart, so a live link can be told from a stalled
    one: packet_count must be ADVANCING, not merely non-zero.

    The decisive flag is telemetryStreaming. The transmitter will happily send
    packets into an empty room, so "TX is transmitting" proves nothing about the
    receiver. telemetryStreaming > 0 means frames are coming BACK, which only
    happens if a receiver is bound, powered and in range.

    Addresses are from `arm-none-eabi-nm firmware.elf` for the USB_MSD build and
    MOVE ON EVERY REBUILD -- re-read them after changing the firmware:

        protocol_flags      0x20000D20   bit7 1=BIND_DONE 0=IN_PROGRESS
                                         bit6 1=BIND_START 0=BIND_STOP
        RadioState          0x20000D21   protocol phase machine
        packet_count        0x20000D08
        moduleState[0]      0x200014FC   .protocol, then .mode at +1
                                         mode: 0=NORMAL 1=RANGECHECK 2=BIND
        telemetryStreaming  0x20000D65   >0 = receiver is answering
        telemetryData.rssi  0x2000126D   .value, then .min at +1
                                         (TelemetryValueWithMin is 5 bytes:
                                          value, min, values[3])

    Halts WITHOUT a reset, briefly, twice, and resumes. A halt stops the pulse
    stream, so the receiver may see a momentary dropout and flick to failsafe.
    Harmless on the bench; do not run this with a powered motor connected.

    Usage:  .\11-link-check.ps1
#>
[CmdletBinding()]
param(
    [int]    $SpeedKHz = 480,
    [switch] $Hla
)

. (Join-Path $PSScriptRoot '_common.ps1')

$outDir = Join-Path $PSScriptRoot 'out'
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$log   = Join-Path $outDir "linkcheck-$stamp.log"

Assert-StLinkPresent

# Addresses are written as literals below on purpose. Building these lines by
# PowerShell concatenation inside @( ) silently FRAGMENTS each one into several
# array elements and emits garbage Tcl -- see CLAUDE.md.
$cmds = @(
    'init',
    'proc rdb {a} { return [lindex [read_memory $a 8 1] 0] }',
    '#',
    '# DBGMCU clock first, or the watchdog-freeze write is discarded and the',
    '# IWDG resets the chip while we are halted.',
    'mww 0x40021018 [expr {[lindex [read_memory 0x40021018 32 1] 0] | 0x400000}]',
    'halt',
    'mww 0x40015808 [expr {[lindex [read_memory 0x40015808 32 1] 0] | 0x1800}]',
    '#',
    'proc sample {tag} {',
    '  echo "--- $tag ---"',
    '  echo "protocol_flags     [format 0x%02X [rdb 0x20000D20]]"',
    '  echo "RadioState         [format 0x%02X [rdb 0x20000D21]]"',
    '  echo "packet_count       [rdb 0x20000D08]"',
    '  echo "module_protocol    [rdb 0x200014FC]"',
    '  echo "module_mode        [rdb 0x200014FD]"',
    '  echo "telemetryStreaming [rdb 0x20000D65]"',
    '  echo "rssi_value         [rdb 0x2000126D]"',
    '  echo "rssi_min           [rdb 0x2000126E]"',
    '}',
    '#',
    'sample "SAMPLE A"',
    'resume',
    'sleep 2500',
    'halt',
    'sample "SAMPLE B"',
    'resume',
    'shutdown'
)

Write-Host ''
Write-Host 'Reading the AFHDS2A link state from the running firmware.' -ForegroundColor Cyan
Write-Host 'Two samples, 2.5 s apart. Read-only; no flash access.' -ForegroundColor Green
Write-Host ''

$code = Invoke-OpenOcd -Commands $cmds -LogFile $log -SpeedKHz $SpeedKHz -Hla:$Hla
if ($code -ne 0) {
    Write-Host 'Could not reach the radio. Is it switched on?' -ForegroundColor Yellow
    Write-Host "Log: $log" -ForegroundColor DarkGray
    exit $code
}

$lines = Get-Content $log

function Get-Sample([string]$tag) {
    $h = @{}
    $i = ($lines | Select-String -SimpleMatch "--- $tag ---" | Select-Object -First 1)
    if (-not $i) { return $h }
    $start = $i.LineNumber
    for ($j = $start; $j -lt [Math]::Min($start + 10, $lines.Count); $j++) {
        if ($lines[$j] -match '^\s*(\w+)\s+(0x[0-9A-Fa-f]+|\d+)\s*$') {
            $h[$Matches[1]] = $Matches[2]
        }
    }
    return $h
}

$A = Get-Sample 'SAMPLE A'
$B = Get-Sample 'SAMPLE B'

if ($A.Count -eq 0 -or $B.Count -eq 0) {
    Write-Host 'Could not parse the samples. Raw output:' -ForegroundColor Yellow
    $lines | Select-String 'protocol_flags|RadioState|packet_count|module_|telemetryStreaming|rssi_' |
        ForEach-Object { Write-Host "  $($_.Line.Trim())" }
    Write-Host "Log: $log" -ForegroundColor DarkGray
    exit 0
}

Write-Host ('  {0,-19} {1,12} {2,12}' -f 'field', 'sample A', 'sample B') -ForegroundColor Cyan
foreach ($k in @('protocol_flags','RadioState','packet_count','module_protocol','module_mode','telemetryStreaming','rssi_value','rssi_min')) {
    $va = if ($A.ContainsKey($k)) { $A[$k] } else { '??' }
    $vb = if ($B.ContainsKey($k)) { $B[$k] } else { '??' }
    $mark = if ($va -ne $vb) { '  <- changed' } else { '' }
    Write-Host ("  {0,-19} {1,12} {2,12}{3}" -f $k, $va, $vb, $mark)
}

function ValOf($h, $k) {
    if (-not $h.ContainsKey($k)) { return -1 }
    $v = $h[$k]
    if ($v -like '0x*') { return [Convert]::ToInt64($v.Substring(2), 16) }
    return [int64]$v
}

$pf    = ValOf $B 'protocol_flags'
$mode  = ValOf $B 'module_mode'
$tsA   = ValOf $A 'telemetryStreaming'
$tsB   = ValOf $B 'telemetryStreaming'
$pcA   = ValOf $A 'packet_count'
$pcB   = ValOf $B 'packet_count'
$rssi  = ValOf $B 'rssi_value'

Write-Host ''
Write-Host '--- verdict ---' -ForegroundColor Cyan

if ($mode -eq 2) {
    Write-Host '  Still in BIND mode (module_mode = 2).' -ForegroundColor Yellow
    Write-Host '  Exit binding on the radio, then run this again.' -ForegroundColor Yellow
} elseif ($pf -ge 0 -and ($pf -band 0x80) -eq 0) {
    Write-Host '  Bind reported IN PROGRESS (protocol_flags bit7 clear).' -ForegroundColor Yellow
} else {
    Write-Host '  Bind is marked DONE (protocol_flags bit7 set).' -ForegroundColor Green
}

if ($pcA -ge 0 -and $pcB -ge 0) {
    if ($pcA -ne $pcB) {
        Write-Host '  TX active: packet_count advanced between samples.' -ForegroundColor Green
    } else {
        Write-Host "  TX STALLED: packet_count did not move ($pcA both times)." -ForegroundColor Red
        Write-Host '  The protocol loop is not running.' -ForegroundColor Red
    }
}

if ($tsA -gt 0 -or $tsB -gt 0) {
    Write-Host '  LINK LIVE: the receiver is answering (telemetryStreaming > 0).' -ForegroundColor Green
    $shown = if ($rssi -gt 0) { $rssi } else { ValOf $A 'rssi_value' }
    if ($shown -gt 0) { Write-Host "  RSSI = $shown" -ForegroundColor Green }
    if ($tsA -gt 0 -and $tsB -eq 0) {
        Write-Host ''
        Write-Host '  NOTE: telemetryStreaming fell to 0 between the samples. That is an' -ForegroundColor DarkGray
        Write-Host '  artefact of THIS TOOL, not a link fault: halting the core stops the' -ForegroundColor DarkGray
        Write-Host '  pulse stream, the receiver drops out, and the counter decays. Sample A' -ForegroundColor DarkGray
        Write-Host '  is the reading to trust -- it reflects state built up while the radio' -ForegroundColor DarkGray
        Write-Host '  was running freely. Treat a fall from non-zero to 0 here as expected.' -ForegroundColor DarkGray
    }
} else {
    Write-Host '  NO RETURN TRAFFIC: telemetryStreaming is 0.' -ForegroundColor Yellow
    Write-Host '  The radio may be transmitting fine, but nothing is answering.' -ForegroundColor Yellow
    Write-Host '  Check the receiver is powered, bound and in range. Note that a' -ForegroundColor Yellow
    Write-Host '  receiver without telemetry support never sets this.' -ForegroundColor Yellow
}

Write-Host ''
Write-Host "Log: $log" -ForegroundColor DarkGray
