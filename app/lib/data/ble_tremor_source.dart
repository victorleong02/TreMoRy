import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/device_status.dart';
import '../models/phase_result.dart';
import '../models/tremor_result.dart';
import 'ble_ids.dart';
import 'tremor_source.dart';

/// The real TreMoRy device over Bluetooth LE (docs/ble_protocol.md version 1).
/// Same interface as MockTremorSource, so the screens do not know the difference.
///
/// Call open() once after connecting. The connect screen owns the connection:
/// dispose() only stops listening, it does not disconnect.
class BleTremorSource implements TremorSource {
  final BluetoothDevice device;
  BleTremorSource(this.device);

  final _results = StreamController<TremorResult>.broadcast();
  final _status = StreamController<DeviceStatus>.broadcast();
  final _errors = StreamController<DeviceError>.broadcast();
  final _phases = StreamController<PhaseResult>.broadcast();
  final List<StreamSubscription> _subs = [];

  late BluetoothCharacteristic _command;
  DeviceStatus _current = DeviceStatus.idle;

  @override
  Stream<TremorResult> get results => _results.stream;
  @override
  Stream<DeviceStatus> get status => _status.stream;
  @override
  Stream<DeviceError> get errors => _errors.stream;
  @override
  Stream<PhaseResult> get phaseResults => _phases.stream;
  @override
  DeviceStatus get currentStatus => _current;

  /// Find the characteristics, switch on notifications, read the current state.
  Future<void> open() async {
    // Messages are up to 60 bytes. With the default MTU (23) they would be cut off.
    if (device.mtuNow < 64) await device.requestMtu(247);

    final services = await device.discoverServices();
    final service = services.firstWhere(
      (s) => s.uuid == Guid(BleIds.service),
      orElse: () => throw Exception('TreMoRy service not found'),
    );
    BluetoothCharacteristic find(String uuid) => service.characteristics.firstWhere(
          (c) => c.uuid == Guid(uuid),
          orElse: () => throw Exception('Characteristic $uuid not found'),
        );

    _command = find(BleIds.command);
    final status = find(BleIds.status);

    // Every message arrives as one notification of plain text (R, S, E or H)
    for (final c in [find(BleIds.live), status, find(BleIds.testResult)]) {
      _subs.add(c.onValueReceived.listen((bytes) => _handle(utf8.decode(bytes))));
      await c.setNotifyValue(true);
    }

    // Current state, e.g. "S,IDLE". The reply arrives through the listener above.
    await status.read();

    // Connection lost: the firmware stops and returns to IDLE (protocol), so the app does too.
    // The Live screen then offers to save what was recorded so far.
    _subs.add(device.connectionState.listen((s) {
      if (s != BluetoothConnectionState.disconnected) return;
      if (_current.state != DeviceState.idle) {
        _current = DeviceStatus.idle;
        _status.add(_current);
      }
      _errors.add(const DeviceError('DISCONNECTED'));
    }));
  }

  @override
  Future<void> startMonitoring() => _send('START_MON');
  @override
  Future<void> startTest() => _send('START_TEST');
  @override
  Future<void> startCupTest() => _send('START_CUP');
  @override
  Future<void> stop() => _send('STOP');

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _results.close();
    _status.close();
    _errors.close();
    _phases.close();
  }

  Future<void> _send(String cmd) async {
    try {
      await _command.write(utf8.encode(cmd));
    } catch (e) {
      debugPrint('BLE: writing $cmd failed: $e');
      _errors.add(const DeviceError('NOT_CONNECTED'));
    }
  }

  /// Route one protocol line to the right stream (same parsers as the mock).
  void _handle(String line) {
    if (line.isEmpty) return;
    try {
      switch (line[0]) {
        case 'R':
          _results.add(TremorResult.fromProtocol(line));
        case 'S':
          _current = DeviceStatus.fromProtocol(line);
          _status.add(_current);
        case 'E':
          _errors.add(DeviceError.fromProtocol(line));
        case 'H':
          _phases.add(PhaseResult.fromProtocol(line));
        default:
          debugPrint('BLE: unknown message "$line"');
      }
    } on FormatException catch (e) {
      // One bad message must never stop the app; the Live screen counts gaps as lost
      debugPrint('BLE: bad message "$line": ${e.message}');
    }
  }
}