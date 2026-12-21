import 'dart:typed_data';

import 'package:renojot/core/export/file_downloader_stub.dart'
    if (dart.library.js_interop) 'package:renojot/core/export/file_downloader_web.dart';

/// 触发导出文件保存/下载；Web 端直接触发浏览器文件下载，非 Web 端由平台适配器处理。
Future<String> saveExportedFile({
  required String filename,
  required Uint8List bytes,
  required String mimeType,
}) =>
    saveExportedFileImpl(filename: filename, bytes: bytes, mimeType: mimeType);
