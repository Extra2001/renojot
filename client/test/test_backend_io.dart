import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:renojot/data/local/draft_backend.dart';
import 'package:renojot/data/local/draft_backend_io.dart';
import 'package:renojot/data/local/offline_queue_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Directory? _directory;
OfflineQueueStore createStore(SharedPreferences prefs) =>
    OfflineQueueStore(prefs, backend: _createBackend());

PlatformDraftBackend _createBackend() {
  if (_directory == null) {
    _directory = Directory.systemTemp.createTempSync('renojot-drafts');
    addTearDown(() {
      _directory!.deleteSync(recursive: true);
      _directory = null;
    });
  }
  return PlatformDraftBackend(directory: _directory);
}

Future<void> seedDrafts(Map<String, StoredDraft> rows) =>
    _createBackend().commit(rows, []);
