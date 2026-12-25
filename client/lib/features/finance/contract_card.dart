part of 'finance_page.dart';

class _ContractCard extends ConsumerWidget {
  const _ContractCard({required this.contract});
  final ProjectContract contract;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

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
                    ],
                  ),
                ),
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
                  label: '含批准变更总价',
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
                          Text(ch.title, style: tt.bodyMedium),
                          Text(
                            ch.deltaCents >= 0
                                ? '+${formatYuanFromCents(ch.deltaCents)}'
                                : formatYuanFromCents(ch.deltaCents),
                            style: tt.labelLarge?.copyWith(
                              color: ch.deltaCents > 0 ? cs.error : cs.primary,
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
                      if (ch.status == 'pending') ...[
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 4,
                          children: [
                            TextButton(
                              onPressed: () async {
                                try {
                                  await ref
                                      .read(financeControllerProvider.notifier)
                                      .decideChange(
                                        contractId: contract.id,
                                        changeId: ch.id,
                                        decision: 'approved',
                                      );
                                } on AppError catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(e.message)),
                                    );
                                  }
                                }
                              },
                              child: const Text('批准'),
                            ),
                            TextButton(
                              onPressed: () async {
                                try {
                                  await ref
                                      .read(financeControllerProvider.notifier)
                                      .decideChange(
                                        contractId: contract.id,
                                        changeId: ch.id,
                                        decision: 'rejected',
                                      );
                                } on AppError catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(e.message)),
                                    );
                                  }
                                }
                              },
                              child: Text(
                                '拒绝',
                                style: TextStyle(color: cs.error),
                              ),
                            ),
                          ],
                        ),
                      ],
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
