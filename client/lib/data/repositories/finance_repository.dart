import 'package:http/http.dart' as http;
import 'package:renojot/data/models/m2_models.dart';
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
    String category = '',
    String txType = 'expense',
    String paymentStage = 'full',
    required int amountCents,
    String status = 'settled',
    String refundKind = '',
    String originalTransactionId = '',
    bool adjustItemConfirmedTotal = false,
    String note = '',
    required String clientOpId,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/transactions',
        method: 'POST',
        body: {
          if (itemId.isNotEmpty) 'itemId': itemId,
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
          'clientOpId': clientOpId,
        },
      );
      return LedgerTransaction.fromJson(_asMap(raw));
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
