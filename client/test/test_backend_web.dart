import 'package:idb_shim/idb_client_native.dart';
import 'package:renojot/data/local/draft_backend.dart';
import 'package:renojot/data/local/offline_queue_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

OfflineQueueStore createStore(SharedPreferences prefs) =>
    OfflineQueueStore(prefs);

// Open v1 before the application to exercise the in-place upgrade.
Future<void> seedDrafts(Map<String, StoredDraft> rows) async {
  final db = await idbFactoryNative.open(
    'renojot-offline',
    version: 1,
    onUpgradeNeeded: (event) => event.database.createObjectStore('drafts'),
  );
  try {
    final tx = db.transaction('drafts', idbModeReadWrite);
    await Future.wait<dynamic>([
      tx.completed,
      for (final e in rows.entries)
        tx.objectStore('drafts').put({
          'key': e.key,
          'metadata': e.value.metadata,
          'files': e.value.files,
        }, e.key),
    ]);
  } finally {
    db.close();
  }
}
