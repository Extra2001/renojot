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
    return AlertDialog(
      title: const Text('附件存储容量'),
      content: SizedBox(
        width: 380,
        child: _error != null
            ? Text(_error!)
            : _quota == null
            ? const SizedBox(
                height: 64,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.projectName,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: _quota!.ratio),
                  const SizedBox(height: 12),
                  Text(
                    '已使用：${_formatBytes(_quota!.usedBytes)} / ${_formatBytes(_quota!.limitBytes)}',
                  ),
                  const SizedBox(height: 4),
                  Text('共 ${_quota!.fileCount} 个附件文件'),
                ],
              ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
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
    return AlertDialog(
      title: const Text('关键操作记录'),
      content: SizedBox(
        width: 460,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.55,
          ),
          child: _error != null
              ? Center(child: Text(_error!))
              : _items == null
              ? const Center(child: CircularProgressIndicator())
              : _items!.isEmpty
              ? const Center(child: Text('暂无关键操作记录'))
              : ListView.separated(
                  itemCount: _items!.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final log = _items![i];
                    return ListTile(
                      dense: true,
                      title: Text('${log.actorName} · ${log.actionLabel}'),
                      subtitle: Text(
                        '${log.detail}\n${formatLocalDateTime(log.created)}',
                      ),
                      isThreeLine: true,
                    );
                  },
                ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
