import 'package:renojot/data/models/models.dart';

class RecordListState {
  const RecordListState({
    this.projectId,
    this.draftsReady = true,
    this.draftError,
    this.records = const [],
    this.pendingDrafts = const [],
    this.draftIssues = const [],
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
  final bool draftsReady;
  final String? draftError;
  final List<SiteRecord> records;
  final List<PendingDraftSummary> pendingDrafts;
  final List<DraftIssue> draftIssues;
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

  List<PendingDraftSummary> get currentProjectPending {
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
    bool? draftsReady,
    String? draftError,
    List<SiteRecord>? records,
    List<PendingDraftSummary>? pendingDrafts,
    List<DraftIssue>? draftIssues,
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
      draftsReady: draftsReady ?? this.draftsReady,
      draftError: draftsReady == true ? null : draftError ?? this.draftError,
      projectId: clearProjectId ? null : (projectId ?? this.projectId),
      records: records ?? this.records,
      pendingDrafts: pendingDrafts ?? this.pendingDrafts,
      draftIssues: draftIssues ?? this.draftIssues,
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
