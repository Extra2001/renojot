import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/providers.dart';

class SiteState {
  const SiteState({
    this.projectId,
    this.stages = const [],
    this.tasks = const [],
    this.inspections = const [],
    this.issues = const [],
    this.unresolvedIssueCount = 0,
    this.isLoading = false,
    this.errorMessage,
  });

  final String? projectId;
  final List<SiteStage> stages;
  final List<SiteTask> tasks;
  final List<SiteInspection> inspections;
  final List<SiteIssue> issues;
  final int unresolvedIssueCount;
  final bool isLoading;
  final String? errorMessage;

  /// 首页展示当前节点最优先的 4 条未完成待办。
  List<SiteTask> get topFourOpenTasks =>
      tasks.where((t) => !t.isDone).take(4).toList(growable: false);

  SiteState copyWith({
    String? projectId,
    List<SiteStage>? stages,
    List<SiteTask>? tasks,
    List<SiteInspection>? inspections,
    List<SiteIssue>? issues,
    int? unresolvedIssueCount,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SiteState(
      projectId: projectId ?? this.projectId,
      stages: stages ?? this.stages,
      tasks: tasks ?? this.tasks,
      inspections: inspections ?? this.inspections,
      issues: issues ?? this.issues,
      unresolvedIssueCount: unresolvedIssueCount ?? this.unresolvedIssueCount,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class SiteController extends Notifier<SiteState> {
  @override
  SiteState build() {
    final auth = ref.watch(authControllerProvider);
    final (projectId, _) = ref.watch(
      projectControllerProvider.select(
        (s) => (s.activeProject?.id, s.activeProject?.role),
      ),
    );
    if (!auth.isAuthenticated || projectId == null) {
      return const SiteState();
    }
    Future.microtask(() => refresh(projectId: projectId));
    return SiteState(projectId: projectId, isLoading: true);
  }

  Future<void> refresh({String? projectId, bool silent = false}) async {
    final targetId = projectId ?? state.projectId;
    if (targetId == null || state.projectId != targetId) return;
    if (!silent) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    final repo = ref.read(siteRepositoryProvider);
    try {
      final results = await Future.wait([
        repo.listStages(targetId),
        repo.listTasks(targetId),
        repo.listInspections(targetId),
        repo.listIssues(targetId),
      ]);
      if (state.projectId != targetId) return;
      final issueRes =
          results[3] as ({List<SiteIssue> items, int unresolvedCount});
      state = state.copyWith(
        stages: results[0] as List<SiteStage>,
        tasks: results[1] as List<SiteTask>,
        inspections: results[2] as List<SiteInspection>,
        issues: issueRes.items,
        unresolvedIssueCount: issueRes.unresolvedCount,
        isLoading: false,
        clearError: true,
      );
    } on AppError catch (e) {
      if (state.projectId != targetId) return;
      state = state.copyWith(isLoading: false, errorMessage: e.message);
    }
  }

  Future<void> initDefaultStages() async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref.read(siteRepositoryProvider).initDefaultStages(pid);
    await refresh(projectId: pid, silent: true);
  }

  Future<void> createStage(String name) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref
        .read(siteRepositoryProvider)
        .createStage(
          projectId: pid,
          name: name,
          sortOrder: state.stages.length + 1,
        );
    await refresh(projectId: pid, silent: true);
  }

  Future<void> updateStageStatus(String stageId, String status) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref
        .read(siteRepositoryProvider)
        .updateStage(projectId: pid, stageId: stageId, status: status);
    await refresh(projectId: pid, silent: true);
  }

  Future<void> renameStage(String stageId, String name) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref
        .read(siteRepositoryProvider)
        .updateStage(projectId: pid, stageId: stageId, name: name);
    await refresh(projectId: pid, silent: true);
  }

  Future<void> deleteStage(String stageId) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref.read(siteRepositoryProvider).deleteStage(pid, stageId);
    await refresh(projectId: pid, silent: true);
  }

  Future<void> deleteTask(String taskId) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref.read(siteRepositoryProvider).deleteTask(pid, taskId);
    await refresh(projectId: pid, silent: true);
  }

  Future<void> createTask({
    required String title,
    String stageName = '',
    String dueDate = '',
    int priority = 2,
    String visibility = 'family',
    String relatedItemId = '',
    String notes = '',
  }) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref
        .read(siteRepositoryProvider)
        .createTask(
          projectId: pid,
          title: title,
          stageName: stageName,
          dueDate: dueDate,
          priority: priority,
          visibility: visibility,
          relatedItemId: relatedItemId,
          notes: notes,
        );
    await refresh(projectId: pid, silent: true);
  }

  Future<void> toggleTask(SiteTask task) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref
        .read(siteRepositoryProvider)
        .updateTaskStatus(
          projectId: pid,
          taskId: task.id,
          status: task.isDone ? 'open' : 'done',
        );
    await refresh(projectId: pid, silent: true);
  }

  Future<void> updateTask({
    required String taskId,
    required String title,
    required String stageName,
    required String dueDate,
    required int priority,
    required String visibility,
    required String notes,
  }) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref
        .read(siteRepositoryProvider)
        .updateTask(
          projectId: pid,
          taskId: taskId,
          title: title,
          stageName: stageName,
          dueDate: dueDate,
          priority: priority,
          visibility: visibility,
          notes: notes,
        );
    await refresh(projectId: pid, silent: true);
  }

  Future<void> createInspection({
    required String stageName,
    String roomName = '',
    String wallLabel = '',
    required String title,
    required String result,
    String recordId = '',
    String visibility = 'shared',
    String notes = '',
  }) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref
        .read(siteRepositoryProvider)
        .createInspection(
          projectId: pid,
          stageName: stageName,
          roomName: roomName,
          wallLabel: wallLabel,
          title: title,
          result: result,
          recordId: recordId,
          visibility: visibility,
          notes: notes,
        );
    await refresh(projectId: pid, silent: true);
  }

  Future<void> updateInspection({
    required String inspectionId,
    required String stageName,
    String roomName = '',
    String wallLabel = '',
    required String title,
    required String result,
    String recordId = '',
    String notes = '',
  }) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref
        .read(siteRepositoryProvider)
        .updateInspection(
          projectId: pid,
          inspectionId: inspectionId,
          stageName: stageName,
          roomName: roomName,
          wallLabel: wallLabel,
          title: title,
          result: result,
          recordId: recordId,
          notes: notes,
        );
    await refresh(projectId: pid, silent: true);
  }

  Future<void> deleteInspection(String inspectionId) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref.read(siteRepositoryProvider).deleteInspection(pid, inspectionId);
    await refresh(projectId: pid, silent: true);
  }

  Future<void> createIssue({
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
    final pid = state.projectId;
    if (pid == null) return;
    await ref
        .read(siteRepositoryProvider)
        .createIssue(
          projectId: pid,
          inspectionId: inspectionId,
          stageName: stageName,
          roomName: roomName,
          wallLabel: wallLabel,
          title: title,
          description: description,
          assigneeId: assigneeId,
          dueDate: dueDate,
          beforeRecordId: beforeRecordId,
          visibility: visibility,
        );
    await refresh(projectId: pid, silent: true);
  }

  Future<void> updateIssueDetails({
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
    final pid = state.projectId;
    if (pid == null) return;
    await ref
        .read(siteRepositoryProvider)
        .updateIssueDetails(
          projectId: pid,
          issueId: issueId,
          title: title,
          description: description,
          stageName: stageName,
          roomName: roomName,
          wallLabel: wallLabel,
          assigneeId: assigneeId,
          dueDate: dueDate,
          beforeRecordId: beforeRecordId,
        );
    await refresh(projectId: pid, silent: true);
  }

  Future<void> deleteIssue(String issueId) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref.read(siteRepositoryProvider).deleteIssue(pid, issueId);
    await refresh(projectId: pid, silent: true);
  }

  Future<void> updateIssue({
    required String issueId,
    required String action,
    String afterRecordId = '',
    String feedbackNote = '',
    String reinspectionNote = '',
  }) async {
    final pid = state.projectId;
    if (pid == null) return;
    await ref
        .read(siteRepositoryProvider)
        .updateIssue(
          projectId: pid,
          issueId: issueId,
          action: action,
          afterRecordId: afterRecordId,
          feedbackNote: feedbackNote,
          reinspectionNote: reinspectionNote,
        );
    await refresh(projectId: pid, silent: true);
  }

  Future<String> exportStageReportCsv({String stageName = ''}) {
    final pid = state.projectId;
    if (pid == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    return ref
        .read(siteRepositoryProvider)
        .exportStageReportCsv(pid, stageName: stageName);
  }
}

final siteControllerProvider = NotifierProvider<SiteController, SiteState>(
  SiteController.new,
);
