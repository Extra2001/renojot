import 'package:renojot/data/models/models.dart';
import 'package:renojot/data/pocketbase/pb_client_factory.dart';

class ProjectRepository {
  ProjectRepository(this._holder);

  final PbClientHolder _holder;

  Future<List<ProjectSummary>> listProjects() async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects',
        method: 'GET',
      );
      final map = _asMap(raw);
      final items = map['items'] as List? ?? const [];
      return items
          .map((e) => ProjectSummary.fromJson(_asMap(e)))
          .toList(growable: false);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<ProjectSummary> createProject({required String name}) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects',
        method: 'POST',
        body: {'name': name.trim()},
      );
      return ProjectSummary.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<ProjectSummary> renameProject({
    required String projectId,
    required String name,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId',
        method: 'PATCH',
        body: {'name': name.trim()},
      );
      return ProjectSummary.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<List<ProjectMember>> listMembers(String projectId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/members',
        method: 'GET',
      );
      final items = _asMap(raw)['items'] as List? ?? const [];
      return items
          .map((e) => ProjectMember.fromJson(_asMap(e)))
          .toList(growable: false);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> removeMember({
    required String projectId,
    required String memberId,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/members/$memberId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<List<InvitationInfo>> listInvitations(String projectId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/invitations',
        method: 'GET',
      );
      final items = _asMap(raw)['items'] as List? ?? const [];
      return items
          .map((e) => InvitationInfo.fromJson(_asMap(e)))
          .toList(growable: false);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<InvitationInfo> createInvitation({
    required String projectId,
    String role = 'family_admin',
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/invitations',
        method: 'POST',
        body: {'role': role},
      );
      return InvitationInfo.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<InvitationInfo> revokeInvitation({
    required String projectId,
    required String invitationId,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/invitations/$invitationId/revoke',
        method: 'POST',
      );
      return InvitationInfo.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<InvitationPreview> previewInvitation(String code) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/invitations/preview',
        method: 'POST',
        body: {'code': code.trim()},
      );
      return InvitationPreview.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<ProjectSummary> acceptInvitation(String code) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/invitations/accept',
        method: 'POST',
        body: {'code': code.trim()},
      );
      return ProjectSummary.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }
}
