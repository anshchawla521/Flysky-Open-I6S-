<#
    07-i2c-scan.ps1  --  Scan the live I2C2 bus for devices, over SWD.

    Answers the question "is the touch controller really at 0x38 on this board?"
    WITHOUT flashing anything.

    How it works: the stock firmware has already configured I2C2 (pins on AF1,
    peripheral enabled, bus timing programmed). We halt the core WITHOUT a reset
    so that configuration survives, then drive the peripheral ourselves: for each
    7-bit address we start a ZERO-BYTE WRITE with AUTOEND and look at whether the
    device acknowledged its address.

    A zero-byte write is the standard, safe probe: the device ACKs its address
    and the controller immediately issues STOP. No data byte is ever sent, so
    nothing is written -- a 24Cxx EEPROM needs an address byte AND data before
    any internal write cycle begins.

    Device present  <=>  STOPF set AND NACKF clear.

    The EEPROM at 0x50 doubles as a POSITIVE CONTROL: it is known to be on this
    bus (hal.h: I2C_ADDRESS_EEPROM = 0xA0 = 0x50 << 1, and the stock firmware's
    last transfer was a read from it). If 0x50 does not answer, the scan itself
    is not working and no other result should be believed.

    This writes to peripheral registers, never to flash. Peripheral state is not
    persistent -- a power cycle clears it. The core is resumed at the end, but
    the firmware is interrupted mid-flight, so POWER-CYCLE THE RADIO AFTERWARDS.

    Usage:
        .\07-i2c-scan.ps1
        .\07-i2c-scan.ps1 -First 0x08 -Last 0x77
#>
[CmdletBinding()]
param(
    [int]    $First    = 0x08,   # 0x00-0x07 and 0x78-0x7F are reserved
    [int]    $Last     = 0x77,
    [int]    $SpeedKHz = 480,
    [switch] $Hla
)

. (Join-Path $PSScriptRoot '_common.ps1')

$outDir = Join-Path $PSScriptRoot 'out'
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$log   = Join-Path $outDir "i2cscan-$stamp.log"

Assert-StLinkPresent

# I2C2 register offsets (STM32F072 reference manual RM0091)
$I2C2 = 0x40005800
#   CR1 +0x00  CR2 +0x04  TIMINGR +0x10  ISR +0x18  ICR +0x1C
# CR2: SADD[7:1]=addr, RD_WRN b10, START b13, NBYTES[23:16], AUTOEND b25
# ISR: NACKF b4 (0x10), STOPF b5 (0x20), BUSY b15 (0x8000)
# ICR: NACKCF b4 | STOPCF b5 = 0x30

$cmds = @(
    'init'
    # halt, NOT reset halt: a reset would wipe the I2C configuration we rely on
    'halt'
    '#'
    "set base $I2C2"
    'proc rd {a} { return [lindex [read_memory $a 32 1] 0] }'
    '#'
    # The independent watchdog keeps counting while the core is HALTED, so a
    # scan of a hundred addresses outruns it and the chip resets mid-scan --
    # which deconfigures I2C2 and makes every address look empty. Freeze the
    # watchdogs for the duration. DBGMCU_APB1_FZ: WWDG = b11, IWDG = b12.
    # (The port itself does the same under -DDEBUG, in boardInit.)
    # DBGMCU has its own clock gate, and the stock firmware leaves it OFF
    # (measured: RCC_APB2ENR = 0x00051A01, bit 22 DBGMCUEN clear). Writes to
    # DBGMCU registers are silently DISCARDED while it is unclocked, so this
    # must come first or the freeze below does nothing at all.
    'set APB2ENR 0x40021018'
    'mww $APB2ENR [expr {[rd $APB2ENR] | 0x400000}]'
    'echo [format "RCC_APB2ENR -> 0x%08x (DBGMCU clock on)" [rd $APB2ENR]]'
    'set DBGFZ 0x40015808'
    'mww $DBGFZ [expr {[rd $DBGFZ] | 0x1800}]'
    'set fzb [rd $DBGFZ]'
    'if {($fzb & 0x1800) == 0x1800} {'
    '  echo [format "DBGMCU_APB1_FZ = 0x%08x - watchdogs frozen while halted" $fzb]'
    '} else {'
    '  echo [format "WARNING: watchdog freeze did NOT take (0x%08x); expect a reset mid-scan" $fzb]'
    '}'
    '#'
    'echo "===== I2C2 STATE BEFORE SCAN ====="'
    'set cr1 [rd [expr {$base + 0x00}]]'
    'set isr [rd [expr {$base + 0x18}]]'
    'set tmg [rd [expr {$base + 0x10}]]'
    'echo [format "CR1=0x%08x  ISR=0x%08x  TIMINGR=0x%08x" $cr1 $isr $tmg]'
    'if {($cr1 & 1) == 0} {'
    '  echo "I2C2 was DISABLED - enabling it for the scan"'
    '  mww [expr {$base + 0x00}] [expr {$cr1 | 1}]'
    '} else {'
    '  echo "I2C2 enabled by stock firmware, good"'
    '}'
    'if {($isr & 0x8000) != 0} {'
    '  echo "WARNING: bus reads BUSY - a transfer may have been interrupted"'
    '}'
    '#'
    'echo "===== SCAN ====="'
    # built by concatenation: a double-quoted string here would have PowerShell
    # expanding Tcl's own $a before OpenOCD ever sees it
    ('for {set a ' + $First + '} {$a <= ' + $Last + '} {incr a} {')
    '  mww [expr {$base + 0x1C}] 0x30'
    '  mww [expr {$base + 0x04}] [expr {($a << 1) | (1 << 13) | (1 << 25)}]'
    '  sleep 2'
    '  set s [rd [expr {$base + 0x18}]]'
    '  mww [expr {$base + 0x1C}] 0x30'
    '  if {(($s & 0x20) != 0) && (($s & 0x10) == 0)} {'
    '    echo [format "DEVICE at 0x%02x   (ISR=0x%08x)" $a $s]'
    '  }'
    '}'
    '#'
    # If the chip reset mid-scan, I2C2 reverts to its defaults and every address
    # silently looks empty. Re-read the config: unchanged means the scan is valid.
    'set cr1b [rd [expr {$base + 0x00}]]'
    'set tmgb [rd [expr {$base + 0x10}]]'
    'if {($cr1b == $cr1) && ($tmgb == $tmg)} {'
    '  echo "SCAN VALID: I2C2 config unchanged across the scan"'
    '} else {'
    '  echo [format "SCAN INVALID: config changed (CR1 0x%08x->0x%08x, TIMINGR 0x%08x->0x%08x) - the chip reset mid-scan, results mean nothing" $cr1 $cr1b $tmg $tmgb]'
    '}'
    'echo "===== SCAN COMPLETE ====="'
    '#'
    # leave the bus flags clean for the firmware we are about to resume
    'mww [expr {$base + 0x1C}] 0x30'
    'resume'
    'shutdown'
)

Write-Host ''
Write-Host 'Scanning I2C2 for devices.' -ForegroundColor Cyan
Write-Host 'Zero-byte address probes only: nothing is written to any device,' -ForegroundColor Green
Write-Host 'and flash is never touched.' -ForegroundColor Green
Write-Host ''
Write-Host 'Expecting 0x50 (EEPROM) as a positive control, and hoping for 0x38 (FT6236).' -ForegroundColor DarkGray
Write-Host ''

$code = Invoke-OpenOcd -Commands $cmds -LogFile $log -SpeedKHz $SpeedKHz -Hla:$Hla

Write-Host ''
Write-Host "Log: $log" -ForegroundColor DarkGray
if ($code -ne 0) {
    Write-Host 'Scan failed. Check the target voltage in the log (want ~3.3 V).' -ForegroundColor Yellow
    exit $code
}

$hits = Select-String -Path $log -Pattern 'DEVICE at 0x([0-9a-f]{2})' -AllMatches
Write-Host ''
if (-not $hits) {
    Write-Host 'NO DEVICES ANSWERED - including the EEPROM at 0x50, which is known' -ForegroundColor Red
    Write-Host 'to be on this bus. The scan is not working; do not conclude the touch' -ForegroundColor Red
    Write-Host 'controller is absent. Check the SWD voltage and the bus state above.' -ForegroundColor Red
} else {
    $addrs = $hits.Matches | ForEach-Object { $_.Groups[1].Value }
    Write-Host ("Answered: " + (($addrs | ForEach-Object { "0x$_" }) -join ', ')) -ForegroundColor Cyan
    if ($addrs -contains '50') {
        Write-Host 'Control OK: the EEPROM at 0x50 answered, so the scan works.' -ForegroundColor Green
    } else {
        Write-Host 'CONTROL FAILED: the EEPROM at 0x50 did not answer. Treat every' -ForegroundColor Red
        Write-Host 'other result in this scan as unreliable.' -ForegroundColor Red
    }
    if ($addrs -contains '38') {
        Write-Host 'TOUCH CONFIRMED: a device answered at 0x38, the FT6236 address.' -ForegroundColor Green
    } else {
        Write-Host 'No device at 0x38. If the control passed, the touch controller is' -ForegroundColor Yellow
        Write-Host 'at some other address - look at the list above before flashing.' -ForegroundColor Yellow
    }
}
Write-Host ''
Write-Host 'POWER-CYCLE THE RADIO NOW: its firmware was interrupted mid-run.' -ForegroundColor Yellow
