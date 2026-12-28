<#
    14-usart-probe.ps1  --  Is anything coming BACK from the ELRS module?

    The ExpressLRS configurator (Radio Settings -> TOOLS -> ExpressLRS) shows
    an empty screen titled "External TX..." whenever it has pinged the module
    and received no DEVICE_INFO reply. That one symptom covers several very
    different faults, and guessing between them has already cost this project
    time. This tool separates them by reading USART1 itself out of the RUNNING
    firmware, so the answer comes from the peripheral rather than from the UI.

    The decisive question is NOT "did anything arrive" but "did anything arrive
    INTACT". A baud-rate mismatch still delivers bytes -- garbage ones -- and
    still advances the DMA write pointer, so byte movement alone proves
    nothing. USART1->ISR carries the framing and overrun flags, and NOTHING in
    telemetry_driver.cpp ever clears them (the USART IRQ handler services only
    TC, and OVRDIS is not set in CR3), so FE / NF / ORE are CUMULATIVE. A set
    FE bit means at least one byte since power-on failed to frame, which is
    exactly the signature of a wrong baud rate.

    Known relevant case: ExpressLRS targets default the handset link to 420000
    baud, and the radio's table (CROSSFIRE_BAUDRATES in telemetry/crossfire.h)
    has no 420k entry -- the nearest is 400k. That is a 5% mismatch. This
    driver sets USART_CR1_OVER8, halving oversampling to 8x, which TIGHTENS the
    tolerable clock error rather than relaxing it, so 5% is outside spec and
    not merely marginal. The script decodes BRR and says so explicitly.

    What it reads, and what each answer means:

      RCC / GPIOB      Is USART1 clocked, and are PB6/PB7 actually in AF0?
                       If not, the port was never opened -- which happens when
                       the EXTERNAL module type is not CRSF, since
                       telemetry.cpp only calls telemetryPortInit() under
                       PROTOCOL_TELEMETRY_CROSSFIRE.
      USART1->BRR      The configured baud, decoded back through the OVER8
                       divider, and compared against 400k and 420k.
      USART1->ISR      FE / NF / ORE / PE -- bytes arrived but were garbled.
      DMA1_Channel3    CNDTR is the circular write pointer. 128 - CNDTR is how
                       far the DMA has written; if it never moves, nothing is
                       arriving at all and the fault is wiring or the module.
      FIFO contents    128 raw bytes. Real CRSF replies contain 0xEA/0xEE
                       address bytes and frame types 0x29 (DEVICE_INFO) or
                       0x2B (PARAMETER_SETTINGS_ENTRY). Noise does not.
      crossfireModuleStatus
                       Set only once a DEVICE_INFO frame has been PARSED, so
                       it is the end-to-end proof.

    Two samples, 2.5 s apart, because a stalled pointer and a live one look
    identical in a single reading.

    Open the ExpressLRS tool on the radio BEFORE running this, and leave it
    open -- the radio only pings the module from inside that screen.

    Halts WITHOUT a reset, briefly, twice, and resumes. A halt stops the pulse
    stream, so the module will see a dropout; that is an artefact of measuring,
    not a fault. Do not run this with a powered motor connected.

    RAM addresses are resolved from the ELF when one can be found, because they
    MOVE ON EVERY REBUILD. The fallback literals below were read with
    `arm-none-eabi-nm` from the CRSF_PIN_PB67 build (flash 124,624 B):

        crossfireModuleStatus      0x2000035C  major, minor, queryCompleted, isELRS
        telemetryDMAFifo           0x20000364  channel +0, fifo +4, ridx +132
        moduleState                0x20001504  [0]=internal, [1]=external at +4
        outputTelemetryBufferSize  0x20000874
        telemetryStreaming         0x20000D6D

    -ExpectedBaud is the rate the MODULE is configured for, not the radio's --
    the radio's own rate is read from BRR. Pass 420000 if you left the
    ExpressLRS flasher at its default. Both candidates are reported either way.

    Usage:
        .\14-usart-probe.ps1
        .\14-usart-probe.ps1 -Elf ..\..\bld\build-pb67\firmware.elf
        .\14-usart-probe.ps1 -ExpectedBaud 420000
#>
[CmdletBinding()]
param(
    [string] $Elf,
    [int]    $ExpectedBaud = 400000,
    [int]    $SpeedKHz = 480,
    [switch] $Hla
)

. (Join-Path $PSScriptRoot '_common.ps1')

$outDir = Join-Path $PSScriptRoot 'out'
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$log   = Join-Path $outDir "usartprobe-$stamp.log"

# ---------------------------------------------------------------------------
# Fixed STM32F072 peripheral addresses. These never move.
# ---------------------------------------------------------------------------
$USART1_CR1   = '0x40013800'
$USART1_CR3   = '0x40013808'
$USART1_BRR   = '0x4001380C'
$USART1_ISR   = '0x4001381C'
$DMA1_C3_CCR  = '0x40020030'
$DMA1_C3_NDTR = '0x40020034'
$DMA1_C3_CMAR = '0x4002003C'
$RCC_AHBENR   = '0x40021014'
$RCC_APB2ENR  = '0x40021018'
$RCC_CFGR3    = '0x40021030'
$GPIOB_MODER  = '0x48000400'
$GPIOB_AFRL   = '0x48000420'

# ---------------------------------------------------------------------------
# RAM symbols: resolve from the ELF when possible, else use the recorded ones.
# ---------------------------------------------------------------------------
$sym = @{
    crossfireModuleStatus     = 0x2000035C
    telemetryDMAFifo          = 0x20000364
    moduleState               = 0x20001504
    outputTelemetryBufferSize = 0x20000874
    telemetryStreaming        = 0x20000D6D
}
$symSource = 'recorded literals (CRSF_PIN_PB67 build)'

function Find-ArmNm {
    $c = Get-Command arm-none-eabi-nm -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    $guesses = Get-ChildItem -Path 'C:\Program Files\Arm' -Recurse -Filter 'arm-none-eabi-nm.exe' `
                   -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($guesses) { return $guesses.FullName }
    return $null
}

if (-not $Elf) {
    $guess = Join-Path $PSScriptRoot '..\..\bld\build-pb67\firmware.elf'
    if (Test-Path $guess) { $Elf = (Resolve-Path $guess).Path }
}

if ($Elf -and (Test-Path $Elf)) {
    $nm = Find-ArmNm
    if ($nm) {
        $wanted = @($sym.Keys)
        $found = @{}
        # No stderr redirect: in PowerShell 5.1 redirecting a native command's
        # stderr wraps each line in a NativeCommandError and, with
        # $ErrorActionPreference = 'Stop' set by _common.ps1, aborts the script.
        try {
            foreach ($line in (& $nm $Elf)) {
                if ($line -match '^([0-9a-fA-F]{8})\s+\S+\s+(\S+)\s*$') {
                    $name = $Matches[2]
                    if ($wanted -contains $name) {
                        $found[$name] = [Convert]::ToInt64($Matches[1], 16)
                    }
                }
            }
        } catch {
            Write-Host "nm failed ($($_.Exception.Message)); keeping literals." -ForegroundColor Yellow
        }
        if ($found.Count -eq $wanted.Count) {
            foreach ($k in $wanted) { $sym[$k] = $found[$k] }
            $symSource = "resolved from $(Split-Path $Elf -Leaf)"
        } else {
            Write-Host "nm found only $($found.Count)/$($wanted.Count) symbols; keeping literals." -ForegroundColor Yellow
        }
    } else {
        Write-Host 'arm-none-eabi-nm not found; keeping recorded literals.' -ForegroundColor Yellow
    }
}

$A_fifoBuf   = $sym.telemetryDMAFifo + 4
$A_fifoRidx  = $sym.telemetryDMAFifo + 132
$A_extProto  = $sym.moduleState + 4
$A_extMode   = $sym.moduleState + 5
$A_cmsMajor  = $sym.crossfireModuleStatus
$A_cmsQuery  = $sym.crossfireModuleStatus + 2
$A_cmsIsElrs = $sym.crossfireModuleStatus + 3

function Hx([int64]$v) { return ('0x{0:X8}' -f $v) }

# Thousands separators must not follow the machine's locale: an Indian-locale
# host renders 400000 as "4,00,000", which reads as a different number.
function Num([int64]$v) { return $v.ToString('N0', [cultureinfo]::InvariantCulture) }

Assert-StLinkPresent

# ---------------------------------------------------------------------------
# Build the Tcl. A List is used rather than an array literal on purpose:
# per CLAUDE.md, concatenating strings INSIDE @( ) silently fragments a line
# into several array elements and emits broken Tcl. .Add() cannot do that.
# ---------------------------------------------------------------------------
$cmds = New-Object 'System.Collections.Generic.List[string]'
$cmds.Add('init')
$cmds.Add('proc rdb {a} { return [lindex [read_memory $a 8 1] 0] }')
$cmds.Add('proc rdw {a} { return [lindex [read_memory $a 32 1] 0] }')
$cmds.Add('#')
$cmds.Add('# DBGMCU has its own clock gate and the firmware leaves it off, so')
$cmds.Add('# enable it BEFORE trying to freeze the watchdog, or the freeze is')
$cmds.Add('# silently discarded and the IWDG resets the chip while we are halted.')
$cmds.Add('mww 0x40021018 [expr {[lindex [read_memory 0x40021018 32 1] 0] | 0x400000}]')
$cmds.Add('halt')
$cmds.Add('mww 0x40015808 [expr {[lindex [read_memory 0x40015808 32 1] 0] | 0x1800}]')
$cmds.Add('#')
$cmds.Add('proc sample {tag} {')
$cmds.Add('  echo "--- $tag ---"')
# NOTE: single-quoted format strings. PowerShell does NOT treat \" as an escape
# inside a double-quoted string -- the backslash would survive into the Tcl and
# break the echo. Use -f with the quotes already literal instead.
$cmds.Add(('  echo "rcc_apb2enr        [format 0x%08X [rdw {0}]]"' -f $RCC_APB2ENR))
$cmds.Add(('  echo "rcc_ahbenr         [format 0x%08X [rdw {0}]]"' -f $RCC_AHBENR))
$cmds.Add(('  echo "rcc_cfgr3          [format 0x%08X [rdw {0}]]"' -f $RCC_CFGR3))
$cmds.Add(('  echo "gpiob_moder        [format 0x%08X [rdw {0}]]"' -f $GPIOB_MODER))
$cmds.Add(('  echo "gpiob_afrl         [format 0x%08X [rdw {0}]]"' -f $GPIOB_AFRL))
$cmds.Add(('  echo "usart1_cr1         [format 0x%08X [rdw {0}]]"' -f $USART1_CR1))
$cmds.Add(('  echo "usart1_cr3         [format 0x%08X [rdw {0}]]"' -f $USART1_CR3))
$cmds.Add(('  echo "usart1_brr         [format 0x%08X [rdw {0}]]"' -f $USART1_BRR))
$cmds.Add(('  echo "usart1_isr         [format 0x%08X [rdw {0}]]"' -f $USART1_ISR))
$cmds.Add(('  echo "dma3_ccr           [format 0x%08X [rdw {0}]]"' -f $DMA1_C3_CCR))
$cmds.Add(('  echo "dma3_cndtr         [rdw {0}]"' -f $DMA1_C3_NDTR))
$cmds.Add(('  echo "dma3_cmar          [format 0x%08X [rdw {0}]]"' -f $DMA1_C3_CMAR))
$cmds.Add(('  echo "fifo_ridx          [rdw {0}]"' -f (Hx $A_fifoRidx)))
$cmds.Add(('  echo "ext_protocol       [rdb {0}]"' -f (Hx $A_extProto)))
$cmds.Add(('  echo "ext_mode           [rdb {0}]"' -f (Hx $A_extMode)))
$cmds.Add(('  echo "cms_major          [rdb {0}]"' -f (Hx $A_cmsMajor)))
$cmds.Add(('  echo "cms_queryCompleted [rdb {0}]"' -f (Hx $A_cmsQuery)))
$cmds.Add(('  echo "cms_isELRS         [rdb {0}]"' -f (Hx $A_cmsIsElrs)))
$cmds.Add(('  echo "out_buf_size       [rdb {0}]"' -f (Hx $sym.outputTelemetryBufferSize)))
$cmds.Add(('  echo "telem_streaming    [rdb {0}]"' -f (Hx $sym.telemetryStreaming)))
$cmds.Add('}')
$cmds.Add('#')
$cmds.Add('proc dumpfifo {} {')
$cmds.Add(('  set b [read_memory {0} 8 128]' -f (Hx $A_fifoBuf)))
$cmds.Add('  set s ""')
$cmds.Add('  foreach x $b { append s [format %02X $x] }')
$cmds.Add('  echo "fifo_dump $s"')
$cmds.Add('}')
$cmds.Add('#')
$cmds.Add('sample "SAMPLE A"')
$cmds.Add('resume')
$cmds.Add('sleep 2500')
$cmds.Add('halt')
$cmds.Add('sample "SAMPLE B"')
$cmds.Add('dumpfifo')
$cmds.Add('resume')
$cmds.Add('shutdown')

Write-Host ''
Write-Host 'Reading USART1 and the CRSF receive path from the running firmware.' -ForegroundColor Cyan
Write-Host "Symbol addresses: $symSource" -ForegroundColor DarkGray
Write-Host 'Open Radio Settings -> TOOLS -> ExpressLRS on the radio first, and' -ForegroundColor Yellow
Write-Host 'leave it open: the radio only pings the module from that screen.' -ForegroundColor Yellow
Write-Host ''

$code = Invoke-OpenOcd -Commands $cmds.ToArray() -LogFile $log -SpeedKHz $SpeedKHz -Hla:$Hla
if ($code -ne 0) {
    Write-Host 'Could not reach the radio. Is it switched on?' -ForegroundColor Yellow
    Write-Host "Log: $log" -ForegroundColor DarkGray
    exit $code
}

$lines = Get-Content $log

function Get-Sample([string]$tag) {
    $h = @{}
    $m = ($lines | Select-String -SimpleMatch "--- $tag ---" | Select-Object -First 1)
    if (-not $m) { return $h }
    $start = $m.LineNumber
    for ($j = $start; $j -lt [Math]::Min($start + 24, $lines.Count); $j++) {
        if ($lines[$j] -match '^\s*(\w+)\s+(0x[0-9A-Fa-f]+|\d+)\s*$') {
            $h[$Matches[1]] = $Matches[2]
        }
    }
    return $h
}

function ValOf($h, $k) {
    if (-not $h.ContainsKey($k)) { return -1 }
    $v = $h[$k]
    if ($v -like '0x*') { return [Convert]::ToInt64($v.Substring(2), 16) }
    return [int64]$v
}

$A = Get-Sample 'SAMPLE A'
$B = Get-Sample 'SAMPLE B'

if ($A.Count -eq 0 -or $B.Count -eq 0) {
    Write-Host 'Could not parse the samples. Raw output:' -ForegroundColor Yellow
    $lines | Select-String 'usart1_|dma3_|fifo_|ext_|cms_|rcc_|gpiob_|out_buf|telem_' |
        ForEach-Object { Write-Host "  $($_.Line.Trim())" }
    Write-Host "Log: $log" -ForegroundColor DarkGray
    exit 0
}

$fields = @('rcc_apb2enr','rcc_ahbenr','rcc_cfgr3','gpiob_moder','gpiob_afrl',
            'usart1_cr1','usart1_cr3','usart1_brr','usart1_isr',
            'dma3_ccr','dma3_cndtr','dma3_cmar','fifo_ridx',
            'ext_protocol','ext_mode','cms_major','cms_queryCompleted','cms_isELRS',
            'out_buf_size','telem_streaming')

Write-Host ('  {0,-19} {1,12} {2,12}' -f 'field', 'sample A', 'sample B') -ForegroundColor Cyan
foreach ($k in $fields) {
    $va = '??'; if ($A.ContainsKey($k)) { $va = $A[$k] }
    $vb = '??'; if ($B.ContainsKey($k)) { $vb = $B[$k] }
    $mark = ''
    if ($va -ne $vb) { $mark = '  <- changed' }
    Write-Host ("  {0,-19} {1,12} {2,12}{3}" -f $k, $va, $vb, $mark)
}

# ---------------------------------------------------------------------------
# Decode
# ---------------------------------------------------------------------------
$apb2  = ValOf $B 'rcc_apb2enr'
$cfgr3 = ValOf $B 'rcc_cfgr3'
$moder = ValOf $B 'gpiob_moder'
$afrl  = ValOf $B 'gpiob_afrl'
$cr1   = ValOf $B 'usart1_cr1'
$cr3   = ValOf $B 'usart1_cr3'
$brr   = ValOf $B 'usart1_brr'
$isr   = ValOf $B 'usart1_isr'
$ccr   = ValOf $B 'dma3_ccr'
$ndtrA = ValOf $A 'dma3_cndtr'
$ndtrB = ValOf $B 'dma3_cndtr'
$proto = ValOf $B 'ext_protocol'
$isElrs = ValOf $B 'cms_isELRS'
$cmsMaj = ValOf $B 'cms_major'

$over8 = (($cr1 -band 0x8000) -ne 0)

# USART1SW: 00 = PCLK, 01 = SYSCLK, 10 = LSE, 11 = HSI
$fck = 48000000
$clkName = 'PCLK 48 MHz'
switch ($cfgr3 -band 0x3) {
    1 { $fck = 48000000; $clkName = 'SYSCLK 48 MHz' }
    2 { $fck = 32768;    $clkName = 'LSE 32.768 kHz' }
    3 { $fck = 8000000;  $clkName = 'HSI 8 MHz' }
}

function Get-BaudFromBrr([int64]$b, [int64]$clk, [bool]$o8) {
    if ($b -le 0) { return 0 }
    if ($o8) {
        $usartdiv = ($b -band 0xFFF0) -bor (($b -band 0x7) -shl 1)
        if ($usartdiv -le 0) { return 0 }
        return [int64][Math]::Round((2.0 * $clk) / $usartdiv)
    }
    return [int64][Math]::Round($clk / [double]$b)
}

$actualBaud = Get-BaudFromBrr $brr $fck $over8

Write-Host ''
Write-Host '--- decode ---' -ForegroundColor Cyan
Write-Host ("  USART1 clock source   {0}" -f $clkName)
Write-Host ("  oversampling          {0}" -f $(if ($over8) { '8x  (OVER8 set)' } else { '16x' }))
if ($actualBaud -gt 0) {
    Write-Host ("  configured baud       {0}" -f (Num $actualBaud))
} else {
    Write-Host '  configured baud       -- (BRR is zero, port not initialised)'
}
Write-Host ("  PB6 mode/AF           {0} / AF{1}   (USART1_TX, pad marked RX)" -f `
    (($moder -shr 12) -band 0x3), (($afrl -shr 24) -band 0xF))
Write-Host ("  PB7 mode/AF           {0} / AF{1}   (USART1_RX, pad marked TX)" -f `
    (($moder -shr 14) -band 0x3), (($afrl -shr 28) -band 0xF))

$flagNames = @()
if (($isr -band 0x1) -ne 0) { $flagNames += 'PE(parity)' }
if (($isr -band 0x2) -ne 0) { $flagNames += 'FE(framing)' }
if (($isr -band 0x4) -ne 0) { $flagNames += 'NF(noise)' }
if (($isr -band 0x8) -ne 0) { $flagNames += 'ORE(overrun)' }
if ($flagNames.Count -gt 0) {
    Write-Host ("  ISR error flags       {0}" -f ($flagNames -join ', ')) -ForegroundColor Yellow
} else {
    Write-Host '  ISR error flags       none'
}

$writtenA = 128 - $ndtrA
$writtenB = 128 - $ndtrB
Write-Host ("  DMA write pointer     {0} -> {1} of 128" -f $writtenA, $writtenB)

# FIFO contents
$dumpLine = ($lines | Select-String -Pattern '^\s*fifo_dump\s+([0-9A-Fa-f]+)\s*$' | Select-Object -First 1)
$bytes = @()
if ($dumpLine) {
    $hex = $dumpLine.Matches[0].Groups[1].Value
    for ($i = 0; $i + 1 -lt $hex.Length; $i += 2) {
        $bytes += [Convert]::ToByte($hex.Substring($i, 2), 16)
    }
}
$nonZero = ($bytes | Where-Object { $_ -ne 0 }).Count
$hasAddr = (($bytes | Where-Object { $_ -eq 0xEA -or $_ -eq 0xEE -or $_ -eq 0xEC }).Count -gt 0)
$hasInfo = (($bytes | Where-Object { $_ -eq 0x29 -or $_ -eq 0x2B }).Count -gt 0)
if ($bytes.Count -gt 0) {
    Write-Host ("  FIFO non-zero bytes   {0} of {1}" -f $nonZero, $bytes.Count)
    Write-Host '  FIFO (first 32 bytes):' -ForegroundColor DarkGray
    $first = ($bytes | Select-Object -First 32 | ForEach-Object { '{0:X2}' -f $_ }) -join ' '
    Write-Host "    $first" -ForegroundColor DarkGray
}

# ---------------------------------------------------------------------------
# Verdict
# ---------------------------------------------------------------------------
Write-Host ''
Write-Host '--- verdict ---' -ForegroundColor Cyan

$fatal = $false

if (($apb2 -band 0x4000) -eq 0) {
    Write-Host '  USART1 IS NOT CLOCKED (RCC_APB2ENR bit 14 clear).' -ForegroundColor Red
    Write-Host '  telemetryPortInit() has never run. The port is only opened under' -ForegroundColor Red
    Write-Host '  PROTOCOL_TELEMETRY_CROSSFIRE, so set Model Setup -> EXTERNAL module' -ForegroundColor Red
    Write-Host '  -> CRSF (not the internal one), then power-cycle and retry.' -ForegroundColor Red
    $fatal = $true
} elseif (($cr1 -band 0x1) -eq 0) {
    Write-Host '  USART1 is clocked but DISABLED (CR1.UE clear).' -ForegroundColor Red
    $fatal = $true
} else {
    Write-Host '  USART1 is clocked and enabled.' -ForegroundColor Green
}

if (-not $fatal) {
    if (($cr1 -band 0x4) -eq 0) {
        Write-Host '  RECEIVER OFF: CR1.RE is clear, so nothing can be received.' -ForegroundColor Red
        Write-Host '  In a full-duplex build RE should never be cleared.' -ForegroundColor Red
        $fatal = $true
    }
    if (($ccr -band 0x1) -eq 0) {
        Write-Host '  RX DMA CHANNEL DISABLED (DMA1_Channel3 CCR.EN clear).' -ForegroundColor Red
        $fatal = $true
    }
    if (($cr3 -band 0x8) -ne 0) {
        Write-Host '  HDSEL is set: the USART is in HALF-DUPLEX single-wire mode.' -ForegroundColor Red
        Write-Host '  This is not the CRSF_PIN_PB67 image -- PB7 will never be read.' -ForegroundColor Red
        $fatal = $true
    }
    $pb6af = (($afrl -shr 24) -band 0xF)
    $pb7af = (($afrl -shr 28) -band 0xF)
    $pb6m  = (($moder -shr 12) -band 0x3)
    $pb7m  = (($moder -shr 14) -band 0x3)
    if ($pb6m -ne 2 -or $pb7m -ne 2 -or $pb6af -ne 0 -or $pb7af -ne 0) {
        Write-Host '  PB6/PB7 ARE NOT BOTH IN AF0. The pads are not connected to' -ForegroundColor Red
        Write-Host '  USART1 inside the chip, whatever is soldered to them.' -ForegroundColor Red
        $fatal = $true
    } else {
        Write-Host '  PB6/PB7 are both in AF0 -- the pads reach USART1.' -ForegroundColor Green
    }
}

if (-not $fatal -and $actualBaud -gt 0) {
    # Always show both candidate rates. 400000 is the only one the radio can be
    # set to; 420000 is what ExpressLRS targets default to. Seeing the pair side
    # by side is what makes the mismatch obvious.
    foreach ($cand in @(400000, 420000)) {
        $e = [Math]::Abs($actualBaud - $cand) / [double]$cand * 100.0
        $tag = 'within tolerance'
        if ($e -gt 2.5) { $tag = 'OUT OF TOLERANCE at 8x oversampling' }
        Write-Host ("  vs {0,-7} module: {1,6:N2}% apart  -- {2}" -f (Num $cand), $e, $tag)
    }
    $err = [Math]::Abs($actualBaud - $ExpectedBaud) / [double]$ExpectedBaud * 100.0
    Write-Host ("  Radio is running at {0} baud; you told me the module uses {1} ({2:N2}% apart)." -f `
        (Num $actualBaud), (Num $ExpectedBaud), $err)
    if ($err -gt 2.5) {
        Write-Host '  OUT OF TOLERANCE. With OVER8 set the USART samples at 8x, which' -ForegroundColor Red
        Write-Host '  tolerates roughly 2.5% of clock error, not 5%. Expect framing' -ForegroundColor Red
        Write-Host '  errors and corrupt frames rather than clean silence.' -ForegroundColor Red
        Write-Host '  Fix on the module: reflash it with the 400000 handset-baud option.' -ForegroundColor Yellow
        Write-Host '  CROSSFIRE_BAUDRATES has no 420k entry, so the radio cannot meet it' -ForegroundColor Yellow
        Write-Host '  without a firmware change.' -ForegroundColor Yellow
    }
}

if (-not $fatal) {
    if ($writtenA -eq 0 -and $writtenB -eq 0 -and $nonZero -eq 0) {
        Write-Host '  NOTHING HAS EVER ARRIVED. The DMA pointer has not moved and the' -ForegroundColor Yellow
        Write-Host '  FIFO is entirely zero, so PB7 has seen no edges at all. With the' -ForegroundColor Yellow
        Write-Host '  pins correct, that points outside the chip: the module TX wire,' -ForegroundColor Yellow
        Write-Host '  a missing signal ground, or series resistance on the pad' -ForegroundColor Yellow
        Write-Host '  (run 12-pin-probe.ps1).' -ForegroundColor Yellow
    } elseif ($writtenA -eq $writtenB -and $nonZero -gt 0) {
        Write-Host '  Bytes arrived EARLIER but the pointer is now STALLED. Something' -ForegroundColor Yellow
        Write-Host '  spoke once and stopped -- check the ExpressLRS tool is still open.' -ForegroundColor Yellow
    } else {
        Write-Host '  BYTES ARE ARRIVING: the DMA write pointer advanced.' -ForegroundColor Green
    }

    if ($nonZero -gt 0) {
        if ($hasAddr -and $hasInfo) {
            Write-Host '  FIFO holds plausible CRSF: address and DEVICE_INFO/PARAM bytes.' -ForegroundColor Green
        } elseif ($hasAddr) {
            Write-Host '  FIFO holds CRSF address bytes but no DEVICE_INFO/PARAM type.' -ForegroundColor Yellow
        } else {
            Write-Host '  FIFO holds bytes but NO CRSF address byte (0xEA/0xEE/0xEC).' -ForegroundColor Yellow
            Write-Host '  That is the signature of a wrong baud rate: real edges, wrong' -ForegroundColor Yellow
            Write-Host '  sampling. Compare the decoded baud above with the module.' -ForegroundColor Yellow
        }
    }

    if ($isElrs -gt 0 -or $cmsMaj -gt 0) {
        Write-Host ("  END TO END OK: a DEVICE_INFO was parsed (isELRS={0}, major={1})." -f $isElrs, $cmsMaj) -ForegroundColor Green
        Write-Host '  If the tool screen is still empty, the fault is in the UI, not the link.' -ForegroundColor Green
    } else {
        Write-Host '  No DEVICE_INFO has been parsed: crossfireModuleStatus is still clear.' -ForegroundColor Yellow
    }
}

Write-Host ''
Write-Host '  Reminder: halting stops the pulse stream, so the module drops out' -ForegroundColor DarkGray
Write-Host '  between samples. A pointer that moves is meaningful; one that stops' -ForegroundColor DarkGray
Write-Host '  moving may just be this tool. Trust sample A for live state.' -ForegroundColor DarkGray
Write-Host ''
Write-Host "Log: $log" -ForegroundColor DarkGray
