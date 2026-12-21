import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renojot/data/models/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_backend_io.dart'
    if (dart.library.js_interop) 'test_backend_web.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  test('损坏编辑草稿不被覆盖，待发原件按条读取并拒绝缺失及同长度篡改', () async {
    final prefs = await SharedPreferences.getInstance();
    final original = Uint8List.fromList([1, 2, 3]);
    final hash = sha256.convert(original).toString();
    String metadata(String op) => jsonEncode({
      'projectId': 'p1',
      'clientOpId': op,
      'content': '',
      'roomName': '',
      'wallLabel': '',
      'stageName': '',
      'visibility': 'family',
      'errorMessage': '离线',
      'createdAt': '2026-12-20T00:00:00Z',
      'files': [
        {'name': 'pic.png', 'ref': hash},
      ],
    });
    await seedDrafts({
      'u1/p1/compose': (
        metadata: metadata('edit'),
        files: <String, Uint8List>{},
      ),
      'u1/p1/pending/missing': (
        metadata: metadata('missing'),
        files: <String, Uint8List>{},
      ),
      'u1/p1/pending/changed': (
        metadata: metadata('changed'),
        files: {
          hash: Uint8List.fromList([3, 2, 1]),
        },
      ),
      'u1/p1/pending/ok': (metadata: metadata('ok'), files: {hash: original}),
      'u1/p1/pending/broken': (metadata: '{', files: <String, Uint8List>{}),
    });
    final store = createStore(prefs);
    final loaded = await store.load('u1', 'p1');
    expect(loaded.compose.isEmpty, isTrue);
    expect(loaded.issues, hasLength(2));
    expect(loaded.pending, hasLength(3));
    await store.saveComposeDraft(
      'u1',
      'p1',
      const ComposeDraft(content: '新记录'),
    );
    final restarted = createStore(prefs);
    final restored = await restarted.load('u1', 'p1');
    expect(restored.compose.content, '新记录');
    expect(restored.issues, hasLength(2));
    for (final op in ['changed', 'missing']) {
      await expectLater(
        restarted.loadPending('u1', 'p1', op),
        throwsFormatException,
      );
    }
    expect(
      (await restarted.loadPending('u1', 'p1', 'ok')).files.single.bytes,
      original,
    );
    final issue = restored.issues.singleWhere(
      (i) => i.key.endsWith('/compose'),
    );
    await restarted.discardIssue('u1', 'p1', issue);
    final after = await restarted.load('u1', 'p1');
    expect(after.issues, hasLength(1));
    expect(after.compose.content, '新记录');
    expect(after.pending, hasLength(3));
    await restarted.clearAllForUser('u1');
  });

  test('OfflineQueueStore 持久化草稿与待发队列，按账号隔离且退出时彻底清理', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = createStore(prefs);
    final imgBytes = Uint8List(5 * 1024 * 1024)..last = 255;

    await store.saveComposeDraft(
      'u1',
      'p1',
      ComposeDraft(
        content: '餐厅水电草稿',
        roomName: '餐厅',
        wallLabel: '东墙',
        stageName: '水电',
        visibility: 'shared',
        clientOpId: 'op-draft-1',
        files: [PickedAttachment(name: 'a.png', bytes: imgBytes)],
      ),
    );
    final restoredDraft = (await createStore(prefs).load('u1', 'p1')).compose;
    expect(restoredDraft.content, '餐厅水电草稿');
    expect(restoredDraft.wallLabel, '东墙');
    expect(restoredDraft.clientOpId, 'op-draft-1');
    expect(
      sha256.convert(restoredDraft.files.first.bytes),
      sha256.convert(imgBytes),
    );

    await store.enqueue(
      'u1',
      PendingRecordDraft(
        clientOpId: 'op-pend-1',
        projectId: 'p1',
        content: '断网待发记录',
        roomName: '主卧',
        wallLabel: '北墙',
        stageName: '水电',
        visibility: 'family',
        files: [PickedAttachment(name: 'b.png', bytes: imgBytes)],
        createdAt: DateTime(2026, 12, 21, 12, 0),
        errorMessage: '网络中断',
      ),
    );

    // 同一账号重新读取完全恢复
    expect((await store.load('u1', 'p1')).compose.isEmpty, isTrue);
    expect((await store.load('u1', 'p2')).pending, isEmpty);
    final restoredPending = (await createStore(prefs).load('u1', 'p1')).pending;
    expect(restoredPending.length, 1);
    expect(restoredPending.single.attachmentCount, 1);
    expect(restoredPending.first.clientOpId, 'op-pend-1');
    expect(
      sha256.convert(
        (await store.loadPending('u1', 'p1', 'op-pend-1')).files.single.bytes,
      ),
      sha256.convert(imgBytes),
    );

    // 另一账号完全隔离，读不到 u1 的私有草稿和待发队列
    expect((await store.load('u2', 'p1')).compose.isEmpty, isTrue);
    expect((await store.load('u2', 'p1')).pending, isEmpty);

    // 退出账号后彻底清理
    await store.clearAllForUser('u1');
    expect((await createStore(prefs).load('u1', 'p1')).compose.isEmpty, isTrue);
    expect((await createStore(prefs).load('u1', 'p1')).pending, isEmpty);
  });

  test('旧草稿迁移保留原图，写入无效附件不会覆盖之前的草稿', () async {
    final prefs = await SharedPreferences.getInstance();
    const key = 'renojot_v1_draft_u1_p1';
    await prefs.setString(
      key,
      jsonEncode({
        'clientOpId': 'legacy',
        'content': '',
        'wallLabel': '',
        'roomName': '',
        'stageName': '',
        'visibility': 'family',
        'files': [
          {'name': 'a.jpg', 'b64': 'AQID'},
        ],
      }),
    );
    final store = createStore(prefs);
    expect((await store.load('u1', 'p1')).compose.files.single.bytes, [
      1,
      2,
      3,
    ]);
    expect(prefs.containsKey(key), isFalse);
    await expectLater(
      store.saveComposeDraft(
        'u1',
        'p1',
        ComposeDraft(
          files: [PickedAttachment(name: 'b.jpg', bytes: Uint8List(0))],
        ),
      ),
      throwsFormatException,
    );
    expect((await store.load('u1', 'p1')).compose.clientOpId, 'legacy');
    await store.clearAllForUser('u1');
  });

  test('迁移逐条隔离旧版空记录和坏照片，保留其他项目和正常待发', () async {
    final prefs = await SharedPreferences.getInstance();
    const key = 'renojot_v1_pending_u1';
    final row = {
      'projectId': 'p1',
      'clientOpId': 'ok',
      'content': '',
      'visibility': 'family',
      'roomName': '',
      'wallLabel': '',
      'stageName': '',
      'errorMessage': '离线',
      'createdAt': '2026-12-20T00:00:00Z',
      'files': [
        {'name': 'pic.png', 'b64': 'AQID'},
      ],
    };
    await prefs.setString(
      key,
      jsonEncode([
        {...row, 'clientOpId': 'empty', 'files': []},
        row,
        {
          ...row,
          'projectId': 'p2',
          'files': [
            {'name': 'pic.png', 'b64': '!'},
          ],
        },
      ]),
    );
    final store = createStore(prefs);
    final local = await store.load('u1', 'p1');
    expect(local.issues, hasLength(1));
    expect(local.pending.single.clientOpId, 'ok');
    expect((await store.loadPending('u1', 'p1', 'ok')).files.single.bytes, [
      1,
      2,
      3,
    ]);
    expect(prefs.containsKey(key), isFalse);
    expect((await store.load('u1', 'p2')).issues, hasLength(1));
    await expectLater(
      store.discardIssue('u1', 'p2', local.issues.single),
      throwsStateError,
    );
    await store.discardIssue('u1', 'p1', local.issues.single);
    expect((await store.load('u1', 'p1')).issues, isEmpty);
    expect((await store.load('u1', 'p2')).issues, hasLength(1));
    await store.clearAllForUser('u1');
  });
}
