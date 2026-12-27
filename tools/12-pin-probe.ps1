<#
    12-pin-probe.ps1  --  Is this pin actually free on the BOARD?

    The firmware not using a pin says nothing about what is soldered to it.
    That mistake cost this project two commits once already (the I2C2 touch
    detour -- see README, "A wrong turn worth recording"). This script asks the
    board instead of the source.

    METHOD. For each pin: force it to a plain INPUT, then switch the MCU's own
    internal pull resistor (~40k) between pull-down and pull-up and watch IDR.

        pd=0  up=1   the pin follows the internal pull -> nothing low-impedance
                     is attached -> CANDIDATE FREE
        pd=1         something holds it HIGH against a 40k pull-down -> OCCUPIED
        up=0         something holds it LOW  against a 40k pull-up   -> OCCUPIED

    The pull-up is read TWICE, once immediately and once after a delay, to spot
    capacitance. 40k into 100nF is a 4 ms rise; an SWD transaction is tens of
    microseconds, so a cap shows up as upfast=0, upslow=1. That distinction
    matters here: PB6/PB7 are candidates for CRSF at 400+ kbaud, and a charge
    pump or filter cap on the line would wreck the signal even though the pin
    looks "free" by the DC test.

    SAFETY. Pins are only ever set to INPUT and given an internal pull. Nothing
    is driven as an output, so nothing attached can be fought. Every pin's
    original MODER and PUPDR is saved first and written back afterwards.

    PC0 is probed as a CONTROL. It is the battery divider, so it is known to be
    attached and should come back OCCUPIED. If PC0 reads "free", the test
    itself is wrong and nothing else in the output means anything. Its ADC
    reading will be briefly wrong while it is a digital input; at worst that is
    a momentary battery-alarm beep.

    Halts WITHOUT a reset, so live peripheral configuration survives, and
    resumes before exiting. Read-only as far as flash is concerned.

    Usage:  .\12-pin-probe.ps1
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
$log   = Join-Path $outDir "pinprobe-$stamp.log"

Assert-StLinkPresent

# Literal Tcl only. Building these lines by PowerShell concatenation inside
# @( ) silently FRAGMENTS each one into several array elements -- see CLAUDE.md.
# Single-quoted throughout so PowerShell leaves Tcl's $ alone.
$cmds = @(
    'init',
    'proc rd {a} { return [lindex [read_memory $a 32 1] 0] }',
    'proc wr {a v} { write_memory $a 32 [list [expr {$v & 0xFFFFFFFF}]] }',
    '#',
    '# DBGMCU clock FIRST or the watchdog-freeze write is silently discarded',
    '# and the IWDG resets the chip while we sit halted.',
    'mww 0x40021018 [expr {[lindex [read_memory 0x40021018 32 1] 0] | 0x400000}]',
    'halt',
    'mww 0x40015808 [expr {[lindex [read_memory 0x40015808 32 1] 0] | 0x1800}]',
    '#',
    '# GPIOB + GPIOC clocks on (RCC_AHBENR bits 18,19). Harmless if already on.',
    'mww 0x40021014 [expr {[lindex [read_memory 0x40021014 32 1] 0] | 0xC0000}]',
    '#',
    'proc probe {name base pin} {',
    '  set MODER $base',
    '  set PUPDR [expr {$base + 0x0C}]',
    '  set IDR   [expr {$base + 0x10}]',
    '  set sh  [expr {2 * $pin}]',
    '  set msk [expr {3 << $sh}]',
    '  set m0 [rd $MODER]',
    '  set p0 [rd $PUPDR]',
    '  wr $MODER [expr {$m0 & ~$msk}]',
    '  wr $PUPDR [expr {($p0 & ~$msk) | (2 << $sh)}]',
    '  sleep 40',
    '  set pd [expr {([rd $IDR] >> $pin) & 1}]',
    '  wr $PUPDR [expr {($p0 & ~$msk) | (1 << $sh)}]',
    '  set uf [expr {([rd $IDR] >> $pin) & 1}]',
    '  sleep 40',
    '  set us [expr {([rd $IDR] >> $pin) & 1}]',
    '  wr $PUPDR [expr {$p0 & ~$msk}]',
    '  sleep 20',
    '  set np [expr {([rd $IDR] >> $pin) & 1}]',
    '  wr $PUPDR $p0',
    '  wr $MODER $m0',
    '  echo "PROBE $name pd=$pd upfast=$uf upslow=$us nopull=$np mode=[format 0x%08X $m0] pupd=[format 0x%08X $p0]"',
    '}',
    '#',
    'echo "--- RESULTS ---"',
    'probe PB6 0x48000400 6',
    'probe PB7 0x48000400 7',
    'probe PC1 0x48000800 1',
    'probe PC2 0x48000800 2',
    'probe PC3 0x48000800 3',
    'probe PC4 0x48000800 4',
    'probe PC5 0x48000800 5',
    'probe PC0 0x48000800 0',
    'echo "--- END ---"',
    'resume',
    'shutdown'
)

Write-Host ''
Write-Host 'Probing pins the firmware does not claim, to see what the BOARD says.' -ForegroundColor Cyan
Write-Host 'Pins are set to INPUT only -- nothing is driven. Flash is not touched.' -ForegroundColor Green
Write-Host 'PC0 (battery divider) is the control: it MUST come back OCCUPIED.' -ForegroundColor DarkGray
Write-Host ''

$code = Invoke-OpenOcd -Commands $cmds -LogFile $log -SpeedKHz $SpeedKHz -Hla:$Hla
if ($code -ne 0) {
    Write-Host 'Could not reach the radio. Is it switched on and the ST-Link attached?' -ForegroundColor Yellow
    Write-Host "Log: $log" -ForegroundColor DarkGray
    exit $code
}

$rows = Get-Content $log |
        Select-String '^PROBE ' |
        ForEach-Object {
            if ($_.Line -match '^PROBE (\S+) pd=(\d) upfast=(\d) upslow=(\d) nopull=(\d)') {
                [pscustomobject]@{
                    Pin     = $Matches[1]
                    Pd      = [int]$Matches[2]
                    UpFast  = [int]$Matches[3]
                    UpSlow  = [int]$Matches[4]
                    NoPull  = [int]$Matches[5]
                }
            }
        }

if (-not $rows) {
    Write-Host 'No probe lines came back. Raw output:' -ForegroundColor Yellow
    Get-Content $log | Select-String 'PROBE|Error|error' | ForEach-Object { Write-Host "  $($_.Line.Trim())" }
    Write-Host "Log: $log" -ForegroundColor DarkGray
    exit 1
}

Write-Host ('  {0,-5} {1,4} {2,7} {3,7} {4,7}  {5}' -f 'pin','pd','upfast','upslow','nopull','verdict') -ForegroundColor Cyan

$free = @()
foreach ($r in $rows) {
    if ($r.Pd -eq 0 -and $r.UpSlow -eq 1) {
        if ($r.UpFast -eq 1) {
            $verdict = 'FREE (follows pulls, no capacitance)'
            $colour  = 'Green'
            $free   += $r.Pin
        } else {
            $verdict = 'free DC, but CAPACITIVE -- unfit for fast serial'
            $colour  = 'Yellow'
        }
    }
    elseif ($r.Pd -eq 1 -and $r.UpSlow -eq 1) {
        $verdict = 'OCCUPIED -- held HIGH externally'
        $colour  = 'Red'
    }
    elseif ($r.Pd -eq 0 -and $r.UpSlow -eq 0) {
        $verdict = 'OCCUPIED -- held LOW externally'
        $colour  = 'Red'
    }
    else {
        $verdict = 'inconsistent -- re-run'
        $colour  = 'Magenta'
    }
    Write-Host ('  {0,-5} {1,4} {2,7} {3,7} {4,7}  {5}' -f `
        $r.Pin, $r.Pd, $r.UpFast, $r.UpSlow, $r.NoPull, $verdict) -ForegroundColor $colour
}

Write-Host ''
$ctl = $rows | Where-Object { $_.Pin -eq 'PC0' }
if ($ctl -and $ctl.Pd -eq 0 -and $ctl.UpSlow -eq 1) {
    Write-Host 'CONTROL FAILED: PC0 is the battery divider and should read OCCUPIED.' -ForegroundColor Red
    Write-Host 'The test is not discriminating. Treat every verdict above as void.' -ForegroundColor Red
} elseif ($ctl) {
    Write-Host 'Control OK: PC0 reads occupied, as it must.' -ForegroundColor Green
}

Write-Host ''
if ($free -contains 'PB6' -or $free -contains 'PB7') {
    Write-Host 'PB6/PB7 are USART1_TX/RX alternate (AF0). A free one is a CRSF home' -ForegroundColor Cyan
    Write-Host 'that costs no rear button. Confirm with a meter before soldering.' -ForegroundColor Cyan
} else {
    Write-Host 'PB6/PB7 did not come back clean. Stock firmware drove them as an' -ForegroundColor Yellow
    Write-Host 'antiphase output pair, so something is attached; this agrees with that.' -ForegroundColor Yellow
}
Write-Host ''
Write-Host "Log: $log" -ForegroundColor DarkGray
