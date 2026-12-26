import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/records/record_detail_view.dart';
import 'package:renojot/features/records/records_page.dart';
import 'package:renojot/features/site/inspection_detail_page.dart';
import 'package:renojot/features/site/issue_detail_page.dart';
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

    final openTaskCount = stageTasks.where((t) => !t.isDone).length;
    final unresolvedIssueCount = stageIssues
        .where((i) => i.isUnresolved)
        .length;
    final statusColor =
        current.status == 'done' || current.status == 'in_progress'
        ? cs.primary
        : cs.onSurfaceVariant;

    return Scaffold(
      appBar: AppBar(
        title: Text(current.name),
        actions: [
          if (isFamily) ...[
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      stageStatusLabel(current.status),
                      style: tt.labelLarge?.copyWith(color: statusColor),
                    ),
                    Icon(Icons.arrow_drop_down, size: 18, color: statusColor),
                  ],
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: '添加内容',
              icon: const Icon(Icons.add),
              onSelected: (v) {
                if (v == 'task') {
                  openTaskFormPage(
                    context,
                    stages: site.stages,
                    initialStageName: current.name,
                  );
                } else if (v == 'inspection') {
                  openInspectionFormPage(
                    context,
                    stages: site.stages,
                    initialStageName: current.name,
                  );
                } else if (v == 'issue') {
                  openIssueFormPage(
                    context,
                    stages: site.stages,
                    initialStageName: current.name,
                  );
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'task', child: Text('新增待办')),
                PopupMenuItem(value: 'inspection', child: Text('新增验收')),
                PopupMenuItem(value: 'issue', child: Text('新增整改')),
              ],
            ),
          ],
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
                if (allEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: Text(
                        isFamily ? '暂无关联内容，点右上角 + 添加' : '暂无关联内容',
                        style: tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else ...[
                  // 极简汇总行（仅在有多类信息时显示）
                  if ([
                        stageTasks.isNotEmpty,
                        stageRecords.isNotEmpty,
                        stageInspections.isNotEmpty,
                        stageIssues.isNotEmpty,
                      ].where((b) => b).length >=
                      2) ...[
                    Text(
                      [
                        if (stageTasks.isNotEmpty)
                          '待办 $openTaskCount/${stageTasks.length}',
                        if (stageRecords.isNotEmpty)
                          '记录 ${stageRecords.length}',
                        if (stageInspections.isNotEmpty)
                          '验收 ${stageInspections.length}',
                        if (stageIssues.isNotEmpty)
                          unresolvedIssueCount > 0
                              ? '待整改 $unresolvedIssueCount'
                              : '整改 ${stageIssues.length}',
                      ].join(' · '),
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (stageTasks.isNotEmpty) ...[
                    _SectionHeader(
                      title: '待办',
                      count: stageTasks.length,
                      onAdd: isFamily
                          ? () => openTaskFormPage(
                              context,
                              stages: site.stages,
                              initialStageName: current.name,
                            )
                          : null,
                      addTooltip: '新增待办',
                    ),
                    const SizedBox(height: 6),
                    Card.outlined(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < stageTasks.length; i++) ...[
                            if (i > 0)
                              const Divider(
                                height: 1,
                                indent: 52,
                                endIndent: 16,
                              ),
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
                  if (stageInspections.isNotEmpty) ...[
                    _SectionHeader(
                      title: '验收',
                      count: stageInspections.length,
                      onAdd: isFamily
                          ? () => openInspectionFormPage(
                              context,
                              stages: site.stages,
                              initialStageName: current.name,
                            )
                          : null,
                      addTooltip: '新增验收',
                    ),
                    const SizedBox(height: 6),
                    Card.outlined(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < stageInspections.length; i++) ...[
                            if (i > 0)
                              const Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                              ),
                            ListTile(
                              onTap: () => openInspectionDetailPage(
                                context,
                                stageInspections[i],
                              ),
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
                                inspectionResultLabel(
                                  stageInspections[i].result,
                                ),
                                style: tt.labelMedium?.copyWith(
                                  color: stageInspections[i].result == 'pass'
                                      ? cs.primary
                                      : stageInspections[i].result == 'fail'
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
                    _SectionHeader(
                      title: '整改',
                      count: stageIssues.length,
                      onAdd: isFamily
                          ? () => openIssueFormPage(
                              context,
                              stages: site.stages,
                              initialStageName: current.name,
                            )
                          : null,
                      addTooltip: '新增整改',
                    ),
                    const SizedBox(height: 6),
                    Card.outlined(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < stageIssues.length; i++) ...[
                            if (i > 0)
                              const Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                              ),
                            ListTile(
                              onTap: () =>
                                  openIssueDetailPage(context, stageIssues[i]),
                              title: Text(stageIssues[i].title),
                              subtitle:
                                  [
                                    if (stageIssues[i].roomName.isNotEmpty)
                                      stageIssues[i].roomName,
                                    if (stageIssues[i].assigneeName.isNotEmpty)
                                      stageIssues[i].assigneeName,
                                    if (stageIssues[i].dueDate.isNotEmpty)
                                      '期限 ${stageIssues[i].dueDate}',
                                  ].isNotEmpty
                                  ? Text(
                                      [
                                        if (stageIssues[i].roomName.isNotEmpty)
                                          stageIssues[i].roomName,
                                        if (stageIssues[i]
                                            .assigneeName
                                            .isNotEmpty)
                                          stageIssues[i].assigneeName,
                                        if (stageIssues[i].dueDate.isNotEmpty)
                                          '期限 ${stageIssues[i].dueDate}',
                                      ].join(' · '),
                                    )
                                  : null,
                              trailing: Text(
                                issueStatusLabel(stageIssues[i].status),
                                style: tt.labelMedium?.copyWith(
                                  color: stageIssues[i].isUnresolved
                                      ? cs.error
                                      : cs.primary,
                                ),
                              ),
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
                  ],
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
  const _SectionHeader({
    required this.title,
    required this.count,
    this.onAdd,
    this.addTooltip,
  });

  final String title;
  final int count;
  final VoidCallback? onAdd;
  final String? addTooltip;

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
        const Spacer(),
        if (onAdd != null)
          IconButton(
            tooltip: addTooltip ?? '添加',
            visualDensity: VisualDensity.compact,
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 20),
          ),
      ],
    );
  }
}
