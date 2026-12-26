import 'package:http/http.dart' as http;
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/data/pocketbase/pb_client_factory.dart';

class FinanceRepository {
  FinanceRepository(this._holder);

  final PbClientHolder _holder;

  Future<ProjectBudgetSummary> getBudget(String projectId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/budget',
        method: 'GET',
      );
      return ProjectBudgetSummary.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<ProjectBudgetSummary> updateBudgetCap(
    String projectId,
    int? budgetCapCents,
  ) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/budget',
        method: 'PATCH',
        body: {'budgetCapCents': budgetCapCents},
      );
      return ProjectBudgetSummary.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<List<LedgerTransaction>> listTransactions(String projectId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/transactions',
        method: 'GET',
      );
      final list = _asMap(raw)['items'] as List? ?? const [];
      return list
          .map((e) => LedgerTransaction.fromJson(_asMap(e)))
          .toList(growable: false);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<LedgerTransaction> createTransaction({
    required String projectId,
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
    required String clientOpId,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/transactions',
        method: 'POST',
        body: {
          if (itemId.isNotEmpty) 'itemId': itemId,
          if (contractId.isNotEmpty) 'contractId': contractId,
          if (category.trim().isNotEmpty) 'category': category.trim(),
          'txType': txType,
          'paymentStage': paymentStage,
          'amountCents': amountCents,
          'status': status,
          if (refundKind.isNotEmpty) 'refundKind': refundKind,
          if (originalTransactionId.isNotEmpty)
            'originalTransactionId': originalTransactionId,
          'adjustItemConfirmedTotal': adjustItemConfirmedTotal,
          'note': note.trim(),
          if (occurredAt.isNotEmpty) 'occurredAt': occurredAt,
          'clientOpId': clientOpId,
        },
      );
      return LedgerTransaction.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<LedgerTransaction> updateTransaction({
    required String projectId,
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
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/transactions/$transactionId',
        method: 'PATCH',
        body: {
          'itemId': itemId,
          'contractId': contractId,
          'category': category.trim(),
          'txType': txType,
          'paymentStage': paymentStage,
          'amountCents': amountCents,
          'status': status,
          'refundKind': refundKind,
          'originalTransactionId': originalTransactionId,
          'adjustItemConfirmedTotal': adjustItemConfirmedTotal,
          'occurredAt': occurredAt,
          'note': note.trim(),
        },
      );
      return LedgerTransaction.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteTransaction({
    required String projectId,
    required String transactionId,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/transactions/$transactionId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<LedgerTransaction> settleRefund({
    required String projectId,
    required String transactionId,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/transactions/$transactionId/settle',
        method: 'PATCH',
      );
      return LedgerTransaction.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> reverseTransaction({
    required String projectId,
    required String transactionId,
    String reason = '',
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/transactions/$transactionId/reverse',
        method: 'PATCH',
        body: {'reason': reason.trim()},
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<List<ProjectContract>> listContracts(String projectId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/contracts',
        method: 'GET',
      );
      final list = _asMap(raw)['items'] as List? ?? const [];
      return list
          .map((e) => ProjectContract.fromJson(_asMap(e)))
          .toList(growable: false);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<ProjectContract> createContract({
    required String projectId,
    required String title,
    String vendorName = '',
    String category = '装修合同',
    required int baseAmountCents,
    int softFurnishingAllowanceCents = 0,
    String notes = '',
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/contracts',
        method: 'POST',
        body: {
          'title': title.trim(),
          'vendorName': vendorName.trim(),
          'category': category.trim(),
          'baseAmountCents': baseAmountCents,
          'softFurnishingAllowanceCents': softFurnishingAllowanceCents,
          'notes': notes.trim(),
        },
      );
      return ProjectContract.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<ProjectContract> updateContract({
    required String projectId,
    required String contractId,
    required String title,
    String vendorName = '',
    String category = '',
    required int baseAmountCents,
    int softFurnishingAllowanceCents = 0,
    String notes = '',
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/contracts/$contractId',
        method: 'PATCH',
        body: {
          'title': title.trim(),
          'vendorName': vendorName.trim(),
          'category': category.trim(),
          'baseAmountCents': baseAmountCents,
          'softFurnishingAllowanceCents': softFurnishingAllowanceCents,
          'notes': notes.trim(),
        },
      );
      return ProjectContract.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteContract({
    required String projectId,
    required String contractId,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/contracts/$contractId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<ContractChangeOrder> createChange({
    required String projectId,
    required String contractId,
    required String title,
    String originalPlan = '',
    String proposedPlan = '',
    String reason = '',
    required int deltaCents,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/contracts/$contractId/changes',
        method: 'POST',
        body: {
          'title': title.trim(),
          'originalPlan': originalPlan.trim(),
          'proposedPlan': proposedPlan.trim(),
          'reason': reason.trim(),
          'deltaCents': deltaCents,
        },
      );
      return ContractChangeOrder.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> decideChange({
    required String projectId,
    required String contractId,
    required String changeId,
    required String decision,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/contracts/$contractId/changes/$changeId/decide',
        method: 'POST',
        body: {'decision': decision},
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> voidContract({
    required String projectId,
    required String contractId,
    String reason = '',
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/contracts/$contractId/void',
        method: 'POST',
        body: {'reason': reason.trim()},
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> voidChange({
    required String projectId,
    required String contractId,
    required String changeId,
    String reason = '',
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/contracts/$contractId/changes/$changeId/void',
        method: 'POST',
        body: {'reason': reason.trim()},
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<String> exportTransactionsCsv(String projectId) async {
    final uri = Uri.parse(
      '${_holder.baseUrl}/api/renovation/v1/projects/$projectId/export/transactions.csv',
    );
    final resp = await http.get(
      uri,
      headers: {'Authorization': 'Bearer ${_holder.client.authStore.token}'},
    );
    if (resp.statusCode != 200) {
      throw mapPocketBaseError(Exception('导出失败'));
    }
    return resp.body;
  }

  Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }
}
