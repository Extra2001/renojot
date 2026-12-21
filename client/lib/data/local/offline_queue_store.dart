import 'dart:convert';
import 'dart:typed_data';

import 'package:renojot/data/models/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'draft_backend.dart';
import 'draft_backend_io.dart'
    if (dart.library.js_interop) 'draft_backend_web.dart';
import 'draft_codec.dart';

typedef ProjectDrafts = ({
  ComposeDraft compose,
  List<PendingDraftSummary> pending,
  List<DraftIssue> issues,
});

class OfflineQueueStore {
  OfflineQueueStore(this._prefs, {DraftBackend? backend})
    : _backend = backend ?? PlatformDraftBackend();
  final SharedPreferences _prefs;
  final DraftBackend _backend;
  final _codec = DraftCodec();
  final _active = <String, String>{};
  Future<void> _tail = Future.value();

  // Serialize autosaves, enqueue, retry and logout. Failures always reach the caller.
  Future<T> _run<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  String _prefix(String uid, String pid) => '$uid/$pid/';
  String _compose(String uid, String pid) =>
      _active[_prefix(uid, pid)] ?? '$uid/$pid/compose';
  String _pending(String uid, String pid, String op) => '$uid/$pid/pending/$op';

  // Keep malformed M4 entries verbatim, out of the metadata index. Never
  // remove the old preferences until both healthy and damaged rows are durable.
  Future<void> _migrate(String uid, String pid) async {
    final pendingKey = 'renojot_v1_pending_$uid';
    final draftKey = 'renojot_v1_draft_${uid}_$pid';
    final raw = _prefs.getString(pendingKey);
    final draft = _prefs.getString(draftKey);
    if (raw == null && draft == null) return;
    final writes = <String, StoredDraft>{};

    Future<void> isolate(String project, String source, String data) async {
      final bytes = Uint8List.fromList(utf8.encode(data));
      final hash = await attachmentHash(bytes);
      writes['$uid/$project/damaged/$source-$hash'] = (
        metadata: '{}',
        files: {hash: bytes},
      );
    }

    if (raw != null) {
      List rows = const [];
      try {
        rows = jsonDecode(raw) as List;
      } catch (error) {
        if (error is! FormatException && error is! TypeError) rethrow;
        await isolate(pid, 'queue', raw);
      }
      for (final (index, row) in rows.indexed) {
        final project = row is Map ? row['projectId'] : null;
        try {
          final p = _codec.summary(row as Map);
          final key = _pending(uid, p.projectId, p.clientOpId);
          if (writes.containsKey(key)) throw const FormatException('重复待发记录');
          final d = await _codec.decode(row, null);
          writes[key] = await _codec.encode(d, pending: _codec.pending(p, d));
        } catch (error) {
          if (error is! FormatException && error is! TypeError) rethrow;
          await isolate(
            project is String && project.isNotEmpty && !project.contains('/')
                ? project
                : pid,
            'pending-$index',
            jsonEncode(row),
          );
        }
      }
    }
    if (draft != null) {
      try {
        final d = await _codec.decode(jsonDecode(draft) as Map, null);
        if (d.isEmpty) throw const FormatException('旧草稿内容缺失');
        writes[_compose(uid, pid)] = await _codec.encode(d);
      } catch (error) {
        if (error is! FormatException && error is! TypeError) rethrow;
        await isolate(pid, 'compose', draft);
      }
    }
    await _backend.commit(writes, []);
    for (final key in [
      if (raw != null) pendingKey,
      if (draft != null) draftKey,
    ]) {
      if (!await _prefs.remove(key)) throw StateError('无法清理旧草稿');
    }
  }

  PendingDraftSummary _summary(String uid, String pid, String key, Map m) {
    final p = _codec.summary(m);
    if (p.projectId != pid || key != _pending(uid, pid, p.clientOpId)) {
      throw const FormatException('待发记录不匹配');
    }
    return p;
  }

  Future<ProjectDrafts> load(String uid, String pid) => _run(() async {
    await _migrate(uid, pid);
    final prefix = _prefix(uid, pid);
    final rows = await _backend.readMetadata(prefix);
    final pending = <PendingDraftSummary>[];
    final issues = <DraftIssue>[];
    final composeKeys = <int, String>{};
    for (final e in rows.entries) {
      final suffix = e.key.substring(prefix.length);
      if (suffix.startsWith('damaged/')) {
        issues.add((key: e.key, description: '旧版草稿内容不完整，已保留本机原始数据。'));
        continue;
      }
      try {
        if (suffix == 'compose' || suffix.startsWith('compose/')) {
          final generation = suffix == 'compose'
              ? 0
              : int.parse(suffix.substring(8));
          if (generation < 0 || composeKeys.containsKey(generation)) {
            throw const FormatException('草稿编号无效');
          }
          composeKeys[generation] = e.key;
        } else {
          pending.add(_summary(uid, pid, e.key, jsonDecode(e.value) as Map));
        }
      } catch (error) {
        if (error is! FormatException && error is! TypeError) rethrow;
        issues.add((key: e.key, description: '待发记录信息损坏，无法发送。'));
      }
    }

    // Leave a damaged compose row and its original directory untouched. Only
    // the newest generation can be active, including after an app restart.
    var compose = const ComposeDraft();
    var active = '${prefix}compose';
    if (composeKeys.isNotEmpty) {
      final newest = composeKeys.keys.reduce((a, b) => a > b ? a : b);
      active = composeKeys.remove(newest)!;
      try {
        final row = await _backend.readDraft(active);
        compose = await _codec.decode(
          jsonDecode(row.metadata) as Map,
          row.files,
        );
      } catch (_) {
        composeKeys[newest] = active;
        active = '${prefix}compose/${newest + 1}';
      }
      for (final key in composeKeys.values) {
        issues.add((key: key, description: '编辑中的草稿或附件无法读取，已单独保留。'));
      }
    }
    _active[prefix] = active;
    pending.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return (compose: compose, pending: pending, issues: issues);
  });

  Future<PendingRecordDraft> loadPending(String uid, String pid, String op) =>
      _run(() async {
        final key = _pending(uid, pid, op);
        final row = await _backend.readDraft(key);
        final m = jsonDecode(row.metadata) as Map;
        final summary = _summary(uid, pid, key, m);
        final draft = await _codec.decode(m, row.files);
        return _codec.pending(summary, draft);
      });

  Future<void> saveComposeDraft(String uid, String pid, ComposeDraft d) =>
      _run(() async {
        final key = _compose(uid, pid);
        return d.isEmpty
            ? _backend.commit({}, [key])
            : _backend.commit({key: await _codec.encode(d)}, []);
      });

  Future<void> enqueue(String uid, PendingRecordDraft p) => _run(() async {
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
      {
        _pending(uid, p.projectId, p.clientOpId): await _codec.encode(
          d,
          pending: p,
        ),
      },
      [_compose(uid, p.projectId)],
    );
  });

  Future<void> removePending(String uid, String pid, String op) =>
      _run(() => _backend.commit({}, [_pending(uid, pid, op)]));

  Future<void> discardIssue(String uid, String pid, DraftIssue issue) =>
      _run(() async {
        if (!issue.key.startsWith(_prefix(uid, pid)) ||
            issue.key == _compose(uid, pid)) {
          throw StateError('草稿已切换');
        }
        await _backend.commit({}, [issue.key]);
      });

  Future<void> clearAllForUser(String uid) => _run(() async {
    if (uid.isEmpty) throw ArgumentError('缺少账号');
    await _backend.clear('$uid/');
    _active.removeWhere((key, _) => key.startsWith('$uid/'));
    for (final key in _prefs.getKeys().where(
      (k) =>
          k == 'renojot_v1_pending_$uid' ||
          k.startsWith('renojot_v1_draft_${uid}_'),
    )) {
      if (!await _prefs.remove(key)) throw StateError('无法清理旧草稿');
    }
  });
}
