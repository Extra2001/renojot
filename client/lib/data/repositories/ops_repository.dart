import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/data/pocketbase/pb_client_factory.dart';

class ProjectQuota {
  const ProjectQuota({
    required this.usedBytes,
    required this.limitBytes,
    required this.fileCount,
  });

  final int usedBytes;
  final int limitBytes;
  final int fileCount;

  double get ratio =>
      limitBytes <= 0 ? 0 : (usedBytes / limitBytes).clamp(0.0, 1.0);

  factory ProjectQuota.fromJson(Map<String, dynamic> json) => ProjectQuota(
    usedBytes: (json['usedBytes'] is num)
        ? (json['usedBytes'] as num).toInt()
        : 0,
    limitBytes: (json['limitBytes'] is num)
        ? (json['limitBytes'] as num).toInt()
        : 0,
    fileCount: (json['fileCount'] is num)
        ? (json['fileCount'] as num).toInt()
        : 0,
  );
}

class AuditLogEntry {
  const AuditLogEntry({
    required this.id,
    required this.actorName,
    required this.action,
    required this.detail,
    required this.created,
  });

  final String id;
  final String actorName;
  final String action;
  final String detail;
  final String created;

  String get actionLabel {
    switch (action) {
      case 'transfer_ownership':
        return '转让项目所有权';
      case 'export_xlsx':
        return '导出项目表格';
      case 'export_archive':
        return '导出完整档案';
      default:
        return action;
    }
  }

  factory AuditLogEntry.fromJson(Map<String, dynamic> json) => AuditLogEntry(
    id: (json['id'] ?? '').toString(),
    actorName: (json['actorName'] ?? '').toString(),
    action: (json['action'] ?? '').toString(),
    detail: (json['detail'] ?? '').toString(),
    created: (json['created'] ?? '').toString(),
  );
}

class OpsRepository {
  OpsRepository(this._holder);

  final PbClientHolder _holder;

  Future<String> requestPasswordReset(String email) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/auth/password-reset/request',
        method: 'POST',
        body: {'email': email.trim()},
      );
      if (raw is Map && raw['message'] != null) {
        return raw['message'].toString();
      }
      return '已提交密码重置申请，请留意邮箱提示';
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteAccount(String password) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/auth/delete-account',
        method: 'POST',
        body: {'password': password},
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<ProjectQuota> getProjectQuota(String projectId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/quota',
        method: 'GET',
      );
      return ProjectQuota.fromJson(
        raw is Map ? Map<String, dynamic>.from(raw) : const {},
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<List<AuditLogEntry>> listAuditLogs(String projectId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/audit-logs',
        method: 'GET',
      );
      final map = raw is Map ? Map<String, dynamic>.from(raw) : const {};
      final list = map['items'] as List? ?? const [];
      return list
          .whereType<Map>()
          .map((e) => AuditLogEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> transferOwnership({
    required String projectId,
    required String targetMemberId,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/transfer-ownership',
        method: 'POST',
        body: {'targetMemberId': targetMemberId},
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteProject({
    required String projectId,
    required String confirmName,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId',
        method: 'DELETE',
        body: {'confirmName': confirmName.trim()},
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<Uint8List> downloadProjectXlsx(String projectId) => _downloadBinary(
    '/api/renovation/v1/projects/$projectId/export/project.xlsx',
  );

  Future<Uint8List> downloadProjectArchiveZip(String projectId) =>
      _downloadBinary(
        '/api/renovation/v1/projects/$projectId/export/archive.zip',
      );

  Future<Uint8List> _downloadBinary(String path) async {
    final uri = Uri.parse('${_holder.baseUrl}$path');
    final resp = await http.get(
      uri,
      headers: {'Authorization': 'Bearer ${_holder.client.authStore.token}'},
    );
    if (resp.statusCode != 200) {
      throw const AppError(
        kind: AppErrorKind.unknown,
        message: '导出文件失败，请确认当前账号拥有家庭成员权限后重试',
      );
    }
    return resp.bodyBytes;
  }
}
