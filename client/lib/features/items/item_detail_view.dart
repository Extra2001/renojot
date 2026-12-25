import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/features/finance/add_transaction_dialog.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:uuid/uuid.dart';

class ItemDetailPage extends ConsumerWidget {
  const ItemDetailPage({super.key, required this.itemId});
  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemState = ref.watch(itemControllerProvider);
    final detail = itemState.selectedDetail?.id == itemId
        ? itemState.selectedDetail
        : null;

    return Scaffold(
      appBar: AppBar(title: Text(detail?.name ?? '物品详情')),
      body: itemState.isLoadingDetail && detail == null
          ? const Center(child: CircularProgressIndicator())
          : detail == null
          ? const Center(child: Text('未找到该物品'))
          : ItemDetailView(item: detail),
    );
  }
}

class ItemDetailView extends ConsumerWidget {
  const ItemDetailView({super.key, required this.item});
  final ProcurementItem item;

  static const _uuid = Uuid();

  Future<void> _editItemStatusAndPrice(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final budgetCtrl = TextEditingController(
      text: item.budgetCents == null
          ? ''
          : (item.budgetCents! / 100).toStringAsFixed(2),
    );
    final confirmedCtrl = TextEditingController(
      text: item.confirmedTotalCents == null
          ? ''
          : (item.confirmedTotalCents! / 100).toStringAsFixed(2),
    );
    final roomCtrl = TextEditingController(text: item.roomName);
    final reasonCtrl = TextEditingController(text: item.selectionReason);
    var source = item.source;
    var progress = item.progress;
    var planStatus = item.planStatus;
    var excludeFromPlan = item.excludeFromPlan;
    var recordFullPayment = false;
    final payOpId = _uuid.v4();
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('更新：${item.name}'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: roomCtrl,
                    decoration: const InputDecoration(
                      labelText: '所属房间（选填）',
                      hintText: '例如：餐厅、主卧、卫生间',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: source,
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
                      if (v != null) setDialogState(() => source = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: progress,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '采购进度（不自动记账）',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'researching',
                        child: Text('待研究'),
                      ),
                      DropdownMenuItem(value: 'comparing', child: Text('选型中')),
                      DropdownMenuItem(value: 'decided', child: Text('已确定')),
                      DropdownMenuItem(value: 'ordered', child: Text('已下单')),
                      DropdownMenuItem(value: 'delivered', child: Text('已到货')),
                      DropdownMenuItem(value: 'installed', child: Text('已安装')),
                      DropdownMenuItem(value: 'accepted', child: Text('已验收')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => progress = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: planStatus,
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
                      if (v != null) setDialogState(() => planStatus = v);
                    },
                  ),
                  if (planStatus == 'paused')
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: excludeFromPlan,
                      onChanged: (v) =>
                          setDialogState(() => excludeFromPlan = v ?? false),
                      title: const Text('暂缓项移出当前预算预留'),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: budgetCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: '行预算（元，留空未知）',
                      hintText: '0 为免费',
                      prefixText: '¥ ',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmedCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: '确定成交总价（元，选填）',
                      prefixText: '¥ ',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: recordFullPayment,
                    onChanged: (v) =>
                        setDialogState(() => recordFullPayment = v ?? false),
                    title: const Text('全款已付清，同时记入账本'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: reasonCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: '选型理由（选填）',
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
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                final bCents = parseYuanInputToCents(budgetCtrl.text);
                final cCents = parseYuanInputToCents(confirmedCtrl.text);
                if (bCents != null && bCents < 0) {
                  setDialogState(() => err = '预算金额格式不正确');
                  return;
                }
                if (cCents != null && cCents < 0) {
                  setDialogState(() => err = '成交总价格式不正确');
                  return;
                }
                final fields = <String, dynamic>{
                  'roomName': roomCtrl.text.trim(),
                  'source': source,
                  'progress': progress,
                  'planStatus': planStatus,
                  'excludeFromPlan': excludeFromPlan,
                  'selectionReason': reasonCtrl.text.trim(),
                  if (bCents == null)
                    'clearBudget': true
                  else
                    'budgetCents': bCents,
                  if (cCents == null)
                    'clearConfirmedTotal': true
                  else
                    'confirmedTotalCents': cCents,
                  if (recordFullPayment) ...{
                    'recordFullPayment': true,
                    'paymentClientOpId': payOpId,
                  },
                };
                try {
                  await ref
                      .read(itemControllerProvider.notifier)
                      .updateItem(
                        itemId: item.id,
                        expectedRevision: item.revision,
                        fields: fields,
                      );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } on AppError catch (e) {
                  if (e.isConflict && ctx.mounted) {
                    await ref
                        .read(itemControllerProvider.notifier)
                        .loadDetail(item.id, silent: true);
                    setDialogState(() => err = '物品刚被家人更新，已刷新，请核对后重试。');
                  } else {
                    setDialogState(() => err = e.message);
                  }
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    budgetCtrl.dispose();
    confirmedCtrl.dispose();
    roomCtrl.dispose();
    reasonCtrl.dispose();
  }

  Future<void> _editItemBasicInfo(BuildContext context, WidgetRef ref) async {
    final nameCtrl = TextEditingController(text: item.name);
    final categoryCtrl = TextEditingController(text: item.category);
    final quantityCtrl = TextEditingController(text: '${item.quantity}');
    final notesCtrl = TextEditingController(text: item.notes);
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('编辑基本信息'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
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
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty || name.runes.length > 160) {
                  setDialogState(() => err = '请填写 1 至 160 字的物品名称');
                  return;
                }
                final quantity = int.tryParse(quantityCtrl.text.trim());
                if (quantity == null || quantity < 1) {
                  setDialogState(() => err = '数量需为大于等于 1 的整数');
                  return;
                }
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
                        expectedRevision: item.revision,
                        fields: fields,
                      );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } on AppError catch (e) {
                  if (e.isConflict && ctx.mounted) {
                    await ref
                        .read(itemControllerProvider.notifier)
                        .loadDetail(item.id, silent: true);
                    setDialogState(() => err = '物品刚被家人更新，已刷新，请核对后重试。');
                  } else {
                    setDialogState(() => err = e.message);
                  }
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    categoryCtrl.dispose();
    quantityCtrl.dispose();
    notesCtrl.dispose();
  }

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

  Future<void> _deleteItem(BuildContext context, WidgetRef ref) async {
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

  Future<void> _showCandidateDialog(
    BuildContext context,
    WidgetRef ref, {
    CandidateModel? editing,
  }) async {
    final brandCtrl = TextEditingController(text: editing?.brand ?? '');
    final modelCtrl = TextEditingController(text: editing?.modelName ?? '');
    final prosCtrl = TextEditingController(text: editing?.pros ?? '');
    final consCtrl = TextEditingController(text: editing?.cons ?? '');
    final bwCtrl = TextEditingController(
      text: editing?.dimensions.bodyWidthMm?.toString() ?? '',
    );
    final bdCtrl = TextEditingController(
      text: editing?.dimensions.bodyDepthMm?.toString() ?? '',
    );
    final bhCtrl = TextEditingController(
      text: editing?.dimensions.bodyHeightMm?.toString() ?? '',
    );
    final mwCtrl = TextEditingController(
      text: editing?.dimensions.minClearanceWidthMm?.toString() ?? '',
    );
    final mdCtrl = TextEditingController(
      text: editing?.dimensions.minClearanceDepthMm?.toString() ?? '',
    );
    final mhCtrl = TextEditingController(
      text: editing?.dimensions.minClearanceHeightMm?.toString() ?? '',
    );
    final cwCtrl = TextEditingController(
      text: editing?.dimensions.cabinetNetWidthMm?.toString() ?? '',
    );
    final cdCtrl = TextEditingController(
      text: editing?.dimensions.cabinetNetDepthMm?.toString() ?? '',
    );
    final chCtrl = TextEditingController(
      text: editing?.dimensions.cabinetNetHeightMm?.toString() ?? '',
    );
    final installCtrl = TextEditingController(
      text: editing?.installNotes ?? '',
    );
    String? err;

    int? parseMm(String raw) {
      final t = raw.trim();
      if (t.isEmpty) return null;
      return int.tryParse(t);
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(editing == null ? '添加候选型号' : '编辑候选型号与尺寸'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: brandCtrl,
                    decoration: const InputDecoration(
                      labelText: '品牌（选填）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: modelCtrl,
                    decoration: const InputDecoration(
                      labelText: '型号（必填）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: prosCtrl,
                    decoration: const InputDecoration(
                      labelText: '优点（选填）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: consCtrl,
                    decoration: const InputDecoration(
                      labelText: '缺点或顾虑（选填）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '尺寸核对（统一毫米 mm，未知留空）',
                    style: Theme.of(ctx).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  _MmTripleRow(label: '机身尺寸', w: bwCtrl, d: bdCtrl, h: bhCtrl),
                  const SizedBox(height: 8),
                  _MmTripleRow(label: '最小预留', w: mwCtrl, d: mdCtrl, h: mhCtrl),
                  const SizedBox(height: 8),
                  _MmTripleRow(label: '柜内净空', w: cwCtrl, d: cdCtrl, h: chCtrl),
                  const SizedBox(height: 10),
                  TextField(
                    controller: installCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: '安装要求（选填）',
                      hintText: '开门、散热、上下水、插座等',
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
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                if (modelCtrl.text.trim().isEmpty) {
                  setDialogState(() => err = '请填写型号名称');
                  return;
                }
                final payload = <String, dynamic>{
                  'brand': brandCtrl.text.trim(),
                  'modelName': modelCtrl.text.trim(),
                  'pros': prosCtrl.text.trim(),
                  'cons': consCtrl.text.trim(),
                  'bodyWidthMm': parseMm(bwCtrl.text),
                  'bodyDepthMm': parseMm(bdCtrl.text),
                  'bodyHeightMm': parseMm(bhCtrl.text),
                  'minClearanceWidthMm': parseMm(mwCtrl.text),
                  'minClearanceDepthMm': parseMm(mdCtrl.text),
                  'minClearanceHeightMm': parseMm(mhCtrl.text),
                  'cabinetNetWidthMm': parseMm(cwCtrl.text),
                  'cabinetNetDepthMm': parseMm(cdCtrl.text),
                  'cabinetNetHeightMm': parseMm(chCtrl.text),
                  'clearDimensions': true,
                  'installNotes': installCtrl.text.trim(),
                };
                try {
                  if (editing == null) {
                    await ref
                        .read(itemControllerProvider.notifier)
                        .addCandidate(itemId: item.id, payload: payload);
                  } else {
                    await ref
                        .read(itemControllerProvider.notifier)
                        .updateCandidate(
                          itemId: item.id,
                          candidateId: editing.id,
                          expectedRevision: editing.revision,
                          payload: payload,
                        );
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } on AppError catch (e) {
                  setDialogState(() => err = e.message);
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    for (final c in [
      brandCtrl,
      modelCtrl,
      prosCtrl,
      consCtrl,
      bwCtrl,
      bdCtrl,
      bhCtrl,
      mwCtrl,
      mdCtrl,
      mhCtrl,
      cwCtrl,
      cdCtrl,
      chCtrl,
      installCtrl,
    ]) {
      c.dispose();
    }
  }

  Future<void> _addQuoteDialog(
    BuildContext context,
    WidgetRef ref,
    CandidateModel cand,
  ) async {
    final priceCtrl = TextEditingController();
    final channelCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('记录报价 · ${cand.displayTitle}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('候选报价仅用于比选，不记入账本。'),
                const SizedBox(height: 12),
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
                const SizedBox(height: 10),
                TextField(
                  controller: channelCtrl,
                  decoration: const InputDecoration(
                    labelText: '渠道或门店',
                    hintText: '例如：建材市场门店、官方旗舰店',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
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
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                final cents = parseYuanInputToCents(priceCtrl.text);
                if (cents == null || cents < 0) {
                  setDialogState(() => err = '请输入有效报价');
                  return;
                }
                try {
                  await ref
                      .read(itemControllerProvider.notifier)
                      .addQuote(
                        itemId: item.id,
                        candidateId: cand.id,
                        priceCents: cents,
                        channel: channelCtrl.text.trim(),
                        quotedDate: DateTime.now().toIso8601String().substring(
                          0,
                          10,
                        ),
                        notes: noteCtrl.text.trim(),
                      );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } on AppError catch (e) {
                  setDialogState(() => err = e.message);
                }
              },
              child: const Text('保存报价'),
            ),
          ],
        ),
      ),
    );
    priceCtrl.dispose();
    channelCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _linkRecordDialog(
    BuildContext context,
    WidgetRef ref, {
    required String targetType,
    required String targetId,
  }) async {
    final records = ref.read(recordControllerProvider).records;
    if (records.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('还没有现场记录，请先在「记录」页添加。')));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('关联已有现场记录'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('关联不会复制照片，也不记支出。'),
                const SizedBox(height: 10),
                for (final r in records)
                  ListTile(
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
                      await ref
                          .read(itemControllerProvider.notifier)
                          .linkRecord(
                            recordId: r.id,
                            targetType: targetType,
                            targetId: targetId,
                            refreshItemId: item.id,
                          );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _generateHandoffDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final recipientCtrl = TextEditingController();
    final sourceCtrl = TextEditingController(text: '厂家参数与定制核对');

    final created = await showDialog<HandoffCard>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('生成安装交底卡'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('交底卡只含型号、毫米尺寸和安装要求，不含价格与住址。'),
              const SizedBox(height: 12),
              TextField(
                controller: recipientCtrl,
                decoration: const InputDecoration(
                  labelText: '接收人（选填）',
                  hintText: '例如：定制设计师、水电师傅',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: sourceCtrl,
                decoration: const InputDecoration(
                  labelText: '参数来源',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              final h = await ref
                  .read(itemControllerProvider.notifier)
                  .createHandoff(
                    itemId: item.id,
                    paramSource: sourceCtrl.text.trim(),
                    recipientName: recipientCtrl.text.trim(),
                  );
              if (ctx.mounted) Navigator.of(ctx).pop(h);
            },
            child: const Text('生成并预览'),
          ),
        ],
      ),
    );
    recipientCtrl.dispose();
    sourceCtrl.dispose();
    if (created != null && context.mounted) {
      await _previewHandoffCard(context, ref, created);
    }
  }

  Future<void> _previewHandoffCard(
    BuildContext context,
    WidgetRef ref,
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

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('安装交底卡 · 第 ${handoff.version} 版'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '已隐藏价格、预算、住址与订单信息，可直接发送核对。',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(copyText),
                ),
              ],
            ),
          ),
        ),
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
                await ref
                    .read(itemControllerProvider.notifier)
                    .updateHandoffStatus(
                      itemId: item.id,
                      handoffId: handoff.id,
                      action: 'mark_sent',
                    );
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('标记已发送'),
            ),
          if (handoff.status != 'confirmed')
            FilledButton(
              onPressed: () async {
                await ref
                    .read(itemControllerProvider.notifier)
                    .updateHandoffStatus(
                      itemId: item.id,
                      handoffId: handoff.id,
                      action: 'mark_confirmed',
                    );
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('标记对方已确认'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // 物品标题与状态标签
        Text(item.name, style: tt.headlineSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Chip(label: Text(itemSourceLabel(item.source))),
            Chip(label: Text(itemProgressLabel(item.progress))),
            Chip(label: Text(itemPlanStatusLabel(item.planStatus))),
            if (item.roomName.isNotEmpty) Chip(label: Text(item.roomName)),
            if (item.category.isNotEmpty) Chip(label: Text(item.category)),
            if (item.quantity != 1) Chip(label: Text('数量 × ${item.quantity}')),
          ],
        ),
        const SizedBox(height: 12),

        // 预算与实付汇总
        Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                _MiniKV('行预算', formatYuanFromCents(item.budgetCents)),
                _MiniKV('成交总价', formatYuanFromCents(item.confirmedTotalCents)),
                _MiniKV(
                  '已付净额',
                  formatYuanFromCents(item.rowBudget.netPaidCents),
                ),
                _MiniKV(
                  '尚需预留',
                  formatYuanFromCents(item.rowBudget.remainingReserveCents),
                ),
                if (item.rowBudget.estimateIncomplete)
                  Text('缺价待补', style: tt.labelLarge?.copyWith(color: cs.error)),
              ],
            ),
          ),
        ),
        if (item.selectionReason.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('选型理由：${item.selectionReason}', style: tt.bodyMedium),
        ],
        if (item.notes.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '备注：${item.notes}',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 12),

        // 快捷操作栏
        Wrap(
          spacing: 0,
          runSpacing: 0,
          children: [
            IconButton(
              tooltip: '状态与价格',
              onPressed: () => _editItemStatusAndPrice(context, ref),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: '基本信息',
              onPressed: () => _editItemBasicInfo(context, ref),
              icon: const Icon(Icons.edit_note),
            ),
            IconButton(
              tooltip: '记一笔',
              onPressed: () => showAddTransactionDialog(
                context,
                ref,
                initialItemId: item.id,
                initialCategory: item.category,
              ),
              icon: const Icon(Icons.payments_outlined),
            ),
            IconButton(
              tooltip: '添加候选',
              onPressed: () => _showCandidateDialog(context, ref),
              icon: const Icon(Icons.add),
            ),
            IconButton(
              tooltip: '关联现场记录',
              onPressed: () => _linkRecordDialog(
                context,
                ref,
                targetType: 'item',
                targetId: item.id,
              ),
              icon: const Icon(Icons.link),
            ),
            IconButton(
              tooltip: '生成安装交底卡',
              onPressed: () => _generateHandoffDialog(context, ref),
              icon: const Icon(Icons.assignment_outlined),
            ),
            IconButton(
              tooltip: '删除物品',
              onPressed: () => _deleteItem(context, ref),
              icon: Icon(Icons.delete_outline, color: cs.error),
            ),
          ],
        ),

        const Divider(height: 28),
        Text('候选比选与尺寸核对（${item.candidates.length}）', style: tt.titleMedium),
        const SizedBox(height: 8),
        if (item.candidates.isEmpty)
          Text(
            '暂无候选型号，点上方 + 添加型号、报价和尺寸。',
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
                        onEdit: () =>
                            _showCandidateDialog(context, ref, editing: cand),
                        onAddQuote: () => _addQuoteDialog(context, ref, cand),
                        onDeleteQuote: (q) =>
                            _deleteQuote(context, ref, cand, q),
                        onLinkRecord: () => _linkRecordDialog(
                          context,
                          ref,
                          targetType: 'candidate',
                          targetId: cand.id,
                        ),
                        onDelete: () => _deleteCandidate(context, ref, cand),
                      ),
                    ),
                ],
              );
            },
          ),

        const Divider(height: 28),
        Text('安装交底卡历史（${item.handoffs.length}）', style: tt.titleMedium),
        const SizedBox(height: 8),
        if (item.handoffs.isEmpty)
          Text(
            '暂无交底卡，选定型号和尺寸后可生成安装卡。',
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
                  trailing: TextButton(
                    onPressed: () => _previewHandoffCard(context, ref, h),
                    child: const Text('预览 / 确认'),
                  ),
                ),
              ),
            ),

        if (item.linkedRecords.isNotEmpty) ...[
          const Divider(height: 28),
          Text('关联的现场记录（${item.linkedRecords.length}）', style: tt.titleMedium),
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
          const Divider(height: 28),
          Text('关联付款记录（${item.transactions.length}）', style: tt.titleMedium),
          const SizedBox(height: 8),
          for (final tx in item.transactions)
            ListTile(
              contentPadding: EdgeInsets.zero,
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
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('当前选定'),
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
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (!isSelected)
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onSelect,
                    child: const Text('选定此型号'),
                  ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onAddQuote,
                  child: const Text('记报价'),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onEdit,
                  child: const Text('尺寸/编辑'),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onLinkRecord,
                  child: const Text('关联记录'),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onDelete,
                  child: const Text('删除'),
                ),
              ],
            ),
          ],
        ),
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
