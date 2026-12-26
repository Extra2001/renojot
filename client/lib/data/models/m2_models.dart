import 'package:renojot/data/models/models.dart';

int? _optInt(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString());
}

Map<String, dynamic> _asMap(dynamic raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  return const {};
}

class RowBudgetSummary {
  const RowBudgetSummary({
    required this.itemId,
    required this.netPaidCents,
    required this.pendingRefundCents,
    required this.expectedTotalCents,
    required this.remainingReserveCents,
    required this.estimateIncomplete,
  });

  final String itemId;
  final int netPaidCents;
  final int pendingRefundCents;
  final int? expectedTotalCents;
  final int remainingReserveCents;
  final bool estimateIncomplete;

  factory RowBudgetSummary.fromJson(Map<String, dynamic> json) {
    return RowBudgetSummary(
      itemId: (json['itemId'] ?? '').toString(),
      netPaidCents: _optInt(json['netPaidCents']) ?? 0,
      pendingRefundCents: _optInt(json['pendingRefundCents']) ?? 0,
      expectedTotalCents: _optInt(json['expectedTotalCents']),
      remainingReserveCents: _optInt(json['remainingReserveCents']) ?? 0,
      estimateIncomplete: json['estimateIncomplete'] == true,
    );
  }
}

class ProjectBudgetSummary {
  const ProjectBudgetSummary({
    this.budgetCapCents,
    this.netPaidCents = 0,
    this.pendingRefundCents = 0,
    this.availableBalanceCents,
    this.remainingReserveCents = 0,
    this.projectedFinalSpendCents = 0,
    this.projectedBalanceCents,
    this.estimateIncompleteCount = 0,
    this.estimateIncomplete = false,
  });

  final int? budgetCapCents;
  final int netPaidCents;
  final int pendingRefundCents;
  final int? availableBalanceCents;
  final int remainingReserveCents;
  final int projectedFinalSpendCents;
  final int? projectedBalanceCents;
  final int estimateIncompleteCount;
  final bool estimateIncomplete;

  factory ProjectBudgetSummary.fromJson(Map<String, dynamic> json) {
    return ProjectBudgetSummary(
      budgetCapCents: _optInt(json['budgetCapCents']),
      netPaidCents: _optInt(json['netPaidCents']) ?? 0,
      pendingRefundCents: _optInt(json['pendingRefundCents']) ?? 0,
      availableBalanceCents: _optInt(json['availableBalanceCents']),
      remainingReserveCents: _optInt(json['remainingReserveCents']) ?? 0,
      projectedFinalSpendCents: _optInt(json['projectedFinalSpendCents']) ?? 0,
      projectedBalanceCents: _optInt(json['projectedBalanceCents']),
      estimateIncompleteCount: _optInt(json['estimateIncompleteCount']) ?? 0,
      estimateIncomplete: json['estimateIncomplete'] == true,
    );
  }
}

class DimensionValues {
  const DimensionValues({
    this.bodyWidthMm,
    this.bodyDepthMm,
    this.bodyHeightMm,
    this.minClearanceWidthMm,
    this.minClearanceDepthMm,
    this.minClearanceHeightMm,
    this.cabinetNetWidthMm,
    this.cabinetNetDepthMm,
    this.cabinetNetHeightMm,
  });

  final int? bodyWidthMm;
  final int? bodyDepthMm;
  final int? bodyHeightMm;
  final int? minClearanceWidthMm;
  final int? minClearanceDepthMm;
  final int? minClearanceHeightMm;
  final int? cabinetNetWidthMm;
  final int? cabinetNetDepthMm;
  final int? cabinetNetHeightMm;

  factory DimensionValues.fromJson(Map<String, dynamic> json) {
    return DimensionValues(
      bodyWidthMm: _optInt(json['bodyWidthMm']),
      bodyDepthMm: _optInt(json['bodyDepthMm']),
      bodyHeightMm: _optInt(json['bodyHeightMm']),
      minClearanceWidthMm: _optInt(json['minClearanceWidthMm']),
      minClearanceDepthMm: _optInt(json['minClearanceDepthMm']),
      minClearanceHeightMm: _optInt(json['minClearanceHeightMm']),
      cabinetNetWidthMm: _optInt(json['cabinetNetWidthMm']),
      cabinetNetDepthMm: _optInt(json['cabinetNetDepthMm']),
      cabinetNetHeightMm: _optInt(json['cabinetNetHeightMm']),
    );
  }
}

class AxisCheck {
  const AxisCheck({
    required this.axis,
    required this.label,
    required this.status,
    required this.message,
    this.requiredMm,
    this.cabinetNetMm,
    this.diffMm,
  });

  final String axis;
  final String label;
  final String status; // ok, insufficient, pending
  final String message;
  final int? requiredMm;
  final int? cabinetNetMm;
  final int? diffMm;

  factory AxisCheck.fromJson(Map<String, dynamic> json) {
    return AxisCheck(
      axis: (json['axis'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
      message: (json['message'] ?? '').toString(),
      requiredMm: _optInt(json['requiredMm']),
      cabinetNetMm: _optInt(json['cabinetNetMm']),
      diffMm: _optInt(json['diffMm']),
    );
  }
}

class DimensionCheck {
  const DimensionCheck({
    required this.status,
    required this.summary,
    this.axes = const [],
  });

  final String status; // ok, insufficient, pending
  final String summary;
  final List<AxisCheck> axes;

  factory DimensionCheck.fromJson(Map<String, dynamic> json) {
    final rawAxes = json['axes'] as List? ?? const [];
    return DimensionCheck(
      status: (json['status'] ?? 'pending').toString(),
      summary: (json['summary'] ?? '尺寸待核对').toString(),
      axes: rawAxes
          .map((e) => AxisCheck.fromJson(_asMap(e)))
          .toList(growable: false),
    );
  }
}

class CandidateQuote {
  const CandidateQuote({
    required this.id,
    required this.candidateId,
    required this.priceCents,
    required this.channel,
    required this.quotedDate,
    required this.notes,
  });

  final String id;
  final String candidateId;
  final int priceCents;
  final String channel;
  final String quotedDate;
  final String notes;

  factory CandidateQuote.fromJson(Map<String, dynamic> json) {
    return CandidateQuote(
      id: (json['id'] ?? '').toString(),
      candidateId: (json['candidateId'] ?? '').toString(),
      priceCents: _optInt(json['priceCents']) ?? 0,
      channel: (json['channel'] ?? '').toString(),
      quotedDate: (json['quotedDate'] ?? '').toString(),
      notes: (json['notes'] ?? '').toString(),
    );
  }
}

class LinkedRecordSummary {
  const LinkedRecordSummary({
    required this.linkId,
    required this.recordId,
    required this.authorName,
    required this.content,
    required this.roomName,
    required this.created,
    required this.attachments,
  });

  final String linkId;
  final String recordId;
  final String authorName;
  final String content;
  final String roomName;
  final String created;
  final List<RecordAttachment> attachments;

  factory LinkedRecordSummary.fromJson(Map<String, dynamic> json) {
    final rawAtts = json['attachments'] as List? ?? const [];
    return LinkedRecordSummary(
      linkId: (json['linkId'] ?? '').toString(),
      recordId: (json['recordId'] ?? '').toString(),
      authorName: (json['authorName'] ?? '未知成员').toString(),
      content: (json['content'] ?? '').toString(),
      roomName: (json['roomName'] ?? '').toString(),
      created: (json['created'] ?? '').toString(),
      attachments: rawAtts
          .map((e) => RecordAttachment.fromJson(_asMap(e)))
          .toList(growable: false),
    );
  }
}

class CandidateModel {
  const CandidateModel({
    required this.id,
    required this.projectId,
    required this.itemId,
    required this.brand,
    required this.modelName,
    required this.url,
    required this.pros,
    required this.cons,
    required this.specsText,
    required this.dimensions,
    required this.dimensionCheck,
    required this.installNotes,
    required this.revision,
    required this.quotes,
    required this.linkedRecords,
  });

  final String id;
  final String projectId;
  final String itemId;
  final String brand;
  final String modelName;
  final String url;
  final String pros;
  final String cons;
  final String specsText;
  final DimensionValues dimensions;
  final DimensionCheck dimensionCheck;
  final String installNotes;
  final int revision;
  final List<CandidateQuote> quotes;
  final List<LinkedRecordSummary> linkedRecords;

  String get displayTitle =>
      brand.trim().isEmpty ? modelName : '${brand.trim()} $modelName';

  factory CandidateModel.fromJson(Map<String, dynamic> json) {
    final rawQuotes = json['quotes'] as List? ?? const [];
    final rawLinks = json['linkedRecords'] as List? ?? const [];
    return CandidateModel(
      id: (json['id'] ?? '').toString(),
      projectId: (json['projectId'] ?? '').toString(),
      itemId: (json['itemId'] ?? '').toString(),
      brand: (json['brand'] ?? '').toString(),
      modelName: (json['modelName'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      pros: (json['pros'] ?? '').toString(),
      cons: (json['cons'] ?? '').toString(),
      specsText: (json['specsText'] ?? '').toString(),
      dimensions: DimensionValues.fromJson(_asMap(json['dimensionsMm'])),
      dimensionCheck: DimensionCheck.fromJson(_asMap(json['dimensionCheck'])),
      installNotes: (json['installNotes'] ?? '').toString(),
      revision: _optInt(json['revision']) ?? 1,
      quotes: rawQuotes
          .map((e) => CandidateQuote.fromJson(_asMap(e)))
          .toList(growable: false),
      linkedRecords: rawLinks
          .map((e) => LinkedRecordSummary.fromJson(_asMap(e)))
          .toList(growable: false),
    );
  }
}

class HandoffCard {
  const HandoffCard({
    required this.id,
    required this.itemId,
    required this.version,
    required this.paramSource,
    required this.recipientName,
    required this.status,
    required this.snapshot,
    required this.sentAt,
    required this.confirmedAt,
    required this.created,
  });

  final String id;
  final String itemId;
  final int version;
  final String paramSource;
  final String recipientName;
  final String status; // draft, sent, confirmed, needs_reconfirm
  final Map<String, dynamic> snapshot;
  final String sentAt;
  final String confirmedAt;
  final String created;

  String get statusLabel => handoffStatusLabel(status);

  factory HandoffCard.fromJson(Map<String, dynamic> json) {
    return HandoffCard(
      id: (json['id'] ?? '').toString(),
      itemId: (json['itemId'] ?? '').toString(),
      version: _optInt(json['version']) ?? 1,
      paramSource: (json['paramSource'] ?? '').toString(),
      recipientName: (json['recipientName'] ?? '').toString(),
      status: (json['status'] ?? 'draft').toString(),
      snapshot: _asMap(json['snapshot']),
      sentAt: (json['sentAt'] ?? '').toString(),
      confirmedAt: (json['confirmedAt'] ?? '').toString(),
      created: (json['created'] ?? '').toString(),
    );
  }
}

class LedgerTransaction {
  const LedgerTransaction({
    required this.id,
    required this.projectId,
    required this.itemId,
    required this.itemName,
    required this.authorName,
    required this.category,
    required this.txType,
    required this.paymentStage,
    required this.amountCents,
    required this.status,
    required this.refundKind,
    required this.originalTransactionId,
    required this.occurredAt,
    required this.note,
    this.contractId = '',
    this.reversedByName = '',
    this.reversedAt = '',
    this.reverseReason = '',
    this.keepItemPrice = false,
    this.itemPriceBeforeCents,
    this.itemPriceAfterCents,
  });

  final String id;
  final String projectId;
  final String itemId;
  final String contractId;
  final String itemName;
  final String authorName;
  final String category;
  final String txType; // expense, refund
  final String
  paymentStage; // full, deposit, milestone, balance, install, other
  final int amountCents;
  final String status; // settled, pending_refund, reversed
  final String refundKind;
  final String originalTransactionId;
  final String occurredAt;
  final String note;
  final String reversedByName;
  final String reversedAt;
  final String reverseReason;
  final bool keepItemPrice;
  final int? itemPriceBeforeCents;
  final int? itemPriceAfterCents;

  bool get isRefund => txType == 'refund';
  bool get isPendingRefund => status == 'pending_refund';
  bool get isReversed => status == 'reversed';

  factory LedgerTransaction.fromJson(Map<String, dynamic> json) {
    return LedgerTransaction(
      id: (json['id'] ?? '').toString(),
      projectId: (json['projectId'] ?? '').toString(),
      itemId: (json['itemId'] ?? '').toString(),
      contractId: (json['contractId'] ?? '').toString(),
      itemName: (json['itemName'] ?? '').toString(),
      authorName: (json['authorName'] ?? '未知成员').toString(),
      category: (json['category'] ?? '').toString(),
      txType: (json['txType'] ?? 'expense').toString(),
      paymentStage: (json['paymentStage'] ?? 'full').toString(),
      amountCents: _optInt(json['amountCents']) ?? 0,
      status: (json['status'] ?? 'settled').toString(),
      refundKind: (json['refundKind'] ?? '').toString(),
      originalTransactionId: (json['originalTransactionId'] ?? '').toString(),
      occurredAt: (json['occurredAt'] ?? '').toString(),
      note: (json['note'] ?? '').toString(),
      reversedByName: (json['reversedByName'] ?? '').toString(),
      reversedAt: (json['reversedAt'] ?? '').toString(),
      reverseReason: (json['reverseReason'] ?? '').toString(),
      keepItemPrice: json['keepItemPrice'] == true,
      itemPriceBeforeCents: _optInt(json['itemPriceBeforeCents']),
      itemPriceAfterCents: _optInt(json['itemPriceAfterCents']),
    );
  }
}

class ProcurementItem {
  const ProcurementItem({
    required this.id,
    required this.projectId,
    required this.name,
    required this.category,
    required this.roomName,
    required this.source,
    required this.progress,
    required this.planStatus,
    required this.excludeFromPlan,
    required this.quantity,
    required this.budgetCents,
    required this.confirmedTotalCents,
    required this.selectedCandidateId,
    required this.selectionReason,
    required this.notes,
    required this.sourceRowId,
    required this.revision,
    required this.rowBudget,
    this.candidateCount = 0,
    this.selectedModelLabel = '',
    this.dimensionStatus = '',
    this.latestHandoffStatus = '',
    this.candidates = const [],
    this.handoffs = const [],
    this.linkedRecords = const [],
    this.transactions = const [],
  });

  final String id;
  final String projectId;
  final String name;
  final String category;
  final String roomName;
  final String source;
  final String progress;
  final String planStatus;
  final bool excludeFromPlan;
  final int quantity;
  final int? budgetCents;
  final int? confirmedTotalCents;
  final String selectedCandidateId;
  final String selectionReason;
  final String notes;
  final String sourceRowId;
  final int revision;
  final RowBudgetSummary rowBudget;
  final int candidateCount;
  final String selectedModelLabel;
  final String dimensionStatus;
  final String latestHandoffStatus;
  final List<CandidateModel> candidates;
  final List<HandoffCard> handoffs;
  final List<LinkedRecordSummary> linkedRecords;
  final List<LedgerTransaction> transactions;

  bool get isPurchased =>
      progress == 'ordered' ||
      progress == 'delivered' ||
      progress == 'installed' ||
      progress == 'accepted';

  factory ProcurementItem.fromJson(Map<String, dynamic> json) {
    final rawCands = json['candidates'] as List? ?? const [];
    final rawHandoffs = json['handoffs'] as List? ?? const [];
    final rawLinks = json['linkedRecords'] as List? ?? const [];
    final rawTxs = json['transactions'] as List? ?? const [];

    return ProcurementItem(
      id: (json['id'] ?? '').toString(),
      projectId: (json['projectId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      roomName: (json['roomName'] ?? '').toString(),
      source: (json['source'] ?? 'self_buy').toString(),
      progress: (json['progress'] ?? 'researching').toString(),
      planStatus: (json['planStatus'] ?? 'active').toString(),
      excludeFromPlan: json['excludeFromPlan'] == true,
      quantity: _optInt(json['quantity']) ?? 1,
      budgetCents: _optInt(json['budgetCents']),
      confirmedTotalCents: _optInt(json['confirmedTotalCents']),
      selectedCandidateId: (json['selectedCandidateId'] ?? '').toString(),
      selectionReason: (json['selectionReason'] ?? '').toString(),
      notes: (json['notes'] ?? '').toString(),
      sourceRowId: (json['sourceRowId'] ?? '').toString(),
      revision: _optInt(json['revision']) ?? 1,
      rowBudget: RowBudgetSummary.fromJson(_asMap(json['rowBudget'])),
      candidateCount: _optInt(json['candidateCount']) ?? rawCands.length,
      selectedModelLabel: (json['selectedModelLabel'] ?? '').toString(),
      dimensionStatus: (json['dimensionStatus'] ?? '').toString(),
      latestHandoffStatus: (json['latestHandoffStatus'] ?? '').toString(),
      candidates: rawCands
          .map((e) => CandidateModel.fromJson(_asMap(e)))
          .toList(growable: false),
      handoffs: rawHandoffs
          .map((e) => HandoffCard.fromJson(_asMap(e)))
          .toList(growable: false),
      linkedRecords: rawLinks
          .map((e) => LinkedRecordSummary.fromJson(_asMap(e)))
          .toList(growable: false),
      transactions: rawTxs
          .map((e) => LedgerTransaction.fromJson(_asMap(e)))
          .toList(growable: false),
    );
  }
}

class CsvPreviewRow {
  const CsvPreviewRow({
    required this.lineNumber,
    required this.sourceRowId,
    required this.category,
    required this.name,
    required this.budgetCents,
    required this.duplicate,
    this.errorMessage = '',
  });

  final int lineNumber;
  final String sourceRowId;
  final String category;
  final String name;
  final int? budgetCents;
  final bool duplicate;
  final String errorMessage;

  factory CsvPreviewRow.fromJson(Map<String, dynamic> json) {
    return CsvPreviewRow(
      lineNumber: _optInt(json['lineNumber']) ?? 0,
      sourceRowId: (json['sourceRowId'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      budgetCents: _optInt(json['budgetCents']),
      duplicate: json['duplicate'] == true,
      errorMessage: (json['errorMessage'] ?? '').toString(),
    );
  }
}

class CsvPreviewResult {
  const CsvPreviewResult({
    required this.currency,
    required this.totalRows,
    required this.importableRows,
    required this.duplicateRows,
    required this.errorRows,
    required this.totalBudgetCents,
    required this.rows,
  });

  final String currency;
  final int totalRows;
  final int importableRows;
  final int duplicateRows;
  final int errorRows;
  final int totalBudgetCents;
  final List<CsvPreviewRow> rows;

  factory CsvPreviewResult.fromJson(Map<String, dynamic> json) {
    final rawRows = json['rows'] as List? ?? const [];
    return CsvPreviewResult(
      currency: (json['currency'] ?? 'CNY').toString(),
      totalRows: _optInt(json['totalRows']) ?? 0,
      importableRows: _optInt(json['importableRows']) ?? 0,
      duplicateRows: _optInt(json['duplicateRows']) ?? 0,
      errorRows: _optInt(json['errorRows']) ?? 0,
      totalBudgetCents: _optInt(json['totalBudgetCents']) ?? 0,
      rows: rawRows
          .map((e) => CsvPreviewRow.fromJson(_asMap(e)))
          .toList(growable: false),
    );
  }
}

String itemSourceLabel(String s) {
  switch (s) {
    case 'self_buy':
      return '自购';
    case 'package':
      return '装修套餐';
    case 'custom':
      return '定制提供';
    case 'existing':
      return '已有利旧';
    case 'gift':
      return '赠送';
    default:
      return s;
  }
}

String itemProgressLabel(String p) {
  switch (p) {
    case 'researching':
      return '待研究';
    case 'comparing':
      return '选型中';
    case 'decided':
      return '已确定';
    case 'ordered':
      return '已下单';
    case 'delivered':
      return '已到货';
    case 'installed':
      return '已安装';
    case 'accepted':
      return '已验收';
    default:
      return p;
  }
}

String itemPlanStatusLabel(String p) {
  switch (p) {
    case 'active':
      return '进行中';
    case 'paused':
      return '暂缓';
    case 'reserved':
      return '仅预留';
    case 'cancelled':
      return '取消';
    default:
      return p;
  }
}

String paymentStageLabel(String s) {
  switch (s) {
    case 'full':
      return '全款';
    case 'deposit':
      return '定金';
    case 'milestone':
      return '合同分期';
    case 'balance':
      return '尾款';
    case 'install':
      return '安装费';
    default:
      return '其他';
  }
}

String handoffStatusLabel(String s) {
  switch (s) {
    case 'draft':
      return '待发送';
    case 'sent':
      return '已发送';
    case 'confirmed':
      return '已确认';
    case 'needs_reconfirm':
      return '需重新确认';
    default:
      return '未生成';
  }
}
