/// Names and UUIDs from docs/ble_protocol.md (version 1).
/// Must stay identical to firmware/src/ble_link.h.
class BleIds {
  static const namePrefix = 'TreMoRy-';  // advertised name is TreMoRy-XXXX
  static const protocolVersion = '1';

  static const service    = 'b6f20001-3c8a-4e5d-9f17-2a4c6e8d0b31';
  static const live       = 'b6f20002-3c8a-4e5d-9f17-2a4c6e8d0b31';  // notify: R
  static const testResult = 'b6f20003-3c8a-4e5d-9f17-2a4c6e8d0b31';  // notify/read: H
  static const status     = 'b6f20004-3c8a-4e5d-9f17-2a4c6e8d0b31';  // notify/read: S, E
  static const command    = 'b6f20005-3c8a-4e5d-9f17-2a4c6e8d0b31';  // write
  static const info       = 'b6f20006-3c8a-4e5d-9f17-2a4c6e8d0b31';  // read: I
}