part of 'me_page.dart';

class _QuotaDialog extends ConsumerStatefulWidget {
  const _QuotaDialog({required this.projectId, required this.projectName});
  final String projectId;
  final String projectName;

  @override
  ConsumerState<_QuotaDialog> createState() => _QuotaDialogState();
}

class _QuotaDialogState extends ConsumerState<_QuotaDialog> {
  ProjectQuota? _quota;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final q = await ref
          .read(opsRepositoryProvider)
          .getProjectQuota(widget.projectId);
      if (mounted) setState(() => _quota = q);
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return AppSheetBody(
      title: '附件存储容量',
      subtitle: widget.projectName,
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
      child: _error != null
          ? Text(_error!)
          : _quota == null
          ? const SizedBox(
              height: 64,
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: _quota!.ratio),
                const SizedBox(height: 12),
                Text(
                  '已使用：${_formatBytes(_quota!.usedBytes)} / ${_formatBytes(_quota!.limitBytes)}',
                  style: tt.bodyMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  '共 ${_quota!.fileCount} 个附件文件',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
    );
  }
}

class _AuditLogsDialog extends ConsumerStatefulWidget {
  const _AuditLogsDialog({required this.projectId});
  final String projectId;

  @override
  ConsumerState<_AuditLogsDialog> createState() => _AuditLogsDialogState();
}

class _AuditLogsDialogState extends ConsumerState<_AuditLogsDialog> {
  List<AuditLogEntry>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await ref
          .read(opsRepositoryProvider)
          .listAuditLogs(widget.projectId);
      if (mounted) setState(() => _items = list);
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return AppSheetBody(
      title: '关键操作记录',
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
      child: _error != null
          ? Text(_error!)
          : items == null
          ? const SizedBox(
              height: 64,
              child: Center(child: CircularProgressIndicator()),
            )
          : items.isEmpty
          ? const Text('暂无关键操作记录')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < items.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${items[i].actorName} · ${items[i].actionLabel}',
                    ),
                    subtitle: Text(
                      '${items[i].detail}\n${formatLocalDateTime(items[i].created)}',
                    ),
                    isThreeLine: true,
                  ),
                ],
              ],
            ),
    );
  }
}
