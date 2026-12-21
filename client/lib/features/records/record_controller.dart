import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/data/repositories/record_repository.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/providers.dart';
import 'package:uuid/uuid.dart';

class RecordListState {
  const RecordListState({
    this.projectId,
    this.records = const [],
    this.pendingDrafts = const [],
    this.composeDraft = const ComposeDraft(),
    this.filterAuthorId,
    this.selectedRecordId,
    this.fileToken,
    this.isLoading = false,
    this.isRealtimeConnected = false,
    this.errorMessage,
  });

  final String? projectId;
  final List<SiteRecord> records;
  final List<PendingRecordDraft> pendingDrafts;
  final ComposeDraft composeDraft;
  final String? filterAuthorId;
  final String? selectedRecordId;
  final String? fileToken;
  final bool isLoading;
  final bool isRealtimeConnected;
  final String? errorMessage;

  List<SiteRecord> get visibleRecords {
    if (filterAuthorId == null || filterAuthorId!.isEmpty) {
      return records;
    }
    return records
        .where((r) => r.createdBy == filterAuthorId)
        .toList(growable: false);
  }

  List<PendingRecordDraft> get currentProjectPending {
    if (projectId == null) return const [];
    return pendingDrafts
        .where((d) => d.projectId == projectId)
        .toList(growable: false);
  }

  SiteRecord? get selectedRecord {
    final list = visibleRecords;
    if (list.isEmpty) return null;
    if (selectedRecordId != null) {
      for (final r in list) {
        if (r.id == selectedRecordId) return r;
      }
    }
    return list.first;
  }

  RecordListState copyWith({
    String? projectId,
    bool clearProjectId = false,
    List<SiteRecord>? records,
    List<PendingRecordDraft>? pendingDrafts,
    ComposeDraft? composeDraft,
    String? filterAuthorId,
    bool clearFilterAuthor = false,
    String? selectedRecordId,
    bool clearSelectedRecord = false,
    String? fileToken,
    bool clearFileToken = false,
    bool? isLoading,
    bool? isRealtimeConnected,
    String? errorMessage,
    bool clearError = false,
  }) {
    return RecordListState(
      projectId: clearProjectId ? null : (projectId ?? this.projectId),
      records: records ?? this.records,
      pendingDrafts: pendingDrafts ?? this.pendingDrafts,
      composeDraft: composeDraft ?? this.composeDraft,
      filterAuthorId: clearFilterAuthor
          ? null
          : (filterAuthorId ?? this.filterAuthorId),
      selectedRecordId: clearSelectedRecord
          ? null
          : (selectedRecordId ?? this.selectedRecordId),
      fileToken: clearFileToken ? null : (fileToken ?? this.fileToken),
      isLoading: isLoading ?? this.isLoading,
      isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class RecordController extends Notifier<RecordListState> {
  static const _uuid = Uuid();
  RealtimeUnsubscribe? _unsub;
  bool _refreshQueued = false;

  @override
  RecordListState build() {
    ref.onDispose(() {
      _teardownRealtime();
    });

    final auth = ref.watch(authControllerProvider);
    final activeProjectId = ref.watch(
      projectControllerProvider.select((s) => s.activeProject?.id),
    );

    if (!auth.isAuthenticated || activeProjectId == null) {
      Future.microtask(_teardownRealtime);
      return const RecordListState();
    }

    Future.microtask(() => _switchProject(activeProjectId));
    return RecordListState(projectId: activeProjectId, isLoading: true);
  }

  Future<void> _teardownRealtime() async {
    final fn = _unsub;
    _unsub = null;
    if (fn != null) {
      await fn();
    }
  }

  Future<void> _switchProject(String projectId) async {
    await _teardownRealtime();
    ref.read(recordRepositoryProvider).clearFileTokenCache();
    await refresh(projectId: projectId);
    await _connectRealtime(projectId);
  }

  Future<void> _connectRealtime(String projectId) async {
    final repo = ref.read(recordRepositoryProvider);
    try {
      _unsub = await repo.subscribeProjectUpdates(
        projectId: projectId,
        onChange: () {
          if (_refreshQueued) return;
          _refreshQueued = true;
          Future.delayed(const Duration(milliseconds: 120), () async {
            _refreshQueued = false;
            if (state.projectId == projectId) {
              await refresh(projectId: projectId, silent: true);
              await ref
                  .read(itemControllerProvider.notifier)
                  .refresh(projectId: projectId, silent: true);
              await ref
                  .read(financeControllerProvider.notifier)
                  .refresh(projectId: projectId, silent: true);
            }
          });
        },
      );
      if (state.projectId == projectId) {
        state = state.copyWith(isRealtimeConnected: true);
      }
    } catch (_) {
      if (state.projectId == projectId) {
        state = state.copyWith(isRealtimeConnected: false);
      }
    }
  }

  Future<void> refresh({String? projectId, bool silent = false}) async {
    final targetId = projectId ?? state.projectId;
    if (targetId == null) return;
    if (!silent) {
      state = state.copyWith(isLoading: true, clearError: true);
    }

    final repo = ref.read(recordRepositoryProvider);
    try {
      final list = await repo.listRecords(targetId);
      String? fileToken;
      if (list.any((r) => r.attachments.isNotEmpty)) {
        fileToken = await repo.getProtectedFileToken();
      }
      if (state.projectId != targetId) return;
      state = state.copyWith(
        records: list,
        fileToken: fileToken ?? state.fileToken,
        isLoading: false,
        clearError: true,
      );
    } on AppError catch (e) {
      if (e.kind == AppErrorKind.unauthenticated) {
        await ref.read(authControllerProvider.notifier).logout();
        return;
      }
      if (e.isAccessLost) {
        // 撤权后立即清理本地记录缓存与订阅
        await _teardownRealtime();
        state = const RecordListState();
        await ref
            .read(projectControllerProvider.notifier)
            .handleAccessRevoked();
        return;
      }
      state = state.copyWith(isLoading: false, errorMessage: e.message);
    } catch (_) {
      state = state.copyWith(isLoading: false, errorMessage: '刷新记录失败，请检查网络');
    }
  }

  Future<void> reconnectAndSync() async {
    final targetId = state.projectId;
    if (targetId == null) return;
    await ref
        .read(projectControllerProvider.notifier)
        .loadProjects(preferProjectId: targetId);
    await _switchProject(targetId);
  }

  void setFilterAuthor(String? authorId) {
    state = state.copyWith(
      filterAuthorId: authorId,
      clearFilterAuthor: authorId == null || authorId.isEmpty,
    );
  }

  void selectRecord(String? recordId) {
    state = state.copyWith(
      selectedRecordId: recordId,
      clearSelectedRecord: recordId == null,
    );
  }

  void updateComposeDraft(ComposeDraft draft) {
    state = state.copyWith(composeDraft: draft);
  }

  void clearComposeDraft() {
    state = state.copyWith(composeDraft: const ComposeDraft());
  }

  /// 提交随手拍记录。网络失败时保留为“未同步”草稿并保留同一 clientOpId，重试后服务端幂等去重仅存一份。
  Future<({bool synced, String? error})> submitRecord({
    required String content,
    required String roomName,
    required String stageName,
    required List<PickedAttachment> files,
    String? existingClientOpId,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) {
      return (synced: false, error: '请先选择项目');
    }
    final trimmedContent = content.trim();
    if (trimmedContent.isEmpty && files.isEmpty) {
      return (synced: false, error: '请填写一句话或至少选择一张照片');
    }

    final opId = (existingClientOpId != null && existingClientOpId.isNotEmpty)
        ? existingClientOpId
        : _uuid.v4();

    try {
      final created = await ref
          .read(recordRepositoryProvider)
          .createRecord(
            projectId: projectId,
            content: trimmedContent,
            roomName: roomName,
            stageName: stageName,
            clientOpId: opId,
            files: files,
          );
      clearComposeDraft();
      _upsertRecord(created);
      await refresh(projectId: projectId, silent: true);
      return (synced: true, error: null);
    } on AppError catch (e) {
      if (e.isAccessLost) {
        await _teardownRealtime();
        state = const RecordListState();
        await ref
            .read(projectControllerProvider.notifier)
            .handleAccessRevoked();
        return (synced: false, error: '你已无权访问该项目');
      }
      if (e.isNetwork) {
        final pending = PendingRecordDraft(
          clientOpId: opId,
          projectId: projectId,
          content: trimmedContent,
          roomName: roomName.trim(),
          stageName: stageName.trim(),
          files: List.unmodifiable(files),
          createdAt: DateTime.now(),
          errorMessage: e.message,
        );
        final nextPending = [
          pending,
          ...state.pendingDrafts.where((d) => d.clientOpId != opId),
        ];
        state = state.copyWith(
          pendingDrafts: nextPending,
          composeDraft: const ComposeDraft(),
        );
        return (synced: false, error: '当前网络不太稳定，已暂存在本机，恢复后可一键重发');
      }
      return (synced: false, error: e.message);
    }
  }

  Future<String?> retryPendingDraft(String clientOpId) async {
    final idx = state.pendingDrafts.indexWhere(
      (d) => d.clientOpId == clientOpId,
    );
    if (idx < 0) return null;
    final draft = state.pendingDrafts[idx];

    state = state.copyWith(
      pendingDrafts: [
        for (final d in state.pendingDrafts)
          if (d.clientOpId == clientOpId) d.copyWith(isRetrying: true) else d,
      ],
    );

    try {
      final created = await ref
          .read(recordRepositoryProvider)
          .createRecord(
            projectId: draft.projectId,
            content: draft.content,
            roomName: draft.roomName,
            stageName: draft.stageName,
            clientOpId: draft.clientOpId,
            files: draft.files,
          );
      state = state.copyWith(
        pendingDrafts: state.pendingDrafts
            .where((d) => d.clientOpId != clientOpId)
            .toList(growable: false),
      );
      if (state.projectId == draft.projectId) {
        _upsertRecord(created);
        await refresh(projectId: draft.projectId, silent: true);
      }
      return null;
    } on AppError catch (e) {
      state = state.copyWith(
        pendingDrafts: [
          for (final d in state.pendingDrafts)
            if (d.clientOpId == clientOpId)
              d.copyWith(isRetrying: false, errorMessage: e.message)
            else
              d,
        ],
      );
      return e.message;
    }
  }

  void discardPendingDraft(String clientOpId) {
    state = state.copyWith(
      pendingDrafts: state.pendingDrafts
          .where((d) => d.clientOpId != clientOpId)
          .toList(growable: false),
    );
  }

  Future<SiteRecord> updateRecord({
    required String recordId,
    required int expectedRevision,
    String? content,
    String? appendNote,
    String? roomName,
    String? stageName,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '未选择项目');
    }
    final updated = await ref
        .read(recordRepositoryProvider)
        .updateRecord(
          projectId: projectId,
          recordId: recordId,
          expectedRevision: expectedRevision,
          content: content,
          appendNote: appendNote,
          roomName: roomName,
          stageName: stageName,
        );
    _upsertRecord(updated);
    return updated;
  }

  Future<SiteRecord> addAttachments({
    required String recordId,
    required List<PickedAttachment> files,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '未选择项目');
    }
    final updated = await ref
        .read(recordRepositoryProvider)
        .addAttachments(
          projectId: projectId,
          recordId: recordId,
          clientOpId: _uuid.v4(),
          files: files,
        );
    final token = await ref
        .read(recordRepositoryProvider)
        .getProtectedFileToken();
    state = state.copyWith(fileToken: token);
    _upsertRecord(updated);
    return updated;
  }

  void applyServerLatest(SiteRecord latest) {
    _upsertRecord(latest);
  }

  String? buildFileUrl(RecordAttachment att, {String? thumb}) {
    final token = state.fileToken;
    if (token == null || token.isEmpty) return null;
    return ref
        .read(recordRepositoryProvider)
        .buildFileUrl(att, token, thumb: thumb);
  }

  void _upsertRecord(SiteRecord record) {
    final next = [record, ...state.records.where((r) => r.id != record.id)];
    next.sort((a, b) => b.created.compareTo(a.created));
    state = state.copyWith(records: next, selectedRecordId: record.id);
  }
}

final recordControllerProvider =
    NotifierProvider<RecordController, RecordListState>(RecordController.new);
