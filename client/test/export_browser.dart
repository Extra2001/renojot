@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/export/file_downloader.dart';
import 'package:web/web.dart' as web;

@JS('window.showSaveFilePicker')
external JSFunction? get _picker;
@JS('window.showSaveFilePicker')
external set _picker(JSFunction? picker);

Future<String> _save(Future<void> Function(ExportWriter) download) =>
    saveExportedFile(
      filename: 'project.zip',
      mimeType: 'application/zip',
      download: download,
    );

void main() {
  final original = _picker;
  tearDown(() => _picker = original);

  test('浏览器缺少保存能力或用户取消选址时不启动下载', () async {
    Future<void> unexpected(ExportWriter _) async => fail('不应发起下载');
    _picker = null;
    await expectLater(_save(unexpected), throwsA(isA<AppError>()));
    _picker = (() => Future<web.FileSystemFileHandle>.error(
      web.DOMException('cancel', 'AbortError'),
    ).toJS).toJS;
    expect(await _save(unexpected), '已取消保存');
  });

  test('使用浏览器文件流写入，下载中断时保留原文件', () async {
    // Substitute only the native picker. Chrome supplies the real writable stream.
    final root = await web.window.navigator.storage.getDirectory().toDart;
    const name = 'renojot-test.zip';
    final handle = await root
        .getFileHandle(name, web.FileSystemGetFileOptions(create: true))
        .toDart;
    addTearDown(() async {
      await root.removeEntry(name).toDart;
    });
    _picker = (() => Future.value(handle).toJS).toJS;
    await _save((write) async {
      await write(Uint8List.fromList([1, 2]));
      await write(Uint8List.fromList([3]));
    });
    await expectLater(
      _save((write) async {
        await write(Uint8List.fromList([4, 5]));
        throw const ExportCancelled();
      }),
      throwsA(isA<ExportCancelled>()),
    );
    final file = await handle.getFile().toDart;
    expect((await file.arrayBuffer().toDart).toDart.asUint8List(), [1, 2, 3]);
  });
}
