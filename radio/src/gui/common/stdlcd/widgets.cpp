/*
 * Copyright (C) OpenTX
 *
 * Based on code named
 *   th9x - http://code.google.com/p/th9x
 *   er9x - http://code.google.com/p/er9x
 *   gruvin9x - http://code.google.com/p/gruvin9x
 *
 * License GPLv2: http://www.gnu.org/licenses/gpl-2.0.html
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License version 2 as
 * published by the Free Software Foundation.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 */

#include "opentx.h"

void drawStringWithIndex(coord_t x, coord_t y, const char * str, uint8_t idx, LcdFlags flags)
{
  if (flags & RIGHT) {
    lcdDrawNumber(x, y, idx, flags);
    lcdDrawText(lcdNextPos, y, str, flags & ~LEADING0);
  }
  else {
    lcdDrawText(x, y, str, flags & ~LEADING0);
    lcdDrawNumber(lcdNextPos, y, idx, flags|LEFT, 2);
  }
}

FlightModesType editFlightModes(coord_t x, coord_t y, event_t event, FlightModesType value, uint8_t attr)
{
  int posHorz = menuHorizontalPosition;
  
  for (uint8_t p=0; p<MAX_FLIGHT_MODES; p++) {
    LcdFlags flags = 0;
    if (attr) {
      flags |= INVERS;
      if (posHorz==p) flags |= BLINK;
    }
    if (value & (1<<p))
      lcdDrawChar(x, y, ' ', flags|FIXEDWIDTH);
    else
      lcdDrawChar(x, y, '0'+p, flags);
    x += FW;
  }
  
  if (attr) {
    if (s_editMode && event==EVT_KEY_BREAK(KEY_ENTER)) {
      s_editMode = 0;
      value ^= (1<<posHorz);
      storageDirty(EE_MODEL);
    }
  }
  
  return value;
}

#if defined(PCBI6S)
extern volatile uint16_t i6sKbdTick; extern volatile uint8_t i6sKbdEvt;
int8_t i6sKbdVal(uint8_t page, uint8_t i);
#endif

void editName(coord_t x, coord_t y, char * name, uint8_t size, event_t event, uint8_t active, LcdFlags attr)
{
  uint8_t mode = 0;
  if (active) {
    if (s_editMode <= 0)
      mode = INVERS + FIXEDWIDTH;
    else
      mode = FIXEDWIDTH;
  }
  
  lcdDrawSizedText(x, y, name, size, attr | mode);
  coord_t backupNextPos = lcdNextPos;
  
  if (active) {
    uint8_t cur = editNameCursorPos;
    if (s_editMode > 0) {
#if defined(PCBI6S)
      if (attr & ZCHAR) {
        i6sKbdTick = 0x100 | (uint8_t)get_tmr10ms();          // show the touch keyboard
        uint8_t e = i6sKbdEvt;
        if (e) {
          i6sKbdEvt = 0;
          if (e == 101) { if (cur > 0) cur--; }
          else if (e == 102) { if (cur < size - 1) cur++; }
          else if (e == 103) { s_editMode = 0; }
          else if (e < 100) {
            name[cur] = i6sKbdVal((e - 1) >> 5, (e - 1) & 31);
            storageDirty(menuVerticalPositions[0] == 0 ? EE_MODEL : EE_GENERAL);
            if (cur < size - 1) cur++;
          }
          editNameCursorPos = cur;
        }
      }
      if (s_editMode <= 0) { cur = 0; goto done; }
#endif
      int8_t c = name[cur];
      int8_t v = c;
      
      if (IS_NEXT_EVENT(event) || IS_PREVIOUS_EVENT(event)) {
        if (attr == ZCHAR) {
          v = checkIncDec(event, abs(v), 0, ZCHAR_MAX, 0);
          if (c <= 0) v = -v;
        }
        else {
          v = checkIncDec(event, abs(v), ' ', 'z', 0);
        }
      }
      
      switch (event) {
        case EVT_KEY_BREAK(KEY_ENTER):
          if (s_editMode == EDIT_MODIFY_FIELD) {
            s_editMode = EDIT_MODIFY_STRING;
            cur = 0;
          }
          else if (cur < size - 1)
            cur++;
          else
            s_editMode = 0;
          break;

#if defined(PCBXLITE) || !defined(PCBTARANIS)
#if !defined(PCBI6X)
        case EVT_KEY_BREAK(KEY_LEFT):
          if (cur>0) cur--;
          break;
#endif
        case EVT_KEY_BREAK(KEY_RIGHT):
          if (cur<size-1) cur++;
          break;
#endif

#if defined(PCBXLITE)
        case EVT_KEY_BREAK(KEY_SHIFT):
#elif defined(PCBTARANIS)
        case EVT_KEY_LONG(KEY_ENTER):
#else
        // case EVT_KEY_LONG(KEY_LEFT): // PCBI6X: KEY_LEFT not present
        case EVT_KEY_LONG(KEY_RIGHT):
#endif
          
          if (attr & ZCHAR) {
#if defined(PCBTARANIS) && !defined(PCBXLITE)
            if (v == 0) {
              s_editMode = 0;
              killEvents(event);
            }
#endif
            if (v >= -26 && v <= 26) {
              v = -v; // toggle case
            }
          }
          else {
#if !defined(PCBXLITE)
            if (v == ' ') {
              s_editMode = 0;
              killEvents(event);
              break;
            }
            else
#endif
            if (v >= 'A' && v <= 'Z') {
              v = 'a' + v - 'A'; // toggle case
            }
            else if (v >= 'a' && v <= 'z') {
              v = 'A' + v - 'a'; // toggle case
            }
          }
#if defined(PCBI6X)
          // Prevent going to next cursor pos when toggling case
          if (event == EVT_KEY_LONG(KEY_RIGHT))
            killEvents(KEY_RIGHT);
#endif
          break;
      }
      
      if (c != v) {
        name[cur] = v;
        storageDirty(menuVerticalPositions[0] == 0 ? EE_MODEL : EE_GENERAL);
      }
      
      if (attr == ZCHAR) {
        lcdDrawChar(x+editNameCursorPos*FW, y, zchar2char(v), ERASEBG|INVERS|FIXEDWIDTH);
      }
      else {
        lcdDrawChar(x+editNameCursorPos*FW, y, v, ERASEBG|INVERS|FIXEDWIDTH);
      }
    }
    else {
      cur = 0;
    }
#if defined(PCBI6S)
done:
#endif
    editNameCursorPos = cur;
    lcdNextPos = backupNextPos;
  }
}

void gvarWeightItem(coord_t x, coord_t y, MixData * md, LcdFlags attr, event_t event)
{
  u_int8int16_t weight;
  MD_WEIGHT_TO_UNION(md, weight);
  weight.word = GVAR_MENU_ITEM(x, y, weight.word, GV_RANGELARGE_WEIGHT_NEG, GV_RANGELARGE_WEIGHT, attr, 0, event);
  MD_UNION_TO_WEIGHT(weight, md);
}

void drawGVarName(coord_t x, coord_t y, int8_t idx, LcdFlags flags)
{
  char s[8];
  getGVarString(s, idx);
  lcdDrawText(x, y, s, flags);
}

#if defined(PCBI6S)
// ---------------------------------------------------------------------------
// Pop-up buttons on a radio with no buttons.
//
// The i6S has no key matrix, so keys are screen zones (touch_driver.cpp): a tap
// at col < 40 is KEY_EXIT, 40 <= col < 88 is KEY_ENTER, col >= 88 is KEY_RIGHT,
// and all three only for rows 16..47 -- above is KEY_UP, below is KEY_DOWN.
// A pop-up's hint line is therefore not a legend, it IS the target.
//
// Upstream draws STR_POPUPS_ENTER_EXIT, which on PCBI6X expands to
// "[OK]" "\010" "[CANCEL]". That puts [OK] at x=12, inside the EXIT zone, and
// [CANCEL] at x=60, inside the ENTER zone: exactly inverted. Measured on the
// ELRS BLE Joystick pop-up 2026-12-28, where tapping [CANCEL] sent ENTER and
// did nothing at all. On a POPUP_CONFIRMATION the same inversion is worse --
// ENTER sets warningResult, so tapping [CANCEL] on DELETE MODEL deletes it.
//
// The order cannot be swapped in the translation: STR_EXIT is defined as
// (STR_POPUPS_ENTER_EXIT + OFS_EXIT), a pointer into that same packed string,
// so moving [CANCEL] to the front would move STR_EXIT with it.
//
// SMLSIZE is font_4x6 and getTextWidth adds 1 px per character, so "CANCEL" is
// 30 px wide. Centred on 24 it spans x 9..39: the whole of the EXIT zone that
// lies inside the message box frame, which starts at x=8. "OK" is 10 px and
// centred on 63 sits well inside the ENTER zone.
#define I6S_HINT_CANCEL_X  24
#define I6S_HINT_OK_X      63
#define I6S_HINT_MAX_Y     42   // font_4x6 is 6 px tall: 42+5 = 47, the last row

void i6sDrawPopupHints(coord_t y, bool withOk)
{
  if (y > I6S_HINT_MAX_Y) y = I6S_HINT_MAX_Y;   // keep glyphs out of the KEY_DOWN strip
  if (withOk) {
    lcdDrawText(I6S_HINT_OK_X, y, "OK", SMLSIZE | CENTERED);
  }
  lcdDrawText(I6S_HINT_CANCEL_X, y, "CANCEL", SMLSIZE | CENTERED);
}
#endif
