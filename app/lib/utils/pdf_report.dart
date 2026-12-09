import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/phase_result.dart';
import 'format.dart';

/// Builds the one-page posture-hold test report as PDF bytes.
/// Pure function (no files, no sharing), like csv_export.dart.
/// Uses the PDF's built-in Helvetica font, so the text is plain ASCII only
/// (write "x" not a times sign, "-" not a long dash).
Future<Uint8List> testReportPdf({
  required DateTime testedAt,
  required String label,
  required List<PhaseResult> phases,
}) {
  PhaseResult? get(TestPhase t) {
    for (final p in phases) {
      if (p.phase == t) return p;
    }
    return null;
  }

  final rest = get(TestPhase.rest);
  final flex = get(TestPhase.flex);
  final ext = get(TestPhase.ext);
  final cols = [rest, flex, ext];

  // Same rules as the results screen
  String fmt(double? v, int decimals) => v == null ? '--' : v.toStringAsFixed(decimals);
  String freq(PhaseResult? p) =>
      (p == null || !p.hasTremorAmplitude) ? '--' : p.meanFreqHz.toStringAsFixed(2);
  String ratio(PhaseResult? p) => (p == null || rest == null || rest.rmsAccMg <= 0)
      ? '--'
      : '${(p.rmsAccMg / rest.rmsAccMg).toStringAsFixed(1)} x rest';

  final rows = <List<String>>[
    ['', 'Rest', 'Flexion', 'Extension'],
    ['Frequency (Hz)', ...cols.map(freq)],
    ['Amplitude (mg = milli-g)', ...cols.map((c) => fmt(c?.rmsAccMg, 1))],
    ['Peak power', ...cols.map((c) => fmt(c?.peakPower, 1))],
    ['Stability (%)', ...cols.map((c) => fmt(c?.stabilityPct, 1))],
    ['Analysed (s)', ...cols.map((c) => fmt(c?.validS, 1))],
  ];

  final bold = pw.TextStyle(fontWeight: pw.FontWeight.bold);
  final small = pw.TextStyle(fontSize: 9, color: PdfColors.grey800);
  final volunteer = label.trim().isEmpty ? '-' : label.trim();

  final doc = pw.Document(title: 'TremorTrack test report', creator: 'TremorTrack');
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('TremorTrack - posture-hold test report',
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          pw.Text('Date: ${formatDateTime(testedAt)}'),
          pw.Text('Volunteer: $volunteer'),
          pw.SizedBox(height: 16),
          _table(rows),
          pw.SizedBox(height: 16),
          pw.Text('Compared with rest', style: bold),
          pw.SizedBox(height: 4),
          pw.Text('Flexion amplitude: ${ratio(flex)}'),
          pw.Text('Extension amplitude: ${ratio(ext)}'),
          pw.SizedBox(height: 16),
          pw.Text('Notes', style: bold),
          pw.SizedBox(height: 4),
          pw.Text('- Test: rest 30 s, flexion hold 30 s, extension hold 30 s, each after a '
              '5 s get-ready countdown. The first 2 s of each phase are not analysed (settling).',
              style: small),
          pw.Text('- Frequency is shown as -- when the amplitude is below '
              '${PhaseResult.minTremorMg.toStringAsFixed(0)} mg (no measurable tremor).', style: small),
          pw.Text('- Amplitude is the RMS of the band-passed (3-12 Hz) acceleration, '
              'in milli-g (1 mg = 0.00981 m/s2).', style: small),
          pw.Text('- Stability: variation of the amplitude during the hold; '
              'a lower % means a steadier tremor.', style: small),
          pw.Text('- Rest frequency is only meaningful if tremor is present at rest.', style: small),
          pw.Spacer(),
          pw.Divider(color: PdfColors.grey400),
          pw.Text('TreMoRy monitoring prototype (USM capstone). Not a diagnostic device.',
              style: small),
        ],
      ),
    ),
  );
  return doc.save();
}

pw.Widget _table(List<List<String>> rows) {
  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey600, width: 0.5),
    columnWidths: const {
      0: pw.FlexColumnWidth(1.6),
      1: pw.FlexColumnWidth(1),
      2: pw.FlexColumnWidth(1),
      3: pw.FlexColumnWidth(1),
    },
    children: [
      for (var r = 0; r < rows.length; r++)
        pw.TableRow(
          decoration: r == 0 ? const pw.BoxDecoration(color: PdfColors.grey200) : null,
          children: [
            for (var c = 0; c < rows[r].length; c++)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
                child: pw.Align(
                  alignment: c == 0 ? pw.Alignment.centerLeft : pw.Alignment.centerRight,
                  child: pw.Text(
                    rows[r][c],
                    style: pw.TextStyle(
                      fontWeight: (r == 0 || c == 0) ? pw.FontWeight.bold : pw.FontWeight.normal,
                    ),
                  ),
                ),
              ),
          ],
        ),
    ],
  );
}