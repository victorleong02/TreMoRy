import 'package:flutter/material.dart';

import 'data/history_repository.dart';
import 'screens/connect_screen.dart';

void main() {
  final history = HistoryRepository();
  runApp(TremorTrackApp(history: history));
}

class TremorTrackApp extends StatelessWidget {
  final HistoryRepository history;
  const TremorTrackApp({super.key, required this.history});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TremorTrack',
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      // Connect screen first; it opens the main tabs with the real device or Demo mode
      home: ConnectScreen(history: history),
    );
  }
}