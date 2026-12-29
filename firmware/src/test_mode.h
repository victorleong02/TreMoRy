// TreMoRy firmware - F5/F7: the two guided tests (docs/ble_protocol.md version 3)
// Posture test: GOTO_REST 5 s -> REST 30 s -> GOTO_FLEX 5 s -> HOLD_FLEX 30 s
//               -> GOTO_EXT 5 s -> HOLD_EXT 30 s -> DONE          (clinic, 9 Dec 2026)
// Cup test:     GOTO_EMPTY 10 s -> HOLD_EMPTY 30 s -> GOTO_CUP 10 s -> HOLD_CUP 30 s
//               -> GOTO_MOUTH 10 s -> HOLD_MOUTH 30 s -> DONE     (IPPT request, Dec 2026)
// Each test is a table of steps below; the same code runs both.
// GOTO steps = "get ready" countdown. Beeps: 2 short = get ready, 1 long = measuring starts,
// 3 = test done. The first kTestDiscardS seconds of every measured phase are not analysed.
// Time is counted in samples (100 per second): the test runs on the same clock as the data.
#pragma once
#include <Arduino.h>
#include <math.h>
#include "config.h"
#include "features.h"
#include "ble_link.h"
#include "buzzer.h"

enum class TestKind { Posture, Cup };
enum class TestEvent { None, Finished, PostureTimeout };

// One step of a test
struct TestStepInfo {
  const char *name;      // sent to the phone in "S,TEST,<name>,<seconds>"
  uint32_t seconds;      // length of the step
  const char *phase;     // name in the "H" result; nullptr = get-ready step, not measured
  bool waitForPosture;   // get-ready step that ends only when the arm is in position (F6)
};

constexpr int kTestStepCount = 6;  // both tests have 3 get-ready steps + 3 measured phases

constexpr TestStepInfo kPostureSteps[kTestStepCount] = {
    {"GOTO_REST", kTestMoveS, nullptr, false},
    {"REST",      kTestRestS, "REST",  false},
    {"GOTO_FLEX", kTestMoveS, nullptr, true},
    {"HOLD_FLEX", kTestHoldS, "FLEX",  false},
    {"GOTO_EXT",  kTestMoveS, nullptr, true},
    {"HOLD_EXT",  kTestHoldS, "EXT",   false},
};

constexpr TestStepInfo kCupSteps[kTestStepCount] = {
    {"GOTO_EMPTY", kCupMoveS,  nullptr, false},
    {"HOLD_EMPTY", kTestHoldS, "EMPTY", false},  // same arm position, no cup = comparison
    {"GOTO_CUP",   kCupMoveS,  nullptr, false},
    {"HOLD_CUP",   kTestHoldS, "CUP",   false},
    {"GOTO_MOUTH", kCupMoveS,  nullptr, false},
    {"HOLD_MOUTH", kTestHoldS, "MOUTH", false},
};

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
  const char *stepLabel() const { return active_ ? step().name : ""; }
  uint32_t secondsLeft() const { return secondsLeft_; }

  // START_TEST or START_CUP arrived at sample n: begin with the first get-ready countdown
  void start(uint32_t n, TestKind kind) {
    active_ = true;
    steps_ = (kind == TestKind::Cup) ? kCupSteps : kPostureSteps;
    Serial.println(kind == TestKind::Cup ? "# cup test started" : "# test started");
    enterStep(0, n);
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

    if (secs < step().seconds) {  // still counting down
      sendStatus(step().seconds - secs);
      return TestEvent::None;
    }

    // Get-ready time is over. GOTO_FLEX / GOTO_EXT wait (showing 0) until the posture is reached.
    if (step().waitForPosture && !postureReached()) {
      if (secs >= kTestPostureTimeoutS) {
        active_ = false;
        Serial.println("# test: posture not reached in time");
        return TestEvent::PostureTimeout;
      }
      sendStatus(0);
      return TestEvent::None;
    }

    // Step finished: a measured phase sends its result, then the next step begins
    if (isMeasured()) sendPhaseResult();
    if (index_ + 1 < kTestStepCount) {
      enterStep(index_ + 1, n);
      return TestEvent::None;
    }
    ble_.setStatus("S,TEST,DONE,0");
    Serial.println("# S,TEST,DONE,0");
    buzzer_.play(BeepPattern::Triple);
    active_ = false;
    return TestEvent::Finished;
  }

  // Call with every new 0.5 s feature window (windowEndN = sample number the window ends on).
  // Only windows lying completely inside the analysed part of a measured phase are used.
  void addFeatures(const Features &f, uint32_t windowEndN) {
    if (!active_ || !isMeasured()) return;
    const uint32_t windowStartN = windowEndN - (kWindowSamples - 1);
    if (windowStartN < analysisStartN_) return;  // window still contains settling or movement
    stats_.add(f);
  }

 private:
  BleLink &ble_;
  Buzzer &buzzer_;
  PhaseStats stats_;
  bool active_ = false;
  const TestStepInfo *steps_ = kPostureSteps;  // table of the test that is running
  int index_ = 0;                              // current row in that table
  uint32_t stepStartN_ = 0;      // sample number when the current step began
  uint32_t analysisStartN_ = 0;  // first sample used for the phase result
  uint32_t secondsLeft_ = 0;     // last countdown sent (shown on the OLED)

  const TestStepInfo &step() const { return steps_[index_]; }
  bool isMeasured() const { return step().phase != nullptr; }

  // F6 TODO: real tilt check from the accelerometer (needs the clinic's joint + angles)
  bool postureReached() const { return !kStubPostureNeverReached; }

  void enterStep(int index, uint32_t n) {
    index_ = index;
    stepStartN_ = n;
    stats_.reset();
    analysisStartN_ = n + kTestDiscardS * kSampleRateHz;  // used by the measured phases
    sendStatus(step().seconds);
    // 2 short beeps = get ready, 1 long beep = measuring starts
    buzzer_.play(isMeasured() ? BeepPattern::Long : BeepPattern::Double);
  }

  void sendStatus(uint32_t secondsLeft) {
    secondsLeft_ = secondsLeft;
    char msg[40];
    snprintf(msg, sizeof(msg), "S,TEST,%s,%lu", step().name, (unsigned long)secondsLeft);
    ble_.setStatus(msg);
    Serial.printf("# %s\n", msg);
  }

  void sendPhaseResult() {
    const float validS = (float)(step().seconds - kTestDiscardS);  // 30 - 2 = 28 s
    char msg[64];
    stats_.format(msg, sizeof(msg), step().phase, validS);
    ble_.sendTestResult(msg);
    Serial.printf("# %s  (%d windows)\n", msg, stats_.windows());
  }
};