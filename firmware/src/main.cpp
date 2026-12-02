// TreMoRy firmware - F1/F2: real sensor driver (MPU-6050 / MPU-6500) + detection
// BLE monitoring as in step 4a. Follows docs/ble_protocol.md version 1.
// Sensor source is chosen at start-up: real MPU on Wire1, or the simulated signal if
// kForceSimSensor is true. If no sensor is found, INFO says NONE and START_MON gets E,SENSOR.

#include <Arduino.h>
#include <math.h>
#include "config.h"
#include "sim_sensor.h"
#include "mpu.h"
#include "bandpass.h"
#include "features.h"
#include "ble_link.h"

enum class DeviceState { Idle, Monitoring };

static QueueHandle_t sampleQueue;             // sampling task -> processing task
static SimSensor sim;
static Mpu mpu;
static SensorType sensorType = SensorType::None;  // set once in setup(), then read-only
static FeatureWindow window;                  // ~22 KB, kept out of the task's stack
static BleLink ble;
static volatile uint32_t droppedSamples = 0;  // queue was full (processing too slow)

// Only the processing task changes these
static DeviceState state = DeviceState::Idle;
static uint32_t liveSeq = 0;  // "R" message counter, restarts at 0 for each session
static bool sensorOk = false; // false = no sensor, or it stopped answering (latched until reset)

// ---- Sampling task: wakes every 10 ms exactly, reads the sensor, queues the sample ----
static void samplingTask(void *) {
  TickType_t lastWake = xTaskGetTickCount();
  uint32_t n = 0;
  for (;;) {
    vTaskDelayUntil(&lastWake, kSamplePeriodTicks);  // fixed 10 ms grid, no drift

    ImuSample s{};  // all zero
    s.n = n;
    s.t_us = esp_timer_get_time();
    switch (sensorType) {
      case SensorType::Sim:
        sim.read(n, s);
        s.ok = true;
        break;
      case SensorType::Mpu6050:
      case SensorType::Mpu6500:
        s.ok = mpu.read(s);  // ~1.7 ms at 100 kHz
        break;
      default:
        s.ok = false;  // no sensor: still send samples so commands keep being handled
        break;
    }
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
        ble.sendError("BUSY");    // protocol: only allowed in IDLE
      } else if (!sensorOk) {
        ble.sendError("SENSOR");  // no sensor, or it was lost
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
  float lastRaw[6] = {0, 0, 0, 0, 0, 0};  // last good reading, reused if a read fails
  int failRun = 0;                        // failed reads in a row
  uint32_t badReads = 0;                  // failed reads in this 10 s report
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

    // 2. Sensor health: a failed read reuses the last good values (keeps the filters smooth)
    if (s.ok) {
      lastRaw[0] = s.ax; lastRaw[1] = s.ay; lastRaw[2] = s.az;
      lastRaw[3] = s.gx; lastRaw[4] = s.gy; lastRaw[5] = s.gz;
      failRun = 0;
    } else {
      badReads++;
      if (++failRun == kSensorFailLimit && sensorOk) {
        sensorOk = false;  // latched: the MPU may come back asleep, so require a reset
        Serial.println("# sensor stopped answering - check the cable, then reset the device");
        if (state != DeviceState::Idle) {
          ble.sendError("SENSOR");
          setState(DeviceState::Idle);
        }
      }
    }

    // 3. Filter and add to the window
    float filt[6];
    for (int i = 0; i < 6; i++) filt[i] = bp[i].process(lastRaw[i]);
    window.add(lastRaw, filt, filt + 3);

    if (kSerialRawLog) {
      Serial.printf("%lu,%lu,%.5f,%.5f,%.5f,%.3f,%.3f,%.3f\n",
                    (unsigned long)s.n, (unsigned long)(s.t_us / 1000),
                    lastRaw[0], lastRaw[1], lastRaw[2], lastRaw[3], lastRaw[4], lastRaw[5]);
    }

    // 4. Features every 50 samples (0.5 s), once settle time + a full window have passed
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

    // 5. Timing check on the real sample times (microsecond resolution)
    if (prevUs >= 0) {
      const int64_t dt = s.t_us - prevUs;
      if (dt < minDtUs) minDtUs = dt;
      if (dt > maxDtUs) maxDtUs = dt;
    }
    prevUs = s.t_us;

    if (++count % 1000 == 0) {  // every 1000 samples = 10 s
      Serial.printf("# samples %lu, dropped %lu, bad reads %lu, period min %.3f ms, "
                    "max %.3f ms, features max %lu us\n",
                    (unsigned long)count, (unsigned long)droppedSamples,
                    (unsigned long)badReads, minDtUs / 1000.0, maxDtUs / 1000.0,
                    (unsigned long)maxComputeUs);
      minDtUs = INT64_MAX;
      maxDtUs = 0;
      maxComputeUs = 0;
      badReads = 0;
    }
  }
}

// ---- Start-up: find the sensor and print one reading as a sanity check ----
static void detectSensor() {
  if (kForceSimSensor) {
    sensorType = SensorType::Sim;
    Serial.println("# sensor: SIMULATED (kForceSimSensor = true)");
    return;
  }
  sensorType = mpu.begin(kSensorAddress);
  if (sensorType == SensorType::None) {
    Serial.println("# sensor: NONE - START_MON will answer E,SENSOR");
    return;
  }
  Serial.printf("# sensor: %s at 0x%02X (WHO_AM_I 0x%02X), +/-4 g, +/-500 dps, DLPF ~44 Hz\n",
                sensorName(sensorType), kSensorAddress, mpu.whoAmI());

  ImuSample s{};
  if (mpu.read(s)) {
    const float mag = sqrtf(s.ax * s.ax + s.ay * s.ay + s.az * s.az);
    Serial.printf("# first reading: a = %.3f %.3f %.3f g (|a| = %.3f, expect ~1.00 still), "
                  "g = %.2f %.2f %.2f dps\n", s.ax, s.ay, s.az, mag, s.gx, s.gy, s.gz);
  }
}

void setup() {
  Serial.begin(kSerialBaud);
  delay(500);
  Serial.println();
  Serial.printf("# TreMoRy firmware %s: BLE monitoring, real sensor driver\n", kFirmwareVersion);

  detectSensor();
  sensorOk = (sensorType != SensorType::None);

  // INFO message: I,<protocol>,<firmware>,<sensor>,<battery_mv>  (-1 = not measured yet)
  char info[40];
  snprintf(info, sizeof(info), "I,%d,%s,%s,%d", kProtocolVersion, kFirmwareVersion,
           sensorName(sensorType), -1);
  ble.begin(info);

  sampleQueue = xQueueCreate(kSampleQueueLength, sizeof(ImuSample));

  // Both on core 1 (Bluetooth runs on core 0). Stack sizes in bytes.
  xTaskCreatePinnedToCore(samplingTask, "sampling", 4096, nullptr, kSamplingPriority, nullptr, 1);
  xTaskCreatePinnedToCore(processingTask, "processing", 8192, nullptr, kProcessingPriority, nullptr, 1);
}

void loop() {
  vTaskDelete(nullptr);  // the tasks do all the work; remove Arduino's loop task
}