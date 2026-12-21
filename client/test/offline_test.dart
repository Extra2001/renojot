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
    expect(restoredPending.first.clientOpId, 'op-pend-1');
    expect(
      sha256.convert(restoredPending.first.files.first.bytes),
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
}
