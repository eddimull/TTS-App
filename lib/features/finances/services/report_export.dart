import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Hands a downloaded report file to the user. Returns a short status line
/// to show (e.g. where it was saved), or null when the share sheet handled it.
///
/// A plugin seam: share_plus/path_provider have no test bindings, so the
/// reports screen takes this as a parameter and tests inject a fake.
typedef ExportReportFile = Future<String?> Function(
  Uint8List bytes,
  String filename, {
  Rect? origin,
});

/// iOS, Android, macOS: the system share sheet (Save to Files, Mail, Drive…).
/// Web: share sheet where the browser supports files, else a plain download.
/// Linux/Windows have no share sheet: save to Downloads and open it.
Future<String?> exportReportFile(
  Uint8List bytes,
  String filename, {
  Rect? origin,
}) async {
  final desktopWithoutShare = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.windows);

  if (desktopWithoutShare) {
    final dir = await getDownloadsDirectory() ?? await getTemporaryDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}$filename');
    await file.writeAsBytes(bytes);
    await OpenFile.open(file.path, type: 'text/csv');
    return 'Saved to ${file.path}';
  }

  await Share.shareXFiles(
    [XFile.fromData(bytes, name: filename, mimeType: 'text/csv')],
    fileNameOverrides: [filename],
    subject: filename,
    sharePositionOrigin: origin,
  );
  return null;
}
