// TreMoRy firmware - Bluetooth Low Energy link (NimBLE)
// Follows docs/ble_protocol.md version 1. One phone at a time.
#pragma once
#include <Arduino.h>
#include <NimBLEDevice.h>
#include <esp_mac.h>
#include <string>
#include "config.h"

// Commands from the phone (plus one event: the phone disconnected)
enum class Command : uint8_t { StartMon, StartTest, StartCup, Stop, Beep, Unknown, Disconnected };

namespace uuid {
constexpr const char *kService    = "b6f20001-3c8a-4e5d-9f17-2a4c6e8d0b31";
constexpr const char *kLive       = "b6f20002-3c8a-4e5d-9f17-2a4c6e8d0b31";
constexpr const char *kTestResult = "b6f20003-3c8a-4e5d-9f17-2a4c6e8d0b31";
constexpr const char *kStatus     = "b6f20004-3c8a-4e5d-9f17-2a4c6e8d0b31";
constexpr const char *kCommand    = "b6f20005-3c8a-4e5d-9f17-2a4c6e8d0b31";
constexpr const char *kInfo       = "b6f20006-3c8a-4e5d-9f17-2a4c6e8d0b31";
}  // namespace uuid

class BleLink : public NimBLEServerCallbacks, public NimBLECharacteristicCallbacks {
 public:
  // Start BLE: create the service + 5 characteristics, start advertising.
  void begin(const char *infoMessage) {
    commands_ = xQueueCreate(8, sizeof(Command));

    // Name = "TreMoRy-" + last 4 hex digits of the Bluetooth MAC address
    uint8_t mac[6];
    esp_read_mac(mac, ESP_MAC_BT);
    snprintf(name_, sizeof(name_), "TreMoRy-%02X%02X", mac[4], mac[5]);

    NimBLEDevice::init(name_);
    NimBLEDevice::setMTU(247);  // preferred MTU; the phone asks for >= 64

    NimBLEServer *server = NimBLEDevice::createServer();
    server->setCallbacks(this);

    NimBLEService *service = server->createService(uuid::kService);
    live_ = service->createCharacteristic(uuid::kLive, NIMBLE_PROPERTY::NOTIFY);
    testResult_ = service->createCharacteristic(uuid::kTestResult,
                                                NIMBLE_PROPERTY::NOTIFY | NIMBLE_PROPERTY::READ);
    status_ = service->createCharacteristic(uuid::kStatus,
                                            NIMBLE_PROPERTY::NOTIFY | NIMBLE_PROPERTY::READ);
    NimBLECharacteristic *command =
        service->createCharacteristic(uuid::kCommand, NIMBLE_PROPERTY::WRITE);
    command->setCallbacks(this);
    NimBLECharacteristic *info = service->createCharacteristic(uuid::kInfo, NIMBLE_PROPERTY::READ);

    setText(info, infoMessage);
    setText(status_, "S,IDLE");
    service->start();

    NimBLEAdvertising *adv = NimBLEDevice::getAdvertising();
    adv->setName(name_);  // name only: name + 128-bit UUID would not fit in 31 bytes
    adv->start();
    Serial.printf("# BLE advertising as %s\n", name_);
  }

  // Called by the processing task: next command from the phone, if any (never waits)
  bool nextCommand(Command &cmd) { return xQueueReceive(commands_, &cmd, 0) == pdTRUE; }

  // LIVE: one "R,..." message
  void sendLive(const char *msg) { notifyText(live_, msg); }

    // TEST_RESULT: one "H,..." message. Also stored, so a phone can READ the latest result.
  void sendTestResult(const char *msg) {
    setText(testResult_, msg);
    testResult_->notify();
  }

  // STATUS: a new state ("S,..."). Also stored, so a phone that READS status gets it.
  void setStatus(const char *msg) {
    setText(status_, msg);
    status_->notify();
  }

  // STATUS: an error ("E,<code>"). Notified only; the stored value stays the last "S,..."
  void sendError(const char *code) {
    char msg[32];
    snprintf(msg, sizeof(msg), "E,%s", code);
    notifyText(status_, msg);
    Serial.printf("# error sent: %s\n", msg);
  }

  const char *name() const { return name_; }
    bool isConnected() const { return connected_; }  // read by the processing task for the OLED

  // ---- NimBLE callbacks (these run in the Bluetooth task on core 0) ----
  void onConnect(NimBLEServer *, NimBLEConnInfo &info) override {
    connected_ = true;
    Serial.printf("# phone connected (%s)\n", info.getAddress().toString().c_str());
  }

  void onDisconnect(NimBLEServer *, NimBLEConnInfo &, int reason) override {
    connected_ = false;
    Serial.printf("# phone disconnected (reason %d)\n", reason);
    post(Command::Disconnected);       // protocol: stop and return to IDLE
    NimBLEDevice::startAdvertising();  // so the phone can connect again
  }

  void onMTUChange(uint16_t mtu, NimBLEConnInfo &) override {
    Serial.printf("# MTU is now %u\n", mtu);
  }

  void onWrite(NimBLECharacteristic *chr, NimBLEConnInfo &) override {
    NimBLEAttValue value = chr->getValue();
    std::string text(reinterpret_cast<const char *>(value.data()), value.length());
    while (!text.empty() && isspace((unsigned char)text.back())) text.pop_back();  // drop \r\n

    Command cmd = Command::Unknown;
    if (text == "START_MON") cmd = Command::StartMon;
    else if (text == "START_TEST") cmd = Command::StartTest;
    else if (text == "START_CUP") cmd = Command::StartCup;
    else if (text == "STOP") cmd = Command::Stop;
    else if (text == "BEEP") cmd = Command::Beep;

    Serial.printf("# command received: \"%s\"\n", text.c_str());
    post(cmd);
  }

 private:
  void post(Command cmd) { xQueueSend(commands_, &cmd, 0); }

  static void setText(NimBLECharacteristic *chr, const char *text) {
    chr->setValue(reinterpret_cast<const uint8_t *>(text), strlen(text));
  }

  static void notifyText(NimBLECharacteristic *chr, const char *text) {
    chr->notify(reinterpret_cast<const uint8_t *>(text), strlen(text));
  }

  QueueHandle_t commands_ = nullptr;
  char name_[16] = "";
  volatile bool connected_ = false;  // written by the Bluetooth task, read by the processing task
  NimBLECharacteristic *live_ = nullptr;
  NimBLECharacteristic *testResult_ = nullptr;  // used in step 5 (test mode)
  NimBLECharacteristic *status_ = nullptr;
};