import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/config/app_config.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/providers.dart';

class ProjectState {
  const ProjectState({
    this.projects = const [],
    this.activeProjectId,
    this.members = const [],
    this.invitations = const [],
    this.isLoading = false,
    this.errorMessage,
    this.revokedNotice,
  });

  final List<ProjectSummary> projects;
  final String? activeProjectId;
  final List<ProjectMember> members;
  final List<InvitationInfo> invitations;
  final bool isLoading;
  final String? errorMessage;
  final String? revokedNotice;

  ProjectSummary? get activeProject {
    if (projects.isEmpty) return null;
    for (final p in projects) {
      if (p.id == activeProjectId) return p;
    }
    return projects.first;
  }

  ProjectState copyWith({
    List<ProjectSummary>? projects,
    String? activeProjectId,
    bool clearActiveProject = false,
    List<ProjectMember>? members,
    List<InvitationInfo>? invitations,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    String? revokedNotice,
    bool clearRevokedNotice = false,
  }) {
    return ProjectState(
      projects: projects ?? this.projects,
      activeProjectId: clearActiveProject
          ? null
          : (activeProjectId ?? this.activeProjectId),
      members: members ?? this.members,
      invitations: invitations ?? this.invitations,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      revokedNotice: clearRevokedNotice
          ? null
          : (revokedNotice ?? this.revokedNotice),
    );
  }
}

class ProjectController extends Notifier<ProjectState> {
  int _epoch = 0;
  @override
  ProjectState build() {
    _epoch++;
    final auth = ref.watch(authControllerProvider);
    if (!auth.isAuthenticated || auth.isInitializing) {
      return const ProjectState();
    }
    Future.microtask(loadProjects);
    return const ProjectState(isLoading: true);
  }

  Future<void> loadProjects({
    String? preferProjectId,
    bool silent = false,
  }) async {
    final token = ++_epoch;
    final user = ref.read(authControllerProvider).user;
    if (user == null) {
      state = const ProjectState();
      return;
    }
    if (!silent) state = state.copyWith(isLoading: true, clearError: true);
    try {
      final repo = ref.read(projectRepositoryProvider);
      final prefs = ref.read(sharedPreferencesProvider);
      final list = await repo.listProjects();
      if (token != _epoch) return;

      String? selectedId =
          preferProjectId ??
          state.activeProjectId ??
          prefs.getString(AppConfig.lastProjectKeyForUser(user.id));

      final exists = list.any((p) => p.id == selectedId);
      if (!exists) {
        selectedId = list.isNotEmpty ? list.first.id : null;
      }

      if (selectedId != null) {
        await prefs.setString(
          AppConfig.lastProjectKeyForUser(user.id),
          selectedId,
        );
      } else {
        await prefs.remove(AppConfig.lastProjectKeyForUser(user.id));
      }

      if (token != _epoch) return;
      final old = state.activeProject;
      final changed =
          old?.id != selectedId ||
          old?.role != list.where((p) => p.id == selectedId).firstOrNull?.role;
      if (changed) ref.read(recordRepositoryProvider).clearFileTokenCache();
      state = state.copyWith(
        members: changed ? const [] : state.members,
        invitations: changed ? const [] : state.invitations,
        revokedNotice: old != null && !list.any((p) => p.id == old.id)
            ? '你在当前项目的访问权限已变更'
            : null,
        projects: list,
        activeProjectId: selectedId,
        clearActiveProject: selectedId == null,
        isLoading: false,
        clearError: true,
      );

      if (selectedId != null) {
        await loadProjectDetails(selectedId);
      } else {
        state = state.copyWith(members: const [], invitations: const []);
      }
    } on AppError catch (e) {
      if (token != _epoch) return;
      if (e.kind == AppErrorKind.unauthenticated) {
        await ref.read(authControllerProvider.notifier).expireSession();
        return;
      }
      state = state.copyWith(isLoading: false, errorMessage: e.message);
    } catch (_) {
      if (token != _epoch) return;
      state = state.copyWith(isLoading: false, errorMessage: '加载项目失败，请稍后重试');
    }
  }

  Future<void> selectProject(String projectId) async {
    final token = ++_epoch;
    final user = ref.read(authControllerProvider).user;
    if (user == null) return;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(AppConfig.lastProjectKeyForUser(user.id), projectId);
    if (token != _epoch) return;
    state = state.copyWith(
      isLoading: false,
      activeProjectId: projectId,
      members: const [],
      invitations: const [],
      clearError: true,
    );
    await loadProjectDetails(projectId);
  }

  Future<void> loadProjectDetails(String projectId) async {
    final token = _epoch;
    final project = state.projects.where((p) => p.id == projectId).firstOrNull;
    if (project == null) return;
    final repo = ref.read(projectRepositoryProvider);
    try {
      final members = await repo.listMembers(projectId);
      var invitations = const <InvitationInfo>[];
      if (project.isFamilyMember) {
        invitations = await repo.listInvitations(projectId);
      }
      if (token != _epoch || state.activeProjectId != projectId) return;
      state = state.copyWith(
        members: members,
        invitations: invitations,
        clearError: true,
      );
    } on AppError catch (e) {
      if (token != _epoch || state.activeProjectId != projectId) return;
      if (e.isAccessLost) {
        await handleAccessRevoked();
        return;
      }
      state = state.copyWith(errorMessage: e.message);
    }
  }

  Future<void> renameProject(String name, {String? projectId}) async {
    final proj = projectId == null
        ? state.activeProject
        : state.projects.where((p) => p.id == projectId).firstOrNull;
    if (proj == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    final updated = await ref
        .read(projectRepositoryProvider)
        .renameProject(projectId: proj.id, name: name);
    state = state.copyWith(
      projects: [
        for (final p in state.projects)
          if (p.id == updated.id) updated else p,
      ],
    );
  }

  Future<ProjectSummary> createProject(String name) async {
    final created = await ref
        .read(projectRepositoryProvider)
        .createProject(name: name);
    await loadProjects(preferProjectId: created.id);
    return created;
  }

  Future<InvitationPreview> previewInvitation(String code) {
    return ref.read(projectRepositoryProvider).previewInvitation(code);
  }

  Future<ProjectSummary> acceptInvitation(String code) async {
    final joined = await ref
        .read(projectRepositoryProvider)
        .acceptInvitation(code);
    await ref.read(authControllerProvider.notifier).setPendingInviteCode('');
    await loadProjects(preferProjectId: joined.id);
    return joined;
  }

  Future<InvitationInfo> createInvitation({
    String role = 'family_admin',
  }) async {
    final proj = state.activeProject;
    if (proj == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    final created = await ref
        .read(projectRepositoryProvider)
        .createInvitation(projectId: proj.id, role: role);
    await loadProjectDetails(proj.id);
    return created;
  }

  Future<void> revokeInvitation(String invitationId) async {
    final proj = state.activeProject;
    if (proj == null) return;
    await ref
        .read(projectRepositoryProvider)
        .revokeInvitation(projectId: proj.id, invitationId: invitationId);
    await loadProjectDetails(proj.id);
  }

  Future<void> removeMember(String memberId) async {
    final proj = state.activeProject;
    if (proj == null) return;
    await ref
        .read(projectRepositoryProvider)
        .removeMember(projectId: proj.id, memberId: memberId);
    await loadProjectDetails(proj.id);
  }

  /// 撤权处理：立即清理受保护文件令牌缓存与订阅，并重新核对可见项目。
  Future<void> handleAccessRevoked() async {
    final recordRepo = ref.read(recordRepositoryProvider);
    _epoch++;
    recordRepo.clearFileTokenCache();
    state = const ProjectState(
      isLoading: true,
      revokedNotice: '访问权限已变更，已返回项目列表',
    );
    await loadProjects();
  }

  void clearRevokedNotice() {
    state = state.copyWith(clearRevokedNotice: true);
  }
}

final projectControllerProvider =
    NotifierProvider<ProjectController, ProjectState>(ProjectController.new);
