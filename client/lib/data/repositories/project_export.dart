import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/export/file_downloader.dart';

enum ProjectExportType {
  archive('archive.zip', 'application/zip', '完整档案.zip'),
  workbook(
    'project.xlsx',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    '完整表格.xlsx',
  );

  const ProjectExportType(this.path, this.mime, this.suffix);
  final String path;
  final String mime;
  final String suffix;
}

/// A single authenticated download. No token is put in the URL or passed to a picker.
class ProjectExport {
  ProjectExport(this.type, this._uri, this._token, this._sessionActive);

  final ProjectExportType type;
  final Uri _uri;
  final String _token;
  final bool Function() _sessionActive;
  final _abort = Completer<void>();

  void cancel() {
    if (!_abort.isCompleted) _abort.complete();
  }

  void _checkActive() {
    if (_abort.isCompleted) throw const ExportCancelled();
    if (_token.isEmpty || !_sessionActive()) {
      throw const AppError(
        kind: AppErrorKind.unauthenticated,
        message: '登录状态已变化，请重新导出',
      );
    }
  }

  Future<void> download(
    ExportWriter write, {
    required void Function(int received, int? total) onProgress,
  }) async {
    _checkActive();
    final client = http.Client();
    try {
      final request =
          http.AbortableRequest('GET', _uri, abortTrigger: _abort.future)
            ..followRedirects = false
            ..headers['Authorization'] = 'Bearer $_token';
      final response = await client
          .send(request)
          .timeout(const Duration(minutes: 10));
      _checkActive();
      if (response.statusCode != 200) {
        throw AppError(
          kind: AppErrorKind.unknown,
          statusCode: response.statusCode,
          message: switch (response.statusCode) {
            401 => '请重新登录后导出',
            403 || 404 => '无法访问此项目，请确认家庭成员权限',
            429 => '已有项目正在归档，请稍后再试',
            507 => '服务器临时磁盘空间不足，归档已中止',
            _ => '服务器未能生成完整文件，请稍后重试',
          },
        );
      }
      final mime = response.headers['content-type']
          ?.split(';')
          .first
          .trim()
          .toLowerCase();
      if (mime != type.mime) throw _invalidFile;
      final length = response.contentLength;
      onProgress(0, length);
      await _copy(
        response.stream.timeout(const Duration(minutes: 2)),
        length,
        write,
        onProgress,
      );
    } on http.RequestAbortedException {
      throw const ExportCancelled();
    } on TimeoutException {
      throw const AppError(kind: AppErrorKind.network, message: '导出超时，请稍后重试');
    } on http.ClientException {
      throw const AppError(
        kind: AppErrorKind.network,
        message: '下载中断，请检查网络后重试',
      );
    } finally {
      cancel();
      client.close();
    }
  }

  static const _invalidFile = AppError(
    kind: AppErrorKind.validation,
    message: '下载的文件不完整或格式不正确，已停止保存',
  );

  // Both Go ZIP writers use an uncommented 22-byte end-of-central-directory
  // record. Keep that much lookbehind even if the response is chunked.
  Future<void> _copy(
    Stream<List<int>> body,
    int? length,
    ExportWriter write,
    void Function(int, int?) progress,
  ) async {
    const block = 128 * 1024;
    const trailer = 22;
    final buffer = Uint8List(block + trailer);
    var used = 0;
    var received = 0;
    var written = 0;
    final clock = Stopwatch()..start();
    Future<void> flush(int count) async {
      _checkActive();
      if (written == 0 &&
          (count < 4 ||
              ByteData.sublistView(buffer).getUint32(0) != 0x504b0304)) {
        throw _invalidFile;
      }
      await write(Uint8List.sublistView(buffer, 0, count));
      _checkActive();
      written += count;
      if (clock.elapsedMilliseconds >= 150) {
        progress(written, length);
        clock.reset();
      }
    }

    await for (final bytes in body) {
      _checkActive();
      received += bytes.length;
      if (length != null && received > length) throw _invalidFile;
      var offset = 0;
      while (offset < bytes.length) {
        final n = (bytes.length - offset).clamp(0, buffer.length - used);
        buffer.setRange(used, used + n, bytes, offset);
        used += n;
        offset += n;
        if (used == buffer.length) {
          await flush(block);
          buffer.setRange(0, trailer, buffer, block);
          used = trailer;
        }
      }
    }
    if ((length != null && received != length) ||
        used < trailer ||
        ByteData.sublistView(buffer).getUint32(used - trailer) != 0x504b0506 ||
        buffer[used - 1] != 0 ||
        buffer[used - 2] != 0) {
      throw _invalidFile;
    }
    await flush(used);
    progress(written, length);
  }
}
