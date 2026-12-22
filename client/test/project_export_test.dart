import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/export/file_downloader.dart';
import 'package:renojot/data/repositories/project_export.dart';

ProjectExport _job() => ProjectExport(
  ProjectExportType.archive,
  Uri.https('example.test', '/archive.zip'),
  'token',
  () => true,
);

Future<void> _download(
  ProjectExport job,
  Stream<List<int>> body,
  ExportWriter write, {
  int? length,
  int status = 200,
  String mime = 'application/zip',
  void Function(int, int?)? progress,
}) => http.runWithClient(
  () => job.download(write, onProgress: progress ?? (_, _) {}),
  () => MockClient.streaming((request, _) async {
    expect(request.followRedirects, isFalse);
    expect(request.headers['Authorization'], 'Bearer token');
    expect(request.url.query, isEmpty);
    return http.StreamedResponse(
      body,
      status,
      contentLength: length,
      headers: {'content-type': mime},
    );
  }),
);

void main() {
  // Match the two signatures of a ZIP without a comment. Payload spans multiple writes.
  final bytes = Uint8List(320001)..setAll(0, [0x50, 0x4b, 3, 4]);
  bytes.setAll(bytes.length - 22, [0x50, 0x4b, 5, 6]);
  for (var i = 4; i < bytes.length - 22; i++) {
    bytes[i] = i % 251;
  }

  test('慢速写入时等待落盘再读下一块，分片跨越文件头和尾部也不丢字节', () async {
    final saved = BytesBuilder();
    Stream<List<int>> body() async* {
      yield bytes.sublist(0, 2);
      yield bytes.sublist(2, 150000);
      expect(saved.length, greaterThan(0));
      yield bytes.sublist(150000, bytes.length - 10);
      yield bytes.sublist(bytes.length - 10);
    }

    var writing = false;
    var received = 0;
    await _download(
      _job(),
      body(),
      (chunk) async {
        expect(writing, isFalse);
        writing = true;
        expect(chunk.length, lessThanOrEqualTo(128 * 1024 + 22));
        await Future<void>.delayed(Duration.zero);
        saved.add(chunk);
        writing = false;
      },
      progress: (count, total) {
        expect(total, isNull);
        received = count;
      },
    );
    expect(received, bytes.length);
    expect(saved.takeBytes(), orderedEquals(bytes));
  });

  test('取消或磁盘写入失败时停止处理同一网络块中的剩余数据', () async {
    final job = _job();
    var writes = 0;
    await expectLater(
      _download(job, Stream.value(bytes), (_) async {
        writes++;
        job.cancel();
      }),
      throwsA(isA<ExportCancelled>()),
    );
    expect(writes, 1);
    await expectLater(
      _download(
        _job(),
        Stream.value(bytes),
        (_) async => throw StateError('disk full'),
      ),
      throwsStateError,
    );
  });

  test('拒绝错误状态、错误类型、长度不符和未知长度的截断响应', () async {
    Future<void> reject({
      int? length,
      int status = 200,
      String mime = 'application/zip',
      List<int>? data,
    }) async {
      await expectLater(
        _download(
          _job(),
          Stream.value(data ?? bytes),
          (_) async {},
          length: length,
          status: status,
          mime: mime,
        ),
        throwsA(isA<AppError>()),
      );
    }

    await reject(status: 429);
    await reject(mime: 'text/html');
    await reject(length: bytes.length + 1);
    await reject(data: bytes.sublist(0, bytes.length - 1));
    await reject(data: Uint8List.fromList(bytes)..[0] = 0);
  });
}
