import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/core/widgets/app_sheet.dart';
import 'package:renojot/core/widgets/horizontal_tag_selector.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/features/items/create_item_page.dart';
import 'package:renojot/features/items/csv_import_page.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/items/item_detail_view.dart';
import 'package:renojot/features/projects/project_controller.dart';

class ItemsPage extends ConsumerWidget {
  const ItemsPage({super.key});

  Future<void> _exportCsv(BuildContext context, WidgetRef ref) async {
    try {
      final csv = await ref.read(itemControllerProvider.notifier).exportCsv();
      if (!context.mounted) return;
      await showAppSheet<void>(
        context: context,
        builder: (ctx) => AppSheetBody(
          title: '采购清单 CSV 导出',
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
          child: SelectableText(csv, style: Theme.of(ctx).textTheme.bodySmall),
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
              constraints.maxWidth < 600 || activeProject == null
                  ? '物品'
                  : '物品 · ${activeProject.name}',
            ),
            actions: [
              IconButton(
                tooltip: '导入 CSV 清单',
                onPressed: () => openCsvImportPage(context),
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
            heroTag: 'fab_items',
            onPressed: () => openCreateItemPage(context),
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
                              showTitle: true,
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
    final groups = <String, List<ProcurementItem>>{};
    for (final it in visible) {
      groups.putIfAbsent(it.roomName.trim(), () => []).add(it);
    }
    final roomKeys = groups.keys.toList()
      ..sort((a, b) {
        if (a.isEmpty) return 1;
        if (b.isEmpty) return -1;
        return a.compareTo(b);
      });
    final expectedTotal = visible.fold<int>(
      0,
      (sum, it) => sum + (it.rowBudget.expectedTotalCents ?? 0),
    );

    Future<void> openItem(ProcurementItem it) async {
      await ref.read(itemControllerProvider.notifier).loadDetail(it.id);
      if (!isMasterDetail && context.mounted) {
        await Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(
            builder: (_) => ItemDetailPage(itemId: it.id),
          ),
        );
      }
    }

    return RefreshIndicator(
      onRefresh: () => ref.read(itemControllerProvider.notifier).refresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          if (itemState.rooms.isNotEmpty) ...[
            HorizontalTagSelector<String?>(
              items: [
                const TagItem<String?>(null, '全部房间'),
                for (final room in itemState.rooms)
                  TagItem<String?>(room, room),
              ],
              selected: itemState.filterRoom,
              onSelected: (v) =>
                  ref.read(itemControllerProvider.notifier).setFilterRoom(v),
            ),
            const SizedBox(height: 8),
          ],
          if (visible.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    '共 ${visible.length} 项 · 预计 ${formatYuanFromCents(expectedTotal)}',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                PopupMenuButton<ItemSortMode>(
                  tooltip: '排序方式',
                  initialValue: itemState.sort,
                  style: const ButtonStyle(
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  onSelected: (mode) =>
                      ref.read(itemControllerProvider.notifier).setSort(mode),
                  itemBuilder: (_) => [
                    for (final mode in ItemSortMode.values)
                      CheckedPopupMenuItem<ItemSortMode>(
                        value: mode,
                        checked: itemState.sort == mode,
                        child: Text(mode.label),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.sort, size: 18, color: cs.onSurfaceVariant),
                        const SizedBox(width: 4),
                        Text(itemState.sort.label, style: tt.labelLarge),
                        Icon(
                          Icons.arrow_drop_down,
                          size: 18,
                          color: cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (itemState.isLoading && visible.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (visible.isEmpty)
            Card.outlined(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('还没有采购物品', style: tt.titleSmall),
                    const SizedBox(height: 6),
                    Text(
                      '点右下角「加物品」，或从右上角导入 CSV 清单。',
                      style: tt.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final room in roomKeys)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _ItemGroupCard(
                  roomName: room,
                  items: groups[room]!,
                  selectedItemId: isMasterDetail
                      ? itemState.selectedItemId
                      : null,
                  onTap: openItem,
                ),
              ),
        ],
      ),
    );
  }
}

class _ItemGroupCard extends StatelessWidget {
  const _ItemGroupCard({
    required this.roomName,
    required this.items,
    required this.selectedItemId,
    required this.onTap,
  });

  final String roomName;
  final List<ProcurementItem> items;
  final String? selectedItemId;
  final ValueChanged<ProcurementItem> onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final total = items.fold<int>(
      0,
      (sum, it) => sum + (it.rowBudget.expectedTotalCents ?? 0),
    );
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          roomName.isEmpty ? '未分房间' : roomName,
                          style: tt.titleSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${items.length} 项',
                        style: tt.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '预计 ${formatYuanFromCents(total)}',
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14),
            _ItemRow(
              item: items[i],
              selected: selectedItemId == items[i].id,
              onTap: () => onTap(items[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final ProcurementItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final warnings = [
      if (item.rowBudget.estimateIncomplete) '缺价提醒',
      if (item.latestHandoffStatus == 'needs_reconfirm') '交底需重确认',
    ];
    return Ink(
      color: selected
          ? cs.secondaryContainer.withValues(alpha: 0.45)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            style: tt.titleSmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          itemProgressLabel(item.progress),
                          style: tt.labelSmall?.copyWith(color: cs.primary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '预计 ${formatYuanFromCents(item.rowBudget.expectedTotalCents)} · '
                      '已付 ${formatYuanFromCents(item.rowBudget.netPaidCents)}',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    if (item.selectedModelLabel.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        '型号：${item.selectedModelLabel}',
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (warnings.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        warnings.join(' · '),
                        style: tt.labelSmall?.copyWith(color: cs.error),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 18, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
