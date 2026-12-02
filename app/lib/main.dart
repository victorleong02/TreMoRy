import 'package:flutter/material.dart';

import 'data/history_repository.dart';
import 'data/mock_tremor_source.dart';
import 'data/tremor_source.dart';
import 'screens/home_shell.dart';

void main() {
  // Swap this for a BLE source later. Nothing else needs to change.
  // To test the error path: MockTremorSource(simulatePostureTimeout: true)
  final TremorSource source = MockTremorSource();
  final history = HistoryRepository();
  runApp(TremorTrackApp(source: source, history: history));
}

class TremorTrackApp extends StatelessWidget {
  final TremorSource source;
  final HistoryRepository history;
  const TremorTrackApp({super.key, required this.source, required this.history});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TremorTrack',
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: HomeShell(source: source, history: history),
    );
  }
}