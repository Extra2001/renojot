import 'dart:async';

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

import 'record_list_state.dart';
export 'record_list_state.dart';

class RecordController extends Notifier<RecordListState> {
  static const _uuid = Uuid();
  RealtimeUnsubscribe? _unsub;
  int _epoch = 0;
  Timer? _timer;
  final _changes = <String>{};

  @override
  RecordListState build() {
    final userId = ref.watch(authControllerProvider.select((s) => s.user?.id));
    final (pid, _) = ref.watch(
      projectControllerProvider.select(
        (s) => (s.activeProject?.id, s.activeProject?.role),
      ),
    );
    final token = ++_epoch;
    ref.onDispose(() {
      _epoch++;
      _timer?.cancel();
      _changes.clear();
      unawaited(_teardownRealtime());
    });
    if (userId == null || pid == null) return const RecordListState();
    Future.microtask(() {
      if (token != _epoch) return;
      ref.read(recordRepositoryProvider).clearFileTokenCache();
      restoreDrafts();
      refresh(projectId: pid);
      _connectRealtime(pid, userId, token);
    });
    return RecordListState(projectId: pid, draftsReady: false, isLoading: true);
  }

  Future<void> restoreDrafts() async {
    final uid = ref.read(authControllerProvider).user?.id;
    final pid = state.projectId;
    final token = _epoch;
    if (uid == null || pid == null) return;
    try {
      final local = await ref.read(offlineQueueStoreProvider).load(uid, pid);
      if (token == _epoch) {
        state = state.copyWith(
          composeDraft: local.compose,
          pendingDrafts: local.pending,
          draftIssues: local.issues,
          draftsReady: true,
        );
      }
    } catch (_) {
      if (token == _epoch) {
        state = state.copyWith(draftError: '本机草稿读取失败，已停止写入以保护原件。');
      }
    }
  }

  Future<void> _teardownRealtime() async {
    final fn = _unsub;
    _unsub = null;
    if (fn != null) await fn();
  }

  Future<void> _connectRealtime(String pid, String uid, int token) async {
    final repo = ref.read(recordRepositoryProvider);
    void queue(String change) {
      if (token != _epoch) return;
      _changes.add(change);
      if (_timer?.isActive ?? false) return;
      _timer = Timer(const Duration(milliseconds: 120), () {
        final batch = Set.of(_changes);
        _changes.clear();
        if (token == _epoch) _sync(pid, token, batch);
      });
    }

    try {
      final close = await repo.subscribeProjectUpdates(
        projectId: pid,
        userId: uid,
        onChange: queue,
        onRevoked: () {
          if (token == _epoch) {
            ref.read(projectControllerProvider.notifier).handleAccessRevoked();
          }
        },
        onConnection: (connected) {
          if (token != _epoch) return;
          state = state.copyWith(isRealtimeConnected: connected);
          if (connected) queue('all');
        },
      );
      if (token != _epoch) {
        await close();
        return;
      }
      _unsub = close;
      state = state.copyWith(isRealtimeConnected: true);
      queue('all');
    } catch (_) {
      if (token == _epoch) state = state.copyWith(isRealtimeConnected: false);
    }
  }

  Future<void> _sync(String pid, int token, Set<String> changes) async {
    bool needs(Set<String> topics) =>
        changes.contains('all') || changes.any(topics.contains);
    if (needs({'projects', 'project_members'})) {
      await ref
          .read(projectControllerProvider.notifier)
          .loadProjects(silent: true);
    }
    if (token != _epoch || state.projectId != pid) return;
    final family =
        ref.read(projectControllerProvider).activeProject?.isFamilyMember ==
        true;
    await Future.wait([
      if (needs({'records', 'attachments', 'record_links'}))
        refresh(projectId: pid, silent: true),
      if (needs({'stages', 'tasks', 'inspections', 'issues'}))
        ref
            .read(siteControllerProvider.notifier)
            .refresh(projectId: pid, silent: true),
      if (family &&
          needs({
            'items',
            'candidates',
            'quotes',
            'handoffs',
            'record_links',
            'transactions',
          }))
        ref
            .read(itemControllerProvider.notifier)
            .refresh(projectId: pid, silent: true),
      if (family &&
          needs({'projects', 'items', 'transactions', 'contracts', 'changes'}))
        ref
            .read(financeControllerProvider.notifier)
            .refresh(projectId: pid, silent: true),
    ]);
  }

  Future<void> refresh({String? projectId, bool silent = false}) async {
    final targetId = projectId ?? state.projectId;
    final token = _epoch;
    if (targetId == null || targetId != state.projectId) return;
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
      if (token != _epoch) return;
      state = state.copyWith(
        records: list,
        fileToken: fileToken ?? state.fileToken,
        isLoading: false,
        clearError: true,
      );
    } on AppError catch (e) {
      if (token != _epoch) return;
      if (e.kind == AppErrorKind.unauthenticated) {
        await ref.read(authControllerProvider.notifier).expireSession();
        return;
      }
      if (e.isAccessLost) {
        await ref
            .read(projectControllerProvider.notifier)
            .handleAccessRevoked();
        return;
      }
      state = state.copyWith(isLoading: false, errorMessage: e.message);
    } catch (_) {
      if (token != _epoch) return;
      state = state.copyWith(isLoading: false, errorMessage: '刷新记录失败，请检查网络');
    }
  }

  Future<void> reconnectAndSync() async {
    final pid = state.projectId;
    final uid = ref.read(authControllerProvider).user?.id;
    if (pid == null || uid == null) return;
    final token = _epoch;
    await _sync(pid, token, {'all'});
    if (token == _epoch && _unsub == null) {
      await _connectRealtime(pid, uid, token);
    }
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

  Future<void> updateComposeDraft(ComposeDraft draft) async {
    final pid = state.projectId;
    final uid = ref.read(authControllerProvider).user?.id;
    if (pid == null || uid == null || !state.draftsReady) {
      throw StateError('草稿不可用');
    }
    final token = _epoch;
    await ref.read(offlineQueueStoreProvider).saveComposeDraft(uid, pid, draft);
    if (token == _epoch) state = state.copyWith(composeDraft: draft);
  }

  /// 提交随手拍记录。网络失败时保留为“未同步”草稿并保留同一 clientOpId，重试后服务端幂等去重仅存一份。
  Future<({bool synced, bool queued, String? error})> submitRecord({
    required String content,
    required String roomName,
    String wallLabel = '',
    required String stageName,
    String visibility = 'family',
    required List<PickedAttachment> files,
    String? existingClientOpId,
  }) async {
    final projectId = state.projectId;
    final uid = ref.read(authControllerProvider).user?.id;
    final token = _epoch;
    if (projectId == null || uid == null || !state.draftsReady) {
      return (synced: false, queued: false, error: '请先选择项目');
    }
    final trimmedContent = content.trim();
    if (trimmedContent.isEmpty && files.isEmpty) {
      return (synced: false, queued: false, error: '请填写一句话或至少选择一张照片');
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
      if (token != _epoch) return (synced: true, queued: false, error: null);
      try {
        await updateComposeDraft(const ComposeDraft());
      } catch (_) {
        return (synced: true, queued: false, error: '已上传，本机草稿清理失败，请勿重复提交');
      }
      if (token != _epoch) return (synced: true, queued: false, error: null);
      _upsertRecord(created);
      await refresh(projectId: projectId, silent: true);
      return (synced: true, queued: false, error: null);
    } on AppError catch (e) {
      if (token != _epoch) {
        return (synced: false, queued: false, error: '项目已切换');
      }
      if (e.isAccessLost) {
        await ref
            .read(projectControllerProvider.notifier)
            .handleAccessRevoked();
        return (synced: false, queued: false, error: '你已无权访问该项目');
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
        try {
          await ref.read(offlineQueueStoreProvider).enqueue(uid, pending);
        } catch (_) {
          return (synced: false, queued: false, error: '未完整保存，请检查本机空间后重试。');
        }
        if (token != _epoch) {
          return (synced: false, queued: true, error: '已保存至原项目待发列表');
        }
        final nextPending = [
          pending.summary(),
          ...state.pendingDrafts.where((d) => d.clientOpId != opId),
        ];
        state = state.copyWith(
          pendingDrafts: nextPending,
          composeDraft: const ComposeDraft(),
        );
        return (synced: false, queued: true, error: '网络不稳，已暂存本机，恢复后可重发');
      }
      return (synced: false, queued: false, error: e.message);
    }
  }

  Future<String?> retryPendingDraft(String clientOpId) async {
    final idx = state.pendingDrafts.indexWhere(
      (d) => d.clientOpId == clientOpId,
    );
    if (idx < 0) return null;
    final summary = state.pendingDrafts[idx];
    if (summary.isRetrying) return '正在重发';
    final uid = ref.read(authControllerProvider).user?.id;
    if (uid == null || summary.projectId != state.projectId) return '项目已切换';
    final token = _epoch;

    state = state.copyWith(
      pendingDrafts: [
        for (final d in state.pendingDrafts)
          if (d.clientOpId == clientOpId) d.copyWith(isRetrying: true) else d,
      ],
    );

    try {
      final PendingRecordDraft draft;
      try {
        draft = await ref
            .read(offlineQueueStoreProvider)
            .loadPending(uid, summary.projectId, clientOpId);
      } catch (_) {
        throw const AppError(
          kind: AppErrorKind.validation,
          message: '本机记录或附件校验失败，未发送，请检查后重试。',
        );
      }
      if (token != _epoch) return '项目已切换';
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
      if (token != _epoch) return null;
      final error = await discardPendingDraft(clientOpId);
      if (error != null) {
        throw AppError(kind: AppErrorKind.unknown, message: '已上传，本机清理失败');
      }
      if (token == _epoch) {
        _upsertRecord(created);
        await refresh(projectId: draft.projectId, silent: true);
      }
      return null;
    } on AppError catch (e) {
      if (token != _epoch) return e.message;
      if (e.isAccessLost) {
        await ref
            .read(projectControllerProvider.notifier)
            .handleAccessRevoked();
        return e.message;
      }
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

  Future<String?> discardDraftIssue(DraftIssue issue) async {
    final token = _epoch;
    final uid = ref.read(authControllerProvider).user?.id;
    final pid = state.projectId;
    if (uid == null || pid == null || !state.draftIssues.contains(issue)) {
      return '项目已切换';
    }
    try {
      await ref.read(offlineQueueStoreProvider).discardIssue(uid, pid, issue);
    } catch (_) {
      return '本机草稿删除失败';
    }
    if (token == _epoch) {
      state = state.copyWith(
        draftIssues: state.draftIssues.where((d) => d != issue).toList(),
      );
    }
    return null;
  }

  Future<String?> discardPendingDraft(String clientOpId) async {
    final token = _epoch;
    final uid = ref.read(authControllerProvider).user?.id;
    final pid = state.projectId;
    if (uid == null || pid == null) return '项目已切换';
    try {
      await ref
          .read(offlineQueueStoreProvider)
          .removePending(uid, pid, clientOpId);
    } catch (_) {
      return '本机待发记录删除失败';
    }
    if (token == _epoch) {
      state = state.copyWith(
        pendingDrafts: state.pendingDrafts
            .where((d) => d.clientOpId != clientOpId)
            .toList(),
      );
    }
    return null;
  }

  Future<({int succeeded, int failed})> retryAllPendingDrafts() async {
    final token = _epoch;
    final targets = state.currentProjectPending;
    var ok = 0;
    var fail = 0;
    for (final d in targets) {
      if (token != _epoch) break;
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
    String? wallLabel,
    String? stageName,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '未选择项目');
    }
    final generation = _epoch;
    final updated = await ref
        .read(recordRepositoryProvider)
        .updateRecord(
          projectId: projectId,
          recordId: recordId,
          expectedRevision: expectedRevision,
          content: content,
          appendNote: appendNote,
          roomName: roomName,
          wallLabel: wallLabel,
          stageName: stageName,
        );
    if (generation == _epoch) _upsertRecord(updated);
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
    final generation = _epoch;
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
    if (generation != _epoch) return updated;
    state = state.copyWith(fileToken: token);
    if (generation == _epoch) _upsertRecord(updated);
    return updated;
  }

  Future<void> deleteRecord(String recordId) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    final generation = _epoch;
    await ref
        .read(recordRepositoryProvider)
        .deleteRecord(projectId: projectId, recordId: recordId);
    if (generation != _epoch) return;
    state = state.copyWith(
      records: state.records.where((r) => r.id != recordId).toList(),
      clearSelectedRecord: state.selectedRecordId == recordId,
    );
  }

  Future<SiteRecord> deleteAttachment({
    required String recordId,
    required String attachmentId,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '未选择项目');
    }
    final generation = _epoch;
    final updated = await ref
        .read(recordRepositoryProvider)
        .deleteAttachment(
          projectId: projectId,
          recordId: recordId,
          attachmentId: attachmentId,
        );
    if (generation == _epoch) _upsertRecord(updated);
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
    if (record.projectId != state.projectId) return;
    final next = [record, ...state.records.where((r) => r.id != record.id)];
    next.sort((a, b) => b.created.compareTo(a.created));
    state = state.copyWith(records: next, selectedRecordId: record.id);
  }
}

final recordControllerProvider =
    NotifierProvider<RecordController, RecordListState>(RecordController.new);
