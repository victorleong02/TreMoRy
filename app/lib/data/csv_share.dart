import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Writes the CSV into the app's temporary folder, then opens Android's
/// Share sheet so the user can send it (Drive, email, Telegram...).
Future<void> shareCsv({required String fileName, required String content}) async {
  final dir = await getTemporaryDirectory();
  final file = File(p.join(dir.path, fileName));
  await file.writeAsString(content);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'text/csv')],
      subject: fileName,
    ),
  );
}