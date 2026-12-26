import 'package:http/http.dart' as http;
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/data/pocketbase/pb_client_factory.dart';

class SiteRepository {
  SiteRepository(this._holder);

  final PbClientHolder _holder;

  Future<List<SiteStage>> listStages(String projectId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/stages',
        method: 'GET',
      );
      final list = _asMap(raw)['items'] as List? ?? const [];
      return list
          .map((e) => SiteStage.fromJson(_asMap(e)))
          .toList(growable: false);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<List<SiteStage>> initDefaultStages(String projectId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/stages/init-defaults',
        method: 'POST',
      );
      final list = _asMap(raw)['items'] as List? ?? const [];
      return list
          .map((e) => SiteStage.fromJson(_asMap(e)))
          .toList(growable: false);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteStage> createStage({
    required String projectId,
    required String name,
    int sortOrder = 10,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/stages',
        method: 'POST',
        body: {'name': name.trim(), 'sortOrder': sortOrder},
      );
      return SiteStage.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteStage> updateStage({
    required String projectId,
    required String stageId,
    String? name,
    String? status,
  }) async {
    try {
      final body = <String, dynamic>{};
      if (name != null) body['name'] = name.trim();
      if (status != null) body['status'] = status;
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/stages/$stageId',
        method: 'PATCH',
        body: body,
      );
      return SiteStage.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteStage(String projectId, String stageId) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/stages/$stageId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<List<SiteTask>> listTasks(String projectId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/tasks',
        method: 'GET',
      );
      final list = _asMap(raw)['items'] as List? ?? const [];
      return list
          .map((e) => SiteTask.fromJson(_asMap(e)))
          .toList(growable: false);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteTask> createTask({
    required String projectId,
    required String title,
    String stageName = '',
    String dueDate = '',
    int priority = 2,
    String visibility = 'family',
    String relatedItemId = '',
    String notes = '',
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/tasks',
        method: 'POST',
        body: {
          'title': title.trim(),
          'stageName': stageName.trim(),
          'dueDate': dueDate.trim(),
          'priority': priority,
          'visibility': visibility,
          'notes': notes.trim(),
          if (relatedItemId.isNotEmpty) 'relatedItemId': relatedItemId,
        },
      );
      return SiteTask.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteTask(String projectId, String taskId) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/tasks/$taskId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteTask> updateTask({
    required String projectId,
    required String taskId,
    String? title,
    String? stageName,
    String? dueDate,
    int? priority,
    String? status,
    String? visibility,
    String? notes,
  }) async {
    try {
      final body = <String, dynamic>{};
      if (title != null) body['title'] = title.trim();
      if (stageName != null) body['stageName'] = stageName.trim();
      if (dueDate != null) body['dueDate'] = dueDate.trim();
      if (priority != null) body['priority'] = priority;
      if (status != null) body['status'] = status;
      if (visibility != null) body['visibility'] = visibility;
      if (notes != null) body['notes'] = notes.trim();
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/tasks/$taskId',
        method: 'PATCH',
        body: body,
      );
      return SiteTask.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteTask> updateTaskStatus({
    required String projectId,
    required String taskId,
    required String status,
  }) => updateTask(projectId: projectId, taskId: taskId, status: status);

  Future<List<SiteInspection>> listInspections(String projectId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/inspections',
        method: 'GET',
      );
      final list = _asMap(raw)['items'] as List? ?? const [];
      return list
          .map((e) => SiteInspection.fromJson(_asMap(e)))
          .toList(growable: false);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteInspection> createInspection({
    required String projectId,
    required String stageName,
    String roomName = '',
    String wallLabel = '',
    required String title,
    required String result,
    String recordId = '',
    String visibility = 'shared',
    String notes = '',
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/inspections',
        method: 'POST',
        body: {
          'stageName': stageName.trim(),
          'roomName': roomName.trim(),
          'wallLabel': wallLabel.trim(),
          'title': title.trim(),
          'result': result,
          if (recordId.isNotEmpty) 'recordId': recordId,
          'visibility': visibility,
          'notes': notes.trim(),
        },
      );
      return SiteInspection.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteInspection> updateInspection({
    required String projectId,
    required String inspectionId,
    required String stageName,
    String roomName = '',
    String wallLabel = '',
    required String title,
    required String result,
    String recordId = '',
    String notes = '',
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/inspections/$inspectionId',
        method: 'PATCH',
        body: {
          'stageName': stageName.trim(),
          'roomName': roomName.trim(),
          'wallLabel': wallLabel.trim(),
          'title': title.trim(),
          'result': result,
          'recordId': recordId,
          'notes': notes.trim(),
        },
      );
      return SiteInspection.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteInspection(String projectId, String inspectionId) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/inspections/$inspectionId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<({List<SiteIssue> items, int unresolvedCount})> listIssues(
    String projectId,
  ) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/issues',
        method: 'GET',
      );
      final map = _asMap(raw);
      final list = map['items'] as List? ?? const [];
      return (
        items: list
            .map((e) => SiteIssue.fromJson(_asMap(e)))
            .toList(growable: false),
        unresolvedCount: (map['unresolvedCount'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteIssue> createIssue({
    required String projectId,
    String inspectionId = '',
    String stageName = '',
    String roomName = '',
    String wallLabel = '',
    required String title,
    String description = '',
    String assigneeId = '',
    String dueDate = '',
    String beforeRecordId = '',
    String visibility = 'shared',
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/issues',
        method: 'POST',
        body: {
          if (inspectionId.isNotEmpty) 'inspectionId': inspectionId,
          'stageName': stageName.trim(),
          'roomName': roomName.trim(),
          'wallLabel': wallLabel.trim(),
          'title': title.trim(),
          'description': description.trim(),
          if (assigneeId.isNotEmpty) 'assigneeId': assigneeId,
          'dueDate': dueDate.trim(),
          if (beforeRecordId.isNotEmpty) 'beforeRecordId': beforeRecordId,
          'visibility': visibility,
        },
      );
      return SiteIssue.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteIssue> updateIssue({
    required String projectId,
    required String issueId,
    required String action,
    String afterRecordId = '',
    String feedbackNote = '',
    String reinspectionNote = '',
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/issues/$issueId',
        method: 'PATCH',
        body: {
          'action': action,
          if (afterRecordId.isNotEmpty) 'afterRecordId': afterRecordId,
          if (feedbackNote.trim().isNotEmpty)
            'feedbackNote': feedbackNote.trim(),
          if (reinspectionNote.trim().isNotEmpty)
            'reinspectionNote': reinspectionNote.trim(),
        },
      );
      return SiteIssue.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<SiteIssue> updateIssueDetails({
    required String projectId,
    required String issueId,
    required String title,
    String description = '',
    String stageName = '',
    String roomName = '',
    String wallLabel = '',
    String assigneeId = '',
    String dueDate = '',
    String beforeRecordId = '',
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/issues/$issueId',
        method: 'PATCH',
        body: {
          'action': 'edit',
          'title': title.trim(),
          'description': description.trim(),
          'stageName': stageName.trim(),
          'roomName': roomName.trim(),
          'wallLabel': wallLabel.trim(),
          'assigneeId': assigneeId,
          'dueDate': dueDate.trim(),
          'beforeRecordId': beforeRecordId,
        },
      );
      return SiteIssue.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteIssue(String projectId, String issueId) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/issues/$issueId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<String> exportStageReportCsv(
    String projectId, {
    String stageName = '',
  }) async {
    final uri =
        Uri.parse(
          '${_holder.baseUrl}/api/renovation/v1/projects/$projectId/export/stage-report.csv',
        ).replace(
          queryParameters: stageName.trim().isEmpty
              ? null
              : {'stageName': stageName.trim()},
        );
    final resp = await http.get(
      uri,
      headers: {'Authorization': 'Bearer ${_holder.client.authStore.token}'},
    );
    if (resp.statusCode != 200) {
      throw mapPocketBaseError(Exception('导出失败'));
    }
    return resp.body;
  }

  Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }
}
