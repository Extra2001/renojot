import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/providers.dart';
import 'package:uuid/uuid.dart';

class FinanceState {
  const FinanceState({
    this.projectId,
    this.budget = const ProjectBudgetSummary(),
    this.transactions = const [],
    this.filterCategory,
    this.filterTxType,
    this.isLoading = false,
    this.errorMessage,
  });

  final String? projectId;
  final ProjectBudgetSummary budget;
  final List<LedgerTransaction> transactions;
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
    final projectId = ref.watch(
      projectControllerProvider.select((s) => s.activeProject?.id),
    );
    if (!auth.isAuthenticated || projectId == null) {
      return const FinanceState();
    }
    Future.microtask(() => refresh(projectId: projectId));
    return FinanceState(projectId: projectId, isLoading: true);
  }

  Future<void> refresh({String? projectId, bool silent = false}) async {
    final targetId = projectId ?? state.projectId;
    if (targetId == null) return;
    if (!silent) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    final repo = ref.read(financeRepositoryProvider);
    try {
      final results = await Future.wait([
        repo.getBudget(targetId),
        repo.listTransactions(targetId),
      ]);
      if (state.projectId != targetId) return;
      state = state.copyWith(
        budget: results[0] as ProjectBudgetSummary,
        transactions: results[1] as List<LedgerTransaction>,
        isLoading: false,
        clearError: true,
      );
    } on AppError catch (e) {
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
    String category = '',
    String txType = 'expense',
    String paymentStage = 'full',
    required int amountCents,
    String status = 'settled',
    String refundKind = '',
    String originalTransactionId = '',
    bool adjustItemConfirmedTotal = false,
    String note = '',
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
          category: category,
          txType: txType,
          paymentStage: paymentStage,
          amountCents: amountCents,
          status: status,
          refundKind: refundKind,
          originalTransactionId: originalTransactionId,
          adjustItemConfirmedTotal: adjustItemConfirmedTotal,
          note: note,
          clientOpId: clientOpId ?? _uuid.v4(),
        );
    await refresh(projectId: projectId, silent: true);
    return created;
  }

  Future<void> settleRefund(String transactionId) async {
    final projectId = state.projectId;
    if (projectId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .settleRefund(projectId: projectId, transactionId: transactionId);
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
