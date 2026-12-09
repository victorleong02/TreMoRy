// TreMoRy firmware - F5/F7: test mode (standardised posture-hold assessment)
// GOTO_REST 5 s -> REST 30 s -> GOTO_FLEX 5 s -> HOLD_FLEX 30 s -> GOTO_EXT 5 s -> HOLD_EXT 30 s -> DONE
// (docs/ble_protocol.md version 2, sections 6, 7 and 9; timings from the clinic, 9 Dec 2026)
// GOTO steps = 5 s "get ready" countdown. Beeps: 2 short = get ready, 1 long = measuring starts,
// 3 = test done. The first kTestDiscardS seconds of every measured phase are not analysed.
// Time is counted in samples (100 per second): the test runs on the same clock as the data.
#pragma once
#include <Arduino.h>
#include <math.h>
#include "config.h"
#include "features.h"
#include "ble_link.h"
#include "buzzer.h"

enum class TestStep { GotoRest, Rest, GotoFlex, HoldFlex, GotoExt, HoldExt };
enum class TestEvent { None, Finished, PostureTimeout };

// Averages the 0.5 s feature windows of one phase into an "H" message
class PhaseStats {
 public:
  void reset() {
    n_ = 0;
    sumFreq_ = sumRms_ = sumRms2_ = sumPeak_ = 0.0;
  }

  void add(const Features &f) {
    n_++;
    sumFreq_ += f.domFreqHz;
    sumRms_ += f.rmsAccG;
    sumRms2_ += (double)f.rmsAccG * f.rmsAccG;
    sumPeak_ += f.peakPower;
  }

  int windows() const { return n_; }

  // H,<phase>,<mean_freq_hz>,<rms_acc_mg>,<peak_power>,<stability_pct>,<valid_s>
  void format(char *buf, size_t size, const char *phase, float validS) const {
    if (n_ == 0) {
      snprintf(buf, size, "H,%s,0.00,0.0,0.0,0.0,0.0", phase);
      return;
    }
    const double meanFreq = sumFreq_ / n_;
    const double meanRms = sumRms_ / n_;
    const double meanPeak = sumPeak_ / n_;
    double var = sumRms2_ / n_ - meanRms * meanRms;  // population variance (numpy std default)
    if (var < 0) var = 0;                             // rounding can make it a tiny bit negative
    const double stabilityPct = (meanRms > 0) ? 100.0 * sqrt(var) / meanRms : 0.0;
    snprintf(buf, size, "H,%s,%.2f,%.1f,%.1f,%.1f,%.1f", phase, meanFreq, meanRms * 1000.0,
             meanPeak, stabilityPct, validS);
  }

 private:
  int n_ = 0;
  double sumFreq_ = 0, sumRms_ = 0, sumRms2_ = 0, sumPeak_ = 0;
};

class TestRun {
 public:
  TestRun(BleLink &ble, Buzzer &buzzer) : ble_(ble), buzzer_(buzzer) {}

  bool active() const { return active_; }
  // For the OLED: current step name ("" when no test is running) and its countdown
  const char *stepLabel() const { return active_ ? stepName() : ""; }
  uint32_t secondsLeft() const { return secondsLeft_; }

  // START_TEST arrived at sample n: begin with the 5 s get-ready countdown
  void start(uint32_t n) {
    active_ = true;
    Serial.println("# test started");
    enterStep(TestStep::GotoRest, n);
  }

  // STOP, phone disconnected, or sensor lost
  void abort() {
    if (active_) Serial.println("# test aborted");
    active_ = false;
  }

  // Call once per sample while testing. Acts once per second.
  TestEvent tick(uint32_t n) {
    if (!active_) return TestEvent::None;
    const uint32_t elapsed = n - stepStartN_;
    if (elapsed == 0 || elapsed % kSampleRateHz != 0) return TestEvent::None;
    const uint32_t secs = elapsed / kSampleRateHz;

    // GOTO steps: 5 s get-ready countdown. GOTO_REST then starts the rest phase straight away;
    // GOTO_FLEX / GOTO_EXT wait (showing 0) until the posture is reached.
    if (isGoto()) {
      if (secs < kTestMoveS) {
        sendStatus(kTestMoveS - secs);
      } else if (step_ == TestStep::GotoRest || postureReached()) {
        enterStep(measuredStepAfter(step_), n);
      } else if (secs >= kTestPostureTimeoutS) {
        active_ = false;
        Serial.println("# test: posture not reached in time");
        return TestEvent::PostureTimeout;
      } else {
        sendStatus(0);
      }
      return TestEvent::None;
    }

    // REST, HOLD_FLEX, HOLD_EXT: count down, then send the phase result
    const uint32_t length = stepLengthS();
    if (secs < length) {
      sendStatus(length - secs);
      return TestEvent::None;
    }
    sendPhaseResult();
    if (step_ == TestStep::Rest) {
      enterStep(TestStep::GotoFlex, n);
    } else if (step_ == TestStep::HoldFlex) {
      enterStep(TestStep::GotoExt, n);
    } else {
      ble_.setStatus("S,TEST,DONE,0");
      Serial.println("# S,TEST,DONE,0");
      buzzer_.play(BeepPattern::Triple);
      active_ = false;
      return TestEvent::Finished;
    }
    return TestEvent::None;
  }

  // Call with every new 0.5 s feature window (windowEndN = sample number the window ends on).
  // Only windows lying completely inside the analysed part of REST / HOLD are used.
  void addFeatures(const Features &f, uint32_t windowEndN) {
    if (!active_ || isGoto()) return;
    const uint32_t windowStartN = windowEndN - (kWindowSamples - 1);
    if (windowStartN < analysisStartN_) return;  // window still contains settling or movement
    stats_.add(f);
  }

 private:
  BleLink &ble_;
  Buzzer &buzzer_;
  PhaseStats stats_;
  bool active_ = false;
  TestStep step_ = TestStep::GotoRest;
  uint32_t stepStartN_ = 0;      // sample number when the current step began
  uint32_t analysisStartN_ = 0;  // first sample used for the phase result
  uint32_t secondsLeft_ = 0;     // last countdown sent (shown on the OLED)

  bool isGoto() const {
    return step_ == TestStep::GotoRest || step_ == TestStep::GotoFlex ||
           step_ == TestStep::GotoExt;
  }

  // The measured step that follows each get-ready step
  static TestStep measuredStepAfter(TestStep gotoStep) {
    switch (gotoStep) {
      case TestStep::GotoRest: return TestStep::Rest;
      case TestStep::GotoFlex: return TestStep::HoldFlex;
      default:                 return TestStep::HoldExt;
    }
  }

  uint32_t stepLengthS() const { return (step_ == TestStep::Rest) ? kTestRestS : kTestHoldS; }

  const char *stepName() const {
    switch (step_) {
      case TestStep::GotoRest: return "GOTO_REST";
      case TestStep::Rest:     return "REST";
      case TestStep::GotoFlex: return "GOTO_FLEX";
      case TestStep::HoldFlex: return "HOLD_FLEX";
      case TestStep::GotoExt:  return "GOTO_EXT";
      default:                 return "HOLD_EXT";
    }
  }

  // F6 TODO: real tilt check from the accelerometer (needs the clinic's joint + angles)
  bool postureReached() const { return !kStubPostureNeverReached; }

  void enterStep(TestStep step, uint32_t n) {
    step_ = step;
    stepStartN_ = n;
    stats_.reset();
    analysisStartN_ = n + kTestDiscardS * kSampleRateHz;  // used by REST and the holds
    sendStatus(isGoto() ? kTestMoveS : stepLengthS());
    // 2 short beeps = get ready, 1 long beep = measuring starts
    buzzer_.play(isGoto() ? BeepPattern::Double : BeepPattern::Long);
  }

  void sendStatus(uint32_t secondsLeft) {
    secondsLeft_ = secondsLeft;
    char msg[40];
    snprintf(msg, sizeof(msg), "S,TEST,%s,%lu", stepName(), (unsigned long)secondsLeft);
    ble_.setStatus(msg);
    Serial.printf("# %s\n", msg);
  }

  void sendPhaseResult() {
    const char *phase = (step_ == TestStep::Rest) ? "REST"
                        : (step_ == TestStep::HoldFlex) ? "FLEX" : "EXT";
    const float validS = (float)(stepLengthS() - kTestDiscardS);  // 30 - 2 = 28 s
    char msg[64];
    stats_.format(msg, sizeof(msg), phase, validS);
    ble_.sendTestResult(msg);
    Serial.printf("# %s  (%d windows)\n", msg, stats_.windows());
  }
};