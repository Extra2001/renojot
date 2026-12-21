import 'dart:convert';
import 'dart:typed_data';

import 'package:renojot/data/models/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 按账号分隔的本地持久草稿与离线待发记录队列（兼容 Web 与移动端，退出账号时彻底清除）。
class OfflineQueueStore {
  OfflineQueueStore(this._prefs);

  final SharedPreferences _prefs;

  /// 单次序列化附件字节上限（约 2 MB），避免超出 Web localStorage 5 MB 限额。
  static const int maxPersistedAttachmentBytes = 2 * 1024 * 1024;

  String _pendingKey(String userId) => 'renojot_v1_pending_$userId';
  String _draftKey(String userId, String projectId) =>
      'renojot_v1_draft_${userId}_$projectId';

  List<PendingRecordDraft> loadPendingDrafts(String userId) {
    if (userId.isEmpty) return const [];
    final raw = _prefs.getString(_pendingKey(userId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map>()
          .map((e) => _pendingFromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// 持久化离线待发记录列表；若因浏览器配额超限导致大附件无法写入，回退仅持久化文字并返还 false。
  Future<bool> savePendingDrafts(
    String userId,
    List<PendingRecordDraft> drafts,
  ) async {
    if (userId.isEmpty) return true;
    final key = _pendingKey(userId);
    if (drafts.isEmpty) {
      await _prefs.remove(key);
      return true;
    }

    int totalAttBytes = 0;
    final encoded = <Map<String, dynamic>>[];
    bool droppedLargeAttachments = false;
    for (final d in drafts) {
      final keepFiles = <PickedAttachment>[];
      for (final f in d.files) {
        if (totalAttBytes + f.bytes.length <= maxPersistedAttachmentBytes) {
          totalAttBytes += f.bytes.length;
          keepFiles.add(f);
        } else {
          droppedLargeAttachments = true;
        }
      }
      encoded.add(_pendingToJson(d, keepFiles));
    }
    try {
      await _prefs.setString(key, jsonEncode(encoded));
      return !droppedLargeAttachments;
    } catch (_) {
      // 存储满时尝试仅保留文字与元信息，避免彻底丢失待发文字
      final textOnly = drafts
          .map((d) => _pendingToJson(d, const []))
          .toList(growable: false);
      try {
        await _prefs.setString(key, jsonEncode(textOnly));
      } catch (_) {}
      return false;
    }
  }

  ComposeDraft loadComposeDraft(String userId, String projectId) {
    if (userId.isEmpty || projectId.isEmpty) return const ComposeDraft();
    final raw = _prefs.getString(_draftKey(userId, projectId));
    if (raw == null || raw.isEmpty) return const ComposeDraft();
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return ComposeDraft(
        content: (map['content'] ?? '').toString(),
        roomName: (map['roomName'] ?? '').toString(),
        wallLabel: (map['wallLabel'] ?? '').toString(),
        stageName: (map['stageName'] ?? '').toString(),
        visibility: (map['visibility'] ?? 'family').toString(),
        clientOpId: map['clientOpId']?.toString(),
        files: _filesFromJson(map['files']),
      );
    } catch (_) {
      return const ComposeDraft();
    }
  }

  Future<void> saveComposeDraft(
    String userId,
    String projectId,
    ComposeDraft draft,
  ) async {
    if (userId.isEmpty || projectId.isEmpty) return;
    final key = _draftKey(userId, projectId);
    if (draft.isEmpty) {
      await _prefs.remove(key);
      return;
    }
    int totalBytes = 0;
    final keptFiles = <PickedAttachment>[];
    for (final f in draft.files) {
      if (totalBytes + f.bytes.length <= maxPersistedAttachmentBytes) {
        totalBytes += f.bytes.length;
        keptFiles.add(f);
      }
    }
    final payload = {
      'content': draft.content,
      'roomName': draft.roomName,
      'wallLabel': draft.wallLabel,
      'stageName': draft.stageName,
      'visibility': draft.visibility,
      'clientOpId': draft.clientOpId,
      'files': _filesToJson(keptFiles),
    };
    try {
      await _prefs.setString(key, jsonEncode(payload));
    } catch (_) {
      // 超限时退回仅保存文字草稿
      payload['files'] = const <Map<String, dynamic>>[];
      try {
        await _prefs.setString(key, jsonEncode(payload));
      } catch (_) {}
    }
  }

  Future<void> clearComposeDraft(String userId, String projectId) async {
    if (userId.isEmpty || projectId.isEmpty) return;
    await _prefs.remove(_draftKey(userId, projectId));
  }

  /// 退出登录或注销账号时清理该账号下的全部本地草稿与待发缓存，防止同设备串号。
  Future<void> clearAllForUser(String userId) async {
    if (userId.isEmpty) return;
    final prefixDraft = 'renojot_v1_draft_${userId}_';
    final keys = _prefs.getKeys().toList(growable: false);
    for (final k in keys) {
      if (k == _pendingKey(userId) || k.startsWith(prefixDraft)) {
        await _prefs.remove(k);
      }
    }
  }

  Map<String, dynamic> _pendingToJson(
    PendingRecordDraft d,
    List<PickedAttachment> files,
  ) => {
    'clientOpId': d.clientOpId,
    'projectId': d.projectId,
    'content': d.content,
    'roomName': d.roomName,
    'wallLabel': d.wallLabel,
    'stageName': d.stageName,
    'visibility': d.visibility,
    'createdAt': d.createdAt.toIso8601String(),
    'errorMessage': d.errorMessage,
    'files': _filesToJson(files),
  };

  PendingRecordDraft _pendingFromJson(Map<String, dynamic> map) =>
      PendingRecordDraft(
        clientOpId: (map['clientOpId'] ?? '').toString(),
        projectId: (map['projectId'] ?? '').toString(),
        content: (map['content'] ?? '').toString(),
        roomName: (map['roomName'] ?? '').toString(),
        wallLabel: (map['wallLabel'] ?? '').toString(),
        stageName: (map['stageName'] ?? '').toString(),
        visibility: (map['visibility'] ?? 'family').toString(),
        createdAt:
            DateTime.tryParse((map['createdAt'] ?? '').toString()) ??
            DateTime.now(),
        errorMessage: (map['errorMessage'] ?? '网络不稳定，暂存在本机').toString(),
        files: _filesFromJson(map['files']),
      );

  List<Map<String, dynamic>> _filesToJson(List<PickedAttachment> files) => [
    for (final f in files)
      {'name': f.name, 'mimeType': f.mimeType, 'b64': base64Encode(f.bytes)},
  ];

  List<PickedAttachment> _filesFromJson(dynamic raw) {
    if (raw is! List) return const [];
    final out = <PickedAttachment>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final b64 = (item['b64'] ?? '').toString();
      if (b64.isEmpty) continue;
      try {
        out.add(
          PickedAttachment(
            name: (item['name'] ?? 'upload.bin').toString(),
            mimeType: item['mimeType']?.toString(),
            bytes: Uint8List.fromList(base64Decode(b64)),
          ),
        );
      } catch (_) {}
    }
    return List.unmodifiable(out);
  }
}
