import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/core/widgets/app_form_page.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/features/items/item_controller.dart';

/// 新建采购物品页面（只需填物品名称即可创建）。
Future<ProcurementItem?> openCreateItemPage(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push<ProcurementItem>(
    MaterialPageRoute(builder: (_) => const CreateItemPage()),
  );
}

class CreateItemPage extends ConsumerStatefulWidget {
  const CreateItemPage({super.key});

  @override
  ConsumerState<CreateItemPage> createState() => _CreateItemPageState();
}

class _CreateItemPageState extends ConsumerState<CreateItemPage> {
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
    return AppFormPage(
      title: '新增物品',
      error: _error,
      submitLabel: '创建',
      submitting: _submitting,
      onSubmit: _submit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(label: requiredLabel(context, '物品名称')),
          ),
          const SizedBox(height: 8),
          OptionalFormSection(
            title: '补充细节',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _roomCtrl,
                  decoration: const InputDecoration(labelText: '房间'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _categoryCtrl,
                  decoration: const InputDecoration(labelText: '类别'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _source,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '来源'),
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
                const SizedBox(height: 12),
                TextField(
                  controller: _budgetCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: '预算',
                    prefixText: '¥ ',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _notesCtrl,
                  maxLines: 3,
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
