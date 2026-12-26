<#
    05-probe-hardware.ps1  --  Read the LIVE peripheral configuration that
    FlySky's own firmware has set up on this board.

    Why this is worth doing: the only existing i6S port was written on a
    V3.2 / APM32 board. Ours is V3.0 / STM32. Rather than trust its pin map,
    we can read the real one straight out of the running stock firmware --
    FlySky's code necessarily configures the actual hardware correctly.

    CRITICAL: this uses `halt`, NOT `reset halt`. A reset returns every
    peripheral register to its default, which would erase exactly the
    information we are trying to read. We halt the running core, read the
    config it had already set up, then `resume` so the radio carries on
    where it left off rather than rebooting.

    Entirely read-only: no flash access, no register writes.

    Usage:
        .\05-probe-hardware.ps1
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
$log   = Join-Path $outDir "probe-$stamp.log"

Assert-StLinkPresent

# --- STM32F072 peripheral map ---
$RCC    = 0x40021000
$GPIO   = [ordered]@{ A = 0x48000000; B = 0x48000400; C = 0x48000800; D = 0x48000C00; E = 0x48001000; F = 0x48001400 }
$I2C    = [ordered]@{ '1' = 0x40005400; '2' = 0x40005800 }
$SPIp   = [ordered]@{ '1' = 0x40013000; '2' = 0x40003800 }
$USART  = [ordered]@{ '1' = 0x40013800; '2' = 0x40004400; '3' = 0x40004800; '4' = 0x40004C00 }

function Get-RegCmd { param([string]$Label, [int64]$Addr, [int]$Count = 1)
    @(
        "echo `"--- $Label @ 0x$('{0:X8}' -f $Addr) ---`""
        "echo [capture {mdw 0x$('{0:X8}' -f $Addr) $Count}]"
    )
}

$cmds = @('init')
# halt, NOT reset halt -- see header.
$cmds += 'halt'

$cmds += 'echo "========== CLOCK ENABLES (which peripherals stock firmware uses) =========="'
$cmds += Get-RegCmd 'RCC_AHBENR  (GPIO: A=b17 B=b18 C=b19 D=b20 E=b21 F=b22, DMA=b0)' ($RCC + 0x14)
$cmds += Get-RegCmd 'RCC_APB2ENR (SPI1=b12 USART1=b14 ADC=b9 TIM1=b11 SYSCFG=b0)'     ($RCC + 0x18)
$cmds += Get-RegCmd 'RCC_APB1ENR (I2C1=b21 I2C2=b22 USART2=b17 USART3=b18 SPI2=b14)'  ($RCC + 0x1C)

$cmds += 'echo "========== GPIO PORT CONFIG =========="'
$cmds += 'echo "Per port: MODER, OTYPER, OSPEEDR, PUPDR, IDR, ODR  then AFRL, AFRH"'
foreach ($k in $GPIO.Keys) {
    $base = $GPIO[$k]
    $cmds += Get-RegCmd "GPIO$k MODER/OTYPER/OSPEEDR/PUPDR/IDR/ODR" $base 6
    $cmds += Get-RegCmd "GPIO$k AFRL/AFRH" ($base + 0x20) 2
}

$cmds += 'echo "========== I2C (touch panel lives here if PB8/PB9 are AF1) =========="'
foreach ($k in $I2C.Keys) {
    $cmds += Get-RegCmd "I2C$k CR1/CR2/OAR1/OAR2" $I2C[$k] 4
    $cmds += Get-RegCmd "I2C$k TIMINGR/TIMEOUTR/ISR" ($I2C[$k] + 0x10) 3
}

$cmds += 'echo "========== SPI (LCD is likely here) =========="'
foreach ($k in $SPIp.Keys) { $cmds += Get-RegCmd "SPI$k CR1/CR2/SR" $SPIp[$k] 3 }

$cmds += 'echo "========== USART =========="'
foreach ($k in $USART.Keys) { $cmds += Get-RegCmd "USART$k CR1/CR2/CR3/BRR" $USART[$k] 4 }

$cmds += 'echo "========== END =========="'
# resume, not reset run: carry on from where the firmware was interrupted
# instead of rebooting the radio.
$cmds += 'resume'
$cmds += 'shutdown'

Write-Host ''
Write-Host 'Reading live peripheral config from the running stock firmware.' -ForegroundColor Cyan
Write-Host 'Read-only: no flash access, no register writes, no reset.' -ForegroundColor Green
Write-Host ''

$code = Invoke-OpenOcd -Commands $cmds -LogFile $log -SpeedKHz $SpeedKHz -Hla:$Hla

Write-Host ''
Write-Host "Log: $log" -ForegroundColor DarkGray
if ($code -ne 0) {
    Write-Host 'Probe failed. Check the target voltage in the log (want ~3.3 V).' -ForegroundColor Yellow
    exit $code
}
Write-Host 'Done. Decode with: python -I 06-decode-probe.py <log>' -ForegroundColor Cyan
