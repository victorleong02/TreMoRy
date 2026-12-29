// TreMoRy firmware - F5/F7: test mode (posture-hold assessment) + buzzer cues
// Monitoring and the sensor driver as before. Follows docs/ble_protocol.md version 1.
// Sensor source is chosen at start-up: real MPU on Wire1, or the simulated signal if
// kForceSimSensor is true. If no sensor is found, INFO says NONE and START_* gets E,SENSOR.

#include <Arduino.h>
#include <math.h>
#include "config.h"
#include "sim_sensor.h"
#include "mpu.h"
#include "bandpass.h"
#include "features.h"
#include "ble_link.h"
#include "buzzer.h"
#include "test_mode.h"
#include "display.h"
#include "posture.h"

enum class DeviceState { Idle, Monitoring, Test };

static QueueHandle_t sampleQueue;             // sampling task -> processing task
static SimSensor sim;
static Mpu mpu;
static SensorType sensorType = SensorType::None;  // set once in setup(), then read-only
static FeatureWindow window;                  // ~22 KB, kept out of the task's stack
static BleLink ble;
static Buzzer buzzer;
static TestRun test(ble, buzzer);
static Display display;
static TiltMeter tilt;  // F6 groundwork: forearm angle from gravity
static volatile uint32_t droppedSamples = 0;  // queue was full (processing too slow)

// Only the processing task changes these
static DeviceState state = DeviceState::Idle;
static uint32_t liveSeq = 0;  // "R" message counter, restarts at 0 for each session
static uint32_t sessionStartN = 0;  // sample number of START_MON / START_TEST (OLED timer)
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
  if (newState == DeviceState::Monitoring) {
    ble.setStatus("S,MON");
    Serial.println("# state -> S,MON");
  } else if (newState == DeviceState::Idle) {
    ble.setStatus("S,IDLE");
    Serial.println("# state -> S,IDLE");
  }
  // Test: TestRun sends the S,TEST,<step>,<seconds> messages itself
}

static void goIdle() {
  test.abort();
  setState(DeviceState::Idle);
}

static void handleCommand(Command cmd, uint32_t n) {
  switch (cmd) {
    case Command::StartMon:
    case Command::StartTest:
    case Command::StartCup:
      if (state != DeviceState::Idle) {
        ble.sendError("BUSY");    // protocol: only allowed in IDLE
      } else if (!sensorOk) {
        ble.sendError("SENSOR");  // no sensor, or it was lost
      } else if (cmd == Command::StartMon) {
        liveSeq = 0;
        sessionStartN = n;
        setState(DeviceState::Monitoring);
      } else {
        liveSeq = 0;
        sessionStartN = n;
        setState(DeviceState::Test);
        test.start(n, cmd == Command::StartCup ? TestKind::Cup : TestKind::Posture);
      }
      break;
    case Command::Stop:
    case Command::Disconnected:
      goIdle();
      break;
    case Command::Beep:
      buzzer.play(BeepPattern::Short);
      break;
    case Command::Unknown:
      ble.sendError("UNKNOWN_CMD");
      break;
  }
}

// ---- Processing task: commands, filter, window, features, test, BLE + serial output ----
static void processingTask(void *) {
  BandPass bp[6];  // one filter per axis (ax, ay, az, gx, gy, gz)

  if (kSerialRawLog) {
    Serial.println("n,t_ms,ax,ay,az,gx,gy,gz");
    Serial.println("F,n,t_ms,dom_freq_hz,rms_acc_g,rms_gyro_dps,band_fraction,peak_power,"
                   "peak_concentration,tremor");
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
  Features lastF{};     // latest 0.5 s result, for the OLED
  bool haveF = false;

  for (;;) {
    xQueueReceive(sampleQueue, &s, portMAX_DELAY);  // sleep until a sample arrives

    // 1. Commands from the phone (handled here, so only this task changes the state)
    Command cmd;
    while (ble.nextCommand(cmd)) handleCommand(cmd, s.n);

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
          goIdle();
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
    
    // 3b. Forearm tilt: 1 s average of the raw accelerometer = gravity direction (F6 groundwork)
    if (tilt.add(lastRaw[0], lastRaw[1], lastRaw[2]) && kTiltLog && !kSerialRawLog && sensorOk) {
      const Tilt &t = tilt.last();
      Serial.printf("# tilt: pitch %+6.1f  roll %+6.1f deg   (g = %+.2f %+.2f %+.2f)\n",
                    t.pitchDeg, t.rollDeg, t.gx, t.gy, t.gz);
    }

    // 4. Buzzer pattern timing (10 ms steps)
    buzzer.update();

    // 5. Test sequence: once per second it counts down / changes step / sends H results.
    //    Runs BEFORE the features below, so a window that crosses a step change never
    //    counts toward the new step.
    if (state == DeviceState::Test) {
      const TestEvent ev = test.tick(s.n);
      if (ev == TestEvent::Finished) {
        display.flash("TEST DONE", "results sent to phone");
        setState(DeviceState::Idle);
      } else if (ev == TestEvent::PostureTimeout) {
        ble.sendError("POSTURE_TIMEOUT");
        display.flash("TEST STOPPED", "posture not reached");
        setState(DeviceState::Idle);
      }
    }

    // 6. Features every 50 samples (0.5 s), once settle time + a full window have passed
    if (s.n >= kFirstResultN && (s.n - kFirstResultN) % kHopSamples == 0) {
      const int64_t t0 = esp_timer_get_time();
      const Features f = window.compute();
      const uint32_t computeUs = esp_timer_get_time() - t0;
      if (computeUs > maxComputeUs) maxComputeUs = computeUs;
      lastF = f;
      haveF = true;
      const unsigned long tMs = (unsigned long)(s.t_us / 1000);

      if (kSerialRawLog) {
                Serial.printf("F,%lu,%lu,%.4f,%.6f,%.4f,%.5f,%.6g,%.5f,%d\n", (unsigned long)s.n, tMs,
                      f.domFreqHz, f.rmsAccG, f.rmsGyroDps, f.bandFraction, f.peakPower,
                      f.peakConcentration, f.tremor ? 1 : 0);
      }

      if (state == DeviceState::Test) test.addFeatures(f, s.n);

      if (state == DeviceState::Monitoring || state == DeviceState::Test) {
        // R,<seq>,<t_ms>,<freq_hz>,<rms_acc_mg>,<rms_gyro_dps>,<band_pct>,<tremor>,<severity>
        char msg[64];
        snprintf(msg, sizeof(msg), "R,%lu,%lu,%.2f,%.1f,%.1f,%d,%d,%d",
                 (unsigned long)liveSeq++, tMs, f.domFreqHz, f.rmsAccG * 1000.0f,
                 f.rmsGyroDps, (int)lroundf(f.bandFraction * 100.0f), f.tremor ? 1 : 0,
                 0);  // severity 0 until calibrated
        ble.sendLive(msg);
        if (!kSerialRawLog && state == DeviceState::Monitoring) Serial.printf("> %s\n", msg);
      }
    }

    // 7. OLED: copy the latest values into the display's mailbox. The display task draws
    //    them every 0.5 s by itself; this copy takes about a microsecond.
    DisplayData d;
    d.mode = (state == DeviceState::Monitoring) ? DisplayMode::Monitoring
             : (state == DeviceState::Test)     ? DisplayMode::Test
                                                : DisplayMode::Idle;
    d.sensorOk = sensorOk;
    d.phoneConnected = ble.isConnected();
    d.haveFeatures = haveF;
    d.freqHz = lastF.domFreqHz;
    d.rmsMg = lastF.rmsAccG * 1000.0f;
    d.tremor = lastF.tremor;
    d.elapsedS = (s.n - sessionStartN) / kSampleRateHz;
    d.testStep = test.stepLabel();
    d.testSecondsLeft = test.secondsLeft();
    display.publish(d);

    // 8. Timing check on the real sample times (microsecond resolution)
    if (prevUs >= 0) {
      const int64_t dt = s.t_us - prevUs;
      if (dt < minDtUs) minDtUs = dt;
      if (dt > maxDtUs) maxDtUs = dt;
    }
    prevUs = s.t_us;

    if (++count % 1000 == 0) {  // every 1000 samples = 10 s
      Serial.printf("# samples %lu, dropped %lu, bad reads %lu, period min %.3f ms, "
                    "max %.3f ms, features max %lu us, oled frame max %lu us\n",
                    (unsigned long)count, (unsigned long)droppedSamples,
                    (unsigned long)badReads, minDtUs / 1000.0, maxDtUs / 1000.0,
                    (unsigned long)maxComputeUs, (unsigned long)display.takeMaxFrameUs());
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
    Serial.println("# sensor: NONE - START_MON / START_TEST will answer E,SENSOR");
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
  Serial.printf("# TreMoRy firmware %s: monitoring + test mode + OLED\n", kFirmwareVersion);

  buzzer.begin(kBuzzerPin);  // LOW = quiet, before anything else can beep
  detectSensor();
  sensorOk = (sensorType != SensorType::None);

  // INFO message: I,<protocol>,<firmware>,<sensor>,<battery_mv>  (-1 = not measured yet)
  char info[40];
  snprintf(info, sizeof(info), "I,%d,%s,%s,%d", kProtocolVersion, kFirmwareVersion,
           sensorName(sensorType), -1);
  ble.begin(info);
  display.begin(ble.name(), sensorName(sensorType), kFirmwareVersion);

  sampleQueue = xQueueCreate(kSampleQueueLength, sizeof(ImuSample));

  // Both on core 1 (Bluetooth runs on core 0). Stack sizes in bytes.
  xTaskCreatePinnedToCore(samplingTask, "sampling", 4096, nullptr, kSamplingPriority, nullptr, 1);
  xTaskCreatePinnedToCore(processingTask, "processing", 8192, nullptr, kProcessingPriority, nullptr, 1);
}

void loop() {
  vTaskDelete(nullptr);  // the tasks do all the work; remove Arduino's loop task
}