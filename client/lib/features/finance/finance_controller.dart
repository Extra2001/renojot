import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/providers.dart';
import 'package:uuid/uuid.dart';

class FinanceState {
  const FinanceState({
    this.projectId,
    this.budget = const ProjectBudgetSummary(),
    this.transactions = const [],
    this.contracts = const [],
    this.filterCategory,
    this.filterTxType,
    this.isLoading = false,
    this.errorMessage,
  });

  final String? projectId;
  final ProjectBudgetSummary budget;
  final List<LedgerTransaction> transactions;
  final List<ProjectContract> contracts;
  final String? filterCategory;
  final String? filterTxType; // null, expense, refund
  final bool isLoading;
  final String? errorMessage;

  List<String> get categories {
    final set = <String>{};
    for (final tx in transactions) {
      if (tx.category.trim().isNotEmpty) set.add(tx.category.trim());
    }
    return set.toList()..sort();
  }

  List<LedgerTransaction> get visibleTransactions {
    return transactions
        .where((tx) {
          if (filterCategory != null &&
              filterCategory!.isNotEmpty &&
              tx.category != filterCategory) {
            return false;
          }
          if (filterTxType != null &&
              filterTxType!.isNotEmpty &&
              tx.txType != filterTxType) {
            return false;
          }
          return true;
        })
        .toList(growable: false);
  }

  FinanceState copyWith({
    String? projectId,
    ProjectBudgetSummary? budget,
    List<LedgerTransaction>? transactions,
    List<ProjectContract>? contracts,
    String? filterCategory,
    bool clearFilterCategory = false,
    String? filterTxType,
    bool clearFilterTxType = false,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return FinanceState(
      projectId: projectId ?? this.projectId,
      budget: budget ?? this.budget,
      transactions: transactions ?? this.transactions,
      contracts: contracts ?? this.contracts,
      filterCategory: clearFilterCategory
          ? null
          : (filterCategory ?? this.filterCategory),
      filterTxType: clearFilterTxType
          ? null
          : (filterTxType ?? this.filterTxType),
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class FinanceController extends Notifier<FinanceState> {
  static const _uuid = Uuid();

  @override
  FinanceState build() {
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
      return const FinanceState();
    }
    Future.microtask(() => refresh(projectId: activeProject.id));
    return FinanceState(projectId: activeProject.id, isLoading: true);
  }

  Future<void> refresh({String? projectId, bool silent = false}) async {
    final targetId = projectId ?? state.projectId;
    if (targetId == null || state.projectId != targetId) return;
    if (!silent) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    final repo = ref.read(financeRepositoryProvider);
    try {
      final results = await Future.wait([
        repo.getBudget(targetId),
        repo.listTransactions(targetId),
        repo.listContracts(targetId),
      ]);
      if (state.projectId != targetId) return;
      state = state.copyWith(
        budget: results[0] as ProjectBudgetSummary,
        transactions: results[1] as List<LedgerTransaction>,
        contracts: results[2] as List<ProjectContract>,
        isLoading: false,
        clearError: true,
      );
    } on AppError catch (e) {
      if (state.projectId != targetId) return;
      if (e.isAccessLost) {
        state = const FinanceState();
        return;
      }
      state = state.copyWith(isLoading: false, errorMessage: e.message);
    }
  }

  void setFilterCategory(String? category) {
    state = state.copyWith(
      filterCategory: category,
      clearFilterCategory: category == null || category.isEmpty,
    );
  }

  void setFilterTxType(String? txType) {
    state = state.copyWith(
      filterTxType: txType,
      clearFilterTxType: txType == null || txType.isEmpty,
    );
  }

  Future<void> updateBudgetCap(int? budgetCapCents) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    final updated = await ref
        .read(financeRepositoryProvider)
        .updateBudgetCap(projectId, budgetCapCents);
    state = state.copyWith(budget: updated, clearError: true);
  }

  Future<LedgerTransaction> recordTransaction({
    String itemId = '',
    String contractId = '',
    String category = '',
    String txType = 'expense',
    String paymentStage = 'full',
    required int amountCents,
    String status = 'settled',
    String refundKind = '',
    String originalTransactionId = '',
    bool adjustItemConfirmedTotal = false,
    String note = '',
    String occurredAt = '',
    String? clientOpId,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    final created = await ref
        .read(financeRepositoryProvider)
        .createTransaction(
          projectId: projectId,
          itemId: itemId,
          contractId: contractId,
          category: category,
          txType: txType,
          paymentStage: paymentStage,
          amountCents: amountCents,
          status: status,
          refundKind: refundKind,
          originalTransactionId: originalTransactionId,
          adjustItemConfirmedTotal: adjustItemConfirmedTotal,
          note: note,
          occurredAt: occurredAt,
          clientOpId: clientOpId ?? _uuid.v4(),
        );
    await refresh(projectId: projectId, silent: true);
    return created;
  }

  Future<LedgerTransaction> updateTransaction({
    required String transactionId,
    String itemId = '',
    String contractId = '',
    String category = '',
    String txType = 'expense',
    String paymentStage = 'full',
    required int amountCents,
    String status = 'settled',
    String refundKind = '',
    String originalTransactionId = '',
    bool adjustItemConfirmedTotal = false,
    required String occurredAt,
    String note = '',
  }) async {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    final updated = await ref
        .read(financeRepositoryProvider)
        .updateTransaction(
          projectId: projectId,
          transactionId: transactionId,
          itemId: itemId,
          contractId: contractId,
          category: category,
          txType: txType,
          paymentStage: paymentStage,
          amountCents: amountCents,
          status: status,
          refundKind: refundKind,
          originalTransactionId: originalTransactionId,
          adjustItemConfirmedTotal: adjustItemConfirmedTotal,
          occurredAt: occurredAt,
          note: note,
        );
    if (state.projectId != projectId) return updated;
    await Future.wait([
      refresh(projectId: projectId, silent: true),
      ref
          .read(itemControllerProvider.notifier)
          .refresh(projectId: projectId, silent: true),
    ]);
    return updated;
  }

  Future<void> deleteTransaction(String transactionId) async {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    await ref
        .read(financeRepositoryProvider)
        .deleteTransaction(projectId: projectId, transactionId: transactionId);
    if (state.projectId != projectId) return;
    state = state.copyWith(
      transactions: state.transactions
          .where((t) => t.id != transactionId)
          .toList(growable: false),
    );
    await Future.wait([
      refresh(projectId: projectId, silent: true),
      ref
          .read(itemControllerProvider.notifier)
          .refresh(projectId: projectId, silent: true),
    ]);
  }

  Future<void> settleRefund(String transactionId) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .settleRefund(projectId: projectId, transactionId: transactionId);
    if (state.projectId != projectId) return;
    await Future.wait([
      refresh(projectId: projectId, silent: true),
      ref
          .read(itemControllerProvider.notifier)
          .refresh(projectId: projectId, silent: true),
    ]);
  }

  Future<void> reverseTransaction(
    String transactionId, {
    String reason = '',
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .reverseTransaction(
          projectId: projectId,
          transactionId: transactionId,
          reason: reason,
        );
    if (state.projectId != projectId) return;
    await Future.wait([
      refresh(projectId: projectId, silent: true),
      ref
          .read(itemControllerProvider.notifier)
          .refresh(projectId: projectId, silent: true),
    ]);
  }

  Future<void> createContract({
    required String title,
    String vendorName = '',
    String category = '装修合同',
    required int baseAmountCents,
    int softFurnishingAllowanceCents = 0,
    String notes = '',
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .createContract(
          projectId: projectId,
          title: title,
          vendorName: vendorName,
          category: category,
          baseAmountCents: baseAmountCents,
          softFurnishingAllowanceCents: softFurnishingAllowanceCents,
          notes: notes,
        );
    await refresh(projectId: projectId, silent: true);
  }

  Future<void> updateContract({
    required String contractId,
    required String title,
    String vendorName = '',
    String category = '',
    required int baseAmountCents,
    int softFurnishingAllowanceCents = 0,
    String notes = '',
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .updateContract(
          projectId: projectId,
          contractId: contractId,
          title: title,
          vendorName: vendorName,
          category: category,
          baseAmountCents: baseAmountCents,
          softFurnishingAllowanceCents: softFurnishingAllowanceCents,
          notes: notes,
        );
    if (state.projectId != projectId) return;
    await refresh(projectId: projectId, silent: true);
  }

  Future<void> deleteContract(String contractId) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .deleteContract(projectId: projectId, contractId: contractId);
    if (state.projectId != projectId) return;
    await refresh(projectId: projectId, silent: true);
  }

  Future<void> createChange({
    required String contractId,
    required String title,
    String originalPlan = '',
    String proposedPlan = '',
    String reason = '',
    required int deltaCents,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .createChange(
          projectId: projectId,
          contractId: contractId,
          title: title,
          originalPlan: originalPlan,
          proposedPlan: proposedPlan,
          reason: reason,
          deltaCents: deltaCents,
        );
    await refresh(projectId: projectId, silent: true);
  }

  Future<void> decideChange({
    required String contractId,
    required String changeId,
    required String decision,
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .decideChange(
          projectId: projectId,
          contractId: contractId,
          changeId: changeId,
          decision: decision,
        );
    await refresh(projectId: projectId, silent: true);
  }

  Future<void> voidContract(String contractId, {String reason = ''}) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .voidContract(
          projectId: projectId,
          contractId: contractId,
          reason: reason,
        );
    await refresh(projectId: projectId, silent: true);
  }

  Future<void> voidChange({
    required String contractId,
    required String changeId,
    String reason = '',
  }) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .voidChange(
          projectId: projectId,
          contractId: contractId,
          changeId: changeId,
          reason: reason,
        );
    await refresh(projectId: projectId, silent: true);
  }

  Future<String> exportCsv() {
    final projectId = state.projectId;
    if (projectId == null) {
      throw const AppError(kind: AppErrorKind.validation, message: '请先选择项目');
    }
    return ref.read(financeRepositoryProvider).exportTransactionsCsv(projectId);
  }
}

final financeControllerProvider =
    NotifierProvider<FinanceController, FinanceState>(FinanceController.new);
