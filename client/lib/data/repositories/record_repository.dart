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
    required String stageName,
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
            'stageName': stageName.trim(),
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
          'stageName': stageName.trim(),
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
    String? stageName,
  }) async {
    try {
      final body = <String, dynamic>{'expectedRevision': expectedRevision};
      if (content != null) body['content'] = content;
      if (appendNote != null && appendNote.trim().isNotEmpty) {
        body['appendNote'] = appendNote.trim();
      }
      if (roomName != null) body['roomName'] = roomName;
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

  Future<String> getProtectedFileToken({bool forceRefresh = false}) =>
      _holder.getFileToken(forceRefresh: forceRefresh);

  void clearFileTokenCache() => _holder.clearFileTokenCache();

  String buildFileUrl(
    RecordAttachment attachment,
    String fileToken, {
    String? thumb,
  }) => _holder.buildProtectedFileUrl(attachment, fileToken, thumb: thumb);

  /// 订阅当前项目的实时记录与附件变更（PocketBase 内置 SSE），收到事件后通知状态层拉取权威数据。
  Future<RealtimeUnsubscribe> subscribeProjectUpdates({
    required String projectId,
    required void Function() onChange,
  }) async {
    final unsubRecords = await _holder.client.collection('records').subscribe(
      '*',
      (e) {
        final recProject = e.record?.getStringValue('project') ?? '';
        if (recProject.isEmpty || recProject == projectId) {
          onChange();
        }
      },
    );
    final unsubAtts = await _holder.client.collection('attachments').subscribe(
      '*',
      (e) {
        final attProject = e.record?.getStringValue('project') ?? '';
        if (attProject.isEmpty || attProject == projectId) {
          onChange();
        }
      },
    );
    return () async {
      try {
        await unsubRecords();
      } catch (_) {}
      try {
        await unsubAtts();
      } catch (_) {}
    };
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
