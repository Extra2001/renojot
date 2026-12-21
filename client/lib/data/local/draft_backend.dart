import 'dart:typed_data';

typedef StoredDraft = ({String metadata, Map<String, Uint8List> files});

abstract interface class DraftBackend {
  Future<Map<String, StoredDraft>> read(String prefix);
  Future<void> commit(Map<String, StoredDraft> writes, List<String> deletes);
  Future<void> clear(String prefix);
}
