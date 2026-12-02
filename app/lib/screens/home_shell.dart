import 'dart:async';

import 'package:flutter/material.dart';

import '../data/history_repository.dart';
import '../data/tremor_source.dart';
import '../models/device_status.dart';
import 'history_screen.dart';
import 'live_screen.dart';
import 'test_screen.dart';

/// Bottom tabs (Live / Test / History) and pop-up messages for device errors.
class HomeShell extends StatefulWidget {
  final TremorSource source;
  final HistoryRepository history;
  const HomeShell({super.key, required this.source, required this.history});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  StreamSubscription<DeviceError>? _errSub;

  @override
  void initState() {
    super.initState();
    _errSub = widget.source.errors.listen((e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    });
  }

  @override
  void dispose() {
    _errSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack keeps all screens alive when switching tabs
      body: IndexedStack(
        index: _tab,
        children: [
          LiveScreen(source: widget.source, history: widget.history),
          TestScreen(source: widget.source, history: widget.history),
          HistoryScreen(history: widget.history),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.monitor_heart_outlined),
            selectedIcon: Icon(Icons.monitor_heart),
            label: 'Live',
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment),
            label: 'Test',
          ),
          NavigationDestination(
            icon: Icon(Icons.history),
            label: 'History',
          ),
        ],
      ),
    );
  }
}