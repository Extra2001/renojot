import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/finance/add_transaction_page.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/finance/reversal_dialog.dart';

Future<void> openTransactionDetailPage(
  BuildContext context,
  LedgerTransaction transaction,
) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      builder: (_) => TransactionDetailPage(
        transactionId: transaction.id,
        initialTransaction: transaction,
      ),
    ),
  );
}

class TransactionDetailPage extends ConsumerStatefulWidget {
  const TransactionDetailPage({
    super.key,
    required this.transactionId,
    required this.initialTransaction,
  });

  final String transactionId;
  final LedgerTransaction initialTransaction;

  @override
  ConsumerState<TransactionDetailPage> createState() =>
      _TransactionDetailPageState();
}

class _TransactionDetailPageState extends ConsumerState<TransactionDetailPage> {
  bool _busy = false;

  LedgerTransaction? _findCurrent() {
    final fin = ref.watch(financeControllerProvider);
    for (final tx in fin.transactions) {
      if (tx.id == widget.transactionId) return tx;
    }
    if (fin.isLoading || fin.projectId == null) {
      return widget.initialTransaction;
    }
    return null;
  }

  Future<void> _edit(LedgerTransaction tx) async {
    final saved = await openEditTransactionPage(context, tx);
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('已保存修改')));
    }
  }

  Future<void> _delete(LedgerTransaction tx) async {
    final fin = ref.read(financeControllerProvider);
    final refundCount = fin.transactions
        .where((t) => t.isRefund && t.originalTransactionId == tx.id)
        .length;
    if (!tx.isRefund && refundCount > 0) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('无法删除'),
          content: const Text('该支出已有退款记录，请先删除退款记录。'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return;
    }

    final restoresPrice =
        tx.isRefund && tx.refundKind == 'price_drop' && tx.status == 'settled';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除这笔${tx.isRefund ? '退款' : '支出'}？'),
        content: Text(
          restoresPrice
              ? '删除后不可恢复；若物品成交价未被改动，将恢复记账前的成交价，并写入操作日志。'
              : '删除后不可恢复，操作将写入操作日志。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .deleteTransaction(tx.id);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(const SnackBar(content: Text('已删除流水')));
      if (mounted) navigator.pop();
    } on AppError catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _settleRefund(LedgerTransaction tx) async {
    setState(() => _busy = true);
    try {
      await ref.read(financeControllerProvider.notifier).settleRefund(tx.id);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('已标记到账')));
      }
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reverse(LedgerTransaction tx) async {
    final reason = await showVoidConfirmDialog(
      context,
      title: tx.isRefund ? '冲正这笔退款？' : '冲正这笔流水？',
      message: tx.isRefund
          ? '冲正后不再计入账本，原记录保留并写入操作日志。'
          : '冲正后不再计入已付，原记录保留并写入操作日志。',
      confirmLabel: '冲正',
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .reverseTransaction(tx.id, reason: reason);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(tx.isRefund ? '退款已冲正' : '流水已冲正')),
          );
      }
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _refundKindLabel(String kind) {
    switch (kind) {
      case 'price_drop':
        return '降价退差';
      case 'rebuy':
        return '退货重买';
      case 'cancel':
        return '取消订单退款';
      default:
        return '其他';
    }
  }

  String _statusLabel(LedgerTransaction tx) {
    if (tx.isReversed) return '已冲正';
    if (tx.isRefund) return tx.isPendingRefund ? '待退' : '已到账';
    return '已入账';
  }

  @override
  Widget build(BuildContext context) {
    final fin = ref.watch(financeControllerProvider);
    final current = _findCurrent();
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('流水详情'),
        actions: current == null
            ? null
            : [
                IconButton(
                  tooltip: '编辑流水',
                  onPressed: _busy ? null : () => _edit(current),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: '删除流水',
                  onPressed: _busy ? null : () => _delete(current),
                  icon: Icon(Icons.delete_outline, color: cs.error),
                ),
              ],
      ),
      body: current == null
          ? const Center(child: Text('未找到该流水或已删除'))
          : SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      _SummaryCard(tx: current),
                      const SizedBox(height: 16),
                      _DetailCard(
                        tx: current,
                        contracts: fin.contracts,
                        transactions: fin.transactions,
                        statusLabel: _statusLabel(current),
                        refundKindLabel: _refundKindLabel(current.refundKind),
                      ),
                      if (!current.isReversed) ...[
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            if (current.isPendingRefund)
                              FilledButton.tonalIcon(
                                onPressed: _busy
                                    ? null
                                    : () => _settleRefund(current),
                                icon: const Icon(Icons.check_circle_outline),
                                label: const Text('标记已到账'),
                              ),
                            OutlinedButton.icon(
                              onPressed: _busy ? null : () => _reverse(current),
                              icon: const Icon(Icons.undo),
                              label: Text(current.isRefund ? '冲正退款' : '冲正流水'),
                            ),
                          ],
                        ),
                      ],
                      if (current.isReversed) ...[
                        const SizedBox(height: 12),
                        Text(
                          '该流水已冲正，保留记录但不计入账本。',
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.tx});

  final LedgerTransaction tx;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final title = tx.itemName.isNotEmpty
        ? tx.itemName
        : (tx.note.trim().isNotEmpty
              ? tx.note.trim()
              : (tx.isRefund ? '未关联退款' : '未关联支出'));
    final amountText =
        '${tx.isRefund ? '+' : '-'}${formatYuanFromCents(tx.amountCents)}';
    final muted = tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant);

    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: tt.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  tx.isRefund ? '退款' : '支出',
                  style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                amountText,
                style: tt.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: tx.isReversed
                      ? cs.onSurfaceVariant
                      : tx.isRefund
                      ? cs.primary
                      : cs.onSurface,
                  decoration: tx.isReversed ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${tx.isReversed
                  ? '已冲正'
                  : tx.isRefund
                  ? (tx.isPendingRefund ? '待退' : '已到账')
                  : '已入账'} · ${formatLocalDateTimeFull(tx.occurredAt)}',
              style: muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({
    required this.tx,
    required this.contracts,
    required this.transactions,
    required this.statusLabel,
    required this.refundKindLabel,
  });

  final LedgerTransaction tx;
  final List<ProjectContract> contracts;
  final List<LedgerTransaction> transactions;
  final String statusLabel;
  final String refundKindLabel;

  String get _contractTitle {
    for (final c in contracts) {
      if (c.id == tx.contractId) return c.title;
    }
    return tx.contractId.isEmpty ? '' : '已关联合同';
  }

  String get _originalSummary {
    for (final t in transactions) {
      if (t.id == tx.originalTransactionId) {
        final name = t.itemName.isNotEmpty
            ? t.itemName
            : (t.note.trim().isNotEmpty ? t.note.trim() : '支出');
        return '$name · ${formatYuanFromCents(t.amountCents)}';
      }
    }
    return '原付款记录不可用';
  }

  String get _priceSummary {
    if (tx.keepItemPrice) return '不变动物品成交价';
    final before = tx.itemPriceBeforeCents;
    final after = tx.itemPriceAfterCents;
    if (before != null && after != null) {
      return '${formatYuanFromCents(before)} → ${formatYuanFromCents(after)}';
    }
    if (after != null) return '调整为 ${formatYuanFromCents(after)}';
    return '不自动改价';
  }

  @override
  Widget build(BuildContext context) {
    final showPrice =
        tx.isRefund &&
        (tx.refundKind == 'price_drop' ||
            tx.keepItemPrice ||
            tx.itemPriceBeforeCents != null ||
            tx.itemPriceAfterCents != null);

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _InfoRow(label: '类型', value: tx.isRefund ? '退款' : '支出'),
            _InfoRow(label: '状态', value: statusLabel),
            _InfoRow(
              label: '日期时间',
              value: formatLocalDateTimeFull(tx.occurredAt),
            ),
            _InfoRow(
              label: '分类',
              value: tx.category.trim().isEmpty ? '未分类' : tx.category.trim(),
            ),
            if (tx.isRefund)
              _InfoRow(label: '退款原因', value: refundKindLabel)
            else
              _InfoRow(
                label: '付款类型',
                value: paymentStageLabel(tx.paymentStage),
              ),
            if (tx.itemName.isNotEmpty && tx.itemId.isNotEmpty)
              _InfoRow(label: '关联物品', value: tx.itemName),
            if (_contractTitle.isNotEmpty)
              _InfoRow(label: '关联合同', value: _contractTitle),
            if (tx.isRefund && tx.originalTransactionId.isNotEmpty)
              _InfoRow(label: '原付款', value: _originalSummary),
            if (showPrice) _InfoRow(label: '物品成交价', value: _priceSummary),
            _InfoRow(
              label: '记录人',
              value: tx.authorName.isEmpty ? '未知成员' : tx.authorName,
            ),
            _InfoRow(
              label: '备注',
              value: tx.note.trim().isEmpty ? '无' : tx.note.trim(),
            ),
            if (tx.isReversed) ...[
              const Divider(height: 20),
              _InfoRow(
                label: '冲正人',
                value: tx.reversedByName.isEmpty ? '未知成员' : tx.reversedByName,
              ),
              if (tx.reversedAt.isNotEmpty)
                _InfoRow(
                  label: '冲正时间',
                  value: formatLocalDateTimeFull(tx.reversedAt),
                ),
              _InfoRow(
                label: '冲正原因',
                value: tx.reverseReason.trim().isEmpty
                    ? '未填写'
                    : tx.reverseReason.trim(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              label,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(value, style: tt.bodyMedium)),
        ],
      ),
    );
  }
}
