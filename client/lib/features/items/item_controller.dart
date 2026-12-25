import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/providers.dart';

enum ItemSortMode { progress, amount, name }

extension ItemSortModeLabel on ItemSortMode {
  String get label {
    switch (this) {
      case ItemSortMode.progress:
        return '按进度';
      case ItemSortMode.amount:
        return '按金额';
      case ItemSortMode.name:
        return '按名称';
    }
  }
}

const _itemProgressRank = {
  'researching': 0,
  'comparing': 1,
  'decided': 2,
  'ordered': 3,
  'delivered': 4,
  'installed': 5,
  'accepted': 6,
};

int _planRank(ProcurementItem item) => item.planStatus == 'cancelled' ? 1 : 0;

int _compareItems(ProcurementItem a, ProcurementItem b, ItemSortMode mode) {
  final plan = _planRank(a).compareTo(_planRank(b));
  if (plan != 0) return plan;
  if (mode == ItemSortMode.progress) {
    final progress = (_itemProgressRank[a.progress] ?? 99).compareTo(
      _itemProgressRank[b.progress] ?? 99,
    );
    if (progress != 0) return progress;
  } else if (mode == ItemSortMode.amount) {
    final amount = (b.rowBudget.expectedTotalCents ?? 0).compareTo(
      a.rowBudget.expectedTotalCents ?? 0,
    );
    if (amount != 0) return amount;
  } else {
    final name = a.name.compareTo(b.name);
    if (name != 0) return name;
  }
  return a.name.compareTo(b.name);
}

class ItemListState {
  const ItemListState({
    this.projectId,
    this.items = const [],
    this.selectedItemId,
    this.selectedDetail,
    this.filterRoom,
    this.sort = ItemSortMode.progress,
    this.isLoading = false,
    this.isLoadingDetail = false,
    this.errorMessage,
  });

  final String? projectId;
  final List<ProcurementItem> items;
  final String? selectedItemId;
  final ProcurementItem? selectedDetail;
  final String? filterRoom;
  final ItemSortMode sort;
  final bool isLoading;
  final bool isLoadingDetail;
  final String? errorMessage;

  List<String> get rooms {
    final set = <String>{};
    for (final it in items) {
      if (it.roomName.trim().isNotEmpty) set.add(it.roomName.trim());
    }
    return set.toList()..sort();
  }

  List<ProcurementItem> get visibleItems {
    final filtered = filterRoom == null || filterRoom!.isEmpty
        ? items
        : items
              .where((it) => it.roomName.trim() == filterRoom)
              .toList(growable: false);
    final sorted = [...filtered];
    sorted.sort((a, b) => _compareItems(a, b, sort));
    return sorted;
  }

  ItemListState copyWith({
    String? projectId,
    List<ProcurementItem>? items,
    String? selectedItemId,
    bool clearSelectedItem = false,
    ProcurementItem? selectedDetail,
    bool clearSelectedDetail = false,
    String? filterRoom,
    bool clearFilterRoom = false,
    ItemSortMode? sort,
    bool? isLoading,
    bool? isLoadingDetail,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ItemListState(
      projectId: projectId ?? this.projectId,
      items: items ?? this.items,
      selectedItemId: clearSelectedItem
          ? null
          : (selectedItemId ?? this.selectedItemId),
      selectedDetail: clearSelectedDetail
          ? null
          : (selectedDetail ?? this.selectedDetail),
      filterRoom: clearFilterRoom ? null : (filterRoom ?? this.filterRoom),
      sort: sort ?? this.sort,
      isLoading: isLoading ?? this.isLoading,
      isLoadingDetail: isLoadingDetail ?? this.isLoadingDetail,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class ItemController extends Notifier<ItemListState> {
  @override
  ItemListState build() {
    final auth = ref.watch(authControllerProvider);
    ref.watch(
      projectControllerProvider.select(
        (s) => (s.activeProject?.id, s.activeProject?.role),
      ),
    );
    final activeProject = ref.read(projectControllerProvider).activeProject;
    if (!auth.isAuthenticated ||
        activeProject == null ||
        !activeProject.isFamilyMember) {
      return const ItemListState();
    }
    Future.microtask(() => refresh(projectId: activeProject.id));
    return ItemListState(projectId: activeProject.id, isLoading: true);
  }

  Future<void> refresh({String? projectId, bool silent = false}) async {
    final targetId = projectId ?? state.projectId;
    if (targetId == null || state.projectId != targetId) return;
    if (!silent) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    try {
      final res = await ref.read(itemRepositoryProvider).listItems(targetId);
      if (state.projectId != targetId) return;
      final selectedId =
          state.selectedItemId ??
          (res.items.isNotEmpty ? res.items.first.id : null);
      state = state.copyWith(
        items: res.items,
        selectedItemId: selectedId,
        clearSelectedItem: selectedId == null,
        isLoading: false,
        clearError: true,
      );
      if (selectedId != null && res.items.any((it) => it.id == selectedId)) {
        await loadDetail(selectedId, silent: true);
      } else {
        state = state.copyWith(clearSelectedDetail: true);
      }
    } on AppError catch (e) {
      if (state.projectId != targetId) return;
      if (e.isAccessLost) {
        state = const ItemListState();
        return;
      }
      state = state.copyWith(isLoading: false, errorMessage: e.message);
    }
  }

  Future<void> loadDetail(String itemId, {bool silent = false}) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    if (!silent) {
      state = state.copyWith(
        selectedItemId: itemId,
        isLoadingDetail: true,
        clearError: true,
      );
    } else {
      state = state.copyWith(selectedItemId: itemId);
    }
    try {
      final detail = await ref
          .read(itemRepositoryProvider)
          .getItemDetail(projectId, itemId);
      if (state.projectId != projectId) return;
      state = state.copyWith(selectedDetail: detail, isLoadingDetail: false);
    } on AppError catch (e) {
      state = state.copyWith(isLoadingDetail: false, errorMessage: e.message);
    }
  }

  void setFilterRoom(String? room) {
    state = state.copyWith(
      filterRoom: room,
      clearFilterRoom: room == null || room.isEmpty,
    );
  }

  void setSort(ItemSortMode sort) {
    state = state.copyWith(sort: sort);
  }

  Future<ProcurementItem> createItem({
    required String name,
    String category = '',
    String roomName = '',
    String source = 'self_buy',
    int? budgetCents,
    String notes = '',
  }) async {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    final created = await ref
        .read(itemRepositoryProvider)
        .createItem(
          projectId: projectId,
          name: name,
          category: category,
          roomName: roomName,
          source: source,
          budgetCents: budgetCents,
          notes: notes,
        );
    await refresh(projectId: projectId, silent: true);
    await loadDetail(created.id, silent: true);
    await ref.read(financeControllerProvider.notifier).refresh(silent: true);
    return created;
  }

  Future<ProcurementItem> updateItem({
    required String itemId,
    required int expectedRevision,
    required Map<String, dynamic> fields,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    final updated = await ref
        .read(itemRepositoryProvider)
        .updateItem(
          projectId: projectId,
          itemId: itemId,
          expectedRevision: expectedRevision,
          fields: fields,
        );
    state = state.copyWith(selectedDetail: updated);
    await refresh(projectId: projectId, silent: true);
    await ref.read(financeControllerProvider.notifier).refresh(silent: true);
    return updated;
  }

  Future<void> deleteItem(String itemId) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(itemRepositoryProvider)
        .deleteItem(projectId: projectId, itemId: itemId);
    if (state.selectedItemId == itemId) {
      state = state.copyWith(
        clearSelectedItem: true,
        clearSelectedDetail: true,
      );
    }
    await refresh(projectId: projectId, silent: true);
    await ref.read(financeControllerProvider.notifier).refresh(silent: true);
  }

  Future<void> addCandidate({
    required String itemId,
    required Map<String, dynamic> payload,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(itemRepositoryProvider)
        .createCandidate(
          projectId: projectId,
          itemId: itemId,
          payload: payload,
        );
    await loadDetail(itemId, silent: true);
    await refresh(projectId: projectId, silent: true);
  }

  Future<void> updateCandidate({
    required String itemId,
    required String candidateId,
    required int expectedRevision,
    required Map<String, dynamic> payload,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(itemRepositoryProvider)
        .updateCandidate(
          projectId: projectId,
          itemId: itemId,
          candidateId: candidateId,
          expectedRevision: expectedRevision,
          payload: payload,
        );
    await loadDetail(itemId, silent: true);
    await refresh(projectId: projectId, silent: true);
  }

  Future<void> deleteCandidate({
    required String itemId,
    required String candidateId,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(itemRepositoryProvider)
        .deleteCandidate(
          projectId: projectId,
          itemId: itemId,
          candidateId: candidateId,
        );
    await loadDetail(itemId, silent: true);
    await refresh(projectId: projectId, silent: true);
  }

  Future<void> addQuote({
    required String itemId,
    required String candidateId,
    required int priceCents,
    required String channel,
    required String quotedDate,
    String notes = '',
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(itemRepositoryProvider)
        .addQuote(
          projectId: projectId,
          itemId: itemId,
          candidateId: candidateId,
          priceCents: priceCents,
          channel: channel,
          quotedDate: quotedDate,
          notes: notes,
        );
    await loadDetail(itemId, silent: true);
  }

  Future<void> deleteQuote({
    required String itemId,
    required String candidateId,
    required String quoteId,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(itemRepositoryProvider)
        .deleteQuote(
          projectId: projectId,
          itemId: itemId,
          candidateId: candidateId,
          quoteId: quoteId,
        );
    await loadDetail(itemId, silent: true);
  }

  Future<HandoffCard> createHandoff({
    required String itemId,
    String? candidateId,
    required String paramSource,
    required String recipientName,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    final h = await ref
        .read(itemRepositoryProvider)
        .createHandoff(
          projectId: projectId,
          itemId: itemId,
          candidateId: candidateId,
          paramSource: paramSource,
          recipientName: recipientName,
        );
    await loadDetail(itemId, silent: true);
    await refresh(projectId: projectId, silent: true);
    return h;
  }

  Future<void> updateHandoffStatus({
    required String itemId,
    required String handoffId,
    required String action,
    String recipientName = '',
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(itemRepositoryProvider)
        .updateHandoffStatus(
          projectId: projectId,
          itemId: itemId,
          handoffId: handoffId,
          action: action,
          recipientName: recipientName,
        );
    await loadDetail(itemId, silent: true);
    await refresh(projectId: projectId, silent: true);
  }

  Future<void> linkRecord({
    required String recordId,
    required String targetType,
    required String targetId,
    String? refreshItemId,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(itemRepositoryProvider)
        .linkRecord(
          projectId: projectId,
          recordId: recordId,
          targetType: targetType,
          targetId: targetId,
        );
    if (refreshItemId != null) {
      await loadDetail(refreshItemId, silent: true);
    }
  }

  Future<void> unlinkRecord(String linkId, {String? refreshItemId}) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(itemRepositoryProvider)
        .unlinkRecord(projectId: projectId, linkId: linkId);
    if (refreshItemId != null) {
      await loadDetail(refreshItemId, silent: true);
    }
  }

  Future<CsvPreviewResult> previewCsv(String csvText) {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    return ref
        .read(itemRepositoryProvider)
        .previewCsv(projectId: projectId, csvText: csvText);
  }

  Future<({int imported, int skipped})> commitCsv(String csvText) async {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    final res = await ref
        .read(itemRepositoryProvider)
        .commitCsv(projectId: projectId, csvText: csvText);
    await refresh(projectId: projectId, silent: true);
    await ref.read(financeControllerProvider.notifier).refresh(silent: true);
    return res;
  }

  Future<String> exportCsv() {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    return ref.read(itemRepositoryProvider).exportItemsCsv(projectId);
  }
}

final itemControllerProvider = NotifierProvider<ItemController, ItemListState>(
  ItemController.new,
);
