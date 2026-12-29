// TreMoRy firmware - settings shared by all files
#pragma once
#include <Arduino.h>

// ---- Serial ----
constexpr uint32_t kSerialBaud = 921600;  // must match monitor_speed and capture_serial.py

// ---- Versions (sent in the BLE INFO message) ----
constexpr int kProtocolVersion = 3;     // docs/ble_protocol.md (v3: Cup test)
constexpr const char *kFirmwareVersion = "0.7.0";

// ---- Serial output ----
// false: readable log (state changes, R messages)   true: raw CSV + F lines for capture_serial.py
constexpr bool kSerialRawLog = false;

// ---- Sampling ----
constexpr uint32_t kSampleRateHz = 100;
constexpr TickType_t kSamplePeriodTicks = pdMS_TO_TICKS(1000 / kSampleRateHz);  // 10 ms
constexpr int kSampleQueueLength = 50;  // 0.5 s of buffering between tasks

// ---- Task priorities (higher number = runs first) ----
constexpr UBaseType_t kSamplingPriority = 5;    // must never be late
constexpr UBaseType_t kProcessingPriority = 2;  // filter, FFT, serial output
constexpr UBaseType_t kDisplayPriority = 1;     // OLED: lowest, may always wait

// ---- Algorithm: copied from analysis/tremor.py CONFIG, keep identical ----
constexpr int kWindowSamples = 400;  // WINDOW_S = 4.0 s
constexpr int kHopSamples = 50;      // HOP_S = 0.5 s -> 2 results per second
constexpr int kSettleSamples = 100;  // SETTLE_S = 1.0 s (filter start-up)
constexpr int kNfft = 512;           // NFFT (400 samples zero-padded to 512)
constexpr float kBandLowHz = 3.0f;   // BAND_LOW_HZ
constexpr float kBandHighHz = 12.0f; // BAND_HIGH_HZ
constexpr float kTotalLowHz = 0.5f;  // TOTAL_LOW_HZ
// Detection rule (A2, 3 Dec 2026): copied from tremor.py, TBC with volunteer recordings
constexpr float kDetectMinFraction = 0.4f;       // DETECT_MIN_FRACTION
constexpr float kDetectMinRmsG = 0.015f;         // DETECT_MIN_RMS_G
constexpr float kDetectMinConcentration = 0.7f;  // DETECT_MIN_CONCENTRATION
constexpr int kPeakHalfWidthBins = 2;            // PEAK_HALF_WIDTH_BINS (+/- 0.39 Hz)
// First result when sample 499 arrives (settle 100 + window 400 - 1), like tremor.analyse()
constexpr uint32_t kFirstResultN = kSettleSamples + kWindowSamples - 1;

// ---- Pins (30-pin DevKit + 1.3" OLED, 3 Dec 2026, see CLAUDE.md section 3) ----
constexpr int kOledSda = 21;    // OLED bus, Wire (external 1.3" module)
constexpr int kOledScl = 22;
constexpr int kOledReset = -1;  // 4-pin module has no reset pin (U8X8_PIN_NONE)
constexpr uint8_t kOledAddress = 0x3C;    // SH1106, confirmed by I2C scan 3 Dec 2026
constexpr uint32_t kOledI2cHz = 400000;   // 36.2 ms per full frame (measured)
constexpr uint32_t kOledRefreshMs = 500;  // 2 Hz redraw
constexpr int kSensorSda = 13;  // sensor bus, Wire1
constexpr int kSensorScl = 14;
constexpr int kBuzzerPin = 25;

// ---- Sensor (F1/F2) ----
constexpr bool kForceSimSensor = false;      // true = ignore the real sensor, use the simulated signal
constexpr uint8_t kSensorAddress = 0x68;     // forearm sensor, AD0 = GND
constexpr uint32_t kSensorI2cHz = 100000;    // 100 kHz: long wire across the elbow
constexpr uint16_t kSensorI2cTimeoutMs = 5;  // a stuck bus can never block sampling for long
constexpr int kSensorFailLimit = 10;         // 10 failed reads in a row (0.1 s) -> E,SENSOR


// ---- Test mode (docs/ble_protocol.md section 9, timings from the clinic 9 Dec 2026) ----
constexpr uint32_t kTestRestS = 30;            // rest baseline (clinic, 9 Dec 2026)
constexpr uint32_t kTestHoldS = 30;            // each hold (clinic, 9 Dec 2026)
constexpr uint32_t kTestDiscardS = 2;          // settling time ignored at the start of every measured phase
constexpr uint32_t kTestMoveS = 5;             // "get ready" countdown in GOTO steps (clinic, 9 Dec 2026)
constexpr uint32_t kCupMoveS = 10;             // Cup test: longer break between holds, so the arm can rest (TBC with the doctor)
constexpr uint32_t kTestPostureTimeoutS = 15;  // from the start of a GOTO step
constexpr bool kStubPostureNeverReached = false;  // true = bench test of E,POSTURE_TIMEOUT (until F6)

// ---- Posture (F6 groundwork: tilt from gravity) ----
constexpr int kTiltSamples = 100;  // average 1 s of raw accel: tremor cancels, gravity remains
constexpr bool kTiltLog = true;    // print "# tilt: ..." once per second (readable log only)