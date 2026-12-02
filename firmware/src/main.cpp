// TreMoRy firmware - Step 4a: BLE monitoring (simulated sensor)
// Phone (nRF Connect or the app) connects, writes START_MON, receives "R,..." at 2 Hz, writes STOP.
// Follows docs/ble_protocol.md version 1. Test mode (START_TEST) comes in step 5.

#include <Arduino.h>
#include <math.h>
#include "config.h"
#include "sim_sensor.h"
#include "bandpass.h"
#include "features.h"
#include "ble_link.h"

enum class DeviceState { Idle, Monitoring };

static QueueHandle_t sampleQueue;             // sampling task -> processing task
static SimSensor sim;
static FeatureWindow window;                  // ~22 KB, kept out of the task's stack
static BleLink ble;
static volatile uint32_t droppedSamples = 0;  // queue was full (processing too slow)

// Only the processing task changes these
static DeviceState state = DeviceState::Idle;
static uint32_t liveSeq = 0;  // "R" message counter, restarts at 0 for each session

// ---- Sampling task: wakes every 10 ms exactly, reads the sensor, queues the sample ----
static void samplingTask(void *) {
  TickType_t lastWake = xTaskGetTickCount();
  uint32_t n = 0;
  for (;;) {
    vTaskDelayUntil(&lastWake, kSamplePeriodTicks);  // fixed 10 ms grid, no drift

    ImuSample s;
    s.n = n;
    s.t_us = esp_timer_get_time();
    sim.read(n, s);
    n++;

    if (xQueueSend(sampleQueue, &s, 0) != pdTRUE) {  // 0 = never wait here
      droppedSamples++;
    }
  }
}

// ---- State machine ----
static void setState(DeviceState newState) {
  state = newState;
  const char *msg = (newState == DeviceState::Monitoring) ? "S,MON" : "S,IDLE";
  ble.setStatus(msg);
  Serial.printf("# state -> %s\n", msg);
}

static void handleCommand(Command cmd) {
  switch (cmd) {
    case Command::StartMon:
      if (state != DeviceState::Idle) {
        ble.sendError("BUSY");  // protocol: only allowed in IDLE
      } else {
        liveSeq = 0;
        setState(DeviceState::Monitoring);
      }
      break;
    case Command::StartTest:
      ble.sendError("UNKNOWN_CMD");  // TEMPORARY: test mode is added in step 5
      break;
    case Command::Stop:
    case Command::Disconnected:
      setState(DeviceState::Idle);
      break;
    case Command::Beep:
      Serial.println("# BEEP (buzzer not wired yet)");
      break;
    case Command::Unknown:
      ble.sendError("UNKNOWN_CMD");
      break;
  }
}

// ---- Processing task: commands, filter, window, features, BLE + serial output ----
static void processingTask(void *) {
  BandPass bp[6];  // one filter per axis (ax, ay, az, gx, gy, gz)

  if (kSerialRawLog) {
    Serial.println("n,t_ms,ax,ay,az,gx,gy,gz");
    Serial.println("F,n,t_ms,dom_freq_hz,rms_acc_g,rms_gyro_dps,band_fraction,peak_power,tremor");
  }

  ImuSample s;
  int64_t prevUs = -1;
  int64_t minDtUs = INT64_MAX;
  int64_t maxDtUs = 0;
  uint32_t maxComputeUs = 0;
  uint32_t count = 0;

  for (;;) {
    xQueueReceive(sampleQueue, &s, portMAX_DELAY);  // sleep until a sample arrives

    // 1. Commands from the phone (handled here, so only this task changes the state)
    Command cmd;
    while (ble.nextCommand(cmd)) handleCommand(cmd);

    // 2. Filter and add to the window
    const float raw[6] = {s.ax, s.ay, s.az, s.gx, s.gy, s.gz};
    float filt[6];
    for (int i = 0; i < 6; i++) filt[i] = bp[i].process(raw[i]);
    window.add(raw, filt, filt + 3);

    if (kSerialRawLog) {
      Serial.printf("%lu,%lu,%.5f,%.5f,%.5f,%.3f,%.3f,%.3f\n",
                    (unsigned long)s.n, (unsigned long)(s.t_us / 1000),
                    raw[0], raw[1], raw[2], raw[3], raw[4], raw[5]);
    }

    // 3. Features every 50 samples (0.5 s), once settle time + a full window have passed
    if (s.n >= kFirstResultN && (s.n - kFirstResultN) % kHopSamples == 0) {
      const int64_t t0 = esp_timer_get_time();
      const Features f = window.compute();
      const uint32_t computeUs = esp_timer_get_time() - t0;
      if (computeUs > maxComputeUs) maxComputeUs = computeUs;
      const unsigned long tMs = (unsigned long)(s.t_us / 1000);

      if (kSerialRawLog) {
        Serial.printf("F,%lu,%lu,%.4f,%.6f,%.4f,%.5f,%.6g,%d\n", (unsigned long)s.n, tMs,
                      f.domFreqHz, f.rmsAccG, f.rmsGyroDps, f.bandFraction, f.peakPower,
                      f.tremor ? 1 : 0);
      }

      if (state == DeviceState::Monitoring) {
        // R,<seq>,<t_ms>,<freq_hz>,<rms_acc_mg>,<rms_gyro_dps>,<band_pct>,<tremor>,<severity>
        char msg[64];
        snprintf(msg, sizeof(msg), "R,%lu,%lu,%.2f,%.1f,%.1f,%d,%d,%d",
                 (unsigned long)liveSeq++, tMs, f.domFreqHz, f.rmsAccG * 1000.0f,
                 f.rmsGyroDps, (int)lroundf(f.bandFraction * 100.0f), f.tremor ? 1 : 0,
                 0);  // severity 0 until calibrated
        ble.sendLive(msg);
        if (!kSerialRawLog) Serial.printf("> %s\n", msg);
      }
    }

    // 4. Timing check on the real sample times (microsecond resolution)
    if (prevUs >= 0) {
      const int64_t dt = s.t_us - prevUs;
      if (dt < minDtUs) minDtUs = dt;
      if (dt > maxDtUs) maxDtUs = dt;
    }
    prevUs = s.t_us;

    if (++count % 1000 == 0) {  // every 1000 samples = 10 s
      Serial.printf("# samples %lu, dropped %lu, period min %.3f ms, max %.3f ms, "
                    "features max %lu us\n",
                    (unsigned long)count, (unsigned long)droppedSamples,
                    minDtUs / 1000.0, maxDtUs / 1000.0, (unsigned long)maxComputeUs);
      minDtUs = INT64_MAX;
      maxDtUs = 0;
      maxComputeUs = 0;
    }
  }
}

void setup() {
  Serial.begin(kSerialBaud);
  delay(500);
  Serial.println();
  Serial.println("# TreMoRy step 4a: BLE monitoring, SIMULATED sensor");

  // INFO message: I,<protocol>,<firmware>,<sensor>,<battery_mv>  (-1 = not measured yet)
  char info[40];
  snprintf(info, sizeof(info), "I,%d,%s,%s,%d", kProtocolVersion, kFirmwareVersion,
           kSensorName, -1);
  ble.begin(info);

  sampleQueue = xQueueCreate(kSampleQueueLength, sizeof(ImuSample));

  // Both on core 1 (Bluetooth runs on core 0). Stack sizes in bytes.
  xTaskCreatePinnedToCore(samplingTask, "sampling", 4096, nullptr, kSamplingPriority, nullptr, 1);
  xTaskCreatePinnedToCore(processingTask, "processing", 8192, nullptr, kProcessingPriority, nullptr, 1);
}

void loop() {
  vTaskDelete(nullptr);  // the tasks do all the work; remove Arduino's loop task
}