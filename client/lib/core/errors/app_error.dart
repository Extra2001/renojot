import 'package:renojot/data/models/models.dart';

enum AppErrorKind {
  unauthenticated,
  forbiddenOrNotFound,
  conflict,
  payloadTooLarge,
  validation,
  network,
  unknown,
}

class AppError implements Exception {
  const AppError({
    required this.kind,
    required this.message,
    this.code,
    this.statusCode,
    this.latestRecord,
    this.latestPayload,
  });

  final AppErrorKind kind;
  final String message;
  final String? code;
  final int? statusCode;
  final SiteRecord? latestRecord;
  final Map<String, dynamic>? latestPayload;

  bool get isNetwork => kind == AppErrorKind.network;
  bool get isConflict => kind == AppErrorKind.conflict;
  bool get isAccessLost => kind == AppErrorKind.forbiddenOrNotFound;

  @override
  String toString() => message;
}
