import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/features/items/item_controller.dart';

/// UTF-8 CSV 采购清单导入弹窗：先预览映射、行数、重复项与总预算，确认后再写入。
Future<bool?> showCsvImportDialog(BuildContext context, WidgetRef ref) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => const _CsvImportDialog(),
  );
}

class _CsvImportDialog extends ConsumerStatefulWidget {
  const _CsvImportDialog();

  @override
  ConsumerState<_CsvImportDialog> createState() => _CsvImportDialogState();
}

class _CsvImportDialogState extends ConsumerState<_CsvImportDialog> {
  final _csvController = TextEditingController();
  CsvPreviewResult? _preview;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _csvController.dispose();
    super.dispose();
  }

  Future<void> _pickCsvFile() async {
    final res = await FilePicker.platform.pickFiles(
      withData: true,
      type: FileType.custom,
      allowedExtensions: const ['csv', 'txt'],
    );
    if (res == null || res.files.isEmpty) return;
    final bytes = res.files.first.bytes;
    if (bytes == null || bytes.isEmpty) return;
    try {
      final text = utf8.decode(bytes, allowMalformed: false);
      _csvController.text = text;
      await _runPreview();
    } catch (_) {
      setState(() => _error = '文件编码不是有效的 UTF-8，请另存为 UTF-8 CSV 后重试');
    }
  }

  Future<void> _runPreview() async {
    final text = _csvController.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请选择 CSV 文件或粘贴表格内容');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _preview = null;
    });
    try {
      final preview = await ref
          .read(itemControllerProvider.notifier)
          .previewCsv(text);
      if (mounted) setState(() => _preview = preview);
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _commit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref
          .read(itemControllerProvider.notifier)
          .commitCsv(_csvController.text.trim());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已导入 ${res.imported} 项物品（跳过重复 ${res.skipped} 项）'),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return AlertDialog(
      title: const Text('导入采购清单（UTF-8 CSV）'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '支持标准表头（来源行ID、类别、采购项目、预算、是否已购、备注）。导入不会覆盖已有付款，重复行自动跳过。',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _loading ? null : _pickCsvFile,
                    icon: const Icon(Icons.upload_file_outlined),
                    label: const Text('选择 CSV 文件'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _runPreview,
                    icon: const Icon(Icons.preview_outlined),
                    label: const Text('预览校验'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _csvController,
                maxLines: 5,
                minLines: 3,
                decoration: const InputDecoration(
                  labelText: '或直接粘贴 CSV 内容',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (_preview != null) setState(() => _preview = null);
                },
              ),
              if (_loading) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: tt.bodySmall?.copyWith(color: cs.error)),
              ],
              if (preview != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('导入预览（币种：人民币）', style: tt.titleSmall),
                      const SizedBox(height: 6),
                      Text(
                        '总计 ${preview.totalRows} 行 · 可新增 ${preview.importableRows} 行 · 重复跳过 ${preview.duplicateRows} 行 · 异常 ${preview.errorRows} 行',
                        style: tt.bodyMedium,
                      ),
                      Text(
                        '本次新增预算合计：${formatYuanFromCents(preview.totalBudgetCents)}',
                        style: tt.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      for (final row in preview.rows.take(8))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '第 ${row.lineNumber} 行 · ${row.name} · ${formatYuanFromCents(row.budgetCents)}'
                            '${row.duplicate ? '（重复将跳过）' : ''}'
                            '${row.errorMessage.isNotEmpty ? '（${row.errorMessage}）' : ''}',
                            style: tt.bodySmall?.copyWith(
                              color: row.errorMessage.isNotEmpty
                                  ? cs.error
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      if (preview.rows.length > 8)
                        Text(
                          '... 共 ${preview.rows.length} 行',
                          style: tt.bodySmall,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        if (preview != null && preview.importableRows > 0)
          FilledButton(
            onPressed: _loading ? null : _commit,
            child: Text('确认导入 ${preview.importableRows} 项'),
          ),
      ],
    );
  }
}
