import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'file_downloader.dart';

const _channel = MethodChannel('renojot/export');

Future<ExportDestination?> openExportDestination(
  String name,
  String mime,
) async {
  if (Platform.isAndroid) {
    final opened = await _channel.invokeMethod<bool>('create', {
      'name': name,
      'mime': mime,
    });
    if (opened == false) return null;
    if (opened != true) throw StateError('无法创建文件');
    return _AndroidDocument();
  }
  String? path;
  final Directory dir;
  if (Platform.isIOS) {
    // UIDocumentPicker exports a completed file URL after validation.
    dir = await (await getTemporaryDirectory()).createTemp('renojot-export-');
  } else {
    path = await FilePicker.platform.saveFile(
      dialogTitle: '保存项目文件',
      fileName: name,
    );
    if (path == null) return null;
    if (path.isEmpty) throw StateError('未选择有效文件');
    if (Platform.isMacOS) {
      // The sandbox grants access to the selected file, not its parent.
      final staging = await _channel.invokeMethod<String>(
        'stagingDirectory',
        path,
      );
      if (staging == null || staging.isEmpty) throw StateError('无法创建临时目录');
      dir = Directory(staging);
    } else {
      dir = await File(path).parent.createTemp('.renojot-export-');
    }
  }
  try {
    final file = File('${dir.path}/$name');
    return _StagedExport(file, path, await file.open(mode: FileMode.write));
  } catch (_) {
    await dir.delete();
    rethrow;
  }
}

class _AndroidDocument implements ExportDestination {
  @override
  Future<void> write(Uint8List chunk) =>
      _channel.invokeMethod<void>('write', chunk);

  @override
  Future<bool> finish() async {
    await _channel.invokeMethod<void>('finish');
    return true;
  }

  @override
  Future<void> abort() => _channel.invokeMethod<void>('abort');
}

class _StagedExport implements ExportDestination {
  _StagedExport(this._file, this._destination, this._handle);

  final File _file;
  final String? _destination;
  RandomAccessFile? _handle;

  @override
  Future<void> write(Uint8List chunk) async {
    await _handle!.writeFrom(chunk);
  }

  Future<void> _close() async {
    final handle = _handle;
    _handle = null;
    await handle?.close();
  }

  @override
  Future<bool> finish() async {
    await _handle!.flush();
    await _close();
    if (_destination != null) {
      await _file.rename(_destination);
      await _file.parent.delete();
      return true;
    }
    final saved = await _channel.invokeMethod<bool>('export', _file.path);
    if (saved == null) throw StateError('未完成导出');
    await _discard();
    return saved;
  }

  @override
  Future<void> abort() async {
    try {
      await _close();
    } finally {
      await _discard();
    }
  }

  Future<void> _discard() async {
    if (await _file.exists()) await _file.delete();
    await _file.parent.delete();
  }
}
