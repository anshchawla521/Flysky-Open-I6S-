<#
    08-touch-locate.ps1  --  Find where the touch controller actually is.

    07-i2c-scan.ps1 established, with the EEPROM at 0x50 as a passing positive
    control, that NOTHING answers at 0x38 on I2C2. So the touch panel is not a
    responding device on that bus. Two explanations remain, and this script
    tests both.

    EXPERIMENT A -- the panel is on I2C2 but asleep.
      The FT6236 needs a reset pulse and ~300 ms before it talks. The stock
      firmware may have left it powered down. Pulse PA15 (the claimed reset
      line, measured as an output driven high) and scan I2C2 again.

    EXPERIMENT B -- the bus is bit-banged on PB8/PB9.
      The probe found PB8 and PB9 configured as plain GPIO outputs, BOTH IDLE
      HIGH, with the I2C1 peripheral completely unused. Two idle-high lines on
      exactly the pins that I2C1 would use is also what a software I2C bus
      looks like. If FlySky bit-bangs the panel there, the peripheral would
      naturally read as unused -- and the V3.2 port's choice of I2C1 on PB8/PB9
      would be right about the WIRING after all.
      So: drive PB8/PB9 as a software I2C master and scan for an ACK.

    SAFETY
      - Flash is never touched. Only peripheral and GPIO registers.
      - PB8/PB9 are switched to OPEN-DRAIN before being driven, so if a slave
        holds a line low there is no push-pull contention.
      - The original GPIOB mode/type/pull/output registers are saved and
        restored before the core is resumed.
      - If PB8/PB9 turn out NOT to be a bus but two unrelated control lines,
        this briefly drives them low. They are MCU outputs, so this is within
        normal operating levels, but POWER-CYCLE THE RADIO afterwards.

    Usage:  .\08-touch-locate.ps1
#>
[CmdletBinding()]
param(
    [int]    $First    = 0x08,
    [int]    $Last     = 0x77,
    [int]    $SpeedKHz = 480,
    [switch] $Hla
)

. (Join-Path $PSScriptRoot '_common.ps1')

$outDir = Join-Path $PSScriptRoot 'out'
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$log   = Join-Path $outDir "touchlocate-$stamp.log"

Assert-StLinkPresent

$cmds = @(
    'init'
    'halt'
    '#'
    'proc rd {a} { return [lindex [read_memory $a 32 1] 0] }'
    '#'
    # DBGMCU is unclocked by the stock firmware; without this the watchdog
    # freeze below is silently discarded and the chip resets mid-scan.
    'mww 0x40021018 [expr {[rd 0x40021018] | 0x400000}]'
    'mww 0x40015808 [expr {[rd 0x40015808] | 0x1800}]'
    'echo [format "watchdog freeze: DBGMCU_APB1_FZ = 0x%08x" [rd 0x40015808]]'
    '#'
    'set i2c 0x40005800'
    'set gb  0x48000400'
    '#'
    # ---------------- EXPERIMENT A ----------------
    'echo "===== A: pulse the touch reset (PA15), then rescan I2C2 ====="'
    'set pa15was [expr {([rd 0x48000014] >> 15) & 1}]'
    'echo [format "PA15 currently driven %d" $pa15was]'
    'mww 0x48000018 0x80000000'     # BSRR: reset PA15 (low)
    'sleep 20'
    'mww 0x48000018 0x00008000'     # BSRR: set PA15 (high)
    'sleep 400'                     # FT6236 needs ~300 ms after reset
    'set found_a {}'
    ('for {set a ' + $First + '} {$a <= ' + $Last + '} {incr a} {')
    '  mww [expr {$i2c + 0x1C}] 0x30'
    '  mww [expr {$i2c + 0x04}] [expr {($a << 1) | (1 << 13) | (1 << 25)}]'
    '  sleep 2'
    '  set s [rd [expr {$i2c + 0x18}]]'
    '  mww [expr {$i2c + 0x1C}] 0x30'
    '  if {(($s & 0x20) != 0) && (($s & 0x10) == 0)} { lappend found_a $a }'
    '}'
    'if {[llength $found_a] == 0} {'
    '  echo "A: nothing answered at all - even the EEPROM, so treat A as void"'
    '} else {'
    '  foreach a $found_a { echo [format "A: I2C2 device at 0x%02x" $a] }'
    '}'
    '#'
    # ---------------- EXPERIMENT B ----------------
    'echo "===== B: bit-bang a software I2C master on PB8/PB9 ====="'
    # save everything we are about to disturb
    'set m0 [rd [expr {$gb + 0x00}]]'
    'set t0 [rd [expr {$gb + 0x04}]]'
    'set p0 [rd [expr {$gb + 0x0C}]]'
    'set o0 [rd [expr {$gb + 0x14}]]'
    'echo [format "saved GPIOB MODER=0x%08x OTYPER=0x%08x PUPDR=0x%08x ODR=0x%08x" $m0 $t0 $p0 $o0]'
    # PB8/PB9 -> output (MODER 01), open-drain, pull-up
    'mww [expr {$gb + 0x04}] [expr {$t0 | 0x300}]'
    'mww [expr {$gb + 0x0C}] [expr {($p0 & ~0xF0000) | 0x50000}]'
    'mww [expr {$gb + 0x00}] [expr {($m0 & ~0xF0000) | 0x50000}]'
    'mww [expr {$gb + 0x18}] 0x300'          # both lines released high (idle)
    'sleep 5'
    'echo [format "idle levels: SCL(PB8)=%d SDA(PB9)=%d (both should read 1)" [expr {([rd [expr {$gb + 0x10}]] >> 8) & 1}] [expr {([rd [expr {$gb + 0x10}]] >> 9) & 1}]]'
    '#'
    'proc bb_scl {gb v} { if {$v} { mww [expr {$gb + 0x18}] 0x100 } else { mww [expr {$gb + 0x18}] 0x1000000 } }'
    'proc bb_sda {gb v} { if {$v} { mww [expr {$gb + 0x18}] 0x200 } else { mww [expr {$gb + 0x18}] 0x2000000 } }'
    'proc bb_rd  {gb}   { return [expr {([lindex [read_memory [expr {$gb + 0x10}] 32 1] 0] >> 9) & 1}] }'
    '#'
    'proc bb_probe {gb addr} {'
    '  bb_sda $gb 1 ; bb_scl $gb 1'
    '  bb_sda $gb 0 ; bb_scl $gb 0'
    '  set byte [expr {($addr << 1) & 0xFE}]'
    '  for {set i 7} {$i >= 0} {incr i -1} {'
    '    bb_sda $gb [expr {($byte >> $i) & 1}]'
    '    bb_scl $gb 1'
    '    bb_scl $gb 0'
    '  }'
    '  bb_sda $gb 1'
    '  bb_scl $gb 1'
    '  set ack [bb_rd $gb]'
    '  bb_scl $gb 0'
    '  bb_sda $gb 0 ; bb_scl $gb 1 ; bb_sda $gb 1'
    '  return $ack'
    '}'
    '#'
    'set found_b {}'
    ('for {set a ' + $First + '} {$a <= ' + $Last + '} {incr a} {')
    '  if {[bb_probe $gb $a] == 0} { lappend found_b $a }'
    '}'
    'if {[llength $found_b] == 0} {'
    '  echo "B: no ACK from any address on PB8/PB9"'
    '} else {'
    '  foreach a $found_b { echo [format "B: BIT-BANG ACK at 0x%02x" $a] }'
    '}'
    'if {[llength $found_b] > 100} {'
    '  echo "B: almost everything ACKed - SDA is probably stuck low, so B is void"'
    '}'
    '#'
    # put GPIOB back exactly as the firmware had it
    'mww [expr {$gb + 0x14}] $o0'
    'mww [expr {$gb + 0x00}] $m0'
    'mww [expr {$gb + 0x0C}] $p0'
    'mww [expr {$gb + 0x04}] $t0'
    'echo "GPIOB restored"'
    'echo "===== DONE ====="'
    '#'
    'mww [expr {$i2c + 0x1C}] 0x30'
    'resume'
    'shutdown'
)

Write-Host ''
Write-Host 'Locating the touch controller.' -ForegroundColor Cyan
Write-Host 'A: reset-pulse then rescan I2C2.   B: bit-bang PB8/PB9.' -ForegroundColor DarkGray
Write-Host 'Flash is never touched; GPIOB is saved and restored.' -ForegroundColor Green
Write-Host ''

$code = Invoke-OpenOcd -Commands $cmds -LogFile $log -SpeedKHz $SpeedKHz -Hla:$Hla

Write-Host ''
Write-Host "Log: $log" -ForegroundColor DarkGray
if ($code -ne 0) { Write-Host 'Failed - see the log.' -ForegroundColor Yellow; exit $code }

$a = Select-String -Path $log -Pattern 'A: I2C2 device at 0x([0-9a-f]{2})' -AllMatches
$b = Select-String -Path $log -Pattern 'B: BIT-BANG ACK at 0x([0-9a-f]{2})'  -AllMatches
Write-Host ''
Write-Host '--- Experiment A: I2C2 after a reset pulse ---' -ForegroundColor Cyan
if ($a) { Write-Host ('  answered: ' + (($a.Matches | ForEach-Object { '0x' + $_.Groups[1].Value }) -join ', ')) }
else    { Write-Host '  nothing answered' }
Write-Host '--- Experiment B: bit-bang on PB8/PB9 ---' -ForegroundColor Cyan
if ($b) { Write-Host ('  answered: ' + (($b.Matches | ForEach-Object { '0x' + $_.Groups[1].Value }) -join ', ')) }
else    { Write-Host '  nothing answered' }
Write-Host ''
Write-Host 'POWER-CYCLE THE RADIO NOW.' -ForegroundColor Yellow
