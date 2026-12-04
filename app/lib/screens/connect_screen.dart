import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../data/ble_ids.dart';
import '../data/ble_tremor_source.dart';
import '../data/history_repository.dart';
import '../data/mock_tremor_source.dart';
import 'home_shell.dart';

/// First screen: find the TreMoRy device over Bluetooth and connect to it,
/// or open Demo mode (mock device, no hardware needed).
class ConnectScreen extends StatefulWidget {
  final HistoryRepository history;
  const ConnectScreen({super.key, required this.history});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final List<ScanResult> _found = [];      // TreMoRy devices seen in this scan
  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<bool>? _scanningSub;
  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;

  BluetoothAdapterState _adapter = BluetoothAdapterState.unknown;
  bool _scanning = false;
  bool _searchedOnce = false;
  BluetoothDevice? _connecting;  // device we are connecting to right now
  BluetoothDevice? _device;      // connected device
  String? _info;                 // INFO message, e.g. "I,1,0.5.0,MPU6050,-1"
  String? _message;              // problem to show to the user
  bool _opening = false;         // setting up notifications before showing the tabs

  @override
  void initState() {
    super.initState();
    _adapterSub = FlutterBluePlus.adapterState.listen((s) {
      if (mounted) setState(() => _adapter = s);
    });
    _scanningSub = FlutterBluePlus.isScanning.listen((s) {
      if (mounted) setState(() => _scanning = s);
    });
    // Keep only devices whose advertised name starts with "TreMoRy-"
    _scanSub = FlutterBluePlus.onScanResults.listen((results) {
      if (!mounted) return;
      setState(() {
        for (final r in results) {
          if (!r.advertisementData.advName.startsWith(BleIds.namePrefix)) continue;
          final i = _found.indexWhere((f) => f.device.remoteId == r.device.remoteId);
          if (i >= 0) {
            _found[i] = r;  // update the signal strength
          } else {
            _found.add(r);
          }
        }
      });
    });
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _scanningSub?.cancel();
    _adapterSub?.cancel();
    _connSub?.cancel();
    FlutterBluePlus.stopScan();
    super.dispose();
  }

  // ---------------- Actions ----------------

  /// Scan for 10 s. The first time, Android asks for the "Nearby devices" permission.
  Future<void> _scan() async {
    setState(() {
      _message = null;
      _found.clear();
      _searchedOnce = true;
    });
    if (_adapter != BluetoothAdapterState.on) {
      setState(() => _message = 'Bluetooth is off. Turn it on and try again.');
      return;
    }
    try {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));
    } catch (e) {
      setState(() => _message = 'Could not search for devices: $e\n'
          'If you denied "Nearby devices", allow it in Settings > Apps > tremortrack > Permissions.');
    }
  }

  Future<void> _connect(BluetoothDevice device) async {
    await FlutterBluePlus.stopScan();
    setState(() {
      _connecting = device;
      _message = null;
    });
    try {
      // License.nonprofit: flutter_blue_plus is free for educational use (USM capstone).
      // On Android it also asks for a larger MTU (the firmware accepts up to 247).
      await device.connect(license: License.nonprofit, timeout: const Duration(seconds: 10));
      final info = await _readInfo(device);

      // Notice if the device switches off or goes out of range
      _connSub?.cancel();
      _connSub = device.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected && mounted && _device == device) {
          setState(() {
            _device = null;
            _info = null;
            _message = 'Device disconnected (switched off or out of range).';
          });
        }
      });

      if (!mounted) return;
      setState(() {
        _device = device;
        _info = info;
      });
    } catch (e) {
      try {
        await device.disconnect();
      } catch (_) {}
      if (mounted) setState(() => _message = 'Could not connect: $e');
    } finally {
      if (mounted) setState(() => _connecting = null);
    }
  }

  /// Find the TreMoRy service and read the INFO characteristic.
  Future<String> _readInfo(BluetoothDevice device) async {
    final services = await device.discoverServices();
    final service = services.firstWhere(
      (s) => s.uuid == Guid(BleIds.service),
      orElse: () => throw Exception('TreMoRy service not found on this device'),
    );
    final info = service.characteristics.firstWhere(
      (c) => c.uuid == Guid(BleIds.info),
      orElse: () => throw Exception('INFO characteristic not found'),
    );
    return utf8.decode(await info.read());
  }

  Future<void> _disconnect() async {
    _connSub?.cancel();
    await _device?.disconnect();
    setState(() {
      _device = null;
      _info = null;
    });
  }

    /// Set up the real device and open the Live / Test / History tabs with it.
  Future<void> _openDevice() async {
    final device = _device;
    if (device == null) return;
    setState(() {
      _opening = true;
      _message = null;
    });
    final source = BleTremorSource(device);
    try {
      await source.open();
    } catch (e) {
      source.dispose();
      if (mounted) {
        setState(() {
          _opening = false;
          _message = 'Could not open the device: $e';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _opening = false);
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => HomeShell(source: source, history: widget.history),
    ));
    source.dispose();  // back on this screen: stop listening (the connection stays)
  }
  
  void _openDemo() {
    final source = MockTremorSource();
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => HomeShell(source: source, history: widget.history),
        ))
        .then((_) => source.dispose());  // stop the mock when leaving Demo mode
  }

  // ---------------- Screen ----------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('TremorTrack')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_device != null)
            _connectedCard(theme)
          else ...[
            FilledButton.icon(
              onPressed: (_scanning || _connecting != null) ? null : _scan,
              icon: _scanning
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.bluetooth_searching),
              label: Text(_scanning ? 'Searching...' : 'Find TreMoRy device'),
            ),
            if (_adapter == BluetoothAdapterState.off)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.bluetooth_disabled),
                  title: const Text('Bluetooth is off'),
                  trailing: TextButton(
                    onPressed: () => FlutterBluePlus.turnOn(),
                    child: const Text('Turn on'),
                  ),
                ),
              ),
            if (_searchedOnce && !_scanning && _found.isEmpty && _message == null)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text('No device found. Is it switched on and within a few metres?'),
              ),
            const SizedBox(height: 8),
            for (final r in _found)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.sensors),
                  title: Text(r.advertisementData.advName),
                  subtitle: Text('Signal ${r.rssi} dBm'),
                  trailing: _connecting == r.device
                      ? const SizedBox(
                          width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.chevron_right),
                  onTap: _connecting == null ? () => _connect(r.device) : null,
                ),
              ),
          ],
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(_message!, style: TextStyle(color: theme.colorScheme.error)),
            ),
          const Divider(height: 40),
          OutlinedButton.icon(
            onPressed: _openDemo,
            icon: const Icon(Icons.science_outlined),
            label: const Text('Demo mode (no device)'),
          ),
        ],
      ),
    );
  }

  /// INFO is "I,<protocol>,<firmware>,<sensor>,<battery_mv>" (ble_protocol.md section 8)
  Widget _connectedCard(ThemeData theme) {
    final p = (_info ?? '').split(',');
    final ok = p.length >= 5 && p[0] == 'I';
    final protocolOk = ok && p[1] == BleIds.protocolVersion;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.bluetooth_connected, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(_device!.advName, style: theme.textTheme.titleLarge),
            ]),
            const SizedBox(height: 12),
            if (ok) ...[
              Text('Firmware ${p[2]}'),
              Text('Sensor ${p[3]}'),
              Text('Protocol version ${p[1]}'),
              if (!protocolOk)
                Text('Warning: the app expects protocol ${BleIds.protocolVersion}',
                    style: TextStyle(color: theme.colorScheme.error)),
            ] else
              Text('Unexpected INFO message: $_info'),
            const SizedBox(height: 16),
            Row(children: [
              FilledButton.icon(
                onPressed: _opening ? null : _openDevice,
                icon: const Icon(Icons.play_arrow),
                label: Text(_opening ? 'Opening...' : 'Open'),
              ),
              const SizedBox(width: 12),
              OutlinedButton(onPressed: _disconnect, child: const Text('Disconnect')),
            ]),
          ],
        ),
      ),
    );
  }
}