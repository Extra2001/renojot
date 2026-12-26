part of 'finance_page.dart';

Future<void> openContractDetailPage(
  BuildContext context,
  ProjectContract contract,
) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      builder: (_) => ContractDetailPage(
        contractId: contract.id,
        initialContract: contract,
      ),
    ),
  );
}

class ContractDetailPage extends ConsumerStatefulWidget {
  const ContractDetailPage({
    super.key,
    required this.contractId,
    required this.initialContract,
  });

  final String contractId;
  final ProjectContract initialContract;

  @override
  ConsumerState<ContractDetailPage> createState() => _ContractDetailPageState();
}

class _ContractDetailPageState extends ConsumerState<ContractDetailPage> {
  ProjectContract? _findCurrent() {
    final fin = ref.watch(financeControllerProvider);
    for (final contract in fin.contracts) {
      if (contract.id == widget.contractId) return contract;
    }
    if (fin.isLoading || fin.projectId == null) {
      return widget.initialContract;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final current = _findCurrent();
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('合同详情'),
        actions: current == null
            ? null
            : [
                IconButton(
                  tooltip: '编辑合同',
                  onPressed: () => _editContractAction(context, ref, current),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: '删除合同',
                  onPressed: () => _deleteContractAction(
                    context,
                    ref,
                    current,
                    popOnDeleted: true,
                  ),
                  icon: Icon(Icons.delete_outline, color: cs.error),
                ),
              ],
      ),
      body: current == null
          ? const Center(child: Text('未找到该合同或已删除'))
          : SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      _ContractSummaryCard(contract: current),
                      const SizedBox(height: 16),
                      _ContractDetailCard(contract: current),
                      if (!current.isCancelled) ...[
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () => openAddTransactionPage(
                                context,
                                initialContractId: current.id,
                                initialCategory: current.category.isNotEmpty
                                    ? current.category
                                    : '装修合同',
                              ),
                              icon: const Icon(Icons.payments_outlined),
                              label: const Text('记合同付款'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  Navigator.of(
                                    context,
                                    rootNavigator: true,
                                  ).push<void>(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          _AddChangePage(contract: current),
                                    ),
                                  ),
                              icon: const Icon(Icons.edit_note),
                              label: const Text('发起变更单'),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: cs.error,
                              ),
                              onPressed: () =>
                                  _voidContractAction(context, ref, current),
                              icon: const Icon(Icons.block),
                              label: const Text('作废合同'),
                            ),
                          ],
                        ),
                      ],
                      if (current.changes.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text(
                          '变更单 ${current.changes.length}',
                          style: tt.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Card.outlined(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
                            child: Column(
                              children: [
                                for (
                                  int i = 0;
                                  i < current.changes.length;
                                  i++
                                ) ...[
                                  if (i > 0) const Divider(height: 1),
                                  _ChangeOrderRow(
                                    ch: current.changes[i],
                                    contractCancelled: current.isCancelled,
                                    onDecide: (decision) => _decideChangeAction(
                                      context,
                                      ref,
                                      current.id,
                                      current.changes[i].id,
                                      decision,
                                    ),
                                    onVoid: () => _voidChangeAction(
                                      context,
                                      ref,
                                      current.id,
                                      current.changes[i],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (current.isCancelled) ...[
                        const SizedBox(height: 12),
                        Text(
                          '该合同已作废，保留记录但不计入预计支出。',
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

class _ContractSummaryCard extends StatelessWidget {
  const _ContractSummaryCard({required this.contract});

  final ProjectContract contract;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final totalCents = contract.rowBudget.expectedTotalCents;
    final paidCents = contract.rowBudget.netPaidCents;
    final progress =
        (!contract.isCancelled && totalCents != null && totalCents > 0)
        ? (paidCents / totalCents).clamp(0.0, 1.0)
        : null;

    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    contract.title,
                    style: tt.titleMedium?.copyWith(
                      color: contract.isCancelled
                          ? cs.onSurfaceVariant
                          : cs.onSurface,
                      decoration: contract.isCancelled
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  contractStatusLabel(contract.status),
                  style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '计入总价',
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatYuanFromCents(totalCents),
                style: tt.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: contract.isCancelled
                      ? cs.onSurfaceVariant
                      : cs.onSurface,
                ),
              ),
            ),
            if (progress != null) ...[
              const SizedBox(height: 12),
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    backgroundColor: cs.surfaceContainerHighest,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ContractDetailCard extends StatelessWidget {
  const _ContractDetailCard({required this.contract});

  final ProjectContract contract;

  @override
  Widget build(BuildContext context) {
    final paidCents = contract.rowBudget.netPaidCents;
    final remainingCents = contract.rowBudget.remainingReserveCents;
    final approvedDelta = contract.changes
        .where((ch) => ch.isApproved)
        .fold<int>(0, (sum, ch) => sum + ch.deltaCents);
    final deltaText = approvedDelta >= 0
        ? '+${formatYuanFromCents(approvedDelta)}'
        : formatYuanFromCents(approvedDelta);

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ContractInfoRow(
              label: '签约方',
              value: contract.vendorName.trim().isEmpty
                  ? '未填写'
                  : contract.vendorName.trim(),
            ),
            _ContractInfoRow(
              label: '分类',
              value: contract.category.trim().isEmpty
                  ? '未分类'
                  : contract.category.trim(),
            ),
            _ContractInfoRow(
              label: '基础价',
              value: formatYuanFromCents(contract.baseAmountCents),
            ),
            if (contract.softFurnishingAllowanceCents > 0)
              _ContractInfoRow(
                label: '内含软装额度',
                value: formatYuanFromCents(
                  contract.softFurnishingAllowanceCents,
                ),
              ),
            if (!contract.isCancelled && approvedDelta != 0)
              _ContractInfoRow(label: '已批准变更', value: deltaText),
            _ContractInfoRow(
              label: '已付',
              value: formatYuanFromCents(paidCents),
            ),
            if (!contract.isCancelled)
              _ContractInfoRow(
                label: '待付',
                value: formatYuanFromCents(remainingCents),
              ),
            if (contract.isCancelled) ...[
              if (contract.voidedByName.isNotEmpty)
                _ContractInfoRow(label: '作废人', value: contract.voidedByName),
              if (contract.voidedAt.isNotEmpty)
                _ContractInfoRow(
                  label: '作废时间',
                  value: formatLocalDateTimeFull(contract.voidedAt),
                ),
              if (contract.voidReason.trim().isNotEmpty)
                _ContractInfoRow(
                  label: '作废原因',
                  value: contract.voidReason.trim(),
                ),
            ],
            _ContractInfoRow(
              label: '备注',
              value: contract.notes.trim().isEmpty
                  ? '无'
                  : contract.notes.trim(),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContractInfoRow extends StatelessWidget {
  const _ContractInfoRow({required this.label, required this.value});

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
            width: 92,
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
