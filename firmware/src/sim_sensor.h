// TreMoRy firmware - simulated IMU, same signal as analysis/make_synthetic.py
// Lets the whole firmware be built and tested before the real sensor is wired.
#pragma once
#include <Arduino.h>
#include <math.h>

// One reading from the IMU (real or simulated)
struct ImuSample {
  uint32_t n;        // sample number since start (0, 1, 2, ...)
  int64_t t_us;      // time of the reading, microseconds since boot
  float ax, ay, az;  // acceleration, g
  float gx, gy, gz;  // rotation rate, deg/s
  bool ok;           // false = the sensor read failed (I2C error)
};

class SimSensor {
 public:
  // n = sample number since start. The 60 s pattern repeats:
  //   0-20 s rest | 20-40 s 5 Hz, 0.05 g | 40-60 s 8 Hz, 0.10 g + 0.5 Hz arm movement
  void read(uint32_t n, ImuSample &s) {
    const float t = (n % 6000) / 100.0f;  // seconds into the pattern (6000 samples = 60 s)
    float tremor = 0.0f;
    float voluntary = 0.0f;
    if (t >= 20.0f && t < 40.0f) {
      tremor = 0.05f * sinf(TWO_PI * 5.0f * t);
    } else if (t >= 40.0f) {
      tremor = 0.10f * sinf(TWO_PI * 8.0f * t);
      voluntary = 0.05f * sinf(TWO_PI * 0.5f * t);
    }

    // Same axis mix as make_synthetic.py (gravity on Y, forearm sensor)
    s.ax = 0.8f * tremor + voluntary + kAccNoiseG * gauss();
    s.ay = -1.0f + 0.2f * tremor + kAccNoiseG * gauss();
    s.az = 0.5f * tremor + kAccNoiseG * gauss();
    s.gx = 200.0f * tremor + kGyroNoiseDps * gauss();
    s.gy = kGyroNoiseDps * gauss();
    s.gz = 100.0f * tremor + kGyroNoiseDps * gauss();
  }

 private:
  static constexpr float kAccNoiseG = 0.004f;   // like MPU-6050 accel noise
  static constexpr float kGyroNoiseDps = 0.3f;  // like MPU-6050 gyro noise

  // Gaussian (bell-curve) noise, mean 0, standard deviation 1 (Box-Muller method)
  static float gauss() {
    float u1 = (esp_random() + 1.0f) / 4294967297.0f;  // in (0, 1], never 0
    float u2 = esp_random() / 4294967296.0f;           // in [0, 1)
    return sqrtf(-2.0f * logf(u1)) * cosf(TWO_PI * u2);
  }
};