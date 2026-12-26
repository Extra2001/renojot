import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/data/models/models.dart';

Map<String, dynamic> _asMap(dynamic raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  return const {};
}

int _asInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v?.toString() ?? '') ?? fallback;
}

class SiteStage {
  const SiteStage({
    required this.id,
    required this.name,
    required this.sortOrder,
    required this.status,
    required this.visibility,
    required this.notes,
  });

  final String id;
  final String name;
  final int sortOrder;
  final String status; // pending, in_progress, done, skipped
  final String visibility;
  final String notes;

  factory SiteStage.fromJson(Map<String, dynamic> json) => SiteStage(
    id: (json['id'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    sortOrder: _asInt(json['sortOrder']),
    status: (json['status'] ?? 'pending').toString(),
    visibility: (json['visibility'] ?? 'shared').toString(),
    notes: (json['notes'] ?? '').toString(),
  );
}

class SiteTask {
  const SiteTask({
    required this.id,
    required this.title,
    required this.stageName,
    required this.dueDate,
    required this.priority,
    required this.status,
    required this.visibility,
    required this.assigneeId,
    required this.assigneeName,
    required this.relatedItemId,
    required this.notes,
  });

  final String id;
  final String title;
  final String stageName;
  final String dueDate;
  final int priority; // 1 紧急, 2 高, 3 普通
  final String status; // open, done
  final String visibility;
  final String assigneeId;
  final String assigneeName;
  final String relatedItemId;
  final String notes;

  bool get isDone => status == 'done';

  factory SiteTask.fromJson(Map<String, dynamic> json) => SiteTask(
    id: (json['id'] ?? '').toString(),
    title: (json['title'] ?? '').toString(),
    stageName: (json['stageName'] ?? '').toString(),
    dueDate: (json['dueDate'] ?? '').toString(),
    priority: _asInt(json['priority'], 2),
    status: (json['status'] ?? 'open').toString(),
    visibility: (json['visibility'] ?? 'family').toString(),
    assigneeId: (json['assigneeId'] ?? '').toString(),
    assigneeName: (json['assigneeName'] ?? '').toString(),
    relatedItemId: (json['relatedItemId'] ?? '').toString(),
    notes: (json['notes'] ?? '').toString(),
  );
}

class EvidenceRecordSummary {
  const EvidenceRecordSummary({
    required this.id,
    required this.authorName,
    required this.content,
    required this.roomName,
    required this.wallLabel,
    required this.stageName,
    required this.created,
    required this.attachments,
  });

  final String id;
  final String authorName;
  final String content;
  final String roomName;
  final String wallLabel;
  final String stageName;
  final String created;
  final List<RecordAttachment> attachments;

  bool get hasVisibleContent =>
      content.trim().isNotEmpty || attachments.isNotEmpty;

  factory EvidenceRecordSummary.fromJson(Map<String, dynamic> json) {
    final rawAtts = json['attachments'] as List? ?? const [];
    return EvidenceRecordSummary(
      id: (json['id'] ?? '').toString(),
      authorName: (json['authorName'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      roomName: (json['roomName'] ?? '').toString(),
      wallLabel: (json['wallLabel'] ?? '').toString(),
      stageName: (json['stageName'] ?? '').toString(),
      created: (json['created'] ?? '').toString(),
      attachments: rawAtts
          .map((e) => RecordAttachment.fromJson(_asMap(e)))
          .toList(growable: false),
    );
  }
}

class SiteInspection {
  const SiteInspection({
    required this.id,
    required this.authorName,
    required this.stageName,
    required this.roomName,
    required this.wallLabel,
    required this.title,
    required this.result,
    required this.isReinspection,
    required this.parentInspectionId,
    required this.recordId,
    required this.visibility,
    required this.notes,
    required this.created,
    this.evidence,
  });

  final String id;
  final String authorName;
  final String stageName;
  final String roomName;
  final String wallLabel;
  final String title;
  final String result; // pending, pass, fail, na
  final bool isReinspection;
  final String parentInspectionId;
  final String recordId;
  final String visibility;
  final String notes;
  final String created;
  final EvidenceRecordSummary? evidence;

  factory SiteInspection.fromJson(Map<String, dynamic> json) => SiteInspection(
    id: (json['id'] ?? '').toString(),
    authorName: (json['authorName'] ?? '').toString(),
    stageName: (json['stageName'] ?? '').toString(),
    roomName: (json['roomName'] ?? '').toString(),
    wallLabel: (json['wallLabel'] ?? '').toString(),
    title: (json['title'] ?? '').toString(),
    result: (json['result'] ?? 'pending').toString(),
    isReinspection: json['isReinspection'] == true,
    parentInspectionId: (json['parentInspectionId'] ?? '').toString(),
    recordId: (json['recordId'] ?? '').toString(),
    visibility: (json['visibility'] ?? 'shared').toString(),
    notes: (json['notes'] ?? '').toString(),
    created: (json['created'] ?? '').toString(),
    evidence: json['evidence'] is Map
        ? EvidenceRecordSummary.fromJson(_asMap(json['evidence']))
        : null,
  );
}

class IssueHistoryItem {
  const IssueHistoryItem({
    required this.action,
    required this.actorName,
    required this.note,
    required this.at,
  });

  final String action;
  final String actorName;
  final String note;
  final String at;

  factory IssueHistoryItem.fromJson(Map<String, dynamic> json) =>
      IssueHistoryItem(
        action: (json['action'] ?? '').toString(),
        actorName: (json['actorName'] ?? '').toString(),
        note: (json['note'] ?? '').toString(),
        at: (json['at'] ?? '').toString(),
      );
}

class SiteIssue {
  const SiteIssue({
    required this.id,
    required this.inspectionId,
    required this.stageName,
    required this.roomName,
    required this.wallLabel,
    required this.title,
    required this.description,
    required this.assigneeId,
    required this.assigneeName,
    required this.dueDate,
    required this.status,
    required this.beforeRecordId,
    required this.afterRecordId,
    required this.feedbackNote,
    required this.reinspectionNote,
    required this.visibility,
    required this.created,
    required this.history,
    this.beforeEvidence,
    this.afterEvidence,
  });

  final String id;
  final String inspectionId;
  final String stageName;
  final String roomName;
  final String wallLabel;
  final String title;
  final String description;
  final String assigneeId;
  final String assigneeName;
  final String dueDate;
  final String status; // open, in_progress, fixed_pending_verify, verified, accepted_with_defect
  final String beforeRecordId;
  final String afterRecordId;
  final String feedbackNote;
  final String reinspectionNote;
  final String visibility;
  final String created;
  final List<IssueHistoryItem> history;
  final EvidenceRecordSummary? beforeEvidence;
  final EvidenceRecordSummary? afterEvidence;

  bool get isUnresolved =>
      status == 'open' ||
      status == 'in_progress' ||
      status == 'fixed_pending_verify';

  factory SiteIssue.fromJson(Map<String, dynamic> json) {
    final rawHist = json['history'] as List? ?? const [];
    return SiteIssue(
      id: (json['id'] ?? '').toString(),
      inspectionId: (json['inspectionId'] ?? '').toString(),
      stageName: (json['stageName'] ?? '').toString(),
      roomName: (json['roomName'] ?? '').toString(),
      wallLabel: (json['wallLabel'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      assigneeId: (json['assigneeId'] ?? '').toString(),
      assigneeName: (json['assigneeName'] ?? '').toString(),
      dueDate: (json['dueDate'] ?? '').toString(),
      status: (json['status'] ?? 'open').toString(),
      beforeRecordId: (json['beforeRecordId'] ?? '').toString(),
      afterRecordId: (json['afterRecordId'] ?? '').toString(),
      feedbackNote: (json['feedbackNote'] ?? '').toString(),
      reinspectionNote: (json['reinspectionNote'] ?? '').toString(),
      visibility: (json['visibility'] ?? 'shared').toString(),
      created: (json['created'] ?? '').toString(),
      history: rawHist
          .map((e) => IssueHistoryItem.fromJson(_asMap(e)))
          .toList(growable: false),
      beforeEvidence: json['beforeEvidence'] is Map
          ? EvidenceRecordSummary.fromJson(_asMap(json['beforeEvidence']))
          : null,
      afterEvidence: json['afterEvidence'] is Map
          ? EvidenceRecordSummary.fromJson(_asMap(json['afterEvidence']))
          : null,
    );
  }
}

class ContractChangeOrder {
  const ContractChangeOrder({
    required this.id,
    required this.contractId,
    required this.title,
    required this.originalPlan,
    required this.proposedPlan,
    required this.reason,
    required this.deltaCents,
    required this.status,
    required this.decidedByName,
    required this.decidedAt,
    this.voidedByName = '',
    this.voidedAt = '',
    this.voidReason = '',
  });

  final String id;
  final String contractId;
  final String title;
  final String originalPlan;
  final String proposedPlan;
  final String reason;
  final int deltaCents;
  final String status; // pending, approved, rejected, voided
  final String decidedByName;
  final String decidedAt;
  final String voidedByName;
  final String voidedAt;
  final String voidReason;

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isVoided => status == 'voided';

  factory ContractChangeOrder.fromJson(Map<String, dynamic> json) =>
      ContractChangeOrder(
        id: (json['id'] ?? '').toString(),
        contractId: (json['contractId'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        originalPlan: (json['originalPlan'] ?? '').toString(),
        proposedPlan: (json['proposedPlan'] ?? '').toString(),
        reason: (json['reason'] ?? '').toString(),
        deltaCents: _asInt(json['deltaCents']),
        status: (json['status'] ?? 'pending').toString(),
        decidedByName: (json['decidedByName'] ?? '').toString(),
        decidedAt: (json['decidedAt'] ?? '').toString(),
        voidedByName: (json['voidedByName'] ?? '').toString(),
        voidedAt: (json['voidedAt'] ?? '').toString(),
        voidReason: (json['voidReason'] ?? '').toString(),
      );
}

class ProjectContract {
  const ProjectContract({
    required this.id,
    required this.title,
    required this.vendorName,
    required this.category,
    required this.baseAmountCents,
    required this.softFurnishingAllowanceCents,
    required this.status,
    required this.notes,
    required this.rowBudget,
    required this.changes,
    this.voidedByName = '',
    this.voidedAt = '',
    this.voidReason = '',
  });

  final String id;
  final String title;
  final String vendorName;
  final String category;
  final int baseAmountCents;
  final int softFurnishingAllowanceCents;
  final String status; // active, completed, cancelled
  final String notes;
  final RowBudgetSummary rowBudget;
  final List<ContractChangeOrder> changes;
  final String voidedByName;
  final String voidedAt;
  final String voidReason;

  bool get isCancelled => status == 'cancelled';

  factory ProjectContract.fromJson(Map<String, dynamic> json) {
    final rawCh = json['changes'] as List? ?? const [];
    return ProjectContract(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      vendorName: (json['vendorName'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      baseAmountCents: _asInt(json['baseAmountCents']),
      softFurnishingAllowanceCents: _asInt(
        json['softFurnishingAllowanceCents'],
      ),
      status: (json['status'] ?? 'active').toString(),
      notes: (json['notes'] ?? '').toString(),
      rowBudget: RowBudgetSummary.fromJson(_asMap(json['rowBudget'])),
      changes: rawCh
          .map((e) => ContractChangeOrder.fromJson(_asMap(e)))
          .toList(growable: false),
      voidedByName: (json['voidedByName'] ?? '').toString(),
      voidedAt: (json['voidedAt'] ?? '').toString(),
      voidReason: (json['voidReason'] ?? '').toString(),
    );
  }
}

String stageStatusLabel(String s) {
  switch (s) {
    case 'pending':
      return '待开始';
    case 'in_progress':
      return '进行中';
    case 'done':
      return '已完成';
    case 'skipped':
      return '已跳过';
    default:
      return s;
  }
}

String inspectionResultLabel(String r) {
  switch (r) {
    case 'pass':
      return '通过';
    case 'fail':
      return '不通过';
    case 'na':
      return '不适用';
    default:
      return '待确认';
  }
}

String issueStatusLabel(String s) {
  switch (s) {
    case 'open':
      return '待整改';
    case 'in_progress':
      return '整改中';
    case 'fixed_pending_verify':
      return '待复验';
    case 'verified':
      return '复验通过';
    case 'accepted_with_defect':
      return '带遗留项交付';
    default:
      return s;
  }
}

String changeStatusLabel(String s) {
  switch (s) {
    case 'approved':
      return '已批准';
    case 'rejected':
      return '已拒绝';
    case 'voided':
      return '已作废';
    default:
      return '待确认';
  }
}

String contractStatusLabel(String s) {
  switch (s) {
    case 'completed':
      return '已完工';
    case 'cancelled':
      return '已作废';
    default:
      return '履约中';
  }
}
