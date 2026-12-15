
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'groq_summary_service.dart';

class AiSummaryCard extends StatefulWidget {
  final String prompt;

  const AiSummaryCard({
    super.key,
    required this.prompt,
  });

  @override
  State<AiSummaryCard> createState() => _AiSummaryCardState();
}

class _AiSummaryCardState extends State<AiSummaryCard> {
  bool _loading = false;
  String? _summary;
  String? _error;

  static const String _disclaimer =
      'AI-generated summary, not a diagnosis. '
      'For an accurate assessment, consult a doctor.';

  Future<void> _generateSummary() async {
    setState(() {
      _loading = true;
      _summary = null;
      _error = null;
    });

    try {
      final service = GroqSummaryService();
      final result = await service.summarise(
        prompt: widget.prompt,
      );

      if (!mounted) return;

      setState(() {
      _summary = result.replaceAll('**', '');
    });
    } on SocketException {
      _setOfflineError();
    } on http.ClientException {
      _setOfflineError();
    } on TimeoutException {
      _setOfflineError();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = 'Could not generate AI summary. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  void _setOfflineError() {
    if (!mounted) return;

    setState(() {
      _error = 'AI summary needs an internet connection.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome),
                const SizedBox(width: 8),
                Text(
                  'AI Summary',
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(),
                ),
              ),

            if (_summary != null)
              Text(_summary!),

            if (_error != null)
              Text(
                _error!,
                style: TextStyle(
                  color: theme.colorScheme.error,
                ),
              ),

            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _loading ? null : _generateSummary,
                icon: const Icon(Icons.auto_awesome),
                label: Text(
                  _loading ? 'Generating...' : 'Generate AI Summary',
                ),
              ),
            ),

            const SizedBox(height: 12),

            Text(
              _disclaimer,
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}
