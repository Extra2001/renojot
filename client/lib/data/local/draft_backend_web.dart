import 'dart:js_interop';
import 'dart:typed_data';

import 'package:idb_shim/idb_client_native.dart';

import 'draft_backend.dart';

@JS('crypto.subtle.digest')
external JSPromise<JSArrayBuffer> _digest(
  JSString algorithm,
  JSUint8Array bytes,
);

Future<String> attachmentHash(Uint8List bytes) async {
  final hash = await _digest('SHA-256'.toJS, bytes.toJS).toDart;
  return hash.toDart
      .asUint8List()
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
}

class PlatformDraftBackend implements DraftBackend {
  static const _store = 'drafts';
  late final _db = idbFactoryNative.open(
    'renojot-offline',
    version: 2,
    onUpgradeNeeded: (event) {
      final store = event.oldVersion == 0
          ? event.database.createObjectStore(_store)
          : event.transaction.objectStore(_store);
      // IndexedDB indexes existing v1 rows without cloning their files into Dart.
      store.createIndex('summary', ['key', 'metadata']);
    },
  );
  KeyRange _range(String prefix) => KeyRange.bound(prefix, '$prefix\uffff');

  @override
  Future<Map<String, String>> readMetadata(String prefix) async {
    final tx = (await _db).transaction(_store, idbModeReadOnly);
    final store = tx.objectStore(_store);
    final keys = store.getAllKeys(_range(prefix));
    final result = <String, String>{};
    await for (final cursor
        in store
            .index('summary')
            .openKeyCursor(
              range: KeyRange.bound([prefix], ['$prefix\uffff']),
              autoAdvance: true,
            )) {
      final pair = cursor.key as List;
      if (pair.first == cursor.primaryKey && pair.last is String) {
        result[pair.first as String] = pair.last as String;
      }
    }
    // Rows with missing or invalid index keys must remain individually visible.
    for (final key in (await keys).whereType<String>()) {
      result.putIfAbsent(key, () => '');
    }
    await tx.completed;
    return result;
  }

  @override
  Future<StoredDraft> readDraft(String key) async {
    final tx = (await _db).transaction(_store, idbModeReadOnly);
    final row = await tx.objectStore(_store).getObject(key) as Map;
    await tx.completed;
    return (
      metadata: row['metadata'] as String,
      files: Map<String, Uint8List>.from(row['files'] as Map),
    );
  }

  @override
  Future<void> commit(
    Map<String, StoredDraft> writes,
    List<String> deletes,
  ) async {
    final tx = (await _db).transaction(_store, idbModeReadWrite);
    final store = tx.objectStore(_store);
    // Structured clone stores Uint8List directly. Only transaction completion
    // confirms durability; an individual put can succeed before quota abort.
    await Future.wait<dynamic>([
      tx.completed,
      for (final e in writes.entries)
        store.put({
          'key': e.key,
          'metadata': e.value.metadata,
          'files': e.value.files,
        }, e.key),
      for (final key in deletes) store.delete(key),
    ]);
  }

  @override
  Future<void> clear(String prefix) async {
    final tx = (await _db).transaction(_store, idbModeReadWrite);
    await Future.wait<dynamic>([
      tx.completed,
      tx.objectStore(_store).delete(_range(prefix)),
    ]);
  }
}
