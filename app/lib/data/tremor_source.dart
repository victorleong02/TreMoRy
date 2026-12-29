import '../models/device_status.dart';
import '../models/phase_result.dart';
import '../models/tremor_result.dart';

/// Anything that behaves like a TreMoRy device: the mock now, BLE later.
/// Mirrors docs/ble_protocol.md: one stream per message type, one method per command.
abstract class TremorSource {
  Stream<TremorResult> get results;      // LIVE: R messages
  Stream<DeviceStatus> get status;       // STATUS: S messages
  Stream<DeviceError> get errors;        // STATUS: E messages
  Stream<PhaseResult> get phaseResults;  // TEST_RESULT: H messages
  DeviceStatus get currentStatus;        // latest S message (like reading STATUS)

  Future<void> startMonitoring();        // START_MON
  Future<void> startTest();              // START_TEST
  Future<void> startCupTest();           // START_CUP
  Future<void> stop();                   // STOP
  void dispose();
}