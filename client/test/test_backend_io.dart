import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:renojot/data/local/draft_backend_io.dart';
import 'package:renojot/data/local/offline_queue_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Directory? _directory;
OfflineQueueStore createStore(SharedPreferences prefs) {
  if (_directory == null) {
    _directory = Directory.systemTemp.createTempSync('renojot-drafts');
    addTearDown(() {
      _directory!.deleteSync(recursive: true);
      _directory = null;
    });
  }
  return OfflineQueueStore(
    prefs,
    backend: PlatformDraftBackend(directory: _directory),
  );
}
