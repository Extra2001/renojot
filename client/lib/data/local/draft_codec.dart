import 'dart:convert';
import 'dart:typed_data';

import 'package:renojot/data/models/models.dart';

import 'draft_backend.dart';
import 'draft_backend_io.dart'
    if (dart.library.js_interop) 'draft_backend_web.dart';

class DraftCodec {
  final _refs = Expando<String>();

  Future<StoredDraft> encode(
    ComposeDraft d, {
    PendingRecordDraft? pending,
  }) async {
    final files = <String, Uint8List>{};
    final refs = <Map<String, dynamic>>[];
    for (final file in d.files) {
      if (file.bytes.isEmpty) throw const FormatException('附件为空');
      final id = _refs[file] ??= await attachmentHash(file.bytes);
      files[id] = file.bytes;
      refs.add({'name': file.name, 'mimeType': file.mimeType, 'ref': id});
    }
    return (
      metadata: jsonEncode({
        'content': d.content,
        'roomName': d.roomName,
        'wallLabel': d.wallLabel,
        'stageName': d.stageName,
        'visibility': d.visibility,
        'clientOpId': d.clientOpId,
        'files': refs,
        if (pending != null) ...{
          'projectId': pending.projectId,
          'createdAt': pending.createdAt.toIso8601String(),
          'errorMessage': pending.errorMessage,
        },
      }),
      files: files,
    );
  }

  // Only M4 stores the original bytes inline.
  Future<ComposeDraft> decode(Map m, Map<String, Uint8List>? files) async {
    final attachments = <PickedAttachment>[];
    final verified = <String>{};
    for (final f in (m['files'] as List).cast<Map>()) {
      final bytes = files == null
          ? base64Decode(f['b64'] as String)
          : files[f['ref']];
      if (bytes == null || bytes.isEmpty) throw const FormatException('附件缺失');
      final hash = await attachmentHash(bytes);
      if (files != null && hash != f['ref']) {
        throw const FormatException('附件校验失败');
      }
      verified.add(hash);
      final file = PickedAttachment(
        name: f['name'] as String,
        mimeType: f['mimeType'] as String?,
        bytes: bytes,
      );
      _refs[file] = hash;
      attachments.add(file);
    }
    if (files != null && verified.length != files.length) {
      throw const FormatException('附件清单不完整');
    }
    return ComposeDraft(
      content: m['content'] as String,
      roomName: m['roomName'] as String,
      wallLabel: m['wallLabel'] as String,
      stageName: m['stageName'] as String,
      visibility: m['visibility'] as String,
      clientOpId: m['clientOpId'] as String?,
      files: attachments,
    );
  }

  PendingDraftSummary summary(Map m) {
    final content = m['content'] as String;
    final count = (m['files'] as List).length;
    final op = m['clientOpId'] as String;
    final project = m['projectId'] as String;
    if (content.trim().isEmpty && count == 0) {
      throw const FormatException('待发内容缺失');
    }
    if (op.isEmpty ||
        op.contains('/') ||
        project.isEmpty ||
        project.contains('/')) {
      throw const FormatException('待发记录标识无效');
    }
    return PendingDraftSummary(
      clientOpId: op,
      projectId: project,
      content: content,
      attachmentCount: count,
      createdAt: DateTime.parse(m['createdAt'] as String),
      errorMessage: m['errorMessage'] as String,
    );
  }

  PendingRecordDraft pending(PendingDraftSummary p, ComposeDraft d) =>
      PendingRecordDraft(
        clientOpId: p.clientOpId,
        projectId: p.projectId,
        content: d.content,
        roomName: d.roomName,
        wallLabel: d.wallLabel,
        stageName: d.stageName,
        visibility: d.visibility,
        files: d.files,
        createdAt: p.createdAt,
        errorMessage: p.errorMessage,
      );
}
