import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/site/site_common.dart';
import 'package:renojot/features/site/site_controller.dart';
import 'package:renojot/features/site/site_evidence_preview.dart';
import 'package:renojot/features/site/site_form_pages.dart';

Future<void> openInspectionDetailPage(
  BuildContext context,
  SiteInspection inspection,
) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      builder: (_) => InspectionDetailPage(
        inspectionId: inspection.id,
        initialInspection: inspection,
      ),
    ),
  );
}

class InspectionDetailPage extends ConsumerStatefulWidget {
  const InspectionDetailPage({
    super.key,
    required this.inspectionId,
    required this.initialInspection,
  });

  final String inspectionId;
  final SiteInspection initialInspection;

  @override
  ConsumerState<InspectionDetailPage> createState() =>
      _InspectionDetailPageState();
}

class _InspectionDetailPageState extends ConsumerState<InspectionDetailPage> {
  SiteInspection? _findCurrent() {
    final site = ref.watch(siteControllerProvider);
    for (final ins in site.inspections) {
      if (ins.id == widget.inspectionId) return ins;
    }
    if (site.projectId == null) return widget.initialInspection;
    return null;
  }

  Future<void> _edit(SiteInspection current, List<SiteStage> stages) async {
    final saved = await openInspectionFormPage(
      context,
      stages: stages,
      editing: current,
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('已保存修改')));
    }
  }

  Future<void> _delete(SiteInspection current) async {
    final navigator = Navigator.of(context);
    final deleted = await confirmAndDeleteSiteItem(
      context,
      title: '删除这条验收记录？',
      content: '将删除「${current.title}」，不可恢复。',
      onDelete: () => ref
          .read(siteControllerProvider.notifier)
          .deleteInspection(current.id),
      doneMessage: '已删除验收记录',
    );
    if (deleted && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final current = _findCurrent();
    final site = ref.watch(siteControllerProvider);
    final isFamily =
        ref.watch(projectControllerProvider).activeProject?.isFamilyMember ??
        false;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('验收详情'),
        actions: current == null || !isFamily
            ? null
            : [
                IconButton(
                  tooltip: '编辑验收',
                  onPressed: () => _edit(current, site.stages),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: '删除验收',
                  onPressed: () => _delete(current),
                  icon: Icon(Icons.delete_outline, color: cs.error),
                ),
              ],
      ),
      body: current == null
          ? const Center(child: Text('未找到该验收记录或已删除'))
          : SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      _InspectionSummaryCard(inspection: current),
                      const SizedBox(height: 16),
                      _InspectionDetailCard(inspection: current),
                      if (current.evidence != null &&
                          current.evidence!.hasVisibleContent) ...[
                        const SizedBox(height: 16),
                        SiteEvidencePreview(
                          label: '现场记录',
                          evidence: current.evidence!,
                        ),
                      ],
                      if (isFamily && current.result == 'fail') ...[
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () => openIssueFormPage(
                                context,
                                stages: site.stages,
                                fromInspection: current,
                              ),
                              icon: const Icon(Icons.report_problem_outlined),
                              label: const Text('转整改'),
                            ),
                          ],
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

class _InspectionSummaryCard extends StatelessWidget {
  const _InspectionSummaryCard({required this.inspection});

  final SiteInspection inspection;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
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
                    inspection.title,
                    style: tt.titleMedium,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Chip(
                  label: Text(inspectionResultLabel(inspection.result)),
                  backgroundColor: inspection.result == 'fail'
                      ? cs.errorContainer
                      : (inspection.result == 'pass'
                            ? cs.primaryContainer
                            : null),
                ),
              ],
            ),
            if (inspection.isReinspection) ...[
              const SizedBox(height: 8),
              const Chip(label: Text('复验记录')),
            ],
          ],
        ),
      ),
    );
  }
}

class _InspectionDetailCard extends StatelessWidget {
  const _InspectionDetailCard({required this.inspection});

  final SiteInspection inspection;

  @override
  Widget build(BuildContext context) {
    final locationParts = <String>[
      if (inspection.roomName.trim().isNotEmpty) inspection.roomName.trim(),
      if (inspection.wallLabel.trim().isNotEmpty) inspection.wallLabel.trim(),
    ];
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _InspectionInfoRow(
              label: '施工阶段',
              value: inspection.stageName.trim().isEmpty
                  ? '未填写'
                  : inspection.stageName.trim(),
            ),
            _InspectionInfoRow(
              label: '位置',
              value: locationParts.isEmpty ? '未填写' : locationParts.join(' · '),
            ),
            _InspectionInfoRow(
              label: '记录人',
              value: inspection.authorName.trim().isEmpty
                  ? '未记录'
                  : inspection.authorName.trim(),
            ),
            _InspectionInfoRow(
              label: '记录时间',
              value: formatLocalDateTimeFull(inspection.created),
            ),
            _InspectionInfoRow(
              label: '说明',
              value: inspection.notes.trim().isEmpty
                  ? '无'
                  : inspection.notes.trim(),
            ),
          ],
        ),
      ),
    );
  }
}

class _InspectionInfoRow extends StatelessWidget {
  const _InspectionInfoRow({required this.label, required this.value});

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
            width: 76,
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
