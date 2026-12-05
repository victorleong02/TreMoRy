import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Writes the PDF into the app's temporary folder, then opens Android's
/// Share sheet (Drive, email, Telegram, a PDF viewer to print...).
Future<void> sharePdf({required String fileName, required Uint8List bytes}) async {
  final dir = await getTemporaryDirectory();
  final file = File(p.join(dir.path, fileName));
  await file.writeAsBytes(bytes);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'application/pdf')],
      subject: fileName,
    ),
  );
}