# Does ELRS passthrough over USB fit? — a measured evaluation

**Question:** can this firmware gain the OpenTX/EdgeTX-style USB serial
passthrough, so an ELRS board wired to the CRSF pads can be reflashed through
the radio without unsoldering it?

**Answer:** yes, it fits, but it costs about half the remaining flash. The USB
CDC layer already exists and is one CMake flag away; the passthrough routing on
top of it does not exist and has to be written.

Everything below was **measured by building it**, not estimated. Date: 2026-12-27.
No code was changed to produce this document.

---

## 1. The CDC/VCP layer already exists

`radio/src/targets/common/arm/stm32/CMakeLists.txt`, line 7:

```cmake
option(USB_SERIAL "Enable USB serial (CDC)" OFF) # 1.1kB
```

It is **OFF** in every build this project ships. The sources are present
(`usbd_cdc.cpp`, and `STM32_USB_Device_Library/Class/cdc/src/usbd_cdc_core.c`)
and are pulled in by `if(DEBUG OR CLI OR USB_SERIAL)`.

### Measured cost of turning it on

A build directory configured identically to the `CRSF_PIN_PB67` build plus
`-DUSB_SERIAL=YES`. It compiles and links cleanly.

| | PB67 baseline | `+USB_SERIAL` | Cost |
| --- | --- | --- | --- |
| Flash | 124,624 / 131,072 (95%) | 127,276 / 131,072 (**97%**) | **+2,652 B** |
| Flash free | 6,448 B | **3,796 B** | |
| RAM | 15,476 / 16,384 (94%) | 15,716 / 16,384 (**95%**) | **+240 B** |
| RAM free | 908 B | **668 B** | |

**The upstream `# 1.1kB` comment understates the flash cost by about 2.4× in
this configuration.** Do not budget from that comment.

The RAM cost accounts for itself exactly. Diffing the two ELF symbol tables for
objects in `.bss`/`.data` that exist only in the `USB_SERIAL` build:

| Bytes | Symbol |
| --- | --- |
| 128 | `UserTxBufferFS` (`APP_TX_DATA_SIZE`, the VCP output ring) |
| 64 | `USB_Rx_Buffer` (`CDC_DATA_MAX_PACKET_SIZE`) |
| 8 | `CmdBuff` (`CDC_CMD_PACKET_SZE`) |
| 24 | six 4-byte pointers/state: `APP_Tx_ptr_in`, `APP_Rx_ptr_out`, `APP_Rx_length`, `usbd_cdc_AltSet`, `cdcCmd`, `last_packet` |
| 4 | four 1-byte flags: `cdcConnected`, `cdcLen`, `USB_Tx_State`, `FrameCount.0` |
| **228** | **sum** (+12 B alignment = the 240 B measured) |

`APP_TX_DATA_SIZE` is 128 and not 512 because `usbd_conf.h` reduces it under
`#if defined(STM32F0)`.

---

## 2. But `USB_SERIAL` is a debug console, not a passthrough

This is the part that matters most, and it is not obvious from the option name.

- **Outbound** is `serialPutc()` -> `usbSerialPutc()` -> `UserTxBufferFS`. That
  is the trace/printf path (`serial.cpp:31`), nothing else.
- **Inbound** is `VCP_DataRx()`, which pushes into **`cliRxFifo`** — and that
  loop sits inside `#if defined(CLI)`.

**`CLI` is not defined in this build.** Checked against the compiler command
line, not the source:

```
tr ' ' '\n' < build/radio/src/CMakeFiles/firmware.dir/flags.make \
  | grep -oE "^-D(CLI|USB_SERIAL|USB_MSD)$" | sort -u
  -> -DUSB_MSD    (only)
```

So with `USB_SERIAL=YES` and `CLI` off, bytes sent from the host are received
by the USB stack and **discarded**. A third entry appears in the USB popup menu
for free (`main.cpp:105` already lists `STR_USB_SERIAL` under
`#if defined(USB_SERIAL)`), attached to a COM port that does nothing useful.

> A first pass at this check used `grep -c -- "-DCLI"` and returned 3, which is
> a prefix match on longer tokens. `CLI` is not defined. Match the whole token.

---

## 3. What a real passthrough still needs

### Host -> module: can cost zero extra RAM

`telemetry_driver.cpp` sets `TELEMETRY_DMA_Channel_TX->CMAR = (uint32_t) buffer`
— `telemetrySendBuffer()` DMAs from a **caller-supplied** buffer and keeps no
static one of its own. A passthrough can therefore DMA straight out of the
existing 64-byte `USB_Rx_Buffer`, returning `VCP_FAIL` to NAK the host while a
transfer is in flight. The TODO already sitting in `VCP_DataRx` contemplates
exactly this:

> `// TODO: try implementing inbound flow control: if the cliRxFifo does not`
> `// have enough free space ... return VCP_FAIL. Maybe that will throttle`
> `// down the sender`

Add a 128-byte ring instead, for comfort at 420 kbaud, and it costs 128 B.

### Module -> host: already paid for

`UserTxBufferFS` (128 B) covers the USB side and `telemetryDMAFifo` (136 B,
already allocated in every build) already captures inbound CRSF.

### The rest is code, not buffers

1. Route `VCP_DataRx` to the CRSF USART instead of `cliRxFifo`.
2. Apply the CDC `SET_LINE_CODING` baud rate to the USART's `BRR`. `VCP_Ctrl`
   already receives the command; nothing acts on it.
3. **Mute the normal AFHDS2A/CRSF frame output while passthrough is live**, or
   the radio's own channel frames collide with the bootloader traffic.
4. Whatever CRSF frame puts the target into its bootloader.

Estimate for all four: **400–900 B flash, 0–128 B RAM.** This is the one figure
here that is an estimate rather than a measurement.

---

## 4. Verdict

| | Cost | Remaining after |
| --- | --- | --- |
| Flash | ~3,100–3,550 B | ~2,900–3,350 B (of 6,448) |
| RAM | ~240–368 B | ~540–668 B (of 908) |

**It fits — and it takes roughly half the remaining flash for one feature.**

Two things in its favour, both verified rather than assumed:

- **The 1 KiB main stack is already counted** in the RAM figure.
  `STM32F072VB_FLASH.ld` sets `_Main_Stack_Size = 1024` and spends it inside
  `._user_heap_stack : { ... . = . + _Main_Stack_Size; } >RAM`, which shows up
  in the ELF as a 1,024-byte `_end` object. So the "668 B free" is genuinely
  spare, not stack headroom waiting to be eaten.
- The RTOS task stacks are reserved too — `menusStack` 2,240 B and `mixerStack`
  1,600 B are both in the figure.

Against it: the measured build is at **97% of flash**, so it would leave very
little for anything else.

### Where the RAM actually goes

Largest `.bss`/`.data` objects in the `USB_SERIAL` build, for anyone planning a
reclaim:

| Bytes | Symbol | Note |
| --- | --- | --- |
| 2,921 | `g_model` | the live model |
| 2,240 | `menusStack` | task stack |
| 1,600 | `mixerStack` | task stack |
| 1,280 | `telemetryItems` | **32 sensors x 40 B — the obvious lever** |
| 1,024 | `displayBuf` | 128x64 framebuffer |
| 1,024 | `_end` | heap + main stack reservation |
| 952 | `reusableBuffer` | shared scratch union |
| 322 | `g_eeGeneral` | radio settings |
| 280 | `USB_Device_dev` | USB core, present in all builds |
| 240 | `modelHeaders` | |
| 240 | `lswFm` | |
| 192 | `swOn` | |
| 160 | `EventTbl` | |
| 136 | `telemetryDMAFifo` | reusable by a passthrough |

`telemetryItems` is the biggest single lever at 1,280 B, but see `CLAUDE.md`:
`inavRun()` loops to `MAX_TELEMETRY_SENSORS` to find sensors by label, so
cutting it silently hides any sensor past the new limit from the INAV screen.

---

## 5. Caveats

- **Nothing here has been run on the radio.** The `USB_SERIAL` build compiles
  and links; it has not been flashed or tested. The numbers are from the
  toolchain's size report and the ELF, not from a working radio.
- The 1 KiB main stack is a **link-time reservation and a link error if it does
  not fit** — not a runtime guard. Routing USB interrupts into the UART deepens
  the worst-case call chain, and nothing will warn if it overflows into `.bss`.
- **What this would flash is the board on the CRSF pads**, i.e. an ELRS module
  (including an ELRS receiver soldered in to act as one). That is what EdgeTX's
  passthrough flashing targets. It is **not** a route to a separate airborne
  receiver, which still needs Wi-Fi or flight-controller passthrough.
- It effectively depends on the **`CRSF_PIN_PB67` full-duplex wiring**.
  Bidirectional flashing over the half-duplex PA9 default would be awkward at
  best.

## 6. Reproducing these numbers

```sh
cmake -G "Unix Makefiles" \
  -DCMAKE_SYSTEM_NAME=Generic -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
  -DCMAKE_C_COMPILER="<path>/arm-none-eabi-gcc.exe" \
  -DCMAKE_CXX_COMPILER="<path>/arm-none-eabi-g++.exe" \
  -DPCB=I6X -DI6S=YES -DPCBI6X_ELRS=YES -DPCBI6X_INAV=YES \
  -DCRSF_PIN_SWD=OFF -DCRSF_PIN_PB67=YES -DPCBI6X_LOCATOR=YES \
  -DDISABLE_COMPANION=YES -DGVARS=NO -DHELI=NO -DLUA=NO -DMULTIMODULE=NO \
  -DUSB_MSD=YES -DTRANSLATIONS=EN -DDFPLAYER=NO \
  -DUSB_SERIAL=YES  <staged-source-dir>
make firmware -j4
```

Both `-DCMAKE_C_COMPILER`/`-DCMAKE_CXX_COMPILER` **and** the toolchain on
`PATH` are required: the former because the top-level `project()` wants a
compiler, the latter because the build invokes `arm-none-eabi-g++` by bare
name. Under Git Bash, `PATH` entries must be POSIX (`/c/Program Files/...`);
a Windows-style `C:/...` entry is silently ignored and the build fails with
exit 127.

Per-symbol RAM attribution:

```sh
arm-none-eabi-nm --size-sort -S -r firmware.elf \
  | awk 'tolower($3) ~ /^[bd]$/ {printf "%6d  %s\n", strtonum("0x"$2), $4}'
```
