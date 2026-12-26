import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/features/finance/add_transaction_page.dart';
import 'package:renojot/features/finance/transaction_detail_page.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/items/item_edit_pages.dart';

Future<bool> _confirmDelete(
  BuildContext context, {
  required String title,
  required String content,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(content),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('确认删除'),
        ),
      ],
    ),
  );
  return ok == true;
}

Future<void> _deleteItem(
  BuildContext context,
  WidgetRef ref,
  ProcurementItem item,
) async {
  final ok = await _confirmDelete(
    context,
    title: '删除物品「${item.name}」？',
    content: '删除后不可恢复，候选、报价与交底卡一并删除；已记付款保留。',
  );
  if (!ok || !context.mounted) return;
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final canPop = ModalRoute.of(context)?.canPop ?? false;
  try {
    await ref.read(itemControllerProvider.notifier).deleteItem(item.id);
    messenger.showSnackBar(const SnackBar(content: Text('已删除物品')));
    if (canPop) navigator.pop();
  } on AppError catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

List<PopupMenuEntry<String>> _deleteMenuItems(ColorScheme cs) => [
  PopupMenuItem<String>(
    value: 'delete',
    child: Row(
      children: [
        Icon(Icons.delete_outline, color: cs.error),
        const SizedBox(width: 12),
        Text('删除物品', style: TextStyle(color: cs.error)),
      ],
    ),
  ),
];

class ItemDetailPage extends ConsumerWidget {
  const ItemDetailPage({super.key, required this.itemId});
  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemState = ref.watch(itemControllerProvider);
    final detail = itemState.selectedDetail?.id == itemId
        ? itemState.selectedDetail
        : null;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(detail?.name ?? '物品详情'),
        actions: detail == null
            ? null
            : [
                PopupMenuButton<String>(
                  tooltip: '更多操作',
                  icon: const Icon(Icons.more_vert),
                  onSelected: (value) {
                    if (value == 'delete') _deleteItem(context, ref, detail);
                  },
                  itemBuilder: (_) => _deleteMenuItems(cs),
                ),
              ],
      ),
      body: itemState.isLoadingDetail && detail == null
          ? const Center(child: CircularProgressIndicator())
          : detail == null
          ? const Center(child: Text('未找到该物品'))
          : ItemDetailView(item: detail),
    );
  }
}

class ItemDetailView extends ConsumerWidget {
  const ItemDetailView({super.key, required this.item, this.showTitle = false});
  final ProcurementItem item;
  final bool showTitle;

  Future<void> _deleteCandidate(
    BuildContext context,
    WidgetRef ref,
    CandidateModel cand,
  ) async {
    final ok = await _confirmDelete(
      context,
      title: '删除候选型号「${cand.displayTitle}」？',
      content: '删除后不可恢复，报价与关联记录一并删除。',
    );
    if (!ok || !context.mounted) return;
    try {
      await ref
          .read(itemControllerProvider.notifier)
          .deleteCandidate(itemId: item.id, candidateId: cand.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已删除候选型号')));
      }
    } on AppError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _deleteQuote(
    BuildContext context,
    WidgetRef ref,
    CandidateModel cand,
    CandidateQuote quote,
  ) async {
    final ok = await _confirmDelete(
      context,
      title: '删除这条报价？',
      content: '将删除 ${formatYuanFromCents(quote.priceCents)} 的报价，不可恢复。',
    );
    if (!ok || !context.mounted) return;
    try {
      await ref
          .read(itemControllerProvider.notifier)
          .deleteQuote(
            itemId: item.id,
            candidateId: cand.id,
            quoteId: quote.id,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已删除报价')));
      }
    } on AppError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _selectCandidate(
    BuildContext context,
    WidgetRef ref,
    CandidateModel cand,
  ) async {
    try {
      await ref
          .read(itemControllerProvider.notifier)
          .updateItem(
            itemId: item.id,
            expectedRevision: item.revision,
            fields: {
              'selectedCandidateId': cand.id,
              if (item.progress == 'researching' ||
                  item.progress == 'comparing')
                'progress': 'decided',
            },
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已选定「${cand.displayTitle}」')));
      }
    } on AppError catch (e) {
      if (e.isConflict && context.mounted) {
        await ref
            .read(itemControllerProvider.notifier)
            .loadDetail(item.id, silent: true);
        if (!context.mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('型号刚被家人修改'),
            content: const Text('选定型号刚被家人更新，已刷新，请重新确认。'),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
      } else if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final meta = [
      if (item.roomName.isNotEmpty) item.roomName,
      if (item.category.isNotEmpty) item.category,
      if (item.quantity != 1) '× ${item.quantity}',
      if (item.source.isNotEmpty && item.source != 'self_buy')
        itemSourceLabel(item.source),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        if (showTitle) ...[
          Row(
            children: [
              Expanded(child: Text(item.name, style: tt.titleLarge)),
              PopupMenuButton<String>(
                tooltip: '更多操作',
                icon: const Icon(Icons.more_vert),
                onSelected: (value) {
                  if (value == 'delete') _deleteItem(context, ref, item);
                },
                itemBuilder: (_) => _deleteMenuItems(cs),
              ),
            ],
          ),
          const SizedBox(height: 2),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        itemProgressLabel(item.progress),
                        style: tt.labelLarge?.copyWith(color: cs.primary),
                      ),
                      if (item.planStatus != 'active')
                        Text(
                          itemPlanStatusLabel(item.planStatus),
                          style: tt.labelMedium?.copyWith(
                            color: item.planStatus == 'cancelled'
                                ? cs.error
                                : cs.onSurfaceVariant,
                          ),
                        ),
                      if (item.excludeFromPlan)
                        Text(
                          '不计入计划',
                          style: tt.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      children: [
                        for (final label in meta)
                          Text(
                            label,
                            style: tt.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              tooltip: '基本信息',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              onPressed: () => openItemBasicInfoSheet(context, ref, item),
              icon: const Icon(Icons.edit_note, size: 20),
            ),
            IconButton(
              tooltip: '关联现场记录',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              onPressed: () => openItemLinkRecordSheet(
                context,
                ref,
                targetType: 'item',
                targetId: item.id,
                refreshItemId: item.id,
              ),
              icon: const Icon(Icons.link, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 8),

        Card.outlined(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '尚需预留',
                            style: tt.labelMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              formatYuanFromCents(
                                item.rowBudget.remainingReserveCents,
                              ),
                              style: tt.headlineSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '状态与价格',
                      onPressed: () => openItemStatusPricePage(context, item),
                      icon: const Icon(Icons.tune),
                    ),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => openAddTransactionPage(
                        context,
                        initialItemId: item.id,
                        initialCategory: item.category,
                      ),
                      icon: const Icon(Icons.payments_outlined, size: 18),
                      label: const Text('记一笔'),
                    ),
                  ],
                ),
                if (item.rowBudget.estimateIncomplete) ...[
                  const SizedBox(height: 6),
                  Text(
                    '存在缺价项，尚需预留可能不完整',
                    style: tt.labelSmall?.copyWith(color: cs.error),
                  ),
                ],
                const Divider(height: 24),
                Wrap(
                  spacing: 20,
                  runSpacing: 8,
                  children: [
                    _MiniKV('行预算', formatYuanFromCents(item.budgetCents)),
                    _MiniKV(
                      '成交总价',
                      formatYuanFromCents(item.confirmedTotalCents),
                    ),
                    _MiniKV(
                      '已付净额',
                      formatYuanFromCents(item.rowBudget.netPaidCents),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (item.selectionReason.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('选型理由：${item.selectionReason}', style: tt.bodyMedium),
        ],
        if (item.notes.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '备注：${item.notes}',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 16),

        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Text('候选型号', style: tt.titleMedium),
                  if (item.candidates.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${item.candidates.length}',
                      style: tt.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: '添加型号',
              visualDensity: VisualDensity.compact,
              onPressed: () => openCandidateModelPage(context, item: item),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        if (item.candidates.isEmpty)
          Text(
            '暂无型号，点 + 添加',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 600;
              final cardWidth = twoCols
                  ? (constraints.maxWidth - 12) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final cand in item.candidates)
                    SizedBox(
                      width: cardWidth,
                      child: _CandidateCard(
                        candidate: cand,
                        isSelected: item.selectedCandidateId == cand.id,
                        onSelect: () => _selectCandidate(context, ref, cand),
                        onEdit: () => openCandidateModelPage(
                          context,
                          item: item,
                          editing: cand,
                        ),
                        onAddQuote: () => openQuoteSheet(
                          context,
                          ref,
                          item: item,
                          candidate: cand,
                        ),
                        onDeleteQuote: (q) =>
                            _deleteQuote(context, ref, cand, q),
                        onLinkRecord: () => openItemLinkRecordSheet(
                          context,
                          ref,
                          targetType: 'candidate',
                          targetId: cand.id,
                          refreshItemId: item.id,
                        ),
                        onDelete: () => _deleteCandidate(context, ref, cand),
                      ),
                    ),
                ],
              );
            },
          ),

        const Divider(height: 24),
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Text('安装交底卡', style: tt.titleMedium),
                  if (item.handoffs.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${item.handoffs.length}',
                      style: tt.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: '生成安装交底卡',
              visualDensity: VisualDensity.compact,
              onPressed: () => openGenerateHandoffSheet(context, ref, item),
              icon: const Icon(Icons.assignment_outlined),
            ),
          ],
        ),
        if (item.handoffs.isEmpty)
          Text(
            '暂无，选定型号和尺寸后可生成。',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          )
        else
          for (final h in item.handoffs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card.outlined(
                color: h.status == 'needs_reconfirm'
                    ? cs.errorContainer.withValues(alpha: 0.3)
                    : null,
                child: ListTile(
                  title: Text('第 ${h.version} 版 · ${h.statusLabel}'),
                  subtitle: Text(
                    [
                      if (h.recipientName.isNotEmpty) '接收人：${h.recipientName}',
                      h.paramSource,
                      if (h.confirmedAt.isNotEmpty)
                        '确认于 ${formatLocalDateTime(h.confirmedAt)}',
                    ].join(' · '),
                  ),
                  trailing: IconButton(
                    tooltip: '预览交底卡',
                    onPressed: () =>
                        openHandoffPreviewSheet(context, ref, item, h),
                    icon: const Icon(Icons.visibility_outlined),
                  ),
                ),
              ),
            ),

        if (item.linkedRecords.isNotEmpty) ...[
          const Divider(height: 24),
          Row(
            children: [
              Text('现场记录', style: tt.titleMedium),
              const SizedBox(width: 8),
              Text(
                '${item.linkedRecords.length}',
                style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final lr in item.linkedRecords)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card.outlined(
                child: ListTile(
                  title: Text(lr.content.isEmpty ? '（纯照片记录）' : lr.content),
                  subtitle: Text(
                    '${lr.authorName} · ${formatLocalDateTime(lr.created)}'
                    '${lr.attachments.isNotEmpty ? ' · ${lr.attachments.length} 张原图引用' : ''}',
                  ),
                  trailing: IconButton(
                    tooltip: '取消关联',
                    onPressed: () => ref
                        .read(itemControllerProvider.notifier)
                        .unlinkRecord(lr.linkId, refreshItemId: item.id),
                    icon: const Icon(Icons.link_off),
                  ),
                ),
              ),
            ),
        ],

        if (item.transactions.isNotEmpty) ...[
          const Divider(height: 24),
          Row(
            children: [
              Text('付款记录', style: tt.titleMedium),
              const SizedBox(width: 8),
              Text(
                '${item.transactions.length}',
                style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final tx in item.transactions)
            ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: () => openTransactionDetailPage(context, tx),
              title: Text(
                '${tx.isRefund ? '退款' : paymentStageLabel(tx.paymentStage)} · '
                '${tx.isRefund ? '+' : '-'}${formatYuanFromCents(tx.amountCents)}',
                style: tx.isReversed
                    ? tt.bodyLarge?.copyWith(
                        color: cs.onSurfaceVariant,
                        decoration: TextDecoration.lineThrough,
                      )
                    : null,
              ),
              subtitle: Text(
                '${tx.isReversed ? '已冲正 · ' : ''}'
                '${tx.authorName} · ${formatLocalDateTime(tx.occurredAt)}'
                '${tx.note.isNotEmpty ? ' · ${tx.note}' : ''}'
                '${tx.isReversed && tx.reverseReason.isNotEmpty ? ' · 原因：${tx.reverseReason}' : ''}',
                style: tx.isReversed
                    ? tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)
                    : null,
              ),
              trailing: const Icon(Icons.chevron_right),
            ),
        ],
      ],
    );
  }
}

class _CandidateCard extends StatelessWidget {
  const _CandidateCard({
    required this.candidate,
    required this.isSelected,
    required this.onSelect,
    required this.onEdit,
    required this.onAddQuote,
    required this.onDeleteQuote,
    required this.onLinkRecord,
    required this.onDelete,
  });

  final CandidateModel candidate;
  final bool isSelected;
  final VoidCallback onSelect;
  final VoidCallback onEdit;
  final VoidCallback onAddQuote;
  final void Function(CandidateQuote quote) onDeleteQuote;
  final VoidCallback onLinkRecord;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final check = candidate.dimensionCheck;

    return Card.outlined(
      color: isSelected ? cs.secondaryContainer.withValues(alpha: 0.45) : null,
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
                Text(candidate.displayTitle, style: tt.titleSmall),
                if (isSelected)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle, size: 16, color: cs.primary),
                      const SizedBox(width: 4),
                      Text(
                        '已选定',
                        style: tt.labelSmall?.copyWith(color: cs.primary),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              check.summary,
              style: tt.bodySmall?.copyWith(
                color: check.status == 'insufficient'
                    ? cs.error
                    : (check.status == 'ok' ? cs.primary : cs.onSurfaceVariant),
              ),
            ),
            if (candidate.pros.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('优点：${candidate.pros}', style: tt.bodySmall),
            ],
            if (candidate.cons.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('缺点：${candidate.cons}', style: tt.bodySmall),
            ],
            if (candidate.quotes.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final q in candidate.quotes)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '报价 ${formatYuanFromCents(q.priceCents)}'
                        '${q.channel.isNotEmpty ? ' · ${q.channel}' : ''}'
                        '${q.quotedDate.isNotEmpty ? '（${q.quotedDate}）' : ''}',
                        style: tt.bodySmall,
                      ),
                    ),
                    IconButton(
                      tooltip: '删除报价',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(),
                      padding: const EdgeInsets.all(4),
                      onPressed: () => onDeleteQuote(q),
                      icon: const Icon(Icons.delete_outline, size: 16),
                    ),
                  ],
                ),
            ],
            if (candidate.linkedRecords.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '已关联 ${candidate.linkedRecords.length} 条现场记录',
                style: tt.bodySmall?.copyWith(color: cs.primary),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                if (!isSelected)
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onSelect,
                    child: const Text('选定'),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: '记报价',
                  visualDensity: VisualDensity.compact,
                  onPressed: onAddQuote,
                  icon: const Icon(Icons.payments_outlined),
                ),
                IconButton(
                  tooltip: '编辑型号与尺寸',
                  visualDensity: VisualDensity.compact,
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: '关联记录',
                  visualDensity: VisualDensity.compact,
                  onPressed: onLinkRecord,
                  icon: const Icon(Icons.link),
                ),
                IconButton(
                  tooltip: '删除候选',
                  visualDensity: VisualDensity.compact,
                  onPressed: onDelete,
                  icon: Icon(Icons.delete_outline, color: cs.error),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniKV extends StatelessWidget {
  const _MiniKV(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
        Text(value, style: tt.titleSmall),
      ],
    );
  }
}
