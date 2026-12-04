// TreMoRy firmware - F6 groundwork: forearm tilt from gravity
// The accelerometer measures gravity (1 g) plus movement. Averaged over 1 s, tremor (3-12 Hz)
// and small movements cancel out and only gravity is left: that shows which way the sensor points.
//   pitch = angle of the sensor's X axis above horizontal (+90 = X points straight up)
//   roll  = rotation around the X axis (0 = Z axis up, chip facing the ceiling)
#pragma once
#include <Arduino.h>
#include <math.h>
#include "config.h"

struct Tilt {
  float gx = 0, gy = 0, gz = 0;  // averaged acceleration in g (mostly gravity)
  float pitchDeg = 0;
  float rollDeg = 0;
};

class TiltMeter {
 public:
  // Add one raw accelerometer sample (g). Returns true when a new 1 s average is ready.
  bool add(float ax, float ay, float az) {
    sx_ += ax;
    sy_ += ay;
    sz_ += az;
    if (++n_ < kTiltSamples) return false;

    last_.gx = sx_ / n_;
    last_.gy = sy_ / n_;
    last_.gz = sz_ / n_;
    const float rad2deg = 180.0f / PI;
    last_.pitchDeg =
        atan2f(last_.gx, sqrtf(last_.gy * last_.gy + last_.gz * last_.gz)) * rad2deg;
    last_.rollDeg = atan2f(last_.gy, last_.gz) * rad2deg;

    sx_ = sy_ = sz_ = 0;
    n_ = 0;
    return true;
  }

  const Tilt &last() const { return last_; }

 private:
  double sx_ = 0, sy_ = 0, sz_ = 0;
  int n_ = 0;
  Tilt last_;
};