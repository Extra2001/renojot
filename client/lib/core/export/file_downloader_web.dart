import 'dart:js_interop';
import 'dart:typed_data';

import 'package:renojot/core/errors/app_error.dart';
import 'package:web/web.dart' as web;

import 'file_downloader.dart';

@JS('window.showSaveFilePicker')
external JSFunction? get _picker;

@JS('window.showSaveFilePicker')
external JSPromise<web.FileSystemFileHandle> _choose(JSObject options);

Future<ExportDestination?> openExportDestination(
  String name,
  String mime,
) async {
  if (!web.window.isSecureContext || _picker == null) {
    throw const AppError(
      kind: AppErrorKind.validation,
      message: '当前浏览器不支持流式保存，请在 HTTPS 下使用桌面版 Chrome 或 Edge',
    );
  }
  final web.FileSystemFileHandle handle;
  try {
    handle = await _choose({'suggestedName': name}.jsify()! as JSObject).toDart;
  } catch (e) {
    final error = e as JSAny?;
    if (error != null &&
        error.isA<web.DOMException>() &&
        (error as web.DOMException).name == 'AbortError') {
      return null;
    }
    rethrow;
  }
  return _WebDocument(await handle.createWritable().toDart);
}

class _WebDocument implements ExportDestination {
  _WebDocument(this._stream);
  final web.FileSystemWritableFileStream _stream;
  @override
  Future<void> write(Uint8List chunk) async {
    await _stream.write(chunk.toJS).toDart;
  }

  @override
  Future<bool> finish() async {
    await _stream.close().toDart;
    return true;
  }

  @override
  Future<void> abort() async {
    await _stream.abort().toDart;
  }
}
