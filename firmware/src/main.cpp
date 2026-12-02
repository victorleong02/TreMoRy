// TreMoRy firmware - Step 1: "alive" test + I2C pin scanner
// Goal: find which pins the onboard OLED uses (address 0x3C),
// and later confirm the MPU sensor (0x68 / 0x69) and its WHO_AM_I.

#include <Arduino.h>
#include <Wire.h>

// Pin pairs to try as (SDA, SCL). Flash pins 6-11 are never tried.
// 21/22 are not on this board's headers but could be wired to the OLED inside.
struct PinPair {
  int sda;
  int scl;
  const char *name;
};
const PinPair kPairs[] = {
    {13, 14, "sensor bus"},  // MPU sensors (decided 2 Dec 2026)
    {5, 4, "OLED bus"},      // onboard display (confirmed by scan)
};
const int kNumPairs = sizeof(kPairs) / sizeof(kPairs[0]);

// Many OLED boards hold the display in reset until GPIO16 goes HIGH
const int kOledResetPin = 16;

const char *describe(uint8_t addr) {
  switch (addr) {
    case 0x3C:
    case 0x3D: return "OLED display (SSD1306)";
    case 0x68: return "MPU sensor, AD0 = GND (forearm)";
    case 0x69: return "MPU sensor, AD0 = 3V3 (finger)";
    default:   return "unknown device";
  }
}

// Read one register. Returns true if the device answered.
bool readRegister(uint8_t addr, uint8_t reg, uint8_t &value) {
  Wire.beginTransmission(addr);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return false;  // false = keep the bus (repeated start)
  if (Wire.requestFrom(addr, (uint8_t)1) != 1) return false;
  value = Wire.read();
  return true;
}

void checkWhoAmI(uint8_t addr) {
  uint8_t id;
  if (!readRegister(addr, 0x75, id)) {  // 0x75 = WHO_AM_I
    Serial.println("      WHO_AM_I read failed");
    return;
  }
  Serial.printf("      WHO_AM_I = 0x%02X -> ", id);
  if (id == 0x68)      Serial.println("MPU-6050");
  else if (id == 0x70) Serial.println("MPU-6500");
  else                 Serial.println("unexpected value (check the module)");
}

void scanPair(const PinPair &p) {
  Serial.printf("%-10s SDA=%2d SCL=%2d : ", p.name, p.sda, p.scl);
  Wire.begin(p.sda, p.scl, 100000);  // 100 kHz, same speed as the final design
  Wire.setTimeOut(20);               // ms; stops a dead bus from hanging the scan

  int found = 0;
  for (uint8_t addr = 1; addr < 127; addr++) {
    Wire.beginTransmission(addr);
    if (Wire.endTransmission() == 0) {  // 0 = a device acknowledged
      if (found == 0) Serial.println();
      Serial.printf("    found 0x%02X  %s\n", addr, describe(addr));
      if (addr == 0x68 || addr == 0x69) checkWhoAmI(addr);
      found++;
    }
  }
  if (found == 0) Serial.println("nothing");
  Wire.end();  // release the pins before trying the next pair
}

void setup() {
  Serial.begin(115200);
  delay(1000);  // give the serial monitor time to connect

  Serial.println();
  Serial.println("=== TreMoRy is alive ===");
  Serial.printf("Chip: %s rev %d, %d cores, %d MHz\n", ESP.getChipModel(),
                ESP.getChipRevision(), ESP.getChipCores(), ESP.getCpuFreqMHz());
  Serial.printf("MAC : %012llX\n", ESP.getEfuseMac());

  // Release the OLED from reset (harmless if this board doesn't need it)
  pinMode(kOledResetPin, OUTPUT);
  digitalWrite(kOledResetPin, LOW);
  delay(50);
  digitalWrite(kOledResetPin, HIGH);
  delay(50);
}

void loop() {
  Serial.println();
  Serial.println("--- I2C scan ---");
  for (int i = 0; i < kNumPairs; i++) scanPair(kPairs[i]);
  Serial.println("--- done, next scan in 5 s ---");
  delay(5000);  // fine here: this test sketch does no sampling
}