import 'dart:typed_data';

import 'file_downloader_io.dart'
    if (dart.library.js_interop) 'file_downloader_web.dart';

/// The producer can reuse the chunk only after the write has completed.
typedef ExportWriter = Future<void> Function(Uint8List chunk);

abstract interface class ExportDestination {
  Future<void> write(Uint8List chunk);
  Future<bool> finish();
  Future<void> abort();
}

class ExportCancelled implements Exception {
  const ExportCancelled();
}

Future<String> saveExportedFile({
  required String filename,
  required String mimeType,
  required Future<void> Function(ExportWriter) download,
}) async {
  final safeName = filename.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
  final target = await openExportDestination(safeName, mimeType);
  if (target == null) return '已取消保存';
  try {
    await download(target.write);
    if (!await target.finish()) return '已取消保存';
    return '已保存 $safeName';
  } catch (_) {
    await target.abort();
    rethrow;
  }
}
