// TreMoRy firmware - Step 3a: 100 Hz sampling task + serial CSV logger
// Simulated sensor for now; the real MPU replaces SimSensor in step 2.
// CSV columns: t_ms,ax,ay,az,gx,gy,gz (g and deg/s). Lines starting with '#' are reports.

#include <Arduino.h>
#include "config.h"
#include "sim_sensor.h"

static QueueHandle_t sampleQueue;          // sampling task -> logger task
static SimSensor sim;
static volatile uint32_t droppedSamples = 0;  // queue was full (logger too slow)

// ---- Sampling task: wakes every 10 ms exactly, reads the sensor, queues the sample ----
static void samplingTask(void *) {
  TickType_t lastWake = xTaskGetTickCount();
  uint32_t n = 0;
  for (;;) {
    vTaskDelayUntil(&lastWake, kSamplePeriodTicks);  // fixed 10 ms grid, no drift

    ImuSample s;
    s.t_us = esp_timer_get_time();
    sim.read(n++, s);

    if (xQueueSend(sampleQueue, &s, 0) != pdTRUE) {  // 0 = never wait here
      droppedSamples++;
    }
  }
}

// ---- Logger task: prints each sample as a CSV line, plus a timing report every 10 s ----
static void loggerTask(void *) {
  Serial.println("t_ms,ax,ay,az,gx,gy,gz");

  ImuSample s;
  int64_t prevUs = -1;
  int64_t minDtUs = INT64_MAX;
  int64_t maxDtUs = 0;
  uint32_t count = 0;

  for (;;) {
    xQueueReceive(sampleQueue, &s, portMAX_DELAY);  // sleep until a sample arrives

    Serial.printf("%lu,%.4f,%.4f,%.4f,%.2f,%.2f,%.2f\n",
                  (unsigned long)(s.t_us / 1000), s.ax, s.ay, s.az, s.gx, s.gy, s.gz);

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
  Serial.begin(115200);
  delay(500);
  Serial.println();
  Serial.println("# TreMoRy step 3a: 100 Hz sampling, SIMULATED sensor");

  sampleQueue = xQueueCreate(kSampleQueueLength, sizeof(ImuSample));

  // Both on core 1 (core 0 is kept for Bluetooth later). Stack sizes in bytes.
  xTaskCreatePinnedToCore(samplingTask, "sampling", 4096, nullptr, kSamplingPriority, nullptr, 1);
  xTaskCreatePinnedToCore(loggerTask, "logger", 4096, nullptr, kLoggerPriority, nullptr, 1);
}

void loop() {
  vTaskDelete(nullptr);  // the tasks do all the work; remove Arduino's loop task
}