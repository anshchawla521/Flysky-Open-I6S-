<#
    13-pad-identify.ps1  --  Which MCU pin is this pad wired to?

    Counting pins on a 0.5 mm LQFP100 from a photograph is guesswork. This
    asks the chip instead.

    METHOD. Every candidate pin is set to INPUT with its internal pull-up
    (~40k) enabled, so each one idles HIGH. You then tie the pad under test to
    GND through about 1k. Exactly the pin that pad is bonded to is dragged LOW,
    and the script reports it by name. One measurement, no counting, no
    ambiguity.

    SAFETY. Pins are only ever set to INPUT with a pull-up. Nothing is driven,
    so nothing attached is fought, and a short to GND through 1k draws about
    80 uA from the internal pull-up. Every pin's MODER and PUPDR is saved and
    written back. Flash is never touched.

    Use a RESISTOR, not a bare wire. If the pad turns out to be a driven output
    rather than the input we assume, 1k limits the fault current to a few mA.

    SWD pins PA13/PA14 are deliberately excluded -- grounding those kills the
    debug session. PA15 (touch reset) is excluded for the same reason.

    Halts WITHOUT a reset so live configuration survives, and resumes before
    exiting.

    Usage:  .\13-pad-identify.ps1 -PadName TX -Seconds 25
#>
[CmdletBinding()]
param(
    [string] $PadName = 'TX',
    [int]    $Seconds = 25,
    [int]    $SpeedKHz = 480,
    [switch] $Hla
)

. (Join-Path $PSScriptRoot '_common.ps1')

$outDir = Join-Path $PSScriptRoot 'out'
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$log   = Join-Path $outDir "padid-$stamp.log"

Assert-StLinkPresent

$rounds = [Math]::Max(5, [int]($Seconds * 2))

# Literal Tcl only. PowerShell concatenation inside @( ) FRAGMENTS a line into
# several array elements -- see CLAUDE.md. Single-quoted so Tcl keeps its $.
$cmds = @(
    'init',
    'proc rd {a} { return [lindex [read_memory $a 32 1] 0] }',
    'proc wr {a v} { write_memory $a 32 [list [expr {$v & 0xFFFFFFFF}]] }',
    '#',
    '# DBGMCU clock FIRST, or the watchdog-freeze write below is silently',
    '# discarded and the IWDG resets the chip while we sit halted.',
    'mww 0x40021018 [expr {[lindex [read_memory 0x40021018 32 1] 0] | 0x400000}]',
    'halt',
    'mww 0x40015808 [expr {[lindex [read_memory 0x40015808 32 1] 0] | 0x1800}]',
    '#',
    '# GPIOA+B+C+F clocks on (RCC_AHBENR bits 17,18,19,22).',
    'mww 0x40021014 [expr {[lindex [read_memory 0x40021014 32 1] 0] | 0x004E0000}]',
    '#',
    '# name -> {base pin}. PA13/PA14 (SWD) and PA15 (touch reset) excluded.',
    'set cand {',
    '  PF9  {0x48001400 9}   PF10 {0x48001400 10}',
    '  PC15 {0x48000800 15}  PC8  {0x48000800 8}',
    '  PC9  {0x48000800 9}   PC10 {0x48000800 10}',
    '  PC11 {0x48000800 11}  PA8  {0x48000000 8}',
    '  PA9  {0x48000000 9}   PA10 {0x48000000 10}',
    '  PB6  {0x48000400 6}   PB7  {0x48000400 7}',
    '}',
    '#',
    'set saved {}',
    'foreach {nm bp} $cand {',
    '  set base [lindex $bp 0]',
    '  set pin  [lindex $bp 1]',
    '  set sh   [expr {2 * $pin}]',
    '  set msk  [expr {3 << $sh}]',
    '  set m0 [rd $base]',
    '  set p0 [rd [expr {$base + 0x0C}]]',
    '  lappend saved $nm [list $m0 $p0]',
    '  wr $base [expr {$m0 & ~$msk}]',
    '  wr [expr {$base + 0x0C}] [expr {($p0 & ~$msk) | (1 << $sh)}]',
    '}',
    'sleep 50',
    '#',
    '# Baseline: anything already low is held low by the board, not by you.',
    'foreach {nm bp} $cand {',
    '  set v [expr {([rd [expr {[lindex $bp 0] + 0x10}]] >> [lindex $bp 1]) & 1}]',
    '  echo "BASE $nm $v"',
    '}',
    'echo "--- GROUND THE PAD NOW ---"',
    ( 'for {set i 0} {$i < ' + $rounds + '} {incr i} {' ),
    '  foreach {nm bp} $cand {',
    '    set v [expr {([rd [expr {[lindex $bp 0] + 0x10}]] >> [lindex $bp 1]) & 1}]',
    '    if {$v == 0} { echo "HIT $nm" }',
    '  }',
    '  sleep 500',
    '}',
    'echo "--- END ---"',
    '#',
    'foreach {nm bp} $cand {',
    '  set base [lindex $bp 0]',
    '  set pin  [lindex $bp 1]',
    '  set s [dict get $saved $nm]',
    '  wr $base [lindex $s 0]',
    '  wr [expr {$base + 0x0C}] [lindex $s 1]',
    '}',
    'resume',
    'shutdown'
)

Write-Host ''
Write-Host "Identifying which MCU pin the '$PadName' pad is bonded to." -ForegroundColor Cyan
Write-Host 'Every candidate pin is pulled HIGH internally. Nothing is driven.' -ForegroundColor Green
Write-Host ''
Write-Host "When you see 'GROUND THE PAD NOW', touch the $PadName pad to a ground" -ForegroundColor Yellow
Write-Host 'point through a ~1k resistor and hold it there for a few seconds.' -ForegroundColor Yellow
Write-Host 'Use a resistor, not a bare wire.' -ForegroundColor Yellow
Write-Host ''

$code = Invoke-OpenOcd -Commands $cmds -LogFile $log -SpeedKHz $SpeedKHz -Hla:$Hla
if ($code -ne 0) {
    Write-Host 'Could not reach the radio. Is it switched on and the ST-Link attached?' -ForegroundColor Yellow
    Write-Host "Log: $log" -ForegroundColor DarkGray
    exit $code
}

$text = Get-Content $log

$alreadyLow = @($text | Select-String '^BASE (\S+) 0' | ForEach-Object { $_.Matches[0].Groups[1].Value })
$hits = @($text | Select-String '^HIT (\S+)' | ForEach-Object { $_.Matches[0].Groups[1].Value })

if (-not ($text | Select-String '^BASE ')) {
    Write-Host 'No readings came back. Raw output:' -ForegroundColor Yellow
    $text | Select-String 'BASE|HIT|Error|error' | ForEach-Object { Write-Host "  $($_.Line.Trim())" }
    exit 1
}

if ($alreadyLow) {
    Write-Host 'Held LOW by the board even before you touched anything:' -ForegroundColor DarkYellow
    Write-Host ("  " + ($alreadyLow -join ', ')) -ForegroundColor DarkYellow
    Write-Host '  These cannot be told apart by this test. Ignore them below.' -ForegroundColor DarkGray
    Write-Host ''
}

$answer = @($hits | Sort-Object -Unique | Where-Object { $alreadyLow -notcontains $_ })

if ($answer.Count -eq 1) {
    Write-Host ("The '$PadName' pad is " + $answer[0] + ".") -ForegroundColor Green
}
elseif ($answer.Count -eq 0) {
    Write-Host "Nothing went low. The '$PadName' pad is not any of the candidates," -ForegroundColor Yellow
    Write-Host 'or the ground contact was not made while the window was open.' -ForegroundColor Yellow
    Write-Host 'Re-run with -Seconds 40 before concluding anything.' -ForegroundColor Yellow
}
else {
    Write-Host 'More than one pin went low:' -ForegroundColor Magenta
    Write-Host ("  " + ($answer -join ', ')) -ForegroundColor Magenta
    Write-Host 'Either the pad is a shared net, or the probe slipped. Re-run.' -ForegroundColor Magenta
}

Write-Host ''
Write-Host "Log: $log" -ForegroundColor DarkGray
