import 'package:http/http.dart' as http;
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/data/pocketbase/pb_client_factory.dart';

class ItemRepository {
  ItemRepository(this._holder);

  final PbClientHolder _holder;

  Future<({List<ProcurementItem> items, ProjectBudgetSummary budget})>
  listItems(String projectId, {String? roomName}) async {
    try {
      final query = <String, dynamic>{};
      if (roomName != null && roomName.isNotEmpty) {
        query['roomName'] = roomName;
      }
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items',
        method: 'GET',
        query: query,
      );
      final map = _asMap(raw);
      final rawList = map['items'] as List? ?? const [];
      final items = rawList
          .map((e) => ProcurementItem.fromJson(_asMap(e)))
          .toList(growable: false);
      final budget = ProjectBudgetSummary.fromJson(_asMap(map['budget']));
      return (items: items, budget: budget);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<ProcurementItem> getItemDetail(String projectId, String itemId) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/$itemId',
        method: 'GET',
      );
      return ProcurementItem.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<ProcurementItem> createItem({
    required String projectId,
    required String name,
    String category = '',
    String roomName = '',
    String source = 'self_buy',
    String progress = 'researching',
    String planStatus = 'active',
    int quantity = 1,
    int? budgetCents,
    String notes = '',
  }) async {
    try {
      final body = <String, dynamic>{
        'name': name.trim(),
        'category': category.trim(),
        'roomName': roomName.trim(),
        'source': source,
        'progress': progress,
        'planStatus': planStatus,
        'quantity': quantity,
        'notes': notes.trim(),
      };
      if (budgetCents != null) {
        body['budgetCents'] = budgetCents;
      }
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items',
        method: 'POST',
        body: body,
      );
      return ProcurementItem.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<ProcurementItem> updateItem({
    required String projectId,
    required String itemId,
    required int expectedRevision,
    Map<String, dynamic> fields = const {},
  }) async {
    try {
      final body = <String, dynamic>{
        ...fields,
        'expectedRevision': expectedRevision,
      };
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/$itemId',
        method: 'PATCH',
        body: body,
      );
      return ProcurementItem.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteItem({
    required String projectId,
    required String itemId,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/$itemId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<CandidateModel> createCandidate({
    required String projectId,
    required String itemId,
    required Map<String, dynamic> payload,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/$itemId/candidates',
        method: 'POST',
        body: payload,
      );
      return CandidateModel.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<CandidateModel> updateCandidate({
    required String projectId,
    required String itemId,
    required String candidateId,
    required int expectedRevision,
    required Map<String, dynamic> payload,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/$itemId/candidates/$candidateId',
        method: 'PATCH',
        body: {...payload, 'expectedRevision': expectedRevision},
      );
      return CandidateModel.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteCandidate({
    required String projectId,
    required String itemId,
    required String candidateId,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/$itemId/candidates/$candidateId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<CandidateQuote> addQuote({
    required String projectId,
    required String itemId,
    required String candidateId,
    required int priceCents,
    required String channel,
    required String quotedDate,
    String notes = '',
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/$itemId/candidates/$candidateId/quotes',
        method: 'POST',
        body: {
          'priceCents': priceCents,
          'channel': channel.trim(),
          'quotedDate': quotedDate.trim(),
          'notes': notes.trim(),
        },
      );
      return CandidateQuote.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> deleteQuote({
    required String projectId,
    required String itemId,
    required String candidateId,
    required String quoteId,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/$itemId/candidates/$candidateId/quotes/$quoteId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<HandoffCard> createHandoff({
    required String projectId,
    required String itemId,
    String? candidateId,
    required String paramSource,
    required String recipientName,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/$itemId/handoffs',
        method: 'POST',
        body: {
          if (candidateId != null && candidateId.isNotEmpty)
            'candidateId': candidateId,
          'paramSource': paramSource.trim(),
          'recipientName': recipientName.trim(),
        },
      );
      return HandoffCard.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<HandoffCard> updateHandoffStatus({
    required String projectId,
    required String itemId,
    required String handoffId,
    required String action,
    String recipientName = '',
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/$itemId/handoffs/$handoffId',
        method: 'PATCH',
        body: {
          'action': action,
          if (recipientName.trim().isNotEmpty)
            'recipientName': recipientName.trim(),
        },
      );
      return HandoffCard.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> linkRecord({
    required String projectId,
    required String recordId,
    required String targetType,
    required String targetId,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/record-links',
        method: 'POST',
        body: {
          'recordId': recordId,
          'targetType': targetType,
          'targetId': targetId,
        },
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<void> unlinkRecord({
    required String projectId,
    required String linkId,
  }) async {
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/record-links/$linkId',
        method: 'DELETE',
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<CsvPreviewResult> previewCsv({
    required String projectId,
    required String csvText,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/import-csv/preview',
        method: 'POST',
        body: {'csvText': csvText},
      );
      return CsvPreviewResult.fromJson(_asMap(raw));
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<({int imported, int skipped})> commitCsv({
    required String projectId,
    required String csvText,
  }) async {
    try {
      final raw = await _holder.client.send<dynamic>(
        '/api/renovation/v1/projects/$projectId/items/import-csv/commit',
        method: 'POST',
        body: {'csvText': csvText},
      );
      final map = _asMap(raw);
      return (
        imported: (map['importedCount'] as num?)?.toInt() ?? 0,
        skipped: (map['skippedDuplicates'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<String> exportItemsCsv(String projectId) async {
    final uri = Uri.parse(
      '${_holder.baseUrl}/api/renovation/v1/projects/$projectId/export/items.csv',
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
