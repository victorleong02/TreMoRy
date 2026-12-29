import 'package:flutter/material.dart';

import '../data/history_repository.dart';
import '../models/session_record.dart';
import '../models/test_kind.dart';
import '../utils/format.dart';
import 'monitoring_detail_screen.dart';
import 'results_screen.dart';

class HistoryScreen extends StatefulWidget {
  final HistoryRepository history;
  const HistoryScreen({super.key, required this.history});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<SessionRecord>? _sessions; // null while loading
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.history.changes.addListener(_load); // reload after every save/delete
    _load();
  }

  @override
  void dispose() {
    widget.history.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final sessions = await widget.history.listSessions();
      if (!mounted) return;
      setState(() {
        _sessions = sessions;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  Future<bool> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this session?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _open(SessionRecord s) async {
    if (s.kind == SessionKind.monitoring) {
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => MonitoringDetailScreen(history: widget.history, session: s),
      ));
    } else {
      final phases = await widget.history.loadPhaseResults(s.id);
      if (!mounted) return;
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ResultsScreen(phases: phases, testedAt: s.startedAt, label: s.label),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_error != null) return Center(child: Text('Could not load history:\n$_error'));
    final sessions = _sessions;
    if (sessions == null) return const Center(child: CircularProgressIndicator());
    if (sessions.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('No saved sessions yet.\nStop a monitoring session or save a test result.',
              textAlign: TextAlign.center),
        ),
      );
    }

    final scheme = Theme.of(context).colorScheme;
    return ListView.separated(
      itemCount: sessions.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final s = sessions[i];
        final isMonitoring = s.kind == SessionKind.monitoring;
        final title = isMonitoring
            ? 'Monitoring, ${formatDuration(s.duration)}'
            : (s.kind == SessionKind.cupTest ? TestKind.cup : TestKind.posture).title;
        final subtitle = formatDateTime(s.startedAt) + (s.label.isEmpty ? '' : '   ${s.label}');

        return Dismissible(
          key: ValueKey(s.id),
          direction: DismissDirection.endToStart, // swipe left
          background: Container(
            color: scheme.errorContainer,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            child: Icon(Icons.delete, color: scheme.onErrorContainer),
          ),
          confirmDismiss: (_) => _confirmDelete(),
          onDismissed: (_) {
            setState(() => sessions.removeAt(i)); // must leave the list immediately
            widget.history.deleteSession(s.id);
          },
          child: ListTile(
            leading: Icon(isMonitoring
                ? Icons.monitor_heart
                : (s.kind == SessionKind.cupTest ? Icons.local_cafe : Icons.assignment)),
            title: Text(title),
            subtitle: Text(subtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(s),
          ),
        );
      },
    );
  }
}