import 'package:renojot/data/local/offline_queue_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

OfflineQueueStore createStore(SharedPreferences prefs) =>
    OfflineQueueStore(prefs);
