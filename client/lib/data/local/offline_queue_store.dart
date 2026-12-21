import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:renojot/data/models/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'draft_backend.dart';
import 'draft_backend_io.dart'
    if (dart.library.js_interop) 'draft_backend_web.dart';

typedef ProjectDrafts = ({
  ComposeDraft compose,
  List<PendingRecordDraft> pending,
});

class OfflineQueueStore {
  OfflineQueueStore(this._prefs, {DraftBackend? backend})
    : _backend = backend ?? PlatformDraftBackend();
  final SharedPreferences _prefs;
  final DraftBackend _backend;
  final _refs = Expando<String>();
  Future<void> _tail = Future.value();

  // Serialize autosaves, enqueue, retry and logout. Failures always reach the caller.
  Future<T> _run<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  String _prefix(String uid, String pid) => '$uid/$pid/';
  String _compose(String uid, String pid) => '${_prefix(uid, pid)}compose';
  String _pending(String uid, String pid, String op) =>
      '${_prefix(uid, pid)}pending/$op';

  StoredDraft _encode(ComposeDraft d, {PendingRecordDraft? pending}) {
    final files = <String, Uint8List>{};
    final refs = <Map<String, dynamic>>[];
    for (final file in d.files) {
      if (file.bytes.isEmpty) throw const FormatException('附件为空');
      final id = _refs[file] ??= sha256.convert(file.bytes).toString();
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

  ComposeDraft _decode(Map m, Map<String, Uint8List>? files) {
    final attachments = <PickedAttachment>[];
    for (final f in (m['files'] as List).cast<Map>()) {
      final bytes = files == null
          ? base64Decode(f['b64'] as String)
          : files[f['ref']];
      if (bytes == null || bytes.isEmpty) throw const FormatException('附件缺失');
      final hash = sha256.convert(bytes).toString();
      if (files != null && hash != f['ref']) {
        throw const FormatException('附件校验失败');
      }
      final file = PickedAttachment(
        name: f['name'] as String,
        mimeType: f['mimeType'] as String?,
        bytes: bytes,
      );
      _refs[file] = hash;
      attachments.add(file);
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

  PendingRecordDraft _asPending(Map m, ComposeDraft d) {
    if (d.content.trim().isEmpty && d.files.isEmpty) {
      throw const FormatException('待发内容缺失');
    }
    return PendingRecordDraft(
      clientOpId: d.clientOpId!,
      projectId: m['projectId'] as String,
      content: d.content,
      roomName: d.roomName,
      wallLabel: d.wallLabel,
      stageName: d.stageName,
      visibility: d.visibility,
      files: d.files,
      createdAt: DateTime.parse(m['createdAt'] as String),
      errorMessage: m['errorMessage'] as String,
    );
  }

  // M4 keys are removed only after all existing bytes have been committed.
  Future<void> _migrate(String uid, String pid) async {
    final pendingKey = 'renojot_v1_pending_$uid';
    final draftKey = 'renojot_v1_draft_${uid}_$pid';
    final writes = <String, StoredDraft>{};
    final raw = _prefs.getString(pendingKey);
    if (raw != null) {
      for (final row in (jsonDecode(raw) as List).cast<Map>()) {
        final d = _decode(row, null);
        final p = _asPending(row, d);
        writes[_pending(uid, p.projectId, p.clientOpId)] = _encode(
          d,
          pending: p,
        );
      }
    }
    final draft = _prefs.getString(draftKey);
    if (draft != null) {
      writes[_compose(uid, pid)] = _encode(
        _decode(jsonDecode(draft) as Map, null),
      );
    }
    if (raw == null && draft == null) return;
    await _backend.commit(writes, []);
    for (final key in [
      if (raw != null) pendingKey,
      if (draft != null) draftKey,
    ]) {
      if (!await _prefs.remove(key)) throw StateError('无法清理旧草稿');
    }
  }

  Future<ProjectDrafts> load(String uid, String pid) => _run(() async {
    await _migrate(uid, pid);
    final rows = await _backend.read(_prefix(uid, pid));
    var compose = const ComposeDraft();
    final pending = <PendingRecordDraft>[];
    for (final e in rows.entries) {
      final m = jsonDecode(e.value.metadata) as Map;
      final d = _decode(m, e.value.files);
      if (e.key == _compose(uid, pid)) {
        compose = d;
      } else {
        final p = _asPending(m, d);
        if (p.projectId != pid || e.key != _pending(uid, pid, p.clientOpId)) {
          throw const FormatException('待发记录不匹配');
        }
        pending.add(p);
      }
    }
    pending.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return (compose: compose, pending: pending);
  });

  Future<void> saveComposeDraft(String uid, String pid, ComposeDraft d) =>
      _run(() {
        final key = _compose(uid, pid);
        return d.isEmpty
            ? _backend.commit({}, [key])
            : _backend.commit({key: _encode(d)}, []);
      });

  Future<void> enqueue(String uid, PendingRecordDraft p) => _run(() {
    final d = ComposeDraft(
      clientOpId: p.clientOpId,
      content: p.content,
      roomName: p.roomName,
      wallLabel: p.wallLabel,
      stageName: p.stageName,
      visibility: p.visibility,
      files: p.files,
    );
    return _backend.commit(
      {_pending(uid, p.projectId, p.clientOpId): _encode(d, pending: p)},
      [_compose(uid, p.projectId)],
    );
  });

  Future<void> removePending(String uid, String pid, String op) =>
      _run(() => _backend.commit({}, [_pending(uid, pid, op)]));

  Future<void> clearAllForUser(String uid) => _run(() async {
    if (uid.isEmpty) throw ArgumentError('缺少账号');
    await _backend.clear('$uid/');
    for (final key in _prefs.getKeys().where(
      (k) =>
          k == 'renojot_v1_pending_$uid' ||
          k.startsWith('renojot_v1_draft_${uid}_'),
    )) {
      if (!await _prefs.remove(key)) throw StateError('无法清理旧草稿');
    }
  });
}
