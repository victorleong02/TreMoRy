// TreMoRy firmware - 3-12 Hz Butterworth band-pass, order 2 (= two biquad sections)
// Coefficients copied from analysis/tremor.py:
//   signal.butter(2, [3, 12], btype="bandpass", fs=100, output="sos")
// If FS_HZ, BAND_LOW_HZ, BAND_HIGH_HZ or FILTER_ORDER change in tremor.py, regenerate these.
#pragma once

// One second-order section ("biquad"), Direct Form II Transposed:
//   y  = b0*x + s1
//   s1 = b1*x - a1*y + s2
//   s2 = b2*x - a2*y
// s1 and s2 are the filter's memory of previous samples.
class Biquad {
 public:
  Biquad(float b0, float b1, float b2, float a1, float a2)
      : b0_(b0), b1_(b1), b2_(b2), a1_(a1), a2_(a2) {}

  float process(float x) {
    float y = b0_ * x + s1_;
    s1_ = b1_ * x - a1_ * y + s2_;
    s2_ = b2_ * x - a2_ * y;
    return y;
  }

 private:
  float b0_, b1_, b2_, a1_, a2_;  // a0 is always 1
  float s1_ = 0.0f;               // memory starts at zero, same as scipy's sosfilt
  float s2_ = 0.0f;
};

// The full band-pass: the signal goes through section 1, then section 2.
class BandPass {
 public:
  float process(float x) { return sec2_.process(sec1_.process(x)); }

 private:
  Biquad sec1_{0.056448462260736f, 0.112896924521473f, 0.056448462260736f,
               -1.214087493270032f, 0.549732564107444f};
  Biquad sec2_{1.0f, -2.0f, 1.0f,
               -1.777898854002052f, 0.819390117060634f};
};