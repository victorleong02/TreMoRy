// TreMoRy firmware - F10: OLED display (1.3" SH1106 128x64, I2C 0x3C on Wire, SDA 21 / SCL 22)
// Runs in its own lowest-priority task and redraws at 2 Hz. A full frame takes ~36 ms over I2C,
// so drawing must never happen inside the sampling or processing task.
// The processing task only copies the latest values into a small "mailbox" (publish());
// the display task takes a copy every 0.5 s and draws it. A spinlock protects the mailbox.
#pragma once
#include <Arduino.h>
#include <Wire.h>
#include <U8g2lib.h>
#include "config.h"

enum class DisplayMode : uint8_t { Idle, Monitoring, Test };

// Everything the screen shows, filled in by the processing task
struct DisplayData {
  DisplayMode mode = DisplayMode::Idle;
  bool sensorOk = false;
  bool phoneConnected = false;
  bool haveFeatures = false;   // false until the first 0.5 s result after boot
  float freqHz = 0.0f;
  float rmsMg = 0.0f;
  bool tremor = false;
  uint32_t elapsedS = 0;       // since START_MON / START_TEST
  const char *testStep = "";   // "REST", "GOTO_FLEX", ... (from TestRun)
  uint32_t testSecondsLeft = 0;
};

class Display {
 public:
  // Start the OLED, show the start-up screen, start the display task. false = no OLED found.
  bool begin(const char *deviceName, const char *sensorName, const char *firmware) {
    snprintf(deviceName_, sizeof(deviceName_), "%s", deviceName);
    u8g2_.setI2CAddress(kOledAddress * 2);  // U8g2 wants the 8-bit form (0x78)
    u8g2_.setBusClock(kOledI2cHz);
    u8g2_.begin();                          // also starts Wire on SDA 21 / SCL 22

    Wire.beginTransmission(kOledAddress);   // does the OLED answer?
    if (Wire.endTransmission() != 0) {
      Serial.printf("# OLED: not found at 0x%02X - running without display\n", kOledAddress);
      return false;
    }
    drawSplash(sensorName, firmware);
    xTaskCreatePinnedToCore(taskEntry, "display", 4096, this, kDisplayPriority, nullptr, 1);
    Serial.printf("# OLED: SH1106 at 0x%02X, redraw every %lu ms\n", kOledAddress,
                  (unsigned long)kOledRefreshMs);
    return true;
  }

  // Processing task: hand over the latest values (a ~40-byte copy, about 1 us)
  void publish(const DisplayData &d) {
    taskENTER_CRITICAL(&lock_);
    data_ = d;
    haveData_ = true;
    taskEXIT_CRITICAL(&lock_);
  }

  // Processing task: show a two-line message for a few seconds (texts must be fixed strings)
  void flash(const char *line1, const char *line2, uint32_t ms = 4000) {
    const uint32_t until = millis() + ms;
    taskENTER_CRITICAL(&lock_);
    flash1_ = line1;
    flash2_ = line2;
    flashUntilMs_ = until;
    taskEXIT_CRITICAL(&lock_);
  }

  // Longest frame since the last call (for the 10 s timing report)
  uint32_t takeMaxFrameUs() {
    const uint32_t v = maxFrameUs_;
    maxFrameUs_ = 0;
    return v;
  }

 private:
  U8G2_SH1106_128X64_NONAME_F_HW_I2C u8g2_{U8G2_R0, U8X8_PIN_NONE, kOledScl, kOledSda};
  portMUX_TYPE lock_ = portMUX_INITIALIZER_UNLOCKED;
  DisplayData data_;
  bool haveData_ = false;
  const char *flash1_ = nullptr;
  const char *flash2_ = "";
  uint32_t flashUntilMs_ = 0;
  volatile uint32_t maxFrameUs_ = 0;
  char deviceName_[16] = "";

  static void taskEntry(void *self) { static_cast<Display *>(self)->run(); }

  void run() {
    vTaskDelay(pdMS_TO_TICKS(1500));  // keep the start-up screen visible
    TickType_t lastWake = xTaskGetTickCount();
    for (;;) {
      vTaskDelayUntil(&lastWake, pdMS_TO_TICKS(kOledRefreshMs));

      // Take a copy of the mailbox, then draw without holding the lock
      DisplayData d;
      bool have;
      const char *f1, *f2;
      uint32_t until;
      taskENTER_CRITICAL(&lock_);
      d = data_;
      have = haveData_;
      f1 = flash1_;
      f2 = flash2_;
      until = flashUntilMs_;
      taskEXIT_CRITICAL(&lock_);
      if (!have) continue;

      const int64_t t0 = esp_timer_get_time();
      u8g2_.clearBuffer();
      drawHeader(d);
      if (f1 != nullptr && (int32_t)(millis() - until) < 0) {
        drawMessage(f1, f2);
      } else if (!d.sensorOk) {
        drawSensorError();
      } else if (d.mode == DisplayMode::Test) {
        drawTest(d);
      } else {
        drawLive(d);  // IDLE and MON: live values even without a phone (demo backup)
      }
      u8g2_.sendBuffer();  // ~36 ms over I2C; sampling and processing interrupt it freely
      const uint32_t us = (uint32_t)(esp_timer_get_time() - t0);
      if (us > maxFrameUs_) maxFrameUs_ = us;
    }
  }

  // ---- Helpers ----
  void drawCentered(int y, const char *s) { u8g2_.drawStr((128 - u8g2_.getStrWidth(s)) / 2, y, s); }
  void drawRight(int y, const char *s) { u8g2_.drawStr(128 - u8g2_.getStrWidth(s), y, s); }

  // ---- Screens ----
  void drawSplash(const char *sensorName, const char *firmware) {
    char buf[24];
    u8g2_.clearBuffer();
    u8g2_.setFont(u8g2_font_9x15B_tf);
    drawCentered(20, "TreMoRy");
    u8g2_.setFont(u8g2_font_6x10_tf);
    drawCentered(34, deviceName_);
    snprintf(buf, sizeof(buf), "firmware %s", firmware);
    drawCentered(48, buf);
    snprintf(buf, sizeof(buf), "sensor %s", sensorName);
    drawCentered(60, buf);
    u8g2_.sendBuffer();
  }

  // Top line on every screen: device name left, state right
  void drawHeader(const DisplayData &d) {
    u8g2_.setFont(u8g2_font_6x10_tf);
    u8g2_.drawStr(0, 8, deviceName_);
    drawRight(8, d.mode == DisplayMode::Monitoring ? "MON"
                 : d.mode == DisplayMode::Test     ? "TEST"
                                                   : "IDLE");
    u8g2_.drawHLine(0, 11, 128);
  }

  void drawLive(const DisplayData &d) {
    char buf[16];
    // Big dominant frequency; "--" when there is no tremor (same rule as the app)
    if (d.haveFeatures && d.tremor) snprintf(buf, sizeof(buf), "%.1f", d.freqHz);
    else strcpy(buf, "--");
    u8g2_.setFont(u8g2_font_logisoso28_tn);
    u8g2_.drawStr(0, 46, buf);
    const int w = u8g2_.getStrWidth(buf);
    u8g2_.setFont(u8g2_font_6x10_tf);
    u8g2_.drawStr(w + 3, 46, "Hz");

    // Amplitude (RMS of band-passed acceleration)
    u8g2_.drawStr(88, 24, "RMS mg");
    if (d.haveFeatures) snprintf(buf, sizeof(buf), "%.0f", d.rmsMg);
    else strcpy(buf, "--");
    u8g2_.setFont(u8g2_font_9x15B_tf);
    u8g2_.drawStr(88, 42, buf);

    // Bottom line: tremor badge (white box, black text) left; timer or phone state right
    u8g2_.setFont(u8g2_font_6x10_tf);
    if (d.haveFeatures && d.tremor) {
      u8g2_.drawBox(0, 53, 40, 11);
      u8g2_.setDrawColor(0);
      u8g2_.drawStr(2, 62, "TREMOR");
      u8g2_.setDrawColor(1);
    } else {
      u8g2_.drawStr(0, 62, "no tremor");
    }
    if (d.mode == DisplayMode::Monitoring) {
      snprintf(buf, sizeof(buf), "%02lu:%02lu", (unsigned long)(d.elapsedS / 60),
               (unsigned long)(d.elapsedS % 60));
    } else {
      strcpy(buf, d.phoneConnected ? "phone OK" : "no phone");
    }
    drawRight(62, buf);
  }

  void drawTest(const DisplayData &d) {
    const char *label = d.testStep;
    if (!strcmp(label, "GOTO_REST")) label = "GET READY";
    else if (!strcmp(label, "GOTO_FLEX")) label = "MOVE TO FLEX";
    else if (!strcmp(label, "HOLD_FLEX")) label = "HOLD FLEX";
    else if (!strcmp(label, "GOTO_EXT")) label = "MOVE TO EXT";
    else if (!strcmp(label, "HOLD_EXT")) label = "HOLD EXT";
    else if (!strcmp(label, "GOTO_EMPTY")) label = "GET READY";
    else if (!strcmp(label, "HOLD_EMPTY")) label = "EMPTY HAND";
    else if (!strcmp(label, "GOTO_CUP")) label = "PICK UP CUP";
    else if (!strcmp(label, "HOLD_CUP")) label = "HOLD CUP";
    else if (!strcmp(label, "GOTO_MOUTH")) label = "MOVE TO MOUTH";
    else if (!strcmp(label, "HOLD_MOUTH")) label = "NEAR MOUTH";
    u8g2_.setFont(u8g2_font_9x15B_tf);
    drawCentered(28, label);

    char buf[8];
    snprintf(buf, sizeof(buf), "%lu", (unsigned long)d.testSecondsLeft);
    u8g2_.setFont(u8g2_font_logisoso28_tn);
    drawCentered(62, buf);
  }

  void drawMessage(const char *line1, const char *line2) {
    u8g2_.setFont(u8g2_font_9x15B_tf);
    drawCentered(34, line1);
    u8g2_.setFont(u8g2_font_6x10_tf);
    drawCentered(50, line2);
  }

  void drawSensorError() {
    u8g2_.setFont(u8g2_font_9x15B_tf);
    drawCentered(32, "SENSOR ERROR");
    u8g2_.setFont(u8g2_font_6x10_tf);
    drawCentered(46, "check the cable,");
    drawCentered(58, "then press EN (reset)");
  }
};