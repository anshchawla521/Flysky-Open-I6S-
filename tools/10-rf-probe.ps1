<#
    10-rf-probe.ps1  --  Is the A7105 RF chip actually there and talking?

    Talks to the A7105 over the RUNNING firmware's own SPI1 peripheral via SWD,
    and reads back the chip ID that A7105_Init() wrote. That ID is the positive
    control: our own firmware put 0x5475C52A there, so reading it back proves
    the SPI link works in BOTH directions and that a real chip is latching data.
    A missing or miswired chip reads all 0x00 or all 0xFF.

    Why this exists: A7105_Reset() tests for the chip (PLL_II == 0x9E) and
    RETURNS that result, but AFHDS2A_init() discards it:

        A7105_Reset();          // <-- return value dropped on the floor
        A7105_Init();

    so the firmware itself never records whether the RF chip answered. A dead
    A7105 produces a radio that looks completely normal and simply never binds.

    Protocol (from A7105_SPI.cpp): CS low, write addr|0x40, then clock out 0x00
    once per byte wanted, CS high. Reads auto-increment within the ID register.

    Halts WITHOUT a reset (a reset would wipe the SPI and GPIO setup we rely on)
    and resumes afterwards. Read-only: no register is written except SPI1->DR
    and the chip-select line, both of which the firmware re-drives on its next
    transfer.

    Usage:  .\10-rf-probe.ps1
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
$log   = Join-Path $outDir "rfprobe-$stamp.log"

Assert-StLinkPresent

# --- register addresses (STM32F072) ---
$RCC_APB2ENR   = '0x40021018'   # bit 12 SPI1EN, bit 22 DBGMCUEN
$DBGMCU_APB1FZ = '0x40015808'   # bits 11/12 freeze WWDG/IWDG
$SPI1_CR1      = '0x40013000'
$SPI1_SR       = '0x40013008'
$SPI1_DR       = '0x4001300C'
$GPIOE_BSRR    = '0x48001018'
$GPIOE_IDR     = '0x48001010'
$CS_LOW        = '0x10000000'   # BR_12  -> PE12 low  = chip SELECTED (active low)
$CS_HIGH       = '0x00001000'   # BS_12  -> PE12 high = deselected

$cmds = @(
    'init',
    '#',
    '# rd  = 32-bit register read.  rdb = 8-BIT read, mandatory for SPI1->DR:',
    '# on STM32F0 a 16/32-bit read of DR pops TWO bytes off the RX FIFO, which',
    '# would silently eat half the reply.',
    'proc rd  {a} { return [lindex [read_memory $a 32 1] 0] }',
    'proc rdb {a} { return [lindex [read_memory $a 8 1] 0] }',
    'proc wrb {a v} { write_memory $a 8 [list $v] }',
    '#',
    '# DBGMCU needs its clock before the freeze bits take; without this the',
    '# write is silently discarded and the IWDG resets the chip mid-probe.',
    "mww $RCC_APB2ENR [expr {[rd $RCC_APB2ENR] | 0x400000}]",
    'halt',
    "mww $DBGMCU_APB1FZ [expr {[rd $DBGMCU_APB1FZ] | 0x1800}]",
    ('echo "DBGMCU_APB1_FZ = [format 0x%08x [rd ' + $DBGMCU_APB1FZ + ']]"'),
    '#',
    'echo "===== SPI1 STATE ====="',
    ('echo "RCC_APB2ENR = [format 0x%08x [rd ' + $RCC_APB2ENR + ']]  (bit12 = SPI1EN)"'),
    ('echo "SPI1_CR1    = [format 0x%08x [rd ' + $SPI1_CR1 + ']]  (bit6 = SPE)"'),
    ('echo "SPI1_SR     = [format 0x%08x [rd ' + $SPI1_SR + ']]"'),
    ('echo "GPIOE_IDR   = [format 0x%08x [rd ' + $GPIOE_IDR + ']]  (bit12 = CS level)"'),
    '#',
    '# bail out if SPI1 is not enabled -- any transfer would just hang',
    ('if {([rd ' + $RCC_APB2ENR + '] & 0x1000) == 0 || ([rd ' + $SPI1_CR1 + '] & 0x40) == 0} {'),
    '  echo "SPI1 NOT ENABLED -- cannot probe. Is the RF module initialised?"',
    '  resume',
    '  shutdown',
    '}',
    '#',
    '# drain any stale bytes sitting in the receive FIFO (8-bit pops, one each)',
    'for {set i 0} {$i < 4} {incr i} {',
    ('  if {([rd ' + $SPI1_SR + '] & 0x1) != 0} { rdb ' + $SPI1_DR + ' } else { break }'),
    '}',
    '#',
    '# one full-duplex byte: wait TXE, write, wait RXNE, read. Returns -1 on timeout.',
    'proc spi_xfer {b} {',
    ('  set sr ' + $SPI1_SR + ' ; set dr ' + $SPI1_DR),
    '  for {set i 0} {$i < 2000} {incr i} { if {([rd $sr] & 0x2) != 0} break }',
    '  wrb $dr $b',
    '  for {set i 0} {$i < 2000} {incr i} { if {([rd $sr] & 0x1) != 0} break }',
    '  if {([rd $sr] & 0x1) == 0} { return -1 }',
    '  return [rdb $dr]',
    '}',
    '#',
    'echo "===== A7105 ID READ ====="',
    "mww $GPIOE_BSRR $CS_LOW",
    'spi_xfer 0x46',
    'set id ""',
    'set bad 0',
    'for {set i 0} {$i < 4} {incr i} {',
    '  set v [spi_xfer 0x00]',
    '  if {$v < 0} { set bad 1 ; break }',
    '  append id [format %02X $v]',
    '}',
    "mww $GPIOE_BSRR $CS_HIGH",
    'if {$bad} { echo "SPI TIMEOUT: no response from the bus" } else { echo "ID = 0x$id" }',
    '#',
    'echo "===== A7105 MODE REG ====="',
    "mww $GPIOE_BSRR $CS_LOW",
    'spi_xfer 0x40',
    'set m [spi_xfer 0x00]',
    "mww $GPIOE_BSRR $CS_HIGH",
    'if {$m >= 0} { echo "MODE(0x00) = [format 0x%02X $m]" }',
    '#',
    'echo "===== END ====="',
    'resume',
    'shutdown'
)

Write-Host ''
Write-Host 'Reading the A7105 RF chip over the running firmware''s SPI1.' -ForegroundColor Cyan
Write-Host 'Expecting ID 0x5475C52A -- the value A7105_Init() writes.' -ForegroundColor Green
Write-Host ''

$code = Invoke-OpenOcd -Commands $cmds -LogFile $log -SpeedKHz $SpeedKHz -Hla:$Hla
if ($code -ne 0) {
    Write-Host 'Could not reach the radio. Is it switched on?' -ForegroundColor Yellow
    Write-Host "Log: $log" -ForegroundColor DarkGray
    exit $code
}

$lines = Get-Content $log
$lines | Select-String 'RCC_APB2ENR|SPI1_CR1|SPI1_SR|GPIOE_IDR|DBGMCU_APB1_FZ|ID = |MODE\(|TIMEOUT|NOT ENABLED' |
    ForEach-Object { Write-Host "  $($_.Line.Trim())" }

Write-Host ''
Write-Host '--- verdict ---' -ForegroundColor Cyan
$idLine = ($lines | Select-String 'ID = 0x([0-9A-F]{8})' | Select-Object -First 1)
if (-not $idLine) {
    Write-Host '  No ID was read. See the log.' -ForegroundColor Red
} else {
    $id = [regex]::Match($idLine.Line, 'ID = 0x([0-9A-F]{8})').Groups[1].Value
    if ($id -eq '5475C52A') {
        Write-Host '  A7105 PRESENT and responding: the ID read back exactly.' -ForegroundColor Green
        Write-Host '  SPI1 works both ways and the chip is latching data.' -ForegroundColor Green
    } elseif ($id -eq '00000000' -or $id -eq 'FFFFFFFF') {
        Write-Host "  NO CHIP RESPONDING (read 0x$id)." -ForegroundColor Red
        Write-Host '  All-zero or all-ones means nothing is driving the data line:' -ForegroundColor Red
        Write-Host '  wrong pins, chip unpowered, or the chip select is not reaching it.' -ForegroundColor Red
    } else {
        Write-Host "  UNEXPECTED ID 0x$id (wanted 0x5475C52A)." -ForegroundColor Yellow
        Write-Host '  Something answered, so the bus is alive, but it is not the' -ForegroundColor Yellow
        Write-Host '  value our firmware wrote -- possibly a bit-shifted read.' -ForegroundColor Yellow
    }
}
Write-Host ''
Write-Host "Log: $log" -ForegroundColor DarkGray
