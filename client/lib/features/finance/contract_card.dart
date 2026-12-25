part of 'finance_page.dart';

class _ContractCard extends ConsumerWidget {
  const _ContractCard({required this.contract});
  final ProjectContract contract;

  Future<void> _decideChange(
    BuildContext context,
    WidgetRef ref,
    String changeId,
    String decision,
  ) async {
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .decideChange(
            contractId: contract.id,
            changeId: changeId,
            decision: decision,
          );
    } on AppError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _voidContract(BuildContext context, WidgetRef ref) async {
    final reason = await showVoidConfirmDialog(
      context,
      title: '作废这份合同？',
      message: '作废后不再计入预计支出，已付款保留，待审变更单会撤回。',
      confirmLabel: '作废',
    );
    if (reason == null || !context.mounted) return;
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .voidContract(contract.id, reason: reason);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('合同已作废')));
      }
    } on AppError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _voidChange(
    BuildContext context,
    WidgetRef ref,
    ContractChangeOrder ch,
  ) async {
    final pending = ch.isPending;
    final reason = await showVoidConfirmDialog(
      context,
      title: pending ? '撤回这份变更单？' : '作废这份变更单？',
      message: pending ? '撤回后不再生效，记录保留。' : '作废后差额不再计入合同总价，记录保留。',
      confirmLabel: pending ? '撤回' : '作废',
    );
    if (reason == null || !context.mounted) return;
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .voidChange(contractId: contract.id, changeId: ch.id, reason: reason);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(pending ? '变更单已撤回' : '变更单已作废')));
      }
    } on AppError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final voidInfo = [
      if (contract.voidedByName.isNotEmpty) '由 ${contract.voidedByName} 作废',
      if (contract.voidReason.isNotEmpty) '原因：${contract.voidReason}',
    ].join(' · ');

    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(contract.title, style: tt.titleSmall),
                      if (contract.vendorName.isNotEmpty)
                        Text(
                          contract.vendorName,
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      if (contract.isCancelled)
                        Text(
                          contractStatusLabel(contract.status),
                          style: tt.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (!contract.isCancelled) ...[
                  IconButton(
                    tooltip: '记合同付款',
                    onPressed: () => showAddTransactionDialog(
                      context,
                      ref,
                      initialContractId: contract.id,
                      initialCategory: contract.category.isNotEmpty
                          ? contract.category
                          : '装修合同',
                    ),
                    icon: const Icon(Icons.payments_outlined),
                  ),
                  IconButton(
                    tooltip: '发起变更单',
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => _AddChangeDialog(contract: contract),
                    ),
                    icon: const Icon(Icons.edit_note_outlined),
                  ),
                  IconButton(
                    tooltip: '作废合同',
                    onPressed: () => _voidContract(context, ref),
                    icon: const Icon(Icons.block),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                _MetricTile(
                  label: '合同基础价',
                  value: formatYuanFromCents(contract.baseAmountCents),
                ),
                _MetricTile(
                  label: contract.isCancelled ? '作废后计入总价' : '含批准变更总价',
                  value: formatYuanFromCents(
                    contract.rowBudget.expectedTotalCents,
                  ),
                ),
                _MetricTile(
                  label: '已付',
                  value: formatYuanFromCents(contract.rowBudget.netPaidCents),
                ),
                _MetricTile(
                  label: '待付预留',
                  value: formatYuanFromCents(
                    contract.rowBudget.remainingReserveCents,
                  ),
                ),
                if (contract.softFurnishingAllowanceCents > 0)
                  _MetricTile(
                    label: '含软装额度',
                    value: formatYuanFromCents(
                      contract.softFurnishingAllowanceCents,
                    ),
                  ),
              ],
            ),
            if (contract.isCancelled && voidInfo.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                voidInfo,
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
            if (contract.changes.isNotEmpty) ...[
              const Divider(height: 20),
              Text('变更单记录', style: tt.labelLarge),
              const SizedBox(height: 6),
              for (final ch in contract.changes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            ch.title,
                            style: ch.isVoided
                                ? tt.bodyMedium?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    decoration: TextDecoration.lineThrough,
                                  )
                                : tt.bodyMedium,
                          ),
                          Text(
                            ch.deltaCents >= 0
                                ? '+${formatYuanFromCents(ch.deltaCents)}'
                                : formatYuanFromCents(ch.deltaCents),
                            style: tt.labelLarge?.copyWith(
                              color: ch.isVoided
                                  ? cs.onSurfaceVariant
                                  : ch.deltaCents > 0
                                  ? cs.error
                                  : cs.primary,
                              decoration: ch.isVoided
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          Text(
                            changeStatusLabel(ch.status),
                            style: tt.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      if (ch.originalPlan.isNotEmpty ||
                          ch.proposedPlan.isNotEmpty)
                        Text(
                          '${ch.originalPlan} → ${ch.proposedPlan}',
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      if (ch.reason.isNotEmpty)
                        Text(
                          '原因：${ch.reason}',
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      if (ch.isVoided)
                        Text(
                          [
                            if (ch.voidedByName.isNotEmpty)
                              '${ch.voidedByName} 作废',
                            if (ch.voidReason.isNotEmpty) '原因：${ch.voidReason}',
                          ].join(' · '),
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      if (ch.isPending && !contract.isCancelled) ...[
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 4,
                          children: [
                            IconButton.filledTonal(
                              tooltip: '批准变更',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _decideChange(
                                context,
                                ref,
                                ch.id,
                                'approved',
                              ),
                              icon: const Icon(Icons.check),
                            ),
                            IconButton(
                              tooltip: '拒绝变更',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _decideChange(
                                context,
                                ref,
                                ch.id,
                                'rejected',
                              ),
                              icon: Icon(Icons.close, color: cs.error),
                            ),
                            IconButton(
                              tooltip: '撤回变更',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _voidChange(context, ref, ch),
                              icon: const Icon(Icons.undo),
                            ),
                          ],
                        ),
                      ],
                      if (ch.isApproved && !contract.isCancelled)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: IconButton(
                            tooltip: '作废变更单',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _voidChange(context, ref, ch),
                            icon: const Icon(Icons.block),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
