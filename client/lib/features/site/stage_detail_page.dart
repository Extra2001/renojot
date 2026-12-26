import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/records/record_detail_view.dart';
import 'package:renojot/features/records/records_page.dart';
import 'package:renojot/features/site/site_controller.dart';
import 'package:renojot/features/site/site_form_pages.dart';

Future<void> openStageDetailPage(BuildContext context, SiteStage stage) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(builder: (_) => StageDetailPage(stageId: stage.id)),
  );
}

class StageDetailPage extends ConsumerWidget {
  const StageDetailPage({super.key, required this.stageId});

  final String stageId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final site = ref.watch(siteControllerProvider);
    final records = ref.watch(recordControllerProvider).records;
    final activeProject = ref.watch(projectControllerProvider).activeProject;
    final isFamily = activeProject?.isFamilyMember ?? false;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    SiteStage? stage;
    for (final s in site.stages) {
      if (s.id == stageId) {
        stage = s;
        break;
      }
    }

    if (stage == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('阶段详情')),
        body: const Center(child: Text('未找到该施工阶段')),
      );
    }

    final current = stage;
    final stageRecords = records
        .where((r) => r.stageName == current.name)
        .toList(growable: false);
    final stageTasks = site.tasks
        .where((t) => t.stageName == current.name)
        .toList(growable: false);
    final stageInspections = site.inspections
        .where((i) => i.stageName == current.name)
        .toList(growable: false);
    final stageIssues = site.issues
        .where((i) => i.stageName == current.name)
        .toList(growable: false);
    final allEmpty =
        stageRecords.isEmpty &&
        stageTasks.isEmpty &&
        stageInspections.isEmpty &&
        stageIssues.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(current.name),
        actions: [
          if (isFamily)
            PopupMenuButton<String>(
              tooltip: '切换阶段状态',
              onSelected: (status) => ref
                  .read(siteControllerProvider.notifier)
                  .updateStageStatus(current.id, status),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'pending', child: Text('待开始')),
                PopupMenuItem(value: 'in_progress', child: Text('进行中')),
                PopupMenuItem(value: 'done', child: Text('已完成')),
                PopupMenuItem(value: 'skipped', child: Text('已跳过')),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      stageStatusLabel(current.status),
                      style: tt.labelLarge?.copyWith(color: cs.primary),
                    ),
                    Icon(Icons.arrow_drop_down, size: 18, color: cs.primary),
                  ],
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                if (isFamily) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => openTaskFormPage(
                          context,
                          stages: site.stages,
                          initialStageName: current.name,
                        ),
                        icon: const Icon(Icons.add_task, size: 18),
                        label: const Text('加待办'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => openAddInspectionPage(
                          context,
                          stages: site.stages,
                          initialStageName: current.name,
                        ),
                        icon: const Icon(Icons.fact_check_outlined, size: 18),
                        label: const Text('加验收'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => openAddIssuePage(
                          context,
                          stages: site.stages,
                          initialStageName: current.name,
                        ),
                        icon: const Icon(
                          Icons.report_problem_outlined,
                          size: 18,
                        ),
                        label: const Text('加整改'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                if (allEmpty)
                  Card.outlined(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        '暂无关联内容',
                        style: tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                if (stageTasks.isNotEmpty) ...[
                  _SectionHeader(title: '待办', count: stageTasks.length),
                  const SizedBox(height: 8),
                  Card.outlined(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < stageTasks.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, indent: 52, endIndent: 16),
                          CheckboxListTile(
                            value: stageTasks[i].isDone,
                            onChanged: isFamily
                                ? (_) => ref
                                      .read(siteControllerProvider.notifier)
                                      .toggleTask(stageTasks[i])
                                : null,
                            title: Text(
                              stageTasks[i].title,
                              style: stageTasks[i].isDone
                                  ? TextStyle(
                                      decoration: TextDecoration.lineThrough,
                                      color: cs.onSurfaceVariant,
                                    )
                                  : null,
                            ),
                            subtitle: stageTasks[i].dueDate.isNotEmpty
                                ? Text('截止 ${stageTasks[i].dueDate}')
                                : null,
                            secondary: isFamily
                                ? IconButton(
                                    tooltip: '编辑待办',
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 20,
                                    ),
                                    onPressed: () => openTaskFormPage(
                                      context,
                                      stages: site.stages,
                                      editing: stageTasks[i],
                                    ),
                                  )
                                : null,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                if (stageRecords.isNotEmpty) ...[
                  _SectionHeader(title: '现场记录', count: stageRecords.length),
                  const SizedBox(height: 8),
                  for (final rec in stageRecords)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: RecordSummaryCard(
                        record: rec,
                        onTap: () {
                          ref
                              .read(recordControllerProvider.notifier)
                              .selectRecord(rec.id);
                          Navigator.of(context, rootNavigator: true).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  RecordDetailPage(recordId: rec.id),
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 8),
                ],
                if (stageInspections.isNotEmpty) ...[
                  _SectionHeader(title: '验收', count: stageInspections.length),
                  const SizedBox(height: 8),
                  Card.outlined(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < stageInspections.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, indent: 16, endIndent: 16),
                          ListTile(
                            title: Text(stageInspections[i].title),
                            subtitle: Text(
                              [
                                if (stageInspections[i].roomName.isNotEmpty)
                                  stageInspections[i].roomName,
                                formatLocalDateTime(
                                  stageInspections[i].created,
                                ),
                              ].join(' · '),
                            ),
                            trailing: Text(
                              inspectionResultLabel(stageInspections[i].result),
                              style: tt.labelMedium?.copyWith(
                                color: stageInspections[i].result == 'fail'
                                    ? cs.error
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                if (stageIssues.isNotEmpty) ...[
                  _SectionHeader(title: '整改', count: stageIssues.length),
                  const SizedBox(height: 8),
                  Card.outlined(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < stageIssues.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, indent: 16, endIndent: 16),
                          ListTile(
                            title: Text(stageIssues[i].title),
                            subtitle: stageIssues[i].assigneeName.isNotEmpty
                                ? Text(stageIssues[i].assigneeName)
                                : null,
                            trailing: Text(
                              issueStatusLabel(stageIssues[i].status),
                              style: tt.labelMedium?.copyWith(
                                color: stageIssues[i].isUnresolved
                                    ? cs.error
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ],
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

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Row(
      children: [
        Text(title, style: tt.titleMedium),
        const SizedBox(width: 8),
        Text(
          '$count',
          style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}
