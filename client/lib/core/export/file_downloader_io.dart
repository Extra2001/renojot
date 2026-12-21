import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

Future<String> saveExportedFileImpl({
  required String filename,
  required Uint8List bytes,
  required String mimeType,
}) async {
  if (bytes.isEmpty) throw const FormatException('导出文件为空');
  final saved = await FilePicker.platform.saveFile(
    dialogTitle: '保存项目文件',
    fileName: filename,
    bytes: bytes,
  );
  if (saved == null) return '已取消保存';
  if (saved.isEmpty) throw StateError('未能保存文件');
  return '已保存 $filename';
}
