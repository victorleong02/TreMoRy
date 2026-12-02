// TreMoRy firmware - MPU-6050 / MPU-6500 driver, register level on Wire1 (sensor bus IO13/IO14)
// Not the Adafruit library: it rejects the MPU-6500 (WHO_AM_I 0x70), and cheap "6050" boards
// are often 6500s. Data registers 0x3B-0x48 are the same on both chips.
#pragma once
#include <Arduino.h>
#include <Wire.h>
#include "config.h"
#include "sim_sensor.h"  // ImuSample

enum class SensorType { None, Sim, Mpu6050, Mpu6500 };

// Name used in the BLE INFO message (docs/ble_protocol.md section 8)
inline const char *sensorName(SensorType t) {
  switch (t) {
    case SensorType::Sim:     return "SIM";
    case SensorType::Mpu6050: return "MPU6050";
    case SensorType::Mpu6500: return "MPU6500";
    default:                  return "NONE";
  }
}

class Mpu {
 public:
  // Finds and configures the sensor. Returns None if it is missing or not recognised.
  SensorType begin(uint8_t address) {
    addr_ = address;
    Wire1.begin(kSensorSda, kSensorScl, kSensorI2cHz);
    Wire1.setTimeOut(kSensorI2cTimeoutMs);

    // 1. Does anything answer at this address?
    Wire1.beginTransmission(addr_);
    if (Wire1.endTransmission() != 0) {
      Serial.printf("# sensor: nothing answers at 0x%02X (SDA %d, SCL %d)\n", addr_, kSensorSda,
                    kSensorScl);
      return SensorType::None;
    }

    // 2. Which chip is it?
    if (!readRegs(kRegWhoAmI, &whoAmI_, 1)) return SensorType::None;
    SensorType type;
    if (whoAmI_ == 0x68) {
      type = SensorType::Mpu6050;
    } else if (whoAmI_ == 0x70) {
      type = SensorType::Mpu6500;
    } else {
      Serial.printf("# sensor: unexpected WHO_AM_I 0x%02X (expected 0x68 or 0x70)\n", whoAmI_);
      return SensorType::None;
    }

    // 3. Configure
    writeReg(kRegPwrMgmt1, 0x80);  // reset all registers
    delay(100);
    writeReg(kRegPwrMgmt1, 0x01);  // wake up, clock = gyro PLL (more stable than internal 8 MHz)
    delay(10);
    writeReg(kRegSmplrtDiv, 9);        // 1 kHz / (1 + 9) = 100 Hz internal rate
    writeReg(kRegConfig, 0x03);        // DLPF_CFG 3: gyro ~42 Hz (6500: 41 Hz)
    writeReg(kRegGyroConfig, 0x08);    // +/-500 deg/s
    writeReg(kRegAccelConfig, 0x08);   // +/-4 g
    if (type == SensorType::Mpu6500) {
      writeReg(kRegAccelConfig2, 0x03);  // 6500 only: accel low-pass 44.8 Hz
    }                                    // (on the 6050, CONFIG sets accel ~44 Hz too)
    delay(50);  // let the internal filters settle

    // 4. Read one setting back to prove the writes worked
    uint8_t check = 0;
    if (!readRegs(kRegAccelConfig, &check, 1) || (check & 0x18) != 0x08) {
      Serial.printf("# sensor: config read-back failed (ACCEL_CONFIG = 0x%02X)\n", check);
      return SensorType::None;
    }
    return type;
  }

  // One burst read of accel + temperature + gyro (14 bytes). false = I2C error.
  bool read(ImuSample &s) {
    uint8_t b[14];
    if (!readRegs(kRegAccelXoutH, b, sizeof(b))) return false;
    s.ax = toInt16(b[0], b[1]) / kAccLsbPerG;
    s.ay = toInt16(b[2], b[3]) / kAccLsbPerG;
    s.az = toInt16(b[4], b[5]) / kAccLsbPerG;
    // b[6], b[7] = temperature (not used)
    s.gx = toInt16(b[8], b[9]) / kGyroLsbPerDps;
    s.gy = toInt16(b[10], b[11]) / kGyroLsbPerDps;
    s.gz = toInt16(b[12], b[13]) / kGyroLsbPerDps;
    return true;
  }

  uint8_t whoAmI() const { return whoAmI_; }

 private:
  // Register addresses (MPU-6050 / MPU-6500 register maps)
  static constexpr uint8_t kRegSmplrtDiv = 0x19;
  static constexpr uint8_t kRegConfig = 0x1A;
  static constexpr uint8_t kRegGyroConfig = 0x1B;
  static constexpr uint8_t kRegAccelConfig = 0x1C;
  static constexpr uint8_t kRegAccelConfig2 = 0x1D;  // MPU-6500 only
  static constexpr uint8_t kRegAccelXoutH = 0x3B;    // first of 14 data bytes
  static constexpr uint8_t kRegPwrMgmt1 = 0x6B;
  static constexpr uint8_t kRegWhoAmI = 0x75;

  static constexpr float kAccLsbPerG = 8192.0f;   // +/-4 g range
  static constexpr float kGyroLsbPerDps = 65.5f;  // +/-500 deg/s range

  uint8_t addr_ = 0x68;
  uint8_t whoAmI_ = 0;

  // Sensor sends high byte first; combine into a signed 16-bit number
  static int16_t toInt16(uint8_t hi, uint8_t lo) { return (int16_t)((hi << 8) | lo); }

  bool writeReg(uint8_t reg, uint8_t value) {
    Wire1.beginTransmission(addr_);
    Wire1.write(reg);
    Wire1.write(value);
    return Wire1.endTransmission() == 0;
  }

  // Write the register number, then read len bytes (repeated start, no stop in between)
  bool readRegs(uint8_t reg, uint8_t *buf, size_t len) {
    Wire1.beginTransmission(addr_);
    Wire1.write(reg);
    if (Wire1.endTransmission(false) != 0) return false;
    if (Wire1.requestFrom(addr_, len, true) != len) return false;
    for (size_t i = 0; i < len; i++) buf[i] = Wire1.read();
    return true;
  }
};