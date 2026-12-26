<#
    01-identify.ps1  --  READ-ONLY first contact with the FS-i6S mainboard.

    This script NEVER erases, unlocks, writes flash or touches option bytes.
    Its only job is to answer three questions:

      1. Does SWD come up at all, and is the die really an STM32F072 (0x448)?
      2. Is read-out protection (RDP) enabled?
      3. Can we actually read flash -- i.e. is a backup even possible?

    Question 3 decides the whole project. If flash reads come back as zeros or
    bus errors, the stock firmware CANNOT be dumped, and the only way to clear
    RDP is a mass erase that destroys it. Do not proceed past this script
    until you have read its verdict.

    Usage:
        .\01-identify.ps1              # normal attach
        .\01-identify.ps1 -UnderReset  # hold NRST low while attaching
        .\01-identify.ps1 -UnderReset -SpeedKHz 240
#>
[CmdletBinding()]
param(
    [switch] $UnderReset,
    [int]    $SpeedKHz = 480,
    [switch] $Hla
)

. (Join-Path $PSScriptRoot '_common.ps1')

$outDir = Join-Path $PSScriptRoot 'out'
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$log   = Join-Path $outDir "identify-$stamp.log"

Assert-StLinkPresent

$cmds = @(
    'init'
    'reset halt'
    'echo "===== DEVICE IDENTITY ====="'
    'echo "DBGMCU_IDCODE (expect low 12 bits = 0x448 for F071/F072):"'
    "echo [capture {mdw $($REG.DBGMCU_IDCODE)}]"
    'echo "Flash size in KiB (expect 0x0080 = 128):"'
    "echo [capture {mdh $($REG.FLASH_SIZE_KB)}]"
    'echo "Unique device ID (96-bit):"'
    "echo [capture {mdw $($REG.UID_BASE) 3}]"
    'echo "===== PROTECTION STATE ====="'
    'echo "FLASH_OBR: bit0=OPTERR, bit1=RDP level1, bit2=RDP level2"'
    "echo [capture {mdw $($REG.FLASH_OBR)}]"
    'echo "FLASH_WRPR (0xFFFFFFFF = no write protect):"'
    "echo [capture {mdw $($REG.FLASH_WRPR)}]"
    'echo "===== FLASH READ TEST (the decisive one) ====="'
    'echo "word0 = initial SP, expect 0x2000xxxx"'
    'echo "word1 = reset handler, expect 0x080xxxxx"'
    'echo "All zeros, all 0xFF, or an error means RDP is locked."'
    "echo [capture {mdw $($REG.FLASH_BASE) 8}]"
    'echo "===== FLASH BANK INFO ====="'
    'flash probe 0'
    'flash info 0'
    'echo "===== END ====="'
    'reset run'   # MUST resume: shutdown alone leaves the radio frozen
    'shutdown'
)

Write-Host ''
Write-Host 'Attaching read-only. Nothing will be written.' -ForegroundColor Cyan
if ($UnderReset) { Write-Host 'Mode: connect under reset (NRST held low)' -ForegroundColor Yellow }
Write-Host ''

$code = Invoke-OpenOcd -Commands $cmds -LogFile $log -UnderReset:$UnderReset -SpeedKHz $SpeedKHz -Hla:$Hla

Write-Host ''
Write-Host "Log written to: $log" -ForegroundColor DarkGray

if ($code -ne 0) {
    Write-Host ''
    Write-Host 'OpenOCD exited non-zero. Common causes, in order of likelihood:' -ForegroundColor Yellow
    Write-Host '  * Check "Target voltage" in the log. It should read ~3.3V.'
    Write-Host '      ~0-1.5V  -> ST-Link pin 1 (VCC sense) is not on the radio''s 3.3V rail,'
    Write-Host '                  or the radio is off. That reading is just a floating input.'
    Write-Host '  * SWDIO/SWCLK swapped, or GND not shared with the ST-Link'
    Write-Host '  * Target not powered (the radio must be ON, or fed 3.3V)'
    Write-Host '  * Stock firmware remapped PA13/PA14 -> retry with -UnderReset'
    Write-Host '  * Flying leads too long / too fast -> retry with -SpeedKHz 240'
    Write-Host '  * RDP level 2 -> debug permanently disabled, nothing can be done'
    exit $code
}

Write-Host ''
Write-Host 'Read the FLASH READ TEST block above before going any further.' -ForegroundColor Cyan
Write-Host '  Plausible SP + reset handler  -> RDP is off, run 02-backup.ps1' -ForegroundColor Green
Write-Host '  Zeros, 0xFFFFFFFF or errors   -> STOP. Backup is not possible.' -ForegroundColor Red
