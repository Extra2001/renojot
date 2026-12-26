import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/core/widgets/app_form_page.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:uuid/uuid.dart';

/// 统一「记一笔」页面：首页、物品详情、合同、账本页共用同一账本接口。
Future<bool?> openAddTransactionPage(
  BuildContext context, {
  String initialItemId = '',
  String initialContractId = '',
  String initialCategory = '',
}) {
  return Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute(
      builder: (_) => AddTransactionPage(
        initialItemId: initialItemId,
        initialContractId: initialContractId,
        initialCategory: initialCategory,
      ),
    ),
  );
}

Future<bool?> openEditTransactionPage(
  BuildContext context,
  LedgerTransaction transaction,
) {
  return Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute(
      builder: (_) => AddTransactionPage(transaction: transaction),
    ),
  );
}

class AddTransactionPage extends ConsumerStatefulWidget {
  const AddTransactionPage({
    super.key,
    this.initialItemId = '',
    this.initialContractId = '',
    this.initialCategory = '',
    this.transaction,
  });

  final String initialItemId;
  final String initialContractId;
  final String initialCategory;
  final LedgerTransaction? transaction;

  @override
  ConsumerState<AddTransactionPage> createState() => _AddTransactionPageState();
}

String _yuanInputFromCents(int cents) {
  final yuan = cents ~/ 100;
  final fen = (cents % 100).toString().padLeft(2, '0');
  return '$yuan.$fen';
}

class _AddTransactionPageState extends ConsumerState<AddTransactionPage> {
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
  bool _wasReversed = false;
  String _selectedItemId = '';
  String _selectedContractId = '';
  String _selectedOriginalTxId = '';
  late DateTime _occurredAt;
  bool _submitting = false;
  String? _error;

  bool get _isEditing => widget.transaction != null;

  @override
  void initState() {
    super.initState();
    _clientOpId = _uuid.v4();
    final tx = widget.transaction;
    if (tx != null) {
      _amountController.text = _yuanInputFromCents(tx.amountCents);
      _categoryController.text = tx.category;
      _noteController.text = tx.note;
      _txType = tx.txType == 'refund' ? 'refund' : 'expense';
      _paymentStage = tx.paymentStage.isNotEmpty ? tx.paymentStage : 'full';
      _refundKind = tx.refundKind.isNotEmpty ? tx.refundKind : 'price_drop';
      _refundStatus = tx.status == 'pending_refund'
          ? 'pending_refund'
          : 'settled';
      _adjustItemTotal = !tx.keepItemPrice;
      _wasReversed = tx.isReversed;
      _selectedItemId = tx.itemId;
      _selectedContractId = tx.contractId;
      _selectedOriginalTxId = tx.originalTransactionId;
      _occurredAt = parseLocalDateTime(tx.occurredAt) ?? DateTime.now();
    } else {
      _selectedItemId = widget.initialItemId;
      _selectedContractId = widget.initialContractId;
      if (_selectedContractId.isNotEmpty) {
        _paymentStage = 'milestone';
      }
      _categoryController.text = widget.initialCategory;
      _occurredAt = DateTime.now();
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _categoryController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickOccurredAt() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
    );
    if (time == null || !mounted) return;
    setState(() {
      _occurredAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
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
      final keepsExistingContract =
          _isEditing &&
          widget.transaction!.txType == 'expense' &&
          widget.transaction!.contractId == _selectedContractId;
      if (selected != null && selected.isCancelled && !keepsExistingContract) {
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
    final status = _wasReversed
        ? 'reversed'
        : (_txType == 'refund' ? _refundStatus : 'settled');
    try {
      final notifier = ref.read(financeControllerProvider.notifier);
      if (_isEditing) {
        await notifier.updateTransaction(
          transactionId: widget.transaction!.id,
          itemId: _selectedItemId,
          contractId: _selectedContractId,
          category: _categoryController.text.trim(),
          txType: _txType,
          paymentStage: _paymentStage,
          amountCents: cents,
          status: status,
          refundKind: _txType == 'refund' ? _refundKind : '',
          originalTransactionId: _txType == 'refund'
              ? _selectedOriginalTxId
              : '',
          adjustItemConfirmedTotal:
              _txType == 'refund' &&
              _refundKind == 'price_drop' &&
              _adjustItemTotal,
          occurredAt: _occurredAt.toUtc().toIso8601String(),
          note: _noteController.text.trim(),
        );
      } else {
        await notifier.recordTransaction(
          itemId: _selectedItemId,
          contractId: _selectedContractId,
          category: _categoryController.text.trim(),
          txType: _txType,
          paymentStage: _paymentStage,
          amountCents: cents,
          status: status,
          refundKind: _txType == 'refund' ? _refundKind : '',
          originalTransactionId: _txType == 'refund'
              ? _selectedOriginalTxId
              : '',
          adjustItemConfirmedTotal:
              _txType == 'refund' &&
              _refundKind == 'price_drop' &&
              _adjustItemTotal,
          occurredAt: _occurredAt.toUtc().toIso8601String(),
          note: _noteController.text.trim(),
          clientOpId: _clientOpId,
        );
      }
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
        ? contracts
              .where(
                (c) =>
                    !c.isCancelled ||
                    (_isEditing &&
                        c.id == widget.transaction!.contractId &&
                        _selectedContractId == c.id),
              )
              .toList(growable: false)
        : contracts;
    final allTxs = finState.transactions;
    final hasInitialLink =
        !_isEditing &&
        (_selectedItemId.isNotEmpty || _selectedContractId.isNotEmpty);
    final refundableTxs = allTxs
        .where(
          (t) =>
              !t.isRefund &&
              (t.id == _selectedOriginalTxId ||
                  (!t.isReversed &&
                      (!hasInitialLink ||
                          (_selectedItemId.isNotEmpty &&
                              t.itemId == _selectedItemId) ||
                          (_selectedContractId.isNotEmpty &&
                              t.contractId == _selectedContractId)))),
        )
        .toList(growable: false);

    final linkedSummary = _selectedContractId.isNotEmpty
        ? (contracts
                  .where((c) => c.id == _selectedContractId)
                  .firstOrNull
                  ?.title ??
              '')
        : _selectedItemId.isNotEmpty
        ? (items.where((i) => i.id == _selectedItemId).firstOrNull?.name ?? '')
        : '';
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return AppFormPage(
      title: _isEditing ? '编辑流水' : '记一笔',
      error: _error,
      submitLabel: _isEditing ? '保存修改' : '保存',
      submitting: _submitting,
      onSubmit: _submit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_wasReversed) ...[
            Text(
              '该流水已冲正，保存修改后仍保留冲正状态，不计入账本。',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
          ],
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'expense', label: Text('支出')),
              ButtonSegment(value: 'refund', label: Text('退款')),
            ],
            selected: {_txType},
            onSelectionChanged: (s) {
              final next = s.first;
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
          const SizedBox(height: 16),
          TextField(
            controller: _amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            autofocus: !_isEditing,
            style: Theme.of(context).textTheme.headlineMedium,
            decoration: InputDecoration(
              label: requiredLabel(context, '金额'),
              prefixText: '¥ ',
              hintText: '0.00',
            ),
          ),
          const SizedBox(height: 14),
          InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: _submitting ? null : _pickOccurredAt,
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: '日期时间',
                suffixIcon: Icon(Icons.event_outlined),
              ),
              child: Text(
                formatLocalDateTimeFull(_occurredAt.toUtc().toIso8601String()),
                style: tt.bodyLarge,
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_txType == 'expense') ...[
            DropdownButtonFormField<String>(
              initialValue: _paymentStage,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '付款类型'),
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
              decoration: InputDecoration(label: requiredLabel(context, '原付款')),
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
              onChanged: (v) {
                final orig = allTxs.where((t) => t.id == v).firstOrNull;
                setState(() {
                  _selectedOriginalTxId = v ?? '';
                  if (orig != null) {
                    _selectedItemId = orig.itemId;
                    _selectedContractId = orig.contractId;
                    if (_categoryController.text.trim().isEmpty &&
                        orig.category.isNotEmpty) {
                      _categoryController.text = orig.category;
                    }
                  }
                });
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _refundKind,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '退款原因'),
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
            if (_wasReversed)
              Text(
                '已冲正，到账状态不可修改。',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              )
            else
              DropdownButtonFormField<String>(
                initialValue: _refundStatus,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '到账状态'),
                items: const [
                  DropdownMenuItem(value: 'settled', child: Text('已到账')),
                  DropdownMenuItem(
                    value: 'pending_refund',
                    child: Text('待退（到账后扣减）'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _refundStatus = v);
                },
              ),
            if (_refundKind == 'price_drop') ...[
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                value: _adjustItemTotal,
                onChanged: (v) => setState(() => _adjustItemTotal = v ?? true),
                title: const Text('到账后调低物品成交总价'),
              ),
            ],
          ],
          const SizedBox(height: 8),
          OptionalFormSection(
            title: '关联与备注',
            summary: linkedSummary,
            initiallyExpanded: hasInitialLink || _isEditing,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_txType == 'expense' && contractOptions.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    initialValue:
                        contractOptions.any((c) => c.id == _selectedContractId)
                        ? _selectedContractId
                        : '',
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: '关联合同'),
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
                if (_txType == 'expense' &&
                    items.isNotEmpty &&
                    _selectedContractId.isEmpty) ...[
                  DropdownButtonFormField<String>(
                    initialValue: items.any((i) => i.id == _selectedItemId)
                        ? _selectedItemId
                        : '',
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: '关联物品'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('不关联物品')),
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
                TextField(
                  controller: _categoryController,
                  decoration: const InputDecoration(labelText: '分类'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _noteController,
                  maxLines: 3,
                  minLines: 1,
                  decoration: const InputDecoration(labelText: '备注'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
