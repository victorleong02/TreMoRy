// TreMoRy firmware - F4 (software part): buzzer cue patterns that never block sampling
// TMB12A05 active buzzer on GPIO25 via an NPN transistor: HIGH = sound, LOW = quiet.
// update() is called once per sample (every 10 ms), so all timings are multiples of 10 ms.
#pragma once
#include <Arduino.h>
#include "config.h"

enum class BeepPattern { Short, Double, Long, Triple };

class Buzzer {
 public:
  void begin(int pin) {
    pin_ = pin;
    pinMode(pin_, OUTPUT);
    digitalWrite(pin_, LOW);
  }

  // Start a pattern (replaces one that is still playing)
  void play(BeepPattern p) {
    const char *name = "";
    switch (p) {
      case BeepPattern::Short:  steps_ = kShort;  count_ = 1; name = "short";  break;
      case BeepPattern::Double: steps_ = kDouble; count_ = 3; name = "double"; break;
      case BeepPattern::Long:   steps_ = kLong;   count_ = 1; name = "long";   break;
      case BeepPattern::Triple: steps_ = kTriple; count_ = 5; name = "triple"; break;
    }
    index_ = 0;
    msLeft_ = steps_[0];
    digitalWrite(pin_, HIGH);
    Serial.printf("# beep: %s\n", name);
  }

  // Call once per sample
  void update() {
    if (steps_ == nullptr) return;  // nothing playing
    msLeft_ -= kStepMs;
    if (msLeft_ > 0) return;
    index_++;
    if (index_ >= count_) {  // pattern finished
      digitalWrite(pin_, LOW);
      steps_ = nullptr;
      return;
    }
    msLeft_ = steps_[index_];
    digitalWrite(pin_, (index_ % 2 == 0) ? HIGH : LOW);  // even entries = on, odd = off
  }

 private:
  static constexpr int kStepMs = 1000 / kSampleRateHz;  // 10 ms
  // Durations in ms, alternating on, off, on, ...
  static constexpr int kShort[] = {150};
  static constexpr int kDouble[] = {150, 150, 150};
  static constexpr int kLong[] = {600};
  static constexpr int kTriple[] = {150, 150, 150, 150, 150};

  int pin_ = -1;
  const int *steps_ = nullptr;
  int count_ = 0;
  int index_ = 0;
  int msLeft_ = 0;
};