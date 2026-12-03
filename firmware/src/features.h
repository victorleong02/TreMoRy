// TreMoRy firmware - tremor features for one window
// Port of tremor.combined_spectrum() + tremor.window_features() in analysis/tremor.py.
#pragma once
#include <Arduino.h>
#include <arduinoFFT.h>
#include <math.h>
#include "config.h"

struct Features {
  float domFreqHz;     // strongest frequency inside 3-12 Hz
  float rmsAccG;       // RMS of band-passed accel, 3 axes combined (g)
  float rmsGyroDps;    // RMS of band-passed gyro, 3 axes combined (deg/s)
  float bandFraction;  // share of movement power inside 3-12 Hz (0 to 1)
  float peakPower;     // power at domFreqHz (arbitrary units, for comparing only)
  float peakConcentration;  // share of band power in the peak bin +/- 2 bins (0 to 1)
  bool tremor;         // detection result
};

// Keeps the last kWindowSamples samples (a ring buffer) and computes the features.
class FeatureWindow {
 public:
  FeatureWindow() : fft_(re_, im_, kNfft, (float)kSampleRateHz) {
    // Periodic Hann window, same formula as tremor.hann_window(): 0.5 - 0.5*cos(2*pi*i/n)
    for (int i = 0; i < kWindowSamples; i++) {
      hann_[i] = 0.5 - 0.5 * cos(2.0 * PI * i / kWindowSamples);
    }
  }

  // Add one sample. The newest overwrites the oldest once the buffer is full.
  void add(const float accRaw[3], const float accBp[3], const float gyroBp[3]) {
    for (int a = 0; a < 3; a++) {
      accRaw_[a][head_] = accRaw[a];
      accBp_[a][head_] = accBp[a];
      gyroBp_[a][head_] = gyroBp[a];
    }
    head_ = (head_ + 1) % kWindowSamples;  // when full, head_ points at the OLDEST sample
  }

  Features compute() {
    Features f;

    // ---- 1. Power spectrum of the RAW accel, summed over the 3 axes ----
    for (int k = 0; k <= kNfft / 2; k++) power_[k] = 0.0;

    for (int a = 0; a < 3; a++) {
      double sum = 0.0;
      for (int i = 0; i < kWindowSamples; i++) sum += accRaw_[a][i];
      const float mean = sum / kWindowSamples;  // removes gravity and sensor offset

      for (int i = 0; i < kNfft; i++) {
        if (i < kWindowSamples) {
          const int idx = (head_ + i) % kWindowSamples;  // i = 0 is the oldest sample
          re_[i] = (accRaw_[a][idx] - mean) * hann_[i];
        } else {
          re_[i] = 0.0f;  // zero-padding 400 -> 512
        }
        im_[i] = 0.0f;
      }
      fft_.compute(FFTDirection::Forward);

      for (int k = 0; k <= kNfft / 2; k++) {  // bins 0..256, like np.fft.rfft
        power_[k] += (double)re_[k] * re_[k] + (double)im_[k] * im_[k];
      }
    }

    // ---- 2. Band power, total power, dominant frequency ----
    const float binHz = (float)kSampleRateHz / kNfft;  // 0.195 Hz per bin
    double bandPower = 0.0;
    double totalPower = 0.0;
    double peak = -1.0;
    int peakBin = 0;
    int bandFirst = -1;  // first and last FFT bin inside 3-12 Hz
    int bandLast = -1;
    for (int k = 0; k <= kNfft / 2; k++) {
      const float fHz = k * binHz;
      if (fHz >= kTotalLowHz) totalPower += power_[k];
      if (fHz >= kBandLowHz && fHz <= kBandHighHz) {
        if (bandFirst < 0) bandFirst = k;
        bandLast = k;
        bandPower += power_[k];
        if (power_[k] > peak) {  // '>' keeps the FIRST maximum, like np.argmax
          peak = power_[k];
          peakBin = k;
        }
      }
    }
    f.domFreqHz = peakBin * binHz;
    f.peakPower = peak;
    f.bandFraction = totalPower > 0.0 ? bandPower / totalPower : 0.0f;

    // ---- 2b. Peak concentration: band power in the peak bin +/- kPeakHalfWidthBins ----
    // Rhythmic tremor = one narrow peak (high); jerky movement, physiological tremor and
    // noise spread over many peaks (low). Kept inside the band at the edges, like tremor.py.
    const int lo = (peakBin - kPeakHalfWidthBins > bandFirst) ? peakBin - kPeakHalfWidthBins : bandFirst;
    const int hi = (peakBin + kPeakHalfWidthBins < bandLast) ? peakBin + kPeakHalfWidthBins : bandLast;
    double peakArea = 0.0;
    for (int k = lo; k <= hi; k++) peakArea += power_[k];
    f.peakConcentration = bandPower > 0.0 ? peakArea / bandPower : 0.0f;

    // ---- 3. RMS of the band-passed signals (vector magnitude over 3 axes) ----
    double sumAcc = 0.0;
    double sumGyro = 0.0;
    for (int a = 0; a < 3; a++) {
      for (int i = 0; i < kWindowSamples; i++) {
        sumAcc += (double)accBp_[a][i] * accBp_[a][i];
        sumGyro += (double)gyroBp_[a][i] * gyroBp_[a][i];
      }
    }
    f.rmsAccG = sqrt(sumAcc / kWindowSamples);
    f.rmsGyroDps = sqrt(sumGyro / kWindowSamples);

    // ---- 4. Detection (A2 rule, same as tremor.is_tremor) ----
    f.tremor = f.bandFraction >= kDetectMinFraction && f.rmsAccG >= kDetectMinRmsG &&
               f.peakConcentration >= kDetectMinConcentration;
    return f;
  }

 private:
  float accRaw_[3][kWindowSamples];  // for the spectrum
  float accBp_[3][kWindowSamples];   // for RMS accel
  float gyroBp_[3][kWindowSamples];  // for RMS gyro
  int head_ = 0;

  float hann_[kWindowSamples];
  float re_[kNfft];
  float im_[kNfft];
  double power_[kNfft / 2 + 1];
  ArduinoFFT<float> fft_;
};