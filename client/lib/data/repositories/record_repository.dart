import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:renojot/data/models/models.dart';
import 'package:renojot/data/pocketbase/pb_client_factory.dart';

typedef RealtimeUnsubscribe = Future<void> Function();

class RecordRepository {
  RecordRepository(this._holder);

  final PbClientHolder _holder;

  Future<List<SiteRecord>> listRecords(
    String projectId, {
    String? authorId,
  }) async {
    try {
      final query = <String, dynamic>{};
      if (authorId != null && authorId.isNotEmpty) {
        query['createdBy'] = authorId;
      }
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/records',
        method: 'GET',
        query: query,
      );
      final items = _asMap(raw)['items'] as List? ?? const [];
      return items
          .map((e) => SiteRecord.fromJson(_asMap(e)))
          .toList(growable: false);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteRecord> createRecord({
    required String projectId,
    required String content,
    required String roomName,
    String wallLabel = '',
    required String stageName,
    String visibility = 'family',
    required String clientOpId,
    required List<PickedAttachment> files,
  }) async {
    try {
      if (files.isEmpty) {
        final raw = await _holder.client.send<dynamic>(
          '/api/renovation/v1/projects/$projectId/records',
          method: 'POST',
          body: {
            'content': content.trim(),
            'roomName': roomName.trim(),
            'wallLabel': wallLabel.trim(),
            'stageName': stageName.trim(),
            'visibility': visibility,
            'clientOpId': clientOpId,
          },
        );
        return SiteRecord.fromJson(_asMap(raw));
      }

      final multipartFiles = files
          .map(
            (f) => http.MultipartFile.fromBytes(
              'files',
              f.bytes,
              filename: f.name,
            ),
          )
          .toList(growable: false);

      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/records',
        method: 'POST',
        body: {
          'content': content.trim(),
          'roomName': roomName.trim(),
          'wallLabel': wallLabel.trim(),
          'stageName': stageName.trim(),
          'visibility': visibility,
          'clientOpId': clientOpId,
        },
        files: multipartFiles,
      );
      return SiteRecord.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteRecord> updateRecord({
    required String projectId,
    required String recordId,
    required int expectedRevision,
    String? content,
    String? appendNote,
    String? roomName,
    String? wallLabel,
    String? stageName,
  }) async {
    try {
      final body = <String, dynamic>{'expectedRevision': expectedRevision};
      if (content != null) body['content'] = content;
      if (appendNote != null && appendNote.trim().isNotEmpty) {
        body['appendNote'] = appendNote.trim();
      }
      if (roomName != null) body['roomName'] = roomName;
      if (wallLabel != null) body['wallLabel'] = wallLabel;
      if (stageName != null) body['stageName'] = stageName;

      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/records/$recordId',
        method: 'PATCH',
        body: body,
      );
      return SiteRecord.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteRecord> addAttachments({
    required String projectId,
    required String recordId,
    required String clientOpId,
    required List<PickedAttachment> files,
  }) async {
    try {
      final multipartFiles = files
          .map(
            (f) => http.MultipartFile.fromBytes(
              'files',
              f.bytes,
              filename: f.name,
            ),
          )
          .toList(growable: false);
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/records/$recordId/attachments',
        method: 'POST',
        body: {'clientOpId': clientOpId},
        files: multipartFiles,
      );
      return SiteRecord.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteRecord({
    required String projectId,
    required String recordId,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/records/$recordId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteRecord> deleteAttachment({
    required String projectId,
    required String recordId,
    required String attachmentId,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/records/$recordId/attachments/$attachmentId',
        method: 'DELETE',
      );
      return SiteRecord.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<String> getProtectedFileToken({bool forceRefresh = false}) =>
      _holder.getFileToken(forceRefresh: forceRefresh);

  void clearFileTokenCache() => _holder.clearFileTokenCache();

  String buildFileUrl(
    RecordAttachment attachment,
    String fileToken, {
    String? thumb,
  }) => _holder.buildProtectedFileUrl(attachment, fileToken, thumb: thumb);

  Future<RealtimeUnsubscribe> subscribeProjectUpdates({
    required String projectId,
    required String userId,
    required void Function(String collection) onChange,
    required void Function() onRevoked,
    required void Function(bool) onConnection,
  }) async {
    const collections = [
      'projects',
      'project_members',
      'records',
      'attachments',
      'items',
      'candidates',
      'quotes',
      'handoffs',
      'record_links',
      'transactions',
      'contracts',
      'changes',
      'stages',
      'tasks',
      'inspections',
      'issues',
    ];
    final pb = _holder.client;
    final rt = pb.realtime;
    void disconnected(dynamic _) => onConnection(false);
    rt.onDisconnect = disconnected;
    final unsubs = <RealtimeUnsubscribe>[];
    Future<void> close() async {
      if (rt.onDisconnect == disconnected) rt.onDisconnect = null;
      await Future.wait(unsubs.map((fn) => fn()));
    }

    try {
      await Future.wait(
        [
          // The SDK iterates its live listener list synchronously. Revocation
          // disposes the project subscriptions, so wait for dispatch to finish.
          rt.subscribe(
            'access_${userId}_$projectId',
            (_) => scheduleMicrotask(onRevoked),
          ),
          rt.subscribe('PB_CONNECT', (_) => onConnection(true)),
          for (final name in collections)
            pb.collection(name).subscribe('*', (event) {
              final record = event.record;
              final id = name == 'projects'
                  ? record?.id
                  : record?.getStringValue('project');
              if (id == projectId) onChange(name);
            }),
        ].map((sub) => sub.then(unsubs.add)),
      );
      return close;
    } catch (_) {
      await close();
      rethrow;
    }
  }

  Future<void> unsubscribeAll() async {
    try {
      await _holder.client.realtime.unsubscribe();
    } catch (_) {}
  }

  Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }
}
