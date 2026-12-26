# MEASURED: what OUR V3.0 board actually does

Read on 2026-12-27 out of the **running stock firmware** with
`05-probe-hardware.ps1` (halt without reset, so FlySky's own peripheral setup
is still in the registers) and decoded with `06-decode-probe.py`. This is
measured from our hardware, not inferred from someone else's port.

## The headline: the boards are wired the same (but see the correction below)

What the registers show on V3.0, and what it does **not** mean:

| | Reference port (V3.2) | **Our V3.0, measured** |
|---|---|---|
| Touch panel pins | PB8 / PB9 | **PB8 / PB9 — the same** |
| How they are driven | I2C1 peripheral (AF1) | **bit-banged in software** |
| I2C1 peripheral state | in use | **completely unused — all registers `0x00000000`** |
| I2C2 (PB10/PB11, AF1, OD) | — | **in use, by the EEPROM alone** |

Evidence, all mutually consistent:

- `RCC_APB1ENR = 0x00C00102` → **I2C2 and USB clocked; I2C1 is not.**
- `GPIOB_AFRH = 0x00001100` → PB10 and PB11 both AF1, which on STM32F072
  is I2C2_SCL / I2C2_SDA.
- Both are **open-drain**, as I2C requires.
- `I2C2_CR1 = 0x00000001` (peripheral enabled) and
  `I2C2_TIMINGR = 0x10950C27` (a real, computed bus timing).
- Every I2C1 register reads zero.

**CORRECTION.** The registers above are accurate, but the conclusion first drawn
from them — that the panel had moved to I2C2 — was wrong. A later bus scan
(`tools/07-i2c-scan.ps1`, `tools/08-touch-locate.ps1`) found only the EEPROM at
`0x50` on I2C2, and got an ACK at `0x38` from a **bit-banged** master on
PB8/PB9. The stock firmware drives the panel in software on those pins, which is
why the I2C1 peripheral reads as untouched. Upstream's I2C1-on-PB8/PB9 is right
for this board. See PINMAP.md and the README for the full evidence.

## There is already an I2C EEPROM on the board

`I2C2_CR2 = 0x02F404A0` captures stock firmware's last transfer on that bus:

- `SADD[7:1]` = **0x50** — the classic 24Cxx EEPROM address
- `RD_WRN` set → it was a **read**
- `NBYTES` = 244 → a bulk read, consistent with loading settings/models
- `AUTOEND` set

So the i6S already carries an external I2C EEPROM. **This matters for the
flash-headroom problem**: moving model and setting storage off-chip does not
need new hardware, only driver work. It does not help the RAM ceiling.

The EEPROM has this bus to itself: a full `0x08`–`0x77` sweep answered at `0x50`
and nowhere else. The touch controller is **not** on I2C2 — it answers at `0x38`
on PB8/PB9, to a bit-banged master.

## Other measured facts

| Finding | Register evidence |
|---|---|
| **No USART in use at all** | USART1–4 all absent from the clock enables |
| **SPI1 active** — almost certainly the A7105 RF | `SPI1_CR1 = 0x54` (master, enabled, /8); SPI2 all zero |
| **11 analog inputs**: PA0–PA7, PB0, PB1, PC0 | MODER = analog on each |
| **PA8 = AF2** (TIM1 channel — backlight or RF timing) | |
| **PE0–PE12 mostly outputs, PE13–PE15 AF1** | likely LCD bus + timer |
| **PA15 output, driven high** | matches a de-asserted reset line |
| **PA13/PA14 = AF0** with pull-up / pull-down | SWD, as expected |
| **PB14 never configured**; only PB15 is an output | reference port claims *both* for the power latch |
| **PC12 never configured** | reference port claims it as touch INT |

Note the ADC set differs too: the reference port's `adc_driver.cpp` references
PB2, which our stock firmware does not configure, while ours uses PA1–PA6,
which it does not mention.

**Caveat:** this shows which pins stock firmware *configured*, not what is
physically wired to them. It is strong evidence and it is from our own board,
but it is not a schematic.

---

# i6S hardware expectations — extracted from the reference port

Every assignment below was read out of
[Rakish123/Flysky-Open-I6S-](https://github.com/Rakish123/Flysky-Open-I6S-),
which was developed on **`FS_I6S_V3.2` / APM32F072**. Ours is
**`FS_I6S_V3.0` / STM32F072VB**, so this is a *checklist to verify*, not a
description of our board. See the revision table in [README.md](README.md).

## Touch panel — the highest-risk subsystem

From the header of `radio/src/targets/flysky/touch_driver.cpp`:

| Signal | Pin   |
|--------|-------|
| Bus    | I2C1  |
| SCL    | PB8   |
| SDA    | PB9   |
| RST    | PA15  |
| INT    | PC12  |

- Controller: **FT6236**
- I2C address: **0x38** (7-bit). The driver stores it pre-shifted as
  `(0x38 << 1)` = `0x70`, which is the 8-bit write form.
- Needs ~300 ms after reset before it answers (`TP_WARMUP_TICKS 40`).

If V3.0 uses a different controller, or the same one at a different address,
touch silently does nothing. This is the single most likely thing to break.

## ⚠ Pin conflict in the reference build configuration

`hal.h` defines, under `CRSF_PIN_SWD`:

```
// test variant: single-wire half-duplex on USART2 TX = PA14 (SWCLK pad), AF1
#define TELEMETRY_TX_GPIO_PIN   GPIO_Pin_14
#define TELEMETRY_RX_GPIO_PIN   GPIO_Pin_15     // <-- PA15
```

But `touch_driver.cpp` uses **PA15 as the touch panel reset**. The fork's own
CI (`.github/workflows/build-i6s.yml`) builds with `-DPCBI6X_ELRS=YES
-DCRSF_PIN_SWD=ON`, so both claims are active in the shipped configuration.

The comment calls `CRSF_PIN_SWD` a "test variant", and the alternative
(`CRSF_PIN_PA10` / PA9, on USART1) does not touch PA15. Worth resolving
before trusting ELRS and touch at the same time — it may be that touch reset
is pulsed once at init and then released, but that is fragile and unverified.

For our purposes this is also a reason to prefer the **USART1 variant**: PA14
is our SWCLK, and we want SWD to stay usable for recovery.

## Other pins referenced by the i6S drivers

Extracted mechanically; incomplete, and not cross-checked against a schematic.

| Driver                   | Pins seen              | Notes                          |
|--------------------------|------------------------|--------------------------------|
| `adc_driver.cpp`         | PA0, PA7, PB0, PB1, PB2, PC0 | Gimbals, knobs, ADC-read switches |
| `pwr_driver.cpp`         | PB14, PB15             | Power latch — i6S holds its own power |
| `keys_driver.cpp`        | PA9, PA10              | Also the USART1 CRSF pads      |
| `board.cpp`              | PB1, PB2, PD10, PD11   |                                |

`lcd_driver.cpp` and `backlight_driver.cpp` carry no literal `Pxn` names;
their pins come through `hal.h` macros and were not extracted here.

The i6S reads several switches through the **ADC** rather than as digital
inputs — that is what the CMake option text means by "ADC switches/knobs".
Threshold values are revision-sensitive.

## Reference port build configuration

From `.github/workflows/build-i6s.yml`, pinning upstream OpenI6X at commit
`80bed13c7d8046fb58a779294bb117bce511b395` (2026-09-25):

```
cmake -DPCB=I6X -DI6S=YES \
      -DHELI=NO -DDFPLAYER=NO -DPCBI6X_INAV=YES \
      -DMULTIMODULE=NO -DCROSSFIRE=YES \
      -DGVARS=NO -DLUA=NO -DLUA_COMPILER=NO \
      -DUSB_MSD=YES -DUSB_SERIAL=OFF \
      -DPCBI6X_ELRS=YES -DCRSF_PIN_SWD=ON \
      -DSBUS_TRAINER=NO -DFLIGHT_MODES=OFF \
      -DTIMERS=3 -DTRANSLATIONS=EN
```

Note what is switched **off** to fit 128 KiB: Lua, GVARs, flight modes,
MultiModule, DFPlayer. There is little left to cut.

## Scale of the port

Measured against the pinned commit (not master — master has since dropped
CoOS, which made the delta look far larger than it is):

- ~900 changed lines across 36 files, plus `touch_driver.cpp` at 404 new lines
- Concentrated in `board.cpp` (+134), `hal.h` (+51), `adc_driver.cpp` (+51),
  `keys_driver.cpp` (+50), `startup_stm32f072.s` (+54), `elrs.cpp` (+68)
- CoOS changes are tiny: 4, 4 and 40 lines — upstream's own RTOS at that
  commit, lightly tweaked, **not** a bundled replacement

That distribution is what a real board port looks like.
