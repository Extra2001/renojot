import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'draft_backend.dart';

Future<String> attachmentHash(Uint8List bytes) =>
    Isolate.run(() => sha256.convert(bytes).toString());

class PlatformDraftBackend implements DraftBackend {
  PlatformDraftBackend({this.directory});
  final Directory? directory;

  Future<T> _run<T>(T Function(Database, Directory) action) async {
    final root =
        directory ??
        Directory(
          '${(await getApplicationSupportDirectory()).path}/renojot-drafts',
        );
    return Isolate.run(() => _withDatabase(root, action));
  }

  T _withDatabase<T>(Directory root, T Function(Database, Directory) action) {
    root.createSync(recursive: true);
    final db = sqlite3.open('${root.path}/drafts.sqlite');
    try {
      db.execute('PRAGMA secure_delete=ON');
      db.execute(
        'CREATE TABLE IF NOT EXISTS drafts (id TEXT PRIMARY KEY, metadata TEXT NOT NULL, refs TEXT NOT NULL)',
      );
      return action(db, root);
    } finally {
      db.close();
    }
  }

  String _hash(String value) => sha256.convert(utf8.encode(value)).toString();
  Directory _user(Directory root, String key) =>
      Directory('${root.path}/${_hash(key.split("/").first)}');
  Directory _folder(Directory root, String key) =>
      Directory('${_user(root, key).path}/${_hash(key)}');

  @override
  Future<Map<String, String>> readMetadata(String prefix) => _run(
    (db, _) => {
      for (final row in db.select(
        'SELECT id, metadata FROM drafts WHERE instr(id,?)=1',
        [prefix],
      ))
        row['id'] as String: row['metadata'] as String,
    },
  );

  @override
  Future<StoredDraft> readDraft(String key) => _run((db, root) {
    final row = db.select('SELECT metadata, refs FROM drafts WHERE id=?', [
      key,
    ]).single;
    final files = <String, Uint8List>{};
    for (final ref
        in (jsonDecode(row['refs'] as String) as List).cast<String>()) {
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(ref)) {
        throw const FormatException('附件引用无效');
      }
      files[ref] = File('${_folder(root, key).path}/$ref').readAsBytesSync();
    }
    return (metadata: row['metadata'] as String, files: files);
  });

  @override
  Future<void> commit(Map<String, StoredDraft> writes, List<String> deletes) =>
      _run((db, root) {
        // Flush immutable originals before publishing their references. An interrupted
        // write can leave an unreferenced file, never a partially replaced original.
        db.execute('BEGIN IMMEDIATE');
        try {
          for (final entry in writes.entries) {
            final folder = _folder(root, entry.key);
            final draft = entry.value;
            if (draft.files.isNotEmpty) folder.createSync(recursive: true);
            for (final file in draft.files.entries) {
              final path = '${folder.path}/${file.key}';
              if (!File(path).existsSync()) {
                File('$path.tmp')
                  ..writeAsBytesSync(file.value, flush: true)
                  ..renameSync(path);
              }
            }
            db.execute('INSERT OR REPLACE INTO drafts VALUES (?,?,?)', [
              entry.key,
              draft.metadata,
              jsonEncode(draft.files.keys.toList()),
            ]);
          }
          for (final key in deletes) {
            db.execute('DELETE FROM drafts WHERE id=?', [key]);
          }
          db.execute('COMMIT');
        } catch (_) {
          db.execute('ROLLBACK');
          rethrow;
        }
        for (final key in [...deletes, ...writes.keys]) {
          final folder = _folder(root, key);
          if (!folder.existsSync()) continue;
          final keep = writes[key]?.files;
          if (keep == null || keep.isEmpty) {
            folder.deleteSync(recursive: true);
          } else {
            for (final file in folder.listSync()) {
              if (!keep.containsKey(file.uri.pathSegments.last)) {
                file.deleteSync();
              }
            }
          }
        }
      });

  @override
  Future<void> clear(String prefix) => _run((db, root) {
    db.execute('DELETE FROM drafts WHERE instr(id,?)=1', [prefix]);
    final dir = _user(root, prefix);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
}
