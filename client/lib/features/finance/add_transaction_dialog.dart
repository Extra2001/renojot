import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:uuid/uuid.dart';

/// 统一「记一笔」弹窗：首页、物品详情、合同、账本页共用同一账本接口。
Future<bool?> showAddTransactionDialog(
  BuildContext context,
  WidgetRef ref, {
  String initialItemId = '',
  String initialContractId = '',
  String initialCategory = '',
}) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => _AddTransactionDialog(
      initialItemId: initialItemId,
      initialContractId: initialContractId,
      initialCategory: initialCategory,
    ),
  );
}

class _AddTransactionDialog extends ConsumerStatefulWidget {
  const _AddTransactionDialog({
    this.initialItemId = '',
    this.initialContractId = '',
    this.initialCategory = '',
  });

  final String initialItemId;
  final String initialContractId;
  final String initialCategory;

  @override
  ConsumerState<_AddTransactionDialog> createState() =>
      _AddTransactionDialogState();
}

class _AddTransactionDialogState extends ConsumerState<_AddTransactionDialog> {
  static const _uuid = Uuid();
  late final String _clientOpId;
  final _amountController = TextEditingController();
  final _categoryController = TextEditingController();
  final _noteController = TextEditingController();

  String _txType = 'expense'; // expense | refund
  String _paymentStage = 'full';
  String _refundKind = 'price_drop';
  String _refundStatus = 'settled';
  bool _adjustItemTotal = true;
  String _selectedItemId = '';
  String _selectedContractId = '';
  String _selectedOriginalTxId = '';
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _clientOpId = _uuid.v4();
    _selectedItemId = widget.initialItemId;
    _selectedContractId = widget.initialContractId;
    if (_selectedContractId.isNotEmpty) {
      _paymentStage = 'milestone';
    }
    _categoryController.text = widget.initialCategory;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _categoryController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final cents = parseYuanInputToCents(_amountController.text);
    if (cents == null || cents <= 0) {
      setState(() => _error = '请输入大于 0 的金额（最多两位小数）');
      return;
    }
    if (_txType == 'expense' && _selectedContractId.isNotEmpty) {
      final selected = ref
          .read(financeControllerProvider)
          .contracts
          .where((c) => c.id == _selectedContractId)
          .firstOrNull;
      if (selected != null && selected.isCancelled) {
        setState(() => _error = '合同已作废，不能再记付款');
        return;
      }
    }
    if (_txType == 'refund' && _selectedOriginalTxId.isEmpty) {
      setState(() => _error = '退款请选择对应的原付款记录');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .recordTransaction(
            itemId: _selectedItemId,
            contractId: _selectedContractId,
            category: _categoryController.text.trim(),
            txType: _txType,
            paymentStage: _paymentStage,
            amountCents: cents,
            status: _txType == 'refund' ? _refundStatus : 'settled',
            refundKind: _txType == 'refund' ? _refundKind : '',
            originalTransactionId: _txType == 'refund'
                ? _selectedOriginalTxId
                : '',
            adjustItemConfirmedTotal:
                _txType == 'refund' &&
                _refundKind == 'price_drop' &&
                _adjustItemTotal,
            note: _noteController.text.trim(),
            clientOpId: _clientOpId,
          );
      await ref.read(itemControllerProvider.notifier).refresh(silent: true);
      if (mounted) Navigator.of(context).pop(true);
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.read(itemControllerProvider).items;
    final finState = ref.read(financeControllerProvider);
    final contracts = finState.contracts;
    final contractOptions = _txType == 'expense'
        ? contracts.where((c) => !c.isCancelled).toList(growable: false)
        : contracts;
    final allTxs = finState.transactions;
    final refundableTxs = allTxs
        .where(
          (t) =>
              !t.isRefund &&
              !t.isReversed &&
              (_selectedItemId.isEmpty || t.itemId == _selectedItemId) &&
              (_selectedContractId.isEmpty ||
                  t.contractId == _selectedContractId),
        )
        .toList(growable: false);

    return AlertDialog(
      title: const Text('记一笔'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'expense', label: Text('支出')),
                  ButtonSegment(value: 'refund', label: Text('退款')),
                ],
                selected: {_txType},
                onSelectionChanged: (v) {
                  final next = v.first;
                  setState(() {
                    _txType = next;
                    if (next == 'expense') {
                      final selected = contracts
                          .where((c) => c.id == _selectedContractId)
                          .firstOrNull;
                      if (selected != null && selected.isCancelled) {
                        _selectedContractId = '';
                      }
                    }
                    _selectedOriginalTxId = '';
                    _error = null;
                  });
                },
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _amountController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '金额（元）',
                  hintText: '例如：500 或 4500.00',
                  prefixText: '¥ ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              if (contractOptions.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  initialValue:
                      contractOptions.any((c) => c.id == _selectedContractId)
                      ? _selectedContractId
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '关联装修合同（可选）',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('不关联合同')),
                    for (final c in contractOptions)
                      DropdownMenuItem(
                        value: c.id,
                        child: Text(
                          c.isCancelled ? '${c.title}（已作废）' : c.title,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    setState(() {
                      _selectedContractId = v ?? '';
                      if (_selectedContractId.isNotEmpty) {
                        _selectedItemId = '';
                        final matched = contracts
                            .where((c) => c.id == _selectedContractId)
                            .firstOrNull;
                        if (matched != null && matched.category.isNotEmpty) {
                          _categoryController.text = matched.category;
                        }
                      }
                      _selectedOriginalTxId = '';
                    });
                  },
                ),
                const SizedBox(height: 12),
              ],
              if (items.isNotEmpty && _selectedContractId.isEmpty) ...[
                DropdownButtonFormField<String>(
                  initialValue: items.any((i) => i.id == _selectedItemId)
                      ? _selectedItemId
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '关联采购物品（可选）',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('不关联具体物品')),
                    for (final it in items)
                      DropdownMenuItem(value: it.id, child: Text(it.name)),
                  ],
                  onChanged: (v) {
                    setState(() {
                      _selectedItemId = v ?? '';
                      if (_selectedItemId.isNotEmpty) {
                        _selectedContractId = '';
                      }
                      final matched = items
                          .where((i) => i.id == _selectedItemId)
                          .firstOrNull;
                      if (matched != null && matched.category.isNotEmpty) {
                        _categoryController.text = matched.category;
                      }
                      _selectedOriginalTxId = '';
                    });
                  },
                ),
                const SizedBox(height: 12),
              ],
              if (_txType == 'expense') ...[
                DropdownButtonFormField<String>(
                  initialValue: _paymentStage,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '付款类型',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'full', child: Text('全款')),
                    DropdownMenuItem(value: 'deposit', child: Text('定金')),
                    DropdownMenuItem(value: 'milestone', child: Text('合同分期')),
                    DropdownMenuItem(value: 'balance', child: Text('尾款')),
                    DropdownMenuItem(value: 'install', child: Text('安装费')),
                    DropdownMenuItem(value: 'other', child: Text('其他')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _paymentStage = v);
                  },
                ),
              ] else ...[
                DropdownButtonFormField<String>(
                  initialValue:
                      refundableTxs.any((t) => t.id == _selectedOriginalTxId)
                      ? _selectedOriginalTxId
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '对应原付款记录（必选）',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('请选择原付款')),
                    for (final tx in refundableTxs)
                      DropdownMenuItem(
                        value: tx.id,
                        child: Text(
                          '${tx.itemName.isNotEmpty ? tx.itemName : (tx.note.isNotEmpty ? tx.note : '支出')} · ${formatYuanFromCents(tx.amountCents)}',
                        ),
                      ),
                  ],
                  onChanged: (v) =>
                      setState(() => _selectedOriginalTxId = v ?? ''),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _refundKind,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '退款原因',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'price_drop', child: Text('降价退差')),
                    DropdownMenuItem(value: 'rebuy', child: Text('退货重买')),
                    DropdownMenuItem(value: 'cancel', child: Text('取消订单退款')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _refundKind = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _refundStatus,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '到账状态',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'settled', child: Text('已到账')),
                    DropdownMenuItem(
                      value: 'pending_refund',
                      child: Text('待退（到账后再扣减）'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _refundStatus = v);
                  },
                ),
                if (_refundKind == 'price_drop')
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _adjustItemTotal,
                    onChanged: (v) =>
                        setState(() => _adjustItemTotal = v ?? true),
                    title: const Text('到账后调低物品成交总价'),
                  ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _categoryController,
                decoration: const InputDecoration(
                  labelText: '分类（选填）',
                  hintText: '例如：装修合同、家电、家具',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteController,
                decoration: const InputDecoration(
                  labelText: '备注（选填）',
                  hintText: '例如：水电验收分期款、门店刷卡定金',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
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
          child: Text(_submitting ? '保存中...' : '保存'),
        ),
      ],
    );
  }
}
