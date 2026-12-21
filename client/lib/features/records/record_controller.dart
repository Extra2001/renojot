import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/data/repositories/record_repository.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/providers.dart';
import 'package:renojot/features/site/site_controller.dart';
import 'package:uuid/uuid.dart';

class RecordListState {
  const RecordListState({
    this.projectId,
    this.records = const [],
    this.pendingDrafts = const [],
    this.composeDraft = const ComposeDraft(),
    this.filterAuthorId,
    this.filterRoom,
    this.filterWall,
    this.filterStage,
    this.searchQuery = '',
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
  final String? filterRoom;
  final String? filterWall;
  final String? filterStage;
  final String searchQuery;
  final String? selectedRecordId;
  final String? fileToken;
  final bool isLoading;
  final bool isRealtimeConnected;
  final String? errorMessage;

  bool get hasActiveFilters =>
      (filterAuthorId != null && filterAuthorId!.isNotEmpty) ||
      (filterRoom != null && filterRoom!.isNotEmpty) ||
      (filterWall != null && filterWall!.isNotEmpty) ||
      (filterStage != null && filterStage!.isNotEmpty) ||
      searchQuery.trim().isNotEmpty;

  List<String> get availableRooms {
    final set = <String>{};
    for (final r in records) {
      if (r.roomName.trim().isNotEmpty) set.add(r.roomName.trim());
    }
    return set.toList()..sort();
  }

  List<String> get availableWalls {
    final set = <String>{};
    for (final r in records) {
      if (filterRoom != null &&
          filterRoom!.isNotEmpty &&
          r.roomName.trim() != filterRoom) {
        continue;
      }
      if (r.wallLabel.trim().isNotEmpty) set.add(r.wallLabel.trim());
    }
    return set.toList()..sort();
  }

  List<String> get availableStages {
    final set = <String>{};
    for (final r in records) {
      if (r.stageName.trim().isNotEmpty) set.add(r.stageName.trim());
    }
    return set.toList()..sort();
  }

  List<SiteRecord> get visibleRecords {
    final q = searchQuery.trim().toLowerCase();
    return records
        .where((r) {
          if (filterAuthorId != null &&
              filterAuthorId!.isNotEmpty &&
              r.createdBy != filterAuthorId) {
            return false;
          }
          if (filterRoom != null &&
              filterRoom!.isNotEmpty &&
              r.roomName.trim() != filterRoom) {
            return false;
          }
          if (filterWall != null &&
              filterWall!.isNotEmpty &&
              r.wallLabel.trim() != filterWall) {
            return false;
          }
          if (filterStage != null &&
              filterStage!.isNotEmpty &&
              r.stageName.trim() != filterStage) {
            return false;
          }
          if (q.isNotEmpty) {
            final hay =
                '${r.content} ${r.roomName} ${r.wallLabel} ${r.stageName} ${r.authorName}'
                    .toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        })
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
    String? filterRoom,
    bool clearFilterRoom = false,
    String? filterWall,
    bool clearFilterWall = false,
    String? filterStage,
    bool clearFilterStage = false,
    String? searchQuery,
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
      filterRoom: clearFilterRoom ? null : (filterRoom ?? this.filterRoom),
      filterWall: clearFilterWall ? null : (filterWall ?? this.filterWall),
      filterStage: clearFilterStage ? null : (filterStage ?? this.filterStage),
      searchQuery: searchQuery ?? this.searchQuery,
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

    final userId = auth.user?.id ?? '';
    final store = ref.read(offlineQueueStoreProvider);
    final persistedPending = store.loadPendingDrafts(userId);
    final persistedCompose = store.loadComposeDraft(userId, activeProjectId);

    Future.microtask(() => _switchProject(activeProjectId));
    return RecordListState(
      projectId: activeProjectId,
      pendingDrafts: persistedPending,
      composeDraft: persistedCompose,
      isLoading: true,
    );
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
                  .read(siteControllerProvider.notifier)
                  .refresh(projectId: projectId, silent: true);
              final isFamily =
                  ref
                      .read(projectControllerProvider)
                      .activeProject
                      ?.isFamilyMember ??
                  false;
              if (isFamily) {
                await ref
                    .read(itemControllerProvider.notifier)
                    .refresh(projectId: projectId, silent: true);
                await ref
                    .read(financeControllerProvider.notifier)
                    .refresh(projectId: projectId, silent: true);
              }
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
    await ref
        .read(siteControllerProvider.notifier)
        .refresh(projectId: targetId, silent: true);
  }

  void setFilterAuthor(String? authorId) {
    state = state.copyWith(
      filterAuthorId: authorId,
      clearFilterAuthor: authorId == null || authorId.isEmpty,
    );
  }

  void setFilterRoom(String? room) {
    state = state.copyWith(
      filterRoom: room,
      clearFilterRoom: room == null || room.isEmpty,
      clearFilterWall: true,
    );
  }

  void setFilterWall(String? wall) {
    state = state.copyWith(
      filterWall: wall,
      clearFilterWall: wall == null || wall.isEmpty,
    );
  }

  void setFilterStage(String? stage) {
    state = state.copyWith(
      filterStage: stage,
      clearFilterStage: stage == null || stage.isEmpty,
    );
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void clearFilters() {
    state = state.copyWith(
      clearFilterAuthor: true,
      clearFilterRoom: true,
      clearFilterWall: true,
      clearFilterStage: true,
      searchQuery: '',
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
    final uid = ref.read(authControllerProvider).user?.id ?? '';
    final pid = state.projectId ?? '';
    if (uid.isNotEmpty && pid.isNotEmpty) {
      ref.read(offlineQueueStoreProvider).saveComposeDraft(uid, pid, draft);
    }
  }

  void clearComposeDraft() {
    state = state.copyWith(composeDraft: const ComposeDraft());
    final uid = ref.read(authControllerProvider).user?.id ?? '';
    final pid = state.projectId ?? '';
    if (uid.isNotEmpty && pid.isNotEmpty) {
      ref.read(offlineQueueStoreProvider).clearComposeDraft(uid, pid);
    }
  }

  Future<void> _persistPending(List<PendingRecordDraft> drafts) async {
    final uid = ref.read(authControllerProvider).user?.id ?? '';
    if (uid.isNotEmpty) {
      await ref.read(offlineQueueStoreProvider).savePendingDrafts(uid, drafts);
    }
  }

  /// 提交随手拍记录。网络失败时保留为“未同步”草稿并保留同一 clientOpId，重试后服务端幂等去重仅存一份。
  Future<({bool synced, String? error})> submitRecord({
    required String content,
    required String roomName,
    String wallLabel = '',
    required String stageName,
    String visibility = 'family',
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
            wallLabel: wallLabel,
            stageName: stageName,
            visibility: visibility,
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
          wallLabel: wallLabel.trim(),
          stageName: stageName.trim(),
          visibility: visibility,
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
        clearComposeDraft();
        await _persistPending(nextPending);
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
            wallLabel: draft.wallLabel,
            stageName: draft.stageName,
            visibility: draft.visibility,
            clientOpId: draft.clientOpId,
            files: draft.files,
          );
      final remaining = state.pendingDrafts
          .where((d) => d.clientOpId != clientOpId)
          .toList(growable: false);
      state = state.copyWith(pendingDrafts: remaining);
      await _persistPending(remaining);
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
    final remaining = state.pendingDrafts
        .where((d) => d.clientOpId != clientOpId)
        .toList(growable: false);
    state = state.copyWith(pendingDrafts: remaining);
    _persistPending(remaining);
  }

  Future<({int succeeded, int failed})> retryAllPendingDrafts() async {
    final targets = List<PendingRecordDraft>.from(state.currentProjectPending);
    var ok = 0;
    var fail = 0;
    for (final d in targets) {
      final err = await retryPendingDraft(d.clientOpId);
      if (err == null) {
        ok++;
      } else {
        fail++;
      }
    }
    return (succeeded: ok, failed: fail);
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
