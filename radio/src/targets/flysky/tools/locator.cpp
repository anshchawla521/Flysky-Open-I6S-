/*
 * RSSI Model Locator -- FlySky FS-i6S (OpenI6S)
 *
 * A native C++ reimplementation of the OpenTX/EdgeTX "Model Locator (by RSSI)"
 * Lua tool. This radio has NO Lua interpreter and NO SD card, so the script
 * cannot run here in any form; the behaviour is reproduced in C++ instead.
 *
 * Upstream behaviour, from EdgeTX "Model Locator (by RSSI)" (Offer Shmuely)
 * and the older OpenTX RSSILocator.lua (Scott Bauer, 2015). Both gate on:
 *
 *     nextPlayTime = getTime() + delayMillis - signalPercent   -- delayMillis = 100
 *
 * getTime() counts 10 ms ticks, so the gap between beeps is (100 - RSSI%)
 * ticks: one second apart at 0%, continuous at 100%. The tone is a FIXED
 * pitch in both scripts -- only the RATE carries information. Reproduced here.
 *
 * Three deliberate differences, all for field use:
 *
 *  1. The interval is clamped to a 60 ms floor. Upstream reaches a zero-tick
 *     interval at 100%, which on a piezo buzzer is one continuous tone rather
 *     than a countable beep.
 *
 *  2. With no telemetry this stays SILENT and says so. Upstream plays a
 *     "telemetry lost" sound every 8 s. On a locator that is actively
 *     misleading: the single thing you are listening for is whether a beep
 *     exists at all.
 *
 *  3. Adds a peak-hold readout. Sweeping to find the direction of strongest
 *     signal is how the tool is actually used, and holding the peak means you
 *     need not watch the screen while you turn.
 *
 * Audio goes through playTone() rather than audioEvent(). audioEvent() is
 * gated on g_eeGeneral.beepMode, so a radio set to silent would give a mute
 * locator -- the one situation where silence is useless. Volume still follows
 * g_eeGeneral.beepVolume.
 *
 * License GPLv2, as the rest of this firmware.
 */

#include "opentx.h"

#if defined(PCBI6X_LOCATOR)

#define LOC_BAR_X          3
#define LOC_BAR_Y         37
#define LOC_BAR_W        122
#define LOC_BAR_H         11

#define LOC_INTERVAL_MAX 100   // 10ms ticks -> 1000 ms, at 0% signal
#define LOC_INTERVAL_MIN   6   // 10ms ticks ->   60 ms, floor (see note 1)
#define LOC_TONE_MS       50   // beep length; BEEP1 is 60 ms for reference

static tmr10ms_t locNextBeep;
static uint8_t   locPeak;

static void locatorDraw()
{
  int16_t raw = TELEMETRY_STREAMING() ? (int16_t)TELEMETRY_RSSI() : 0;
  if (raw < 0)   raw = 0;
  if (raw > 100) raw = 100;
  uint8_t rssi = (uint8_t)raw;

  if (rssi > locPeak) locPeak = rssi;

  lcdDrawText(1, 0, "RSSI LOCATOR", SMLSIZE);
  lcdDrawSolidHorizontalLine(0, 8, LCD_W);

  if (rssi == 0) {
    lcdDrawText(14, 16, "NO SIGNAL", DBLSIZE);
  }
  else {
    lcdDrawNumber(2, 13, rssi, DBLSIZE);
    lcdDrawText(rssi >= 100 ? 38 : (rssi >= 10 ? 26 : 14), 20, "%", 0);
  }

  // peak hold, right-aligned
  lcdDrawText(LCD_W - 1, 13, "PEAK", SMLSIZE | RIGHT);
  lcdDrawNumber(LCD_W - 1, 20, locPeak, MIDSIZE | RIGHT);

  // signal bar
  lcdDrawRect(LOC_BAR_X, LOC_BAR_Y, LOC_BAR_W, LOC_BAR_H);
  if (rssi > 0) {
    lcdDrawFilledRect(LOC_BAR_X + 1, LOC_BAR_Y + 1,
                      ((LOC_BAR_W - 2) * rssi) / 100, LOC_BAR_H - 2);
  }
  // peak marker on the bar
  if (locPeak > 0) {
    coord_t px = LOC_BAR_X + 1 + (((LOC_BAR_W - 3) * locPeak) / 100);
    lcdDrawSolidVerticalLine(px, LOC_BAR_Y - 2, LOC_BAR_H + 4);
  }

  lcdDrawText(1, 51, "[ENT] zero peak", SMLSIZE);
  lcdDrawText(LCD_W - 1, 51, "HOLD EXIT", SMLSIZE | RIGHT);

  // --- audio cadence: gap = (100 - rssi) ticks, as upstream ---
  if (rssi == 0) {
    locNextBeep = get_tmr10ms();   // silent; do not bank up a backlog
    return;
  }

  if ((int16_t)(get_tmr10ms() - locNextBeep) >= 0) {
    uint8_t interval = LOC_INTERVAL_MAX - rssi;
    if (interval < LOC_INTERVAL_MIN) interval = LOC_INTERVAL_MIN;
    locNextBeep = get_tmr10ms() + interval;
    playTone(BEEP_DEFAULT_FREQ, LOC_TONE_MS, 0, PLAY_NOW, 0);
  }
}

void locatorRun(event_t event)
{
  if (event != 0xff) {
    globalData.cToolRunning = 1;
    lcdClear();
  }

  if (event == EVT_KEY_LONG(KEY_EXIT)) {
    globalData.cToolRunning = 0;
    popMenu();
    return;
  }
  else if (event == EVT_KEY_LONG(KEY_ENTER)) {
    locPeak = 0;
  }

  locatorDraw();
}

#endif // PCBI6X_LOCATOR
