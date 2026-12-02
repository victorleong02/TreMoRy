// TreMoRy firmware - settings shared by all files
#pragma once
#include <Arduino.h>

// ---- Serial ----
constexpr uint32_t kSerialBaud = 921600;  // must match monitor_speed and capture_serial.py

// ---- Sampling ----
constexpr uint32_t kSampleRateHz = 100;
constexpr TickType_t kSamplePeriodTicks = pdMS_TO_TICKS(1000 / kSampleRateHz);  // 10 ms
constexpr int kSampleQueueLength = 50;  // 0.5 s of buffering between tasks

// ---- Task priorities (higher number = runs first) ----
constexpr UBaseType_t kSamplingPriority = 5;    // must never be late
constexpr UBaseType_t kProcessingPriority = 2;  // filter, (later) FFT, serial output

// ---- Pins (confirmed 2 Dec 2026, see CLAUDE.md section 3) ----
constexpr int kOledSda = 5;
constexpr int kOledScl = 4;
constexpr int kOledReset = 16;
constexpr int kSensorSda = 13;  // sensor bus, Wire1
constexpr int kSensorScl = 14;
constexpr int kBuzzerPin = 25;