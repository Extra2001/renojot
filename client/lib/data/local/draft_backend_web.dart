import 'dart:typed_data';

import 'package:idb_shim/idb_client_native.dart';

import 'draft_backend.dart';

class PlatformDraftBackend implements DraftBackend {
  static const _store = 'drafts';
  late final _db = idbFactoryNative.open(
    'renojot-offline',
    version: 1,
    onUpgradeNeeded: (event) {
      event.database.createObjectStore(_store);
    },
  );
  KeyRange _range(String prefix) => KeyRange.bound(prefix, '$prefix\uffff');

  @override
  Future<Map<String, StoredDraft>> read(String prefix) async {
    final tx = (await _db).transaction(_store, idbModeReadOnly);
    final rows = await tx.objectStore(_store).getAll(_range(prefix));
    await tx.completed;
    final result = <String, StoredDraft>{};
    for (final row in rows.cast<Map>()) {
      result[row['key'] as String] = (
        metadata: row['metadata'] as String,
        files: Map<String, Uint8List>.from(row['files'] as Map),
      );
    }
    return result;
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
