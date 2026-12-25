import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/core/widgets/app_form_page.dart';
import 'package:renojot/core/widgets/app_sheet.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:uuid/uuid.dart';

Future<void> openItemStatusPricePage(
  BuildContext context,
  ProcurementItem item,
) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => ItemStatusPricePage(item: item)),
  );
}

class ItemStatusPricePage extends ConsumerStatefulWidget {
  const ItemStatusPricePage({super.key, required this.item});

  final ProcurementItem item;

  @override
  ConsumerState<ItemStatusPricePage> createState() =>
      _ItemStatusPricePageState();
}

class _ItemStatusPricePageState extends ConsumerState<ItemStatusPricePage> {
  late final TextEditingController _budgetCtrl;
  late final TextEditingController _confirmedCtrl;
  late final TextEditingController _roomCtrl;
  late final TextEditingController _reasonCtrl;
  late String _source;
  late String _progress;
  late String _planStatus;
  late bool _excludeFromPlan;
  late int _revision;
  bool _saving = false;
  String? _error;
  final _payOpId = const Uuid().v4();

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _budgetCtrl = TextEditingController(
      text: item.budgetCents == null
          ? ''
          : (item.budgetCents! / 100).toStringAsFixed(2),
    );
    _confirmedCtrl = TextEditingController(
      text: item.confirmedTotalCents == null
          ? ''
          : (item.confirmedTotalCents! / 100).toStringAsFixed(2),
    );
    _roomCtrl = TextEditingController(text: item.roomName);
    _reasonCtrl = TextEditingController(text: item.selectionReason);
    _source = item.source;
    _progress = item.progress;
    _planStatus = item.planStatus;
    _excludeFromPlan = item.excludeFromPlan;
    _revision = item.revision;
  }

  @override
  void dispose() {
    _budgetCtrl.dispose();
    _confirmedCtrl.dispose();
    _roomCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final bCents = parseYuanInputToCents(_budgetCtrl.text);
    final cCents = parseYuanInputToCents(_confirmedCtrl.text);
    if (bCents != null && bCents < 0) {
      setState(() => _error = '预算金额格式不正确');
      return;
    }
    if (cCents != null && cCents < 0) {
      setState(() => _error = '成交总价格式不正确');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final fields = <String, dynamic>{
      'roomName': _roomCtrl.text.trim(),
      'source': _source,
      'progress': _progress,
      'planStatus': _planStatus,
      'excludeFromPlan': _excludeFromPlan,
      'selectionReason': _reasonCtrl.text.trim(),
      if (bCents == null) 'clearBudget': true else 'budgetCents': bCents,
      if (cCents == null)
        'clearConfirmedTotal': true
      else
        'confirmedTotalCents': cCents,
      if (_recordFullPayment) ...{
        'recordFullPayment': true,
        'paymentClientOpId': _payOpId,
      },
    };
    try {
      await ref
          .read(itemControllerProvider.notifier)
          .updateItem(
            itemId: widget.item.id,
            expectedRevision: _revision,
            fields: fields,
          );
      if (mounted) Navigator.of(context).pop();
    } on AppError catch (e) {
      if (e.isConflict && mounted) {
        await ref
            .read(itemControllerProvider.notifier)
            .loadDetail(widget.item.id, silent: true);
        if (mounted) {
          final latest = ref.read(itemControllerProvider).selectedDetail;
          setState(() {
            _revision = latest?.revision ?? _revision;
            _error = '物品刚被家人更新，已刷新，请核对后重试。';
          });
        }
      } else if (mounted) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool _recordFullPayment = false;

  @override
  Widget build(BuildContext context) {
    return AppFormPage(
      title: '更新：${widget.item.name}',
      error: _error,
      submitLabel: '保存',
      submitting: _saving,
      onSubmit: _submit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _roomCtrl,
            decoration: const InputDecoration(
              labelText: '所属房间（选填）',
              hintText: '例如：餐厅、主卧、卫生间',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _source,
            isExpanded: true,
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
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _progress,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: '采购进度（不自动记账）',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'researching', child: Text('待研究')),
              DropdownMenuItem(value: 'comparing', child: Text('选型中')),
              DropdownMenuItem(value: 'decided', child: Text('已确定')),
              DropdownMenuItem(value: 'ordered', child: Text('已下单')),
              DropdownMenuItem(value: 'delivered', child: Text('已到货')),
              DropdownMenuItem(value: 'installed', child: Text('已安装')),
              DropdownMenuItem(value: 'accepted', child: Text('已验收')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _progress = v);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _planStatus,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: '计划状态',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'active', child: Text('进行中')),
              DropdownMenuItem(value: 'paused', child: Text('暂缓')),
              DropdownMenuItem(value: 'reserved', child: Text('仅预留')),
              DropdownMenuItem(value: 'cancelled', child: Text('取消')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _planStatus = v);
            },
          ),
          if (_planStatus == 'paused')
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _excludeFromPlan,
              onChanged: (v) => setState(() => _excludeFromPlan = v ?? false),
              title: const Text('暂缓项移出当前预算预留'),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _budgetCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: '行预算（元，留空未知）',
              hintText: '0 为免费',
              prefixText: '¥ ',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _confirmedCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: '确定成交总价（元，选填）',
              prefixText: '¥ ',
              border: OutlineInputBorder(),
            ),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _recordFullPayment,
            onChanged: (v) => setState(() => _recordFullPayment = v ?? false),
            title: const Text('全款已付清，同时记入账本'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _reasonCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: '选型理由（选填）',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> openCandidateModelPage(
  BuildContext context, {
  required ProcurementItem item,
  CandidateModel? editing,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => CandidateModelPage(item: item, editing: editing),
    ),
  );
}

class CandidateModelPage extends ConsumerStatefulWidget {
  const CandidateModelPage({super.key, required this.item, this.editing});

  final ProcurementItem item;
  final CandidateModel? editing;

  @override
  ConsumerState<CandidateModelPage> createState() => _CandidateModelPageState();
}

class _CandidateModelPageState extends ConsumerState<CandidateModelPage> {
  late final TextEditingController _brandCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _prosCtrl;
  late final TextEditingController _consCtrl;
  late final TextEditingController _bwCtrl;
  late final TextEditingController _bdCtrl;
  late final TextEditingController _bhCtrl;
  late final TextEditingController _mwCtrl;
  late final TextEditingController _mdCtrl;
  late final TextEditingController _mhCtrl;
  late final TextEditingController _cwCtrl;
  late final TextEditingController _cdCtrl;
  late final TextEditingController _chCtrl;
  late final TextEditingController _installCtrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    _brandCtrl = TextEditingController(text: editing?.brand ?? '');
    _modelCtrl = TextEditingController(text: editing?.modelName ?? '');
    _prosCtrl = TextEditingController(text: editing?.pros ?? '');
    _consCtrl = TextEditingController(text: editing?.cons ?? '');
    _bwCtrl = TextEditingController(
      text: editing?.dimensions.bodyWidthMm?.toString() ?? '',
    );
    _bdCtrl = TextEditingController(
      text: editing?.dimensions.bodyDepthMm?.toString() ?? '',
    );
    _bhCtrl = TextEditingController(
      text: editing?.dimensions.bodyHeightMm?.toString() ?? '',
    );
    _mwCtrl = TextEditingController(
      text: editing?.dimensions.minClearanceWidthMm?.toString() ?? '',
    );
    _mdCtrl = TextEditingController(
      text: editing?.dimensions.minClearanceDepthMm?.toString() ?? '',
    );
    _mhCtrl = TextEditingController(
      text: editing?.dimensions.minClearanceHeightMm?.toString() ?? '',
    );
    _cwCtrl = TextEditingController(
      text: editing?.dimensions.cabinetNetWidthMm?.toString() ?? '',
    );
    _cdCtrl = TextEditingController(
      text: editing?.dimensions.cabinetNetDepthMm?.toString() ?? '',
    );
    _chCtrl = TextEditingController(
      text: editing?.dimensions.cabinetNetHeightMm?.toString() ?? '',
    );
    _installCtrl = TextEditingController(text: editing?.installNotes ?? '');
  }

  @override
  void dispose() {
    for (final c in [
      _brandCtrl,
      _modelCtrl,
      _prosCtrl,
      _consCtrl,
      _bwCtrl,
      _bdCtrl,
      _bhCtrl,
      _mwCtrl,
      _mdCtrl,
      _mhCtrl,
      _cwCtrl,
      _cdCtrl,
      _chCtrl,
      _installCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _parseMm(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    return int.tryParse(t);
  }

  Future<void> _submit() async {
    if (_modelCtrl.text.trim().isEmpty) {
      setState(() => _error = '请填写型号名称');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final payload = <String, dynamic>{
      'brand': _brandCtrl.text.trim(),
      'modelName': _modelCtrl.text.trim(),
      'pros': _prosCtrl.text.trim(),
      'cons': _consCtrl.text.trim(),
      'bodyWidthMm': _parseMm(_bwCtrl.text),
      'bodyDepthMm': _parseMm(_bdCtrl.text),
      'bodyHeightMm': _parseMm(_bhCtrl.text),
      'minClearanceWidthMm': _parseMm(_mwCtrl.text),
      'minClearanceDepthMm': _parseMm(_mdCtrl.text),
      'minClearanceHeightMm': _parseMm(_mhCtrl.text),
      'cabinetNetWidthMm': _parseMm(_cwCtrl.text),
      'cabinetNetDepthMm': _parseMm(_cdCtrl.text),
      'cabinetNetHeightMm': _parseMm(_chCtrl.text),
      'clearDimensions': true,
      'installNotes': _installCtrl.text.trim(),
    };
    try {
      final editing = widget.editing;
      if (editing == null) {
        await ref
            .read(itemControllerProvider.notifier)
            .addCandidate(itemId: widget.item.id, payload: payload);
      } else {
        await ref
            .read(itemControllerProvider.notifier)
            .updateCandidate(
              itemId: widget.item.id,
              candidateId: editing.id,
              expectedRevision: editing.revision,
              payload: payload,
            );
      }
      if (mounted) Navigator.of(context).pop();
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppFormPage(
      title: widget.editing == null ? '添加候选型号' : '编辑候选型号与尺寸',
      error: _error,
      submitLabel: '保存',
      submitting: _saving,
      onSubmit: _submit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _brandCtrl,
            decoration: const InputDecoration(
              labelText: '品牌（选填）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _modelCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '型号（必填）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _prosCtrl,
            decoration: const InputDecoration(
              labelText: '优点（选填）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _consCtrl,
            decoration: const InputDecoration(
              labelText: '缺点或顾虑（选填）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '尺寸核对（统一毫米 mm，未知留空）',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          _MmTripleRow(label: '机身尺寸', w: _bwCtrl, d: _bdCtrl, h: _bhCtrl),
          const SizedBox(height: 8),
          _MmTripleRow(label: '最小预留', w: _mwCtrl, d: _mdCtrl, h: _mhCtrl),
          const SizedBox(height: 8),
          _MmTripleRow(label: '柜内净空', w: _cwCtrl, d: _cdCtrl, h: _chCtrl),
          const SizedBox(height: 12),
          TextField(
            controller: _installCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: '安装要求（选填）',
              hintText: '开门、散热、上下水、插座等',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }
}

class _MmTripleRow extends StatelessWidget {
  const _MmTripleRow({
    required this.label,
    required this.w,
    required this.d,
    required this.h,
  });

  final String label;
  final TextEditingController w;
  final TextEditingController d;
  final TextEditingController h;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: w,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '宽',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: d,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '深',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: h,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '高',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> openItemBasicInfoSheet(
  BuildContext context,
  WidgetRef ref,
  ProcurementItem item,
) async {
  final nameCtrl = TextEditingController(text: item.name);
  final categoryCtrl = TextEditingController(text: item.category);
  final quantityCtrl = TextEditingController(text: '${item.quantity}');
  final notesCtrl = TextEditingController(text: item.notes);
  var revision = item.revision;
  var saving = false;
  String? err;

  await showAppSheet<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) => AppSheetBody(
        title: '编辑基本信息',
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty || name.runes.length > 160) {
                      setSheetState(() => err = '请填写 1 至 160 字的物品名称');
                      return;
                    }
                    final quantity = int.tryParse(quantityCtrl.text.trim());
                    if (quantity == null || quantity < 1) {
                      setSheetState(() => err = '数量需为大于等于 1 的整数');
                      return;
                    }
                    setSheetState(() {
                      saving = true;
                      err = null;
                    });
                    final fields = <String, dynamic>{
                      'name': name,
                      'category': categoryCtrl.text.trim(),
                      'quantity': quantity,
                      'notes': notesCtrl.text.trim(),
                    };
                    try {
                      await ref
                          .read(itemControllerProvider.notifier)
                          .updateItem(
                            itemId: item.id,
                            expectedRevision: revision,
                            fields: fields,
                          );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    } on AppError catch (e) {
                      if (e.isConflict && ctx.mounted) {
                        await ref
                            .read(itemControllerProvider.notifier)
                            .loadDetail(item.id, silent: true);
                        final latest = ref
                            .read(itemControllerProvider)
                            .selectedDetail;
                        revision = latest?.revision ?? revision;
                        if (ctx.mounted) {
                          setSheetState(() => err = '物品刚被家人更新，已刷新，请核对后重试。');
                        }
                      } else if (ctx.mounted) {
                        setSheetState(() => err = e.message);
                      }
                    } finally {
                      if (ctx.mounted) setSheetState(() => saving = false);
                    }
                  },
            child: const Text('保存'),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '物品名称（必填）',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: categoryCtrl,
              decoration: const InputDecoration(
                labelText: '类别（选填）',
                hintText: '例如：家电、家具、主材',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: quantityCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '数量',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: notesCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: '备注（选填）',
                border: OutlineInputBorder(),
              ),
            ),
            if (err != null) ...[
              const SizedBox(height: 8),
              Text(
                err!,
                style: Theme.of(ctx).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(ctx).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    ),
  );
  nameCtrl.dispose();
  categoryCtrl.dispose();
  quantityCtrl.dispose();
  notesCtrl.dispose();
}

Future<void> openQuoteSheet(
  BuildContext context,
  WidgetRef ref, {
  required ProcurementItem item,
  required CandidateModel candidate,
}) async {
  final priceCtrl = TextEditingController();
  final channelCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  var saving = false;
  String? err;

  await showAppSheet<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) => AppSheetBody(
        title: '记录报价 · ${candidate.displayTitle}',
        subtitle: '候选报价仅用于比选，不记入账本。',
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    final cents = parseYuanInputToCents(priceCtrl.text);
                    if (cents == null || cents < 0) {
                      setSheetState(() => err = '请输入有效报价');
                      return;
                    }
                    setSheetState(() {
                      saving = true;
                      err = null;
                    });
                    try {
                      await ref
                          .read(itemControllerProvider.notifier)
                          .addQuote(
                            itemId: item.id,
                            candidateId: candidate.id,
                            priceCents: cents,
                            channel: channelCtrl.text.trim(),
                            quotedDate: DateTime.now()
                                .toIso8601String()
                                .substring(0, 10),
                            notes: noteCtrl.text.trim(),
                          );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    } on AppError catch (e) {
                      if (ctx.mounted) setSheetState(() => err = e.message);
                    } finally {
                      if (ctx.mounted) setSheetState(() => saving = false);
                    }
                  },
            child: const Text('保存报价'),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: priceCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '报价（元）',
                prefixText: '¥ ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: channelCtrl,
              decoration: const InputDecoration(
                labelText: '渠道或门店',
                hintText: '例如：建材市场门店、官方旗舰店',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(
                labelText: '备注（选填）',
                hintText: '例如：含送货安装、活动截止日期',
                border: OutlineInputBorder(),
              ),
            ),
            if (err != null) ...[
              const SizedBox(height: 8),
              Text(
                err!,
                style: Theme.of(ctx).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(ctx).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    ),
  );
  priceCtrl.dispose();
  channelCtrl.dispose();
  noteCtrl.dispose();
}

Future<void> openItemLinkRecordSheet(
  BuildContext context,
  WidgetRef ref, {
  required String targetType,
  required String targetId,
  required String refreshItemId,
}) async {
  final records = ref.read(recordControllerProvider).records;
  if (records.isEmpty) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('还没有现场记录，请先在「记录」页添加。')));
    return;
  }
  await showAppSheet<void>(
    context: context,
    builder: (ctx) => AppSheetBody(
      title: '关联已有现场记录',
      subtitle: '关联不会复制照片，也不记支出。',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('关闭'),
        ),
      ],
      child: Column(
        children: [
          for (final r in records)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                r.content.isEmpty ? '（纯图片记录）' : r.content,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${r.authorName} · ${formatLocalDateTime(r.created)}'
                '${r.attachments.isNotEmpty ? ' · ${r.attachments.length} 个附件' : ''}',
              ),
              onTap: () async {
                try {
                  await ref
                      .read(itemControllerProvider.notifier)
                      .linkRecord(
                        recordId: r.id,
                        targetType: targetType,
                        targetId: targetId,
                        refreshItemId: refreshItemId,
                      );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } on AppError catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx)
                        .showSnackBar(SnackBar(content: Text(e.message)));
                  }
                }
              },
            ),
        ],
      ),
    ),
  );
}

Future<void> openGenerateHandoffSheet(
  BuildContext context,
  WidgetRef ref,
  ProcurementItem item,
) async {
  final recipientCtrl = TextEditingController();
  final sourceCtrl = TextEditingController(text: '厂家参数与定制核对');
  var saving = false;
  String? err;

  final created = await showAppSheet<HandoffCard>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) => AppSheetBody(
        title: '生成安装交底卡',
        subtitle: '交底卡只含型号、毫米尺寸和安装要求，不含价格与住址。',
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    setSheetState(() {
                      saving = true;
                      err = null;
                    });
                    try {
                      final h = await ref
                          .read(itemControllerProvider.notifier)
                          .createHandoff(
                            itemId: item.id,
                            paramSource: sourceCtrl.text.trim(),
                            recipientName: recipientCtrl.text.trim(),
                          );
                      if (ctx.mounted) Navigator.of(ctx).pop(h);
                    } on AppError catch (e) {
                      if (ctx.mounted) setSheetState(() => err = e.message);
                    } finally {
                      if (ctx.mounted) setSheetState(() => saving = false);
                    }
                  },
            child: const Text('生成并预览'),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: recipientCtrl,
              decoration: const InputDecoration(
                labelText: '接收人（选填）',
                hintText: '例如：定制设计师、水电师傅',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: sourceCtrl,
              decoration: const InputDecoration(
                labelText: '参数来源',
                border: OutlineInputBorder(),
              ),
            ),
            if (err != null) ...[
              const SizedBox(height: 8),
              Text(
                err!,
                style: Theme.of(ctx).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(ctx).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    ),
  );
  recipientCtrl.dispose();
  sourceCtrl.dispose();
  if (created != null && context.mounted) {
    await openHandoffPreviewSheet(context, ref, item, created);
  }
}

Future<void> openHandoffPreviewSheet(
  BuildContext context,
  WidgetRef ref,
  ProcurementItem item,
  HandoffCard handoff,
) async {
  final snap = handoff.snapshot;
  final dims = DimensionValues.fromJson(
    snap['dimensionsMm'] is Map
        ? Map<String, dynamic>.from(snap['dimensionsMm'] as Map)
        : const {},
  );
  final check = DimensionCheck.fromJson(
    snap['dimensionCheck'] is Map
        ? Map<String, dynamic>.from(snap['dimensionCheck'] as Map)
        : const {},
  );

  String fmtTriple(int? w, int? d, int? h) =>
      '宽 ${w ?? '待定'} × 深 ${d ?? '待定'} × 高 ${h ?? '待定'} mm';

  final copyText = [
    '【安装交底卡 · 第 ${handoff.version} 版】',
    '物品：${snap['itemName'] ?? item.name}'
        '${(snap['roomName'] ?? '').toString().isNotEmpty ? '（${snap['roomName']}）' : ''}',
    '型号：${snap['brand'] ?? ''} ${snap['modelName'] ?? '待定'}'.trim(),
    '机身尺寸：${fmtTriple(dims.bodyWidthMm, dims.bodyDepthMm, dims.bodyHeightMm)}',
    '最小预留：${fmtTriple(dims.minClearanceWidthMm, dims.minClearanceDepthMm, dims.minClearanceHeightMm)}',
    '柜内净空：${fmtTriple(dims.cabinetNetWidthMm, dims.cabinetNetDepthMm, dims.cabinetNetHeightMm)}',
    '净空核对：${check.summary}',
    if ((snap['installNotes'] ?? '').toString().isNotEmpty)
      '安装要求：${snap['installNotes']}',
    '参数来源：${handoff.paramSource}',
    if (handoff.recipientName.isNotEmpty) '接收人：${handoff.recipientName}',
  ].join('\n');

  await showAppSheet<void>(
    context: context,
    builder: (ctx) => AppSheetBody(
      title: '安装交底卡 · 第 ${handoff.version} 版',
      subtitle: '已隐藏价格、预算、住址与订单信息，可直接发送核对。',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('关闭'),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: copyText));
            if (ctx.mounted) {
              ScaffoldMessenger.of(ctx)
                  .showSnackBar(const SnackBar(content: Text('已复制安装交底卡内容')));
            }
          },
          icon: const Icon(Icons.copy),
          label: const Text('复制'),
        ),
        if (handoff.status == 'draft')
          FilledButton.tonal(
            onPressed: () async {
              try {
                await ref
                    .read(itemControllerProvider.notifier)
                    .updateHandoffStatus(
                      itemId: item.id,
                      handoffId: handoff.id,
                      action: 'mark_sent',
                    );
                if (ctx.mounted) Navigator.of(ctx).pop();
              } on AppError catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx)
                      .showSnackBar(SnackBar(content: Text(e.message)));
                }
              }
            },
            child: const Text('标记已发送'),
          ),
        if (handoff.status != 'confirmed')
          FilledButton(
            onPressed: () async {
              try {
                await ref
                    .read(itemControllerProvider.notifier)
                    .updateHandoffStatus(
                      itemId: item.id,
                      handoffId: handoff.id,
                      action: 'mark_confirmed',
                    );
                if (ctx.mounted) Navigator.of(ctx).pop();
              } on AppError catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx)
                      .showSnackBar(SnackBar(content: Text(e.message)));
                }
              }
            },
            child: const Text('标记对方已确认'),
          ),
      ],
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: SelectableText(copyText),
      ),
    ),
  );
}
