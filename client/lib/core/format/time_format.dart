import 'package:intl/intl.dart';

/// 将服务端 UTC 时间字符串转换为本机时区中文显示。
String formatLocalDateTime(String rawUtc) {
  final parsed = _parseUtc(rawUtc);
  if (parsed == null) return rawUtc;
  final local = parsed.toLocal();
  final now = DateTime.now();
  if (local.year == now.year &&
      local.month == now.month &&
      local.day == now.day) {
    return '今天 ${DateFormat('HH:mm').format(local)}';
  }
  if (local.year == now.year) {
    return DateFormat('MM-dd HH:mm').format(local);
  }
  return DateFormat('yyyy-MM-dd HH:mm').format(local);
}

DateTime? _parseUtc(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  // PocketBase 格式可能为 "2026-12-21 12:00:00.000Z" 或 RFC3339
  final normalized = trimmed.contains(' ') && !trimmed.contains('T')
      ? trimmed.replaceFirst(' ', 'T')
      : trimmed;
  return DateTime.tryParse(normalized);
}
