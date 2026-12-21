import 'dart:typed_data';

Future<String> saveExportedFileImpl({
  required String filename,
  required Uint8List bytes,
  required String mimeType,
}) async {
  return '已生成 $filename（${(bytes.length / 1024).ceil()} KB），请在浏览器端直接下载保存';
}
