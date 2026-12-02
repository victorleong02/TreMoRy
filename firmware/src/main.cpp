// TreMoRy firmware - Step 3c: full tremor algorithm on the board
// Simulated sensor. Serial output:
//   n,t_ms,ax,ay,az,gx,gy,gz        raw samples (100 per second), so Python can redo everything
//   F,n,t_ms,dom_freq_hz,...        features computed ON the board (2 per second)
//   # ...                           reports (timing, dropped samples, compute time)
// analysis/compare_features.py checks the board's features against tremor.analyse().

#include <Arduino.h>
#include "config.h"
#include "sim_sensor.h"
#include "bandpass.h"
#include "features.h"

static QueueHandle_t sampleQueue;             // sampling task -> processing task
static SimSensor sim;
static FeatureWindow window;                  // ~22 KB, kept out of the task's stack
static volatile uint32_t droppedSamples = 0;  // queue was full (processing too slow)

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

// ---- Processing task: filter, window, features every 0.5 s, serial output ----
static void processingTask(void *) {
  BandPass bp[6];  // one filter per axis (ax, ay, az, gx, gy, gz)

  Serial.println("n,t_ms,ax,ay,az,gx,gy,gz");
  Serial.println("F,n,t_ms,dom_freq_hz,rms_acc_g,rms_gyro_dps,band_fraction,peak_power,tremor");

  ImuSample s;
  int64_t prevUs = -1;
  int64_t minDtUs = INT64_MAX;
  int64_t maxDtUs = 0;
  uint32_t maxComputeUs = 0;
  uint32_t count = 0;

  for (;;) {
    xQueueReceive(sampleQueue, &s, portMAX_DELAY);  // sleep until a sample arrives

    const float raw[6] = {s.ax, s.ay, s.az, s.gx, s.gy, s.gz};
    float filt[6];
    for (int i = 0; i < 6; i++) filt[i] = bp[i].process(raw[i]);

    window.add(raw, filt, filt + 3);  // raw accel, filtered accel, filtered gyro

    Serial.printf("%lu,%lu,%.5f,%.5f,%.5f,%.3f,%.3f,%.3f\n",
                  (unsigned long)s.n, (unsigned long)(s.t_us / 1000),
                  raw[0], raw[1], raw[2], raw[3], raw[4], raw[5]);

    // A new result every 50 samples, once settle time + a full window have passed
    if (s.n >= kFirstResultN && (s.n - kFirstResultN) % kHopSamples == 0) {
      const int64_t t0 = esp_timer_get_time();
      const Features f = window.compute();
      const uint32_t computeUs = esp_timer_get_time() - t0;
      if (computeUs > maxComputeUs) maxComputeUs = computeUs;

      Serial.printf("F,%lu,%lu,%.4f,%.6f,%.4f,%.5f,%.6g,%d\n",
                    (unsigned long)s.n, (unsigned long)(s.t_us / 1000),
                    f.domFreqHz, f.rmsAccG, f.rmsGyroDps, f.bandFraction,
                    f.peakPower, f.tremor ? 1 : 0);
    }

    // Timing check on the real sample times (microsecond resolution)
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
  Serial.println("# TreMoRy step 3c: full algorithm, SIMULATED sensor");

  sampleQueue = xQueueCreate(kSampleQueueLength, sizeof(ImuSample));

  // Both on core 1 (core 0 is kept for Bluetooth later). Stack sizes in bytes.
  xTaskCreatePinnedToCore(samplingTask, "sampling", 4096, nullptr, kSamplingPriority, nullptr, 1);
  xTaskCreatePinnedToCore(processingTask, "processing", 6144, nullptr, kProcessingPriority, nullptr, 1);
}

void loop() {
  vTaskDelete(nullptr);  // the tasks do all the work; remove Arduino's loop task
}