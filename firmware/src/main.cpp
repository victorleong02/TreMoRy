// TreMoRy firmware - Step 3b: band-pass filter (3-12 Hz) on all 6 axes
// Simulated sensor. Each CSV line: n, t_ms, 6 raw values, 6 filtered values.
// analysis/compare_filter.py runs the Python filter on the same raw values and compares.

#include <Arduino.h>
#include "config.h"
#include "sim_sensor.h"
#include "bandpass.h"

static QueueHandle_t sampleQueue;             // sampling task -> processing task
static SimSensor sim;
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

// ---- Processing task: band-pass each axis, print raw + filtered, timing report ----
static void processingTask(void *) {
  BandPass bp[6];  // one filter per axis (ax, ay, az, gx, gy, gz); each keeps its own memory

  Serial.println("n,t_ms,ax,ay,az,gx,gy,gz,fax,fay,faz,fgx,fgy,fgz");

  ImuSample s;
  int64_t prevUs = -1;
  int64_t minDtUs = INT64_MAX;
  int64_t maxDtUs = 0;
  uint32_t count = 0;

  for (;;) {
    xQueueReceive(sampleQueue, &s, portMAX_DELAY);  // sleep until a sample arrives

    const float raw[6] = {s.ax, s.ay, s.az, s.gx, s.gy, s.gz};
    float f[6];
    for (int i = 0; i < 6; i++) f[i] = bp[i].process(raw[i]);

    // accel in g with 5 decimals, gyro in deg/s with 3 decimals
    Serial.printf("%lu,%lu,%.5f,%.5f,%.5f,%.3f,%.3f,%.3f,%.5f,%.5f,%.5f,%.3f,%.3f,%.3f\n",
                  (unsigned long)s.n, (unsigned long)(s.t_us / 1000),
                  raw[0], raw[1], raw[2], raw[3], raw[4], raw[5],
                  f[0], f[1], f[2], f[3], f[4], f[5]);

    // Timing check on the real sample times (microsecond resolution)
    if (prevUs >= 0) {
      int64_t dt = s.t_us - prevUs;
      if (dt < minDtUs) minDtUs = dt;
      if (dt > maxDtUs) maxDtUs = dt;
    }
    prevUs = s.t_us;

    if (++count % 1000 == 0) {  // every 1000 samples = 10 s
      Serial.printf("# samples %lu, dropped %lu, period min %.3f ms, max %.3f ms\n",
                    (unsigned long)count, (unsigned long)droppedSamples,
                    minDtUs / 1000.0, maxDtUs / 1000.0);
      minDtUs = INT64_MAX;
      maxDtUs = 0;
    }
  }
}

void setup() {
  Serial.begin(kSerialBaud);
  delay(500);
  Serial.println();
  Serial.println("# TreMoRy step 3b: band-pass 3-12 Hz, SIMULATED sensor");

  sampleQueue = xQueueCreate(kSampleQueueLength, sizeof(ImuSample));

  // Both on core 1 (core 0 is kept for Bluetooth later). Stack sizes in bytes.
  xTaskCreatePinnedToCore(samplingTask, "sampling", 4096, nullptr, kSamplingPriority, nullptr, 1);
  xTaskCreatePinnedToCore(processingTask, "processing", 6144, nullptr, kProcessingPriority, nullptr, 1);
}

void loop() {
  vTaskDelete(nullptr);  // the tasks do all the work; remove Arduino's loop task
}