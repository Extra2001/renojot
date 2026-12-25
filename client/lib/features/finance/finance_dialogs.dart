part of 'finance_page.dart';

Future<String?> showVoidConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _VoidConfirmDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
    ),
  );
}

class _VoidConfirmDialog extends StatefulWidget {
  const _VoidConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
  });

  final String title;
  final String message;
  final String confirmLabel;

  @override
  State<_VoidConfirmDialog> createState() => _VoidConfirmDialogState();
}

class _VoidConfirmDialogState extends State<_VoidConfirmDialog> {
  final _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.message),
            const SizedBox(height: 12),
            TextField(
              controller: _reasonCtrl,
              autofocus: true,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: '原因（选填）',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: cs.error,
            foregroundColor: cs.onError,
          ),
          onPressed: () => Navigator.of(context).pop(_reasonCtrl.text.trim()),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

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
    return AlertDialog(
      title: const Text('设置项目预算上限'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('预算上限用于核算余额与结余，留空暂不设限。'),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              autofocus: true,
              decoration: InputDecoration(
                labelText: '总预算上限（元）',
                hintText: '例如：215000',
                prefixText: '¥ ',
                border: const OutlineInputBorder(),
                errorText: _err,
              ),
            ),
          ],
        ),
      ),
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
    );
  }
}

class _AddContractDialog extends ConsumerStatefulWidget {
  const _AddContractDialog();

  @override
  ConsumerState<_AddContractDialog> createState() => _AddContractDialogState();
}

class _AddContractDialogState extends ConsumerState<_AddContractDialog> {
  final _titleCtrl = TextEditingController();
  final _vendorCtrl = TextEditingController();
  final _baseCtrl = TextEditingController();
  final _softCtrl = TextEditingController();
  bool _saving = false;
  String? _err;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _vendorCtrl.dispose();
    _baseCtrl.dispose();
    _softCtrl.dispose();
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
      setState(() => _err = '请输入有效的合同基础金额');
      return;
    }
    final softCents = parseYuanInputToCents(_softCtrl.text) ?? 0;
    if (softCents < 0) {
      setState(() => _err = '软装额度不能为负数');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .createContract(
            title: title,
            vendorName: _vendorCtrl.text.trim(),
            baseAmountCents: baseCents,
            softFurnishingAllowanceCents: softCents,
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
    return AlertDialog(
      title: const Text('新增装修合同'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _titleCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '合同名称',
                  hintText: '例如：整装施工合同、设计合同',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _vendorCtrl,
                decoration: const InputDecoration(
                  labelText: '签约方（选填）',
                  hintText: '例如：XX 装饰公司',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _baseCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: '合同基础价（元）',
                  hintText: '例如：156000',
                  prefixText: '¥ ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _softCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: '内含软装额度（元，选填）',
                  hintText: '如 35000，包内不重复计入',
                  prefixText: '¥ ',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_err != null) ...[
                const SizedBox(height: 10),
                Text(
                  _err!,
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
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _AddChangeDialog extends ConsumerStatefulWidget {
  const _AddChangeDialog({required this.contract});
  final ProjectContract contract;

  @override
  ConsumerState<_AddChangeDialog> createState() => _AddChangeDialogState();
}

class _AddChangeDialogState extends ConsumerState<_AddChangeDialog> {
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
    return AlertDialog(
      title: const Text('发起变更单'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.contract.title,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _titleCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '变更事项',
                  hintText: '例如：全屋水电升级大管径',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('增项（+）')),
                  ButtonSegment(value: false, label: Text('减项（-）')),
                ],
                selected: {_isIncrease},
                onSelectionChanged: (v) =>
                    setState(() => _isIncrease = v.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _deltaCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: '价差金额（元）',
                  hintText: '例如：7000',
                  prefixText: '¥ ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _origCtrl,
                decoration: const InputDecoration(
                  labelText: '原方案（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _propCtrl,
                decoration: const InputDecoration(
                  labelText: '变更后方案（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _reasonCtrl,
                decoration: const InputDecoration(
                  labelText: '变更原因（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_err != null) ...[
                const SizedBox(height: 10),
                Text(
                  _err!,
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
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: const Text('提交变更单'),
        ),
      ],
    );
  }
}
