import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/features/items/csv_import_dialog.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/items/item_detail_view.dart';
import 'package:renojot/features/projects/project_controller.dart';

/// 新建采购物品弹窗（只需填物品名称即可创建）。
Future<ProcurementItem?> showCreateItemDialog(
  BuildContext context,
  WidgetRef ref,
) {
  return showDialog<ProcurementItem>(
    context: context,
    builder: (ctx) => const _CreateItemDialog(),
  );
}

class _CreateItemDialog extends ConsumerStatefulWidget {
  const _CreateItemDialog();

  @override
  ConsumerState<_CreateItemDialog> createState() => _CreateItemDialogState();
}

class _CreateItemDialogState extends ConsumerState<_CreateItemDialog> {
  final _nameCtrl = TextEditingController();
  final _categoryCtrl = TextEditingController();
  final _roomCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _source = 'self_buy';
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _categoryCtrl.dispose();
    _roomCtrl.dispose();
    _budgetCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请填写物品名称，例如「餐岛一体」');
      return;
    }
    final budgetCents = parseYuanInputToCents(_budgetCtrl.text);
    if (budgetCents != null && budgetCents < 0) {
      setState(() => _error = '预算格式不正确（最多两位小数）');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final created = await ref
          .read(itemControllerProvider.notifier)
          .createItem(
            name: name,
            category: _categoryCtrl.text.trim(),
            roomName: _roomCtrl.text.trim(),
            source: _source,
            budgetCents: budgetCents,
            notes: _notesCtrl.text.trim(),
          );
      if (mounted) Navigator.of(context).pop(created);
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新增采购物品'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('只填物品名称即可创建，房间、预算和型号都可以后续补充。'),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '物品名称（必填）',
                  hintText: '例如：洗烘一体机、餐岛一体',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _roomCtrl,
                      decoration: const InputDecoration(
                        labelText: '房间（选填）',
                        hintText: '餐厅/主卧',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _categoryCtrl,
                      decoration: const InputDecoration(
                        labelText: '类别（选填）',
                        hintText: '家电/家具',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _source,
                decoration: const InputDecoration(
                  labelText: '来源',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'self_buy', child: Text('自购')),
                  DropdownMenuItem(value: 'package', child: Text('装修套餐')),
                  DropdownMenuItem(value: 'custom', child: Text('定制提供')),
                  DropdownMenuItem(value: 'existing', child: Text('已有利旧')),
                  DropdownMenuItem(value: 'gift', child: Text('赠送')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _source = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _budgetCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: '预算（元，选填，留空为未知）',
                  prefixText: '¥ ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '备注（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: Text(_submitting ? '保存中...' : '创建'),
        ),
      ],
    );
  }
}

class ItemsPage extends ConsumerWidget {
  const ItemsPage({super.key});

  Future<void> _exportCsv(BuildContext context, WidgetRef ref) async {
    try {
      final csv = await ref.read(itemControllerProvider.notifier).exportCsv();
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('采购清单 CSV 导出'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: SelectableText(
                csv,
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: csv));
                if (ctx.mounted) {
                  ScaffoldMessenger.of(
                    ctx,
                  ).showSnackBar(const SnackBar(content: Text('已复制采购清单 CSV')));
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('复制 CSV'),
            ),
          ],
        ),
      );
    } on AppError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProject = ref.watch(projectControllerProvider).activeProject;
    final itemState = ref.watch(itemControllerProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMasterDetail = constraints.maxWidth >= 960;

        return Scaffold(
          appBar: AppBar(
            title: Text(
              activeProject == null ? '物品' : '物品 · ${activeProject.name}',
            ),
            actions: [
              IconButton(
                tooltip: '导入 CSV 清单',
                onPressed: () => showCsvImportDialog(context, ref),
                icon: const Icon(Icons.upload_file_outlined),
              ),
              IconButton(
                tooltip: '导出 CSV 清单',
                onPressed: () => _exportCsv(context, ref),
                icon: const Icon(Icons.download_outlined),
              ),
              IconButton(
                tooltip: '刷新',
                onPressed: () =>
                    ref.read(itemControllerProvider.notifier).refresh(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => showCreateItemDialog(context, ref),
            icon: const Icon(Icons.add),
            label: const Text('加物品'),
          ),
          body: isMasterDetail
              ? Row(
                  children: [
                    SizedBox(
                      width: 390,
                      child: _ItemListColumn(
                        itemState: itemState,
                        isMasterDetail: true,
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: itemState.selectedDetail == null
                          ? const Center(child: Text('选择左侧物品查看候选、尺寸与交底卡'))
                          : ItemDetailView(
                              key: ValueKey(
                                '${itemState.selectedDetail!.id}_${itemState.selectedDetail!.revision}',
                              ),
                              item: itemState.selectedDetail!,
                            ),
                    ),
                  ],
                )
              : _ItemListColumn(itemState: itemState, isMasterDetail: false),
        );
      },
    );
  }
}

class _ItemListColumn extends ConsumerWidget {
  const _ItemListColumn({
    required this.itemState,
    required this.isMasterDetail,
  });

  final ItemListState itemState;
  final bool isMasterDetail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = itemState.visibleItems;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return RefreshIndicator(
      onRefresh: () => ref.read(itemControllerProvider.notifier).refresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          if (itemState.rooms.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: const Text('全部房间'),
                  selected: itemState.filterRoom == null,
                  onSelected: (_) => ref
                      .read(itemControllerProvider.notifier)
                      .setFilterRoom(null),
                ),
                for (final room in itemState.rooms)
                  FilterChip(
                    label: Text(room),
                    selected: itemState.filterRoom == room,
                    onSelected: (_) => ref
                        .read(itemControllerProvider.notifier)
                        .setFilterRoom(
                          itemState.filterRoom == room ? null : room,
                        ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (itemState.isLoading && visible.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (visible.isEmpty)
            Card.outlined(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('还没有采购物品', style: tt.titleSmall),
                    const SizedBox(height: 6),
                    Text(
                      '可以先加一件正在挑选的家电或家具，也可以直接导入 UTF-8 CSV 采购清单。',
                      style: tt.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => showCreateItemDialog(context, ref),
                          icon: const Icon(Icons.add),
                          label: const Text('新增物品'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => showCsvImportDialog(context, ref),
                          icon: const Icon(Icons.upload_file_outlined),
                          label: const Text('导入 CSV 清单'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          else
            for (final it in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card.outlined(
                  color: isMasterDetail && itemState.selectedItemId == it.id
                      ? cs.secondaryContainer.withValues(alpha: 0.45)
                      : null,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      await ref
                          .read(itemControllerProvider.notifier)
                          .loadDetail(it.id);
                      if (!isMasterDetail && context.mounted) {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => ItemDetailPage(itemId: it.id),
                          ),
                        );
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(it.name, style: tt.titleSmall),
                              Text(
                                itemProgressLabel(it.progress),
                                style: tt.labelMedium?.copyWith(
                                  color: cs.primary,
                                ),
                              ),
                              if (it.roomName.isNotEmpty)
                                Text(
                                  '· ${it.roomName}',
                                  style: tt.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                          if (it.selectedModelLabel.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              '选定型号：${it.selectedModelLabel}',
                              style: tt.bodySmall,
                            ),
                          ],
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              Text(
                                '预计 ${formatYuanFromCents(it.rowBudget.expectedTotalCents)}',
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                '已付 ${formatYuanFromCents(it.rowBudget.netPaidCents)}',
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              if (it.rowBudget.estimateIncomplete)
                                Text(
                                  '缺价提醒',
                                  style: tt.labelSmall?.copyWith(
                                    color: cs.error,
                                  ),
                                ),
                              if (it.latestHandoffStatus == 'needs_reconfirm')
                                Text(
                                  '交底需重确认',
                                  style: tt.labelSmall?.copyWith(
                                    color: cs.error,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
