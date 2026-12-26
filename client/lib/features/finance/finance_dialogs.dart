part of 'finance_page.dart';

class _EditBudgetCapDialog extends ConsumerStatefulWidget {
  const _EditBudgetCapDialog({required this.currentCapCents});
  final int? currentCapCents;

  @override
  ConsumerState<_EditBudgetCapDialog> createState() =>
      _EditBudgetCapDialogState();
}

class _EditBudgetCapDialogState extends ConsumerState<_EditBudgetCapDialog> {
  late final TextEditingController _controller;
  bool _saving = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.currentCapCents == null
          ? ''
          : formatYuanFromCents(widget.currentCapCents)
                .substring(1)
                .replaceAll(',', ''),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final cents = parseYuanInputToCents(_controller.text);
    if (cents != null && cents < 0) {
      setState(() => _err = '请输入有效金额（最多两位小数）');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref.read(financeControllerProvider.notifier).updateBudgetCap(cents);
      if (mounted) Navigator.of(context).pop();
    } on AppError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppSheetBody(
      title: '预算上限',
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: const Text('保存'),
        ),
      ],
      child: TextField(
        controller: _controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        autofocus: true,
        style: Theme.of(context).textTheme.headlineSmall,
        decoration: InputDecoration(
          hintText: '留空不设限',
          prefixText: '¥ ',
          errorText: _err,
        ),
      ),
    );
  }
}

class _ContractFormPage extends ConsumerStatefulWidget {
  const _ContractFormPage({this.contract});
  final ProjectContract? contract;

  @override
  ConsumerState<_ContractFormPage> createState() => _ContractFormPageState();
}

class _ContractFormPageState extends ConsumerState<_ContractFormPage> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _vendorCtrl;
  late final TextEditingController _categoryCtrl;
  late final TextEditingController _baseCtrl;
  late final TextEditingController _softCtrl;
  late final TextEditingController _notesCtrl;
  bool _saving = false;
  String? _err;

  String _yuanInput(int cents) =>
      formatYuanFromCents(cents).substring(1).replaceAll(',', '');

  @override
  void initState() {
    super.initState();
    final c = widget.contract;
    _titleCtrl = TextEditingController(text: c?.title ?? '');
    _vendorCtrl = TextEditingController(text: c?.vendorName ?? '');
    _categoryCtrl = TextEditingController(text: c?.category ?? '');
    _baseCtrl = TextEditingController(
      text: c == null ? '' : _yuanInput(c.baseAmountCents),
    );
    _softCtrl = TextEditingController(
      text: c == null || c.softFurnishingAllowanceCents == 0
          ? ''
          : _yuanInput(c.softFurnishingAllowanceCents),
    );
    _notesCtrl = TextEditingController(text: c?.notes ?? '');
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _vendorCtrl.dispose();
    _categoryCtrl.dispose();
    _baseCtrl.dispose();
    _softCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _err = '请输入合同名称');
      return;
    }
    final baseCents = parseYuanInputToCents(_baseCtrl.text);
    if (baseCents == null || baseCents < 0) {
      setState(() => _err = '请输入有效的合同基础价');
      return;
    }
    final softCents = parseYuanInputToCents(_softCtrl.text) ?? 0;
    if (softCents < 0) {
      setState(() => _err = '软装额度不能为负数');
      return;
    }
    final category = _categoryCtrl.text.trim();
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      final controller = ref.read(financeControllerProvider.notifier);
      if (widget.contract == null) {
        await controller.createContract(
          title: title,
          vendorName: _vendorCtrl.text.trim(),
          category: category.isEmpty ? '装修合同' : category,
          baseAmountCents: baseCents,
          softFurnishingAllowanceCents: softCents,
          notes: _notesCtrl.text.trim(),
        );
      } else {
        await controller.updateContract(
          contractId: widget.contract!.id,
          title: title,
          vendorName: _vendorCtrl.text.trim(),
          category: category,
          baseAmountCents: baseCents,
          softFurnishingAllowanceCents: softCents,
          notes: _notesCtrl.text.trim(),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on AppError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.contract != null;
    return AppFormPage(
      title: editing ? '编辑合同' : '新增合同',
      error: _err,
      submitLabel: '保存',
      submitting: _saving,
      onSubmit: _submit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _titleCtrl,
            autofocus: !editing,
            decoration: InputDecoration(label: requiredLabel(context, '合同名称')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _baseCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              label: requiredLabel(context, '基础价'),
              prefixText: '¥ ',
            ),
          ),
          const SizedBox(height: 8),
          OptionalFormSection(
            initiallyExpanded: editing,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _vendorCtrl,
                  decoration: const InputDecoration(labelText: '签约方'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _categoryCtrl,
                  decoration: const InputDecoration(
                    labelText: '分类',
                    hintText: '如 装修合同',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _softCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: '内含软装额度',
                    prefixText: '¥ ',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _notesCtrl,
                  minLines: 2,
                  maxLines: 4,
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

class _AddChangePage extends ConsumerStatefulWidget {
  const _AddChangePage({required this.contract});
  final ProjectContract contract;

  @override
  ConsumerState<_AddChangePage> createState() => _AddChangePageState();
}

class _AddChangePageState extends ConsumerState<_AddChangePage> {
  final _titleCtrl = TextEditingController();
  final _origCtrl = TextEditingController();
  final _propCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  final _deltaCtrl = TextEditingController();
  bool _isIncrease = true;
  bool _saving = false;
  String? _err;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _origCtrl.dispose();
    _propCtrl.dispose();
    _reasonCtrl.dispose();
    _deltaCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _err = '请输入变更项标题');
      return;
    }
    final absCents = parseYuanInputToCents(_deltaCtrl.text);
    if (absCents == null || absCents < 0) {
      setState(() => _err = '请输入有效的价差金额');
      return;
    }
    final delta = _isIncrease ? absCents : -absCents;
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .createChange(
            contractId: widget.contract.id,
            title: title,
            originalPlan: _origCtrl.text.trim(),
            proposedPlan: _propCtrl.text.trim(),
            reason: _reasonCtrl.text.trim(),
            deltaCents: delta,
          );
      if (mounted) Navigator.of(context).pop();
    } on AppError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppFormPage(
      title: '发起变更单',
      subtitle: widget.contract.title,
      error: _err,
      submitLabel: '提交',
      submitting: _saving,
      onSubmit: _submit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _titleCtrl,
            autofocus: true,
            decoration: InputDecoration(label: requiredLabel(context, '变更事项')),
          ),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('增项 +')),
              ButtonSegment(value: false, label: Text('减项 -')),
            ],
            selected: {_isIncrease},
            onSelectionChanged: (s) => setState(() => _isIncrease = s.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _deltaCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              label: requiredLabel(context, '价差金额'),
              prefixText: '¥ ',
            ),
          ),
          const SizedBox(height: 8),
          OptionalFormSection(
            title: '方案与原因',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _origCtrl,
                  decoration: const InputDecoration(labelText: '原方案'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _propCtrl,
                  decoration: const InputDecoration(labelText: '新方案'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _reasonCtrl,
                  decoration: const InputDecoration(labelText: '原因'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
