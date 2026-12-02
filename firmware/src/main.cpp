// TreMoRy firmware - OLED hello
// Shows text + a moving bar on the onboard 0.96" OLED and measures how long
// one full screen update takes (evidence for the separate-bus decision).

#include <Arduino.h>
#include <Wire.h>
#include <U8g2lib.h>

// OLED pins, confirmed by the I2C scan (2 Dec 2026)
const int kOledSda = 5;
const int kOledScl = 4;
const int kOledReset = 16;
const uint32_t kOledBusHz = 400000;  // 400 kHz: the OLED has this bus to itself

// SSD1306 128x64, full frame buffer ("F"), on the first I2C controller (Wire).
// U8g2 starts Wire on these pins and pulses the reset pin itself at start-up.
// (U8g2's Wire1 mode is an empty stub on ESP32, so the sensors use Wire1 instead.)
U8G2_SSD1306_128X64_NONAME_F_HW_I2C oled(U8G2_R0, kOledReset, kOledScl, kOledSda);

void setup() {
  Serial.begin(115200);
  delay(500);
  Serial.println();
  Serial.println("=== TreMoRy OLED hello ===");

  // U8g2 calls Wire.begin(5, 4) itself inside begin().
  // Wire1 (the second controller) stays free for the sensors on 13/14.
  oled.setBusClock(kOledBusHz);
  oled.begin();
}

void loop() {
  static uint32_t frame = 0;
  char line[24];

  // 1. Draw into the frame buffer in RAM (fast, no I2C traffic yet)
  oled.clearBuffer();
  oled.setFont(u8g2_font_helvB12_tr);
  oled.drawStr(0, 14, "TreMoRy");

  oled.setFont(u8g2_font_6x10_tr);
  snprintf(line, sizeof(line), "Uptime: %lu s", (unsigned long)(millis() / 1000));
  oled.drawStr(0, 32, line);
  snprintf(line, sizeof(line), "Frame : %lu", (unsigned long)frame);
  oled.drawStr(0, 44, line);

  int x = (frame * 4) % 128;   // bar slides across the bottom
  oled.drawBox(x, 54, 16, 8);  // parts past the edge are clipped

  // 2. Send the whole buffer (1 KB) over I2C - this is the slow part
  uint32_t t0 = micros();
  oled.sendBuffer();
  uint32_t sendUs = micros() - t0;

  if (frame % 20 == 0) {
    Serial.printf("frame %lu: sendBuffer took %lu us\n", (unsigned long)frame,
                  (unsigned long)sendUs);
  }
  frame++;
  delay(100);  // ~10 frames/s; fine here because nothing else is running yet
}