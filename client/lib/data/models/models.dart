import 'dart:typed_data';

class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    required this.name,
  });

  final String id;
  final String email;
  final String name;

  String get displayName {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final idx = email.indexOf('@');
    if (idx > 0) return email.substring(0, idx);
    return '未命名用户';
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: (json['id'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'email': email, 'name': name};
}

class ProjectSummary {
  const ProjectSummary({
    required this.id,
    required this.name,
    required this.currency,
    required this.timezone,
    required this.status,
    required this.role,
    required this.membershipId,
    required this.created,
    required this.updated,
  });

  final String id;
  final String name;
  final String currency;
  final String timezone;
  final String status;
  final String role;
  final String membershipId;
  final String created;
  final String updated;

  bool get isOwner => role == 'owner';
  bool get isFamilyMember => role == 'owner' || role == 'family_admin';
  bool get isCollaborator => role == 'collaborator';
  bool get isGuest => role == 'guest';
  bool get canWriteRecords => !isGuest;
  bool get canManageExternalMembers => isFamilyMember;

  String get roleLabel => roleDisplayName(role);

  factory ProjectSummary.fromJson(Map<String, dynamic> json) {
    return ProjectSummary(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      currency: (json['currency'] ?? 'CNY').toString(),
      timezone: (json['timezone'] ?? 'Asia/Shanghai').toString(),
      status: (json['status'] ?? 'active').toString(),
      role: (json['role'] ?? '').toString(),
      membershipId: (json['membershipId'] ?? '').toString(),
      created: (json['created'] ?? '').toString(),
      updated: (json['updated'] ?? '').toString(),
    );
  }
}

class ProjectMember {
  const ProjectMember({
    required this.id,
    required this.projectId,
    required this.userId,
    required this.name,
    required this.role,
    required this.status,
    required this.isSelf,
    required this.joinedAt,
  });

  final String id;
  final String projectId;
  final String userId;
  final String name;
  final String role;
  final String status;
  final bool isSelf;
  final String joinedAt;

  bool get isOwner => role == 'owner';
  bool get isFamilyMember => role == 'owner' || role == 'family_admin';
  bool get isCollaborator => role == 'collaborator';
  bool get isGuest => role == 'guest';
  bool get canWriteRecords => !isGuest;
  bool get canManageExternalMembers => isFamilyMember;
  String get roleLabel => roleDisplayName(role);

  factory ProjectMember.fromJson(Map<String, dynamic> json) {
    return ProjectMember(
      id: (json['id'] ?? '').toString(),
      projectId: (json['projectId'] ?? '').toString(),
      userId: (json['userId'] ?? '').toString(),
      name: (json['name'] ?? '未知成员').toString(),
      role: (json['role'] ?? '').toString(),
      status: (json['status'] ?? 'active').toString(),
      isSelf: json['isSelf'] == true,
      joinedAt: (json['joinedAt'] ?? '').toString(),
    );
  }
}

class InvitationInfo {
  const InvitationInfo({
    required this.id,
    required this.projectId,
    required this.role,
    required this.codeHint,
    required this.status,
    required this.expiresAt,
    required this.created,
    this.code,
    this.usedAt,
    this.revokedAt,
  });

  final String id;
  final String projectId;
  final String role;
  final String codeHint;
  final String status;
  final String expiresAt;
  final String created;
  final String? code;
  final String? usedAt;
  final String? revokedAt;

  bool get isActive => status == 'active';
  String get roleLabel => roleDisplayName(role);

  String get statusLabel {
    switch (status) {
      case 'active':
        return '有效';
      case 'used':
        return '已使用';
      case 'revoked':
        return '已撤销';
      case 'expired':
        return '已过期';
      default:
        return status;
    }
  }

  factory InvitationInfo.fromJson(Map<String, dynamic> json) {
    return InvitationInfo(
      id: (json['id'] ?? '').toString(),
      projectId: (json['projectId'] ?? '').toString(),
      role: (json['role'] ?? '').toString(),
      codeHint: (json['codeHint'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      expiresAt: (json['expiresAt'] ?? '').toString(),
      created: (json['created'] ?? '').toString(),
      code: json['code']?.toString(),
      usedAt: json['usedAt']?.toString(),
      revokedAt: json['revokedAt']?.toString(),
    );
  }
}

class InvitationPreview {
  const InvitationPreview({
    required this.projectId,
    required this.projectName,
    required this.role,
    required this.inviterName,
    required this.expiresAt,
    required this.alreadyMember,
  });

  final String projectId;
  final String projectName;
  final String role;
  final String inviterName;
  final String expiresAt;
  final bool alreadyMember;

  String get roleLabel => roleDisplayName(role);

  factory InvitationPreview.fromJson(Map<String, dynamic> json) {
    return InvitationPreview(
      projectId: (json['projectId'] ?? '').toString(),
      projectName: (json['projectName'] ?? '').toString(),
      role: (json['role'] ?? '').toString(),
      inviterName: (json['inviterName'] ?? '').toString(),
      expiresAt: (json['expiresAt'] ?? '').toString(),
      alreadyMember: json['alreadyMember'] == true,
    );
  }
}

class RecordAttachment {
  const RecordAttachment({
    required this.id,
    required this.collectionId,
    required this.projectId,
    required this.recordId,
    required this.fileName,
    required this.originalName,
    required this.mimeType,
    required this.sizeBytes,
    required this.created,
  });

  final String id;
  final String collectionId;
  final String projectId;
  final String recordId;
  final String fileName;
  final String originalName;
  final String mimeType;
  final int sizeBytes;
  final String created;

  bool get isImage => mimeType.startsWith('image/');

  factory RecordAttachment.fromJson(Map<String, dynamic> json) {
    return RecordAttachment(
      id: (json['id'] ?? '').toString(),
      collectionId: (json['collectionId'] ?? '').toString(),
      projectId: (json['projectId'] ?? '').toString(),
      recordId: (json['recordId'] ?? '').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      originalName: (json['originalName'] ?? '').toString(),
      mimeType: (json['mimeType'] ?? '').toString(),
      sizeBytes: (json['sizeBytes'] is num)
          ? (json['sizeBytes'] as num).toInt()
          : 0,
      created: (json['created'] ?? '').toString(),
    );
  }
}

class SiteRecord {
  const SiteRecord({
    required this.id,
    required this.projectId,
    required this.createdBy,
    required this.authorName,
    required this.content,
    required this.roomName,
    this.wallLabel = '',
    required this.stageName,
    required this.visibility,
    required this.revision,
    required this.clientOpId,
    required this.created,
    required this.updated,
    required this.attachments,
  });

  final String id;
  final String projectId;
  final String createdBy;
  final String authorName;
  final String content;
  final String roomName;
  final String wallLabel;
  final String stageName;
  final String visibility;
  final int revision;
  final String clientOpId;
  final String created;
  final String updated;
  final List<RecordAttachment> attachments;

  factory SiteRecord.fromJson(Map<String, dynamic> json) {
    final rawAtts = json['attachments'];
    final atts = <RecordAttachment>[];
    if (rawAtts is List) {
      for (final item in rawAtts) {
        if (item is Map<String, dynamic>) {
          atts.add(RecordAttachment.fromJson(item));
        } else if (item is Map) {
          atts.add(RecordAttachment.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return SiteRecord(
      id: (json['id'] ?? '').toString(),
      projectId: (json['projectId'] ?? '').toString(),
      createdBy: (json['createdBy'] ?? '').toString(),
      authorName: (json['authorName'] ?? '未知成员').toString(),
      content: (json['content'] ?? '').toString(),
      roomName: (json['roomName'] ?? '').toString(),
      wallLabel: (json['wallLabel'] ?? '').toString(),
      stageName: (json['stageName'] ?? '').toString(),
      visibility: (json['visibility'] ?? 'family').toString(),
      revision: (json['revision'] is num)
          ? (json['revision'] as num).toInt()
          : 1,
      clientOpId: (json['clientOpId'] ?? '').toString(),
      created: (json['created'] ?? '').toString(),
      updated: (json['updated'] ?? '').toString(),
      attachments: atts,
    );
  }
}

/// 客户端待上传/本地选中的附件文件。
class PickedAttachment {
  const PickedAttachment({
    required this.name,
    required this.bytes,
    this.mimeType,
  });

  final String name;
  final Uint8List bytes;
  final String? mimeType;

  bool get isImage {
    final lower = name.toLowerCase();
    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.heic') ||
        lower.endsWith('.heif') ||
        (mimeType?.startsWith('image/') ?? false);
  }
}

/// 断网或提交失败后保留在本地的未同步记录，严禁显示为“已同步”。
class PendingRecordDraft {
  const PendingRecordDraft({
    required this.clientOpId,
    required this.projectId,
    required this.content,
    required this.roomName,
    this.wallLabel = '',
    required this.stageName,
    this.visibility = 'family',
    required this.files,
    required this.createdAt,
    required this.errorMessage,
  });

  final String clientOpId;
  final String projectId;
  final String content;
  final String roomName;
  final String wallLabel;
  final String stageName;
  final String visibility;
  final List<PickedAttachment> files;
  final DateTime createdAt;
  final String errorMessage;

  PendingDraftSummary summary() => PendingDraftSummary(
    clientOpId: clientOpId,
    projectId: projectId,
    content: content,
    createdAt: createdAt,
    errorMessage: errorMessage,
    attachmentCount: files.length,
  );
}

/// 列表只持有摘要，不能直接用来提交记录。
class PendingDraftSummary {
  const PendingDraftSummary({
    required this.clientOpId,
    required this.projectId,
    required this.content,
    required this.createdAt,
    required this.errorMessage,
    required this.attachmentCount,
    this.isRetrying = false,
  });

  final String clientOpId;
  final String projectId;
  final String content;
  final DateTime createdAt;
  final String errorMessage;
  final int attachmentCount;
  final bool isRetrying;

  PendingDraftSummary copyWith({String? errorMessage, bool? isRetrying}) =>
      PendingDraftSummary(
        clientOpId: clientOpId,
        projectId: projectId,
        content: content,
        createdAt: createdAt,
        errorMessage: errorMessage ?? this.errorMessage,
        attachmentCount: attachmentCount,
        isRetrying: isRetrying ?? this.isRetrying,
      );
}

typedef DraftIssue = ({String key, String description});

/// 随手拍离开时暂存的草稿。
class ComposeDraft {
  const ComposeDraft({
    this.content = '',
    this.roomName = '',
    this.wallLabel = '',
    this.stageName = '',
    this.visibility = 'family',
    this.files = const [],
    this.clientOpId,
  });

  final String content;
  final String roomName;
  final String wallLabel;
  final String stageName;
  final String visibility;
  final List<PickedAttachment> files;
  final String? clientOpId;

  bool get isEmpty =>
      content.trim().isEmpty &&
      roomName.trim().isEmpty &&
      wallLabel.trim().isEmpty &&
      stageName.trim().isEmpty &&
      files.isEmpty;

  ComposeDraft copyWith({
    String? content,
    String? roomName,
    String? wallLabel,
    String? stageName,
    String? visibility,
    List<PickedAttachment>? files,
    String? clientOpId,
  }) {
    return ComposeDraft(
      content: content ?? this.content,
      roomName: roomName ?? this.roomName,
      wallLabel: wallLabel ?? this.wallLabel,
      stageName: stageName ?? this.stageName,
      visibility: visibility ?? this.visibility,
      files: files ?? this.files,
      clientOpId: clientOpId ?? this.clientOpId,
    );
  }
}

String roleDisplayName(String role) {
  switch (role) {
    case 'owner':
      return '所有者';
    case 'family_admin':
      return '家庭管理员';
    case 'collaborator':
      return '外部协作者';
    case 'guest':
      return '访客';
    default:
      return role;
  }
}
