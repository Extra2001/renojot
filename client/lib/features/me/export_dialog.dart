part of 'me_page.dart';

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.job, required this.filename});
  final ProjectExport job;
  final String filename;
  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  int? _received;
  int? _total;
  bool _stopping = false;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    _save();
  }

  @override
  void dispose() {
    widget.job.cancel();
    super.dispose();
  }

  void _cancel() {
    if (_stopping || _finishing) return;
    setState(() => _stopping = true);
    widget.job.cancel();
  }

  Future<void> _save() async {
    String message;
    try {
      message = await saveExportedFile(
        filename: widget.filename,
        mimeType: widget.job.type.mime,
        download: (write) async {
          await widget.job.download(
            write,
            onProgress: (bytes, total) {
              if (!mounted) return;
              setState(() {
                _received = bytes;
                _total = total;
              });
            },
          );
          if (mounted) setState(() => _finishing = true);
        },
      );
    } on ExportCancelled {
      message = '已取消保存';
    } on AppError catch (e) {
      message = e.message;
    } on PlatformException catch (e) {
      message = e.code == 'abort' ? '清理失败，请删除保存位置中未完成的文件' : '保存失败，请检查可用空间和写入权限';
    } catch (_) {
      message = '导出失败，请检查网络、可用空间和写入权限';
    }
    if (mounted) Navigator.of(context).pop(message);
  }

  @override
  Widget build(BuildContext context) {
    final received = _received;
    final total = _total;
    final fraction = received != null && total != null && total > 0
        ? received / total
        : null;
    final label = _stopping
        ? '正在取消…'
        : _finishing
        ? '正在完成保存…'
        : received == null
        ? '正在准备文件…'
        : '已下载 ${(received / 1048576).toStringAsFixed(1)} MiB${fraction == null ? '' : '（${(fraction * 100).floor()}%）'}';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: AlertDialog(
        title: const Text('导出项目文件'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: fraction),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _stopping || _finishing ? null : _cancel,
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }
}
