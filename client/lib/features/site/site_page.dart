import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/site/site_controller.dart';

class SitePage extends ConsumerStatefulWidget {
  const SitePage({super.key, this.initialTab = 0});

  final int initialTab; // 0=阶段与待办, 1=验收记录, 2=整改与复验

  @override
  ConsumerState<SitePage> createState() => _SitePageState();
}

class _SitePageState extends ConsumerState<SitePage> {
  late int _tabIndex;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, 2);
  }

  Future<void> _exportStageReport() async {
    try {
      final csv = await ref
          .read(siteControllerProvider.notifier)
          .exportStageReportCsv();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('阶段施工报告（CSV）'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: SelectableText(
                csv,
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: csv));
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('已复制阶段施工报告 CSV')),
                  );
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('复制 CSV'),
            ),
          ],
        ),
      );
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeProject = ref.watch(projectControllerProvider).activeProject;
    final site = ref.watch(siteControllerProvider);
    final isFamily = activeProject?.isFamilyMember ?? false;
    final isCollaborator = activeProject?.isCollaborator ?? false;
    final currentUserId = ref.watch(authControllerProvider).user?.id ?? '';
    final isNarrow = MediaQuery.sizeOf(context).width < 600;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isNarrow || activeProject == null
              ? '施工与验收'
              : '施工与验收 · ${activeProject.name}',
        ),
        actions: [
          IconButton(
            tooltip: '导出阶段施工报告',
            onPressed: _exportStageReport,
            icon: const Icon(Icons.download_outlined),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: () =>
                ref.read(siteControllerProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(siteControllerProvider.notifier).refresh(),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
              children: [
                SegmentedButton<int>(
                  showSelectedIcon: !isNarrow,
                  segments: isNarrow
                      ? [
                          const ButtonSegment(
                            value: 0,
                            label: Text('阶段'),
                            tooltip: '阶段与待办',
                          ),
                          const ButtonSegment(
                            value: 1,
                            label: Text('验收'),
                            tooltip: '验收记录',
                          ),
                          ButtonSegment(
                            value: 2,
                            label: Text(
                              site.unresolvedIssueCount > 0
                                  ? '整改 ${site.unresolvedIssueCount}'
                                  : '整改',
                            ),
                            tooltip: '整改与复验',
                          ),
                        ]
                      : [
                          const ButtonSegment(
                            value: 0,
                            label: Text('阶段与待办'),
                            icon: Icon(Icons.checklist_outlined),
                          ),
                          const ButtonSegment(
                            value: 1,
                            label: Text('验收记录'),
                            icon: Icon(Icons.fact_check_outlined),
                          ),
                          ButtonSegment(
                            value: 2,
                            label: Text(
                              site.unresolvedIssueCount > 0
                                  ? '整改复验（${site.unresolvedIssueCount}）'
                                  : '整改复验',
                            ),
                            icon: const Icon(Icons.build_circle_outlined),
                          ),
                        ],
                  selected: {_tabIndex},
                  onSelectionChanged: (v) =>
                      setState(() => _tabIndex = v.first),
                ),
                const SizedBox(height: 16),
                if (site.errorMessage != null) ...[
                  Card.outlined(
                    child: ListTile(
                      leading: Icon(
                        Icons.error_outline,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      title: Text(site.errorMessage!),
                      trailing: TextButton(
                        onPressed: () =>
                            ref.read(siteControllerProvider.notifier).refresh(),
                        child: const Text('重试'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (site.isLoading &&
                    site.stages.isEmpty &&
                    site.tasks.isEmpty &&
                    site.inspections.isEmpty &&
                    site.issues.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_tabIndex == 0)
                  _StagesAndTasksTab(site: site, isFamily: isFamily)
                else if (_tabIndex == 1)
                  _InspectionsTab(site: site, isFamily: isFamily)
                else
                  _IssuesTab(
                    site: site,
                    isFamily: isFamily,
                    isCollaborator: isCollaborator,
                    currentUserId: currentUserId,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _confirmAndDelete(
  BuildContext context, {
  required String title,
  required String content,
  required Future<void> Function() onDelete,
  required String doneMessage,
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
  if (ok != true || !context.mounted) return;
  try {
    await onDelete();
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(doneMessage)));
    }
  } on AppError catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

class _StagesAndTasksTab extends ConsumerWidget {
  const _StagesAndTasksTab({required this.site, required this.isFamily});

  final SiteState site;
  final bool isFamily;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('施工阶段', style: tt.titleMedium)),
            if (isFamily)
              IconButton.filledTonal(
                tooltip: '新增阶段',
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const _AddStageDialog(),
                ),
                icon: const Icon(Icons.add),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (site.stages.isEmpty)
          Card.outlined(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    isFamily ? '暂无施工阶段，可加载常用 8 阶段或手动新增。' : '暂未配置公开的施工阶段。',
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  if (isFamily)
                    TextButton.icon(
                      onPressed: () async {
                        try {
                          await ref
                              .read(siteControllerProvider.notifier)
                              .initDefaultStages();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已加载常用 8 个施工阶段')),
                            );
                          }
                        } on AppError catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(
                              context,
                            ).showSnackBar(SnackBar(content: Text(e.message)));
                          }
                        }
                      },
                      icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                      label: const Text('加载常用 8 阶段'),
                    ),
                ],
              ),
            ),
          )
        else
          Card.outlined(
            child: Column(
              children: [
                for (int i = 0; i < site.stages.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    leading: CircleAvatar(
                      radius: 14,
                      child: Text('${i + 1}', style: tt.labelSmall),
                    ),
                    title: Text(site.stages[i].name),
                    subtitle: isFamily
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: PopupMenuButton<String>(
                              tooltip: '切换阶段状态',
                              onSelected: (status) => ref
                                  .read(siteControllerProvider.notifier)
                                  .updateStageStatus(site.stages[i].id, status),
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'pending',
                                  child: Text('待开始'),
                                ),
                                PopupMenuItem(
                                  value: 'in_progress',
                                  child: Text('进行中'),
                                ),
                                PopupMenuItem(
                                  value: 'done',
                                  child: Text('已完成'),
                                ),
                                PopupMenuItem(
                                  value: 'skipped',
                                  child: Text('已跳过'),
                                ),
                              ],
                              child: Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  stageStatusLabel(site.stages[i].status),
                                ),
                                avatar: const Icon(
                                  Icons.arrow_drop_down,
                                  size: 18,
                                ),
                              ),
                            ),
                          )
                        : Text(stageStatusLabel(site.stages[i].status)),
                    trailing: isFamily
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: '编辑阶段',
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (_) =>
                                      _EditStageDialog(stage: site.stages[i]),
                                ),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              IconButton(
                                tooltip: '删除阶段',
                                onPressed: () => ref
                                    .read(siteControllerProvider.notifier)
                                    .deleteStage(site.stages[i].id),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          )
                        : null,
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(child: Text('施工与前置待办', style: tt.titleMedium)),
            if (isFamily)
              IconButton.filledTonal(
                tooltip: '新增待办',
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _AddTaskDialog(stages: site.stages),
                ),
                icon: const Icon(Icons.add_task),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (site.tasks.isEmpty)
          Card.outlined(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '暂无待办，例如「水电前确认洗烘尺寸与电位」。',
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          )
        else
          Card.outlined(
            child: Column(
              children: [
                for (int i = 0; i < site.tasks.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    leading: Checkbox(
                      value: site.tasks[i].isDone,
                      semanticLabel: site.tasks[i].title,
                      onChanged: isFamily
                          ? (_) => ref
                                .read(siteControllerProvider.notifier)
                                .toggleTask(site.tasks[i])
                          : null,
                    ),
                    title: Text(
                      site.tasks[i].title,
                      style: site.tasks[i].isDone
                          ? TextStyle(
                              decoration: TextDecoration.lineThrough,
                              color: cs.onSurfaceVariant,
                            )
                          : null,
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            if (site.tasks[i].stageName.isNotEmpty)
                              site.tasks[i].stageName,
                            if (site.tasks[i].dueDate.isNotEmpty)
                              '截止 ${site.tasks[i].dueDate}',
                            site.tasks[i].visibility == 'shared'
                                ? '施工方与访客可见'
                                : '仅家庭可见',
                          ].join(' · '),
                        ),
                        if (site.tasks[i].notes.isNotEmpty)
                          Text('备注：${site.tasks[i].notes}'),
                      ],
                    ),
                    trailing: isFamily
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: '编辑待办',
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (_) => _EditTaskDialog(
                                    task: site.tasks[i],
                                    stages: site.stages,
                                  ),
                                ),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              IconButton(
                                tooltip: '删除待办',
                                onPressed: () => _confirmAndDelete(
                                  context,
                                  title: '删除这条待办？',
                                  content: '将删除「${site.tasks[i].title}」，不可恢复。',
                                  onDelete: () => ref
                                      .read(siteControllerProvider.notifier)
                                      .deleteTask(site.tasks[i].id),
                                  doneMessage: '已删除待办',
                                ),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          )
                        : null,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _InspectionsTab extends ConsumerWidget {
  const _InspectionsTab({required this.site, required this.isFamily});

  final SiteState site;
  final bool isFamily;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('节点验收记录', style: tt.titleMedium)),
            if (isFamily)
              IconButton.filledTonal(
                tooltip: '新增验收',
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _AddInspectionDialog(stages: site.stages),
                ),
                icon: const Icon(Icons.add),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (site.inspections.isEmpty)
          Card.outlined(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '暂无验收记录，关键节点可拍照留存。',
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          )
        else
          for (final ins in site.inspections)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card.outlined(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(ins.title, style: tt.titleSmall),
                          Chip(
                            label: Text(inspectionResultLabel(ins.result)),
                            backgroundColor: ins.result == 'fail'
                                ? cs.errorContainer
                                : (ins.result == 'pass'
                                      ? cs.primaryContainer
                                      : null),
                          ),
                          if (ins.isReinspection) const Chip(label: Text('复验')),
                          if (isFamily && ins.result == 'fail')
                            IconButton(
                              tooltip: '转整改事项',
                              onPressed: () => showDialog<void>(
                                context: context,
                                builder: (_) => _AddIssueDialog(
                                  fromInspection: ins,
                                  stages: site.stages,
                                ),
                              ),
                              icon: Icon(
                                Icons.report_problem_outlined,
                                color: cs.error,
                              ),
                            ),
                          if (isFamily)
                            IconButton(
                              tooltip: '删除验收',
                              onPressed: () => _confirmAndDelete(
                                context,
                                title: '删除这条验收记录？',
                                content: '将删除「${ins.title}」，不可恢复。',
                                onDelete: () => ref
                                    .read(siteControllerProvider.notifier)
                                    .deleteInspection(ins.id),
                                doneMessage: '已删除验收记录',
                              ),
                              icon: const Icon(Icons.delete_outline),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        [
                          if (ins.stageName.isNotEmpty) ins.stageName,
                          if (ins.roomName.isNotEmpty) ins.roomName,
                          if (ins.wallLabel.isNotEmpty) ins.wallLabel,
                          ins.authorName,
                          formatLocalDateTime(ins.created),
                        ].join(' · '),
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      if (ins.notes.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(ins.notes, style: tt.bodyMedium),
                      ],
                      if (ins.evidence != null) ...[
                        const SizedBox(height: 10),
                        _EvidencePreview(
                          label: '验收留证',
                          evidence: ins.evidence!,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _IssuesTab extends ConsumerWidget {
  const _IssuesTab({
    required this.site,
    required this.isFamily,
    required this.isCollaborator,
    required this.currentUserId,
  });

  final SiteState site;
  final bool isFamily;
  final bool isCollaborator;
  final String currentUserId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '整改与复验（未解决 ${site.unresolvedIssueCount} 项）',
                style: tt.titleMedium,
              ),
            ),
            if (isFamily)
              IconButton.filledTonal(
                tooltip: '新增整改',
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _AddIssueDialog(stages: site.stages),
                ),
                icon: const Icon(Icons.add),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (site.issues.isEmpty)
          Card.outlined(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '暂无整改事项，验收不通过可一键转整改。',
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          )
        else
          for (final issue in site.issues)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card.outlined(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(issue.title, style: tt.titleSmall),
                          Chip(
                            label: Text(issueStatusLabel(issue.status)),
                            backgroundColor: issue.isUnresolved
                                ? cs.errorContainer
                                : cs.primaryContainer,
                          ),
                          if (isFamily)
                            IconButton(
                              tooltip: '删除整改事项',
                              onPressed: () => _confirmAndDelete(
                                context,
                                title: '删除这条整改事项？',
                                content: '将删除「${issue.title}」，不可恢复。',
                                onDelete: () => ref
                                    .read(siteControllerProvider.notifier)
                                    .deleteIssue(issue.id),
                                doneMessage: '已删除整改事项',
                              ),
                              icon: const Icon(Icons.delete_outline),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        [
                          if (issue.stageName.isNotEmpty) issue.stageName,
                          if (issue.roomName.isNotEmpty) issue.roomName,
                          if (issue.wallLabel.isNotEmpty) issue.wallLabel,
                          if (issue.assigneeName.isNotEmpty)
                            '负责人：${issue.assigneeName}',
                          if (issue.dueDate.isNotEmpty) '期限：${issue.dueDate}',
                        ].join(' · '),
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      if (issue.description.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(issue.description, style: tt.bodyMedium),
                      ],
                      if (issue.beforeEvidence != null) ...[
                        const SizedBox(height: 10),
                        _EvidencePreview(
                          label: '整改前证据',
                          evidence: issue.beforeEvidence!,
                        ),
                      ],
                      if (issue.afterEvidence != null) ...[
                        const SizedBox(height: 10),
                        _EvidencePreview(
                          label: '整改后证据',
                          evidence: issue.afterEvidence!,
                        ),
                      ],
                      if (issue.feedbackNote.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text('整改反馈：${issue.feedbackNote}', style: tt.bodySmall),
                      ],
                      if (issue.reinspectionNote.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '复验说明：${issue.reinspectionNote}',
                          style: tt.bodySmall?.copyWith(color: cs.primary),
                        ),
                      ],
                      if (issue.history.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          '处理轨迹',
                          style: tt.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        for (final h in issue.history)
                          Text(
                            '· ${h.actorName}（${_historyActionLabel(h.action)}）${h.note.isNotEmpty ? '：${h.note}' : ''}',
                            style: tt.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                      if (isFamily ||
                          (isCollaborator &&
                              issue.assigneeId == currentUserId &&
                              issue.isUnresolved)) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 0,
                          runSpacing: 0,
                          children: [
                            IconButton(
                              tooltip: '提交整改反馈',
                              onPressed: () => showDialog<void>(
                                context: context,
                                builder: (_) => _SubmitFixDialog(issue: issue),
                              ),
                              icon: const Icon(Icons.upload_outlined),
                            ),
                            if (isFamily && issue.isUnresolved) ...[
                              IconButton.filledTonal(
                                tooltip: '复验通过',
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (_) => _ReinspectDialog(
                                    issue: issue,
                                    action: 'verify_pass',
                                    title: '复验通过',
                                  ),
                                ),
                                icon: const Icon(Icons.check_circle_outline),
                              ),
                              IconButton(
                                tooltip: '退回重改',
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (_) => _ReinspectDialog(
                                    issue: issue,
                                    action: 'verify_fail',
                                    title: '退回重改',
                                  ),
                                ),
                                icon: const Icon(Icons.replay),
                              ),
                              IconButton(
                                tooltip: '带遗留项交付',
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (_) => _ReinspectDialog(
                                    issue: issue,
                                    action: 'accept_with_defect',
                                    title: '带遗留项交付',
                                  ),
                                ),
                                icon: const Icon(Icons.done_all),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

String _historyActionLabel(String action) {
  switch (action) {
    case 'created':
      return '发起整改';
    case 'submit_fix':
      return '提交整改';
    case 'verify_pass':
      return '复验通过';
    case 'verify_fail':
    case 'reopen':
      return '退回重改';
    case 'accept_with_defect':
      return '带遗留项交付';
    default:
      return action;
  }
}

class _EvidencePreview extends ConsumerWidget {
  const _EvidencePreview({required this.label, required this.evidence});

  final String label;
  final EvidenceRecordSummary evidence;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final recCtrl = ref.read(recordControllerProvider.notifier);
    ref.watch(recordControllerProvider.select((s) => s.fileToken));
    final images = evidence.attachments
        .where((a) => a.isImage)
        .take(4)
        .toList();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label · ${evidence.authorName} · ${formatLocalDateTime(evidence.created)}',
            style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          if (evidence.content.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(evidence.content, style: tt.bodySmall),
          ],
          if (images.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final att in images)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 64,
                      height: 64,
                      color: cs.surfaceContainerHighest,
                      child: () {
                        final url = recCtrl.buildFileUrl(att, thumb: '320x320');
                        if (url == null) {
                          return const Icon(Icons.image_outlined);
                        }
                        return Image.network(
                          url,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.broken_image_outlined),
                        );
                      }(),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AddStageDialog extends ConsumerStatefulWidget {
  const _AddStageDialog();

  @override
  ConsumerState<_AddStageDialog> createState() => _AddStageDialogState();
}

class _AddStageDialogState extends ConsumerState<_AddStageDialog> {
  final _nameCtrl = TextEditingController();
  bool _saving = false;
  String? _err;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _err = '请输入阶段名称');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref.read(siteControllerProvider.notifier).createStage(name);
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
      title: const Text('新增施工阶段'),
      content: TextField(
        controller: _nameCtrl,
        autofocus: true,
        decoration: InputDecoration(
          labelText: '阶段名称',
          hintText: '例如：防水闭水、全屋定制',
          border: const OutlineInputBorder(),
          errorText: _err,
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

class _EditStageDialog extends ConsumerStatefulWidget {
  const _EditStageDialog({required this.stage});

  final SiteStage stage;

  @override
  ConsumerState<_EditStageDialog> createState() => _EditStageDialogState();
}

class _EditStageDialogState extends ConsumerState<_EditStageDialog> {
  late final TextEditingController _nameCtrl;
  bool _saving = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.stage.name);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _err = '请输入阶段名称');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref
          .read(siteControllerProvider.notifier)
          .renameStage(widget.stage.id, name);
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
      title: const Text('编辑施工阶段'),
      content: TextField(
        controller: _nameCtrl,
        autofocus: true,
        decoration: InputDecoration(
          labelText: '阶段名称',
          border: const OutlineInputBorder(),
          errorText: _err,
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

class _EditTaskDialog extends ConsumerStatefulWidget {
  const _EditTaskDialog({required this.task, required this.stages});

  final SiteTask task;
  final List<SiteStage> stages;

  @override
  ConsumerState<_EditTaskDialog> createState() => _EditTaskDialogState();
}

class _EditTaskDialogState extends ConsumerState<_EditTaskDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _dueCtrl;
  late final TextEditingController _notesCtrl;
  late String _stageName;
  late int _priority;
  late bool _shared;
  bool _saving = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    final task = widget.task;
    _titleCtrl = TextEditingController(text: task.title);
    _dueCtrl = TextEditingController(text: task.dueDate);
    _notesCtrl = TextEditingController(text: task.notes);
    _stageName = task.stageName;
    _priority = task.priority.clamp(1, 3);
    _shared = task.visibility == 'shared';
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _dueCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _err = '请输入待办标题');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref
          .read(siteControllerProvider.notifier)
          .updateTask(
            taskId: widget.task.id,
            title: title,
            stageName: _stageName,
            dueDate: _dueCtrl.text.trim(),
            priority: _priority,
            visibility: _shared ? 'shared' : 'family',
            notes: _notesCtrl.text.trim(),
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
    final stageNames = [for (final s in widget.stages) s.name];
    if (_stageName.isNotEmpty && !stageNames.contains(_stageName)) {
      stageNames.add(_stageName);
    }
    return AlertDialog(
      title: const Text('编辑待办'),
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
                decoration: InputDecoration(
                  labelText: '待办事项',
                  border: const OutlineInputBorder(),
                  errorText: _err,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _stageName,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '所属阶段（选填）',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('不限阶段')),
                  for (final name in stageNames)
                    DropdownMenuItem(value: name, child: Text(name)),
                ],
                onChanged: (v) => setState(() => _stageName = v ?? ''),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _priority,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '优先级',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('紧急')),
                  DropdownMenuItem(value: 2, child: Text('优先')),
                  DropdownMenuItem(value: 3, child: Text('普通')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _priority = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _dueCtrl,
                decoration: const InputDecoration(
                  labelText: '期望日期（选填）',
                  hintText: '例如：2026-12-28',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '备注（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _shared,
                onChanged: (v) => setState(() => _shared = v),
                title: const Text('施工方与访客可见'),
              ),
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

class _AddTaskDialog extends ConsumerStatefulWidget {
  const _AddTaskDialog({required this.stages});
  final List<SiteStage> stages;

  @override
  ConsumerState<_AddTaskDialog> createState() => _AddTaskDialogState();
}

class _AddTaskDialogState extends ConsumerState<_AddTaskDialog> {
  final _titleCtrl = TextEditingController();
  final _dueCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _stageName = '';
  int _priority = 2;
  bool _shared = true;
  bool _saving = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    if (widget.stages.isNotEmpty) {
      _stageName = widget.stages.first.name;
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _dueCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _err = '请输入待办标题');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref
          .read(siteControllerProvider.notifier)
          .createTask(
            title: title,
            stageName: _stageName,
            dueDate: _dueCtrl.text.trim(),
            priority: _priority,
            visibility: _shared ? 'shared' : 'family',
            notes: _notesCtrl.text.trim(),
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
      title: const Text('新增施工待办'),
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
                decoration: InputDecoration(
                  labelText: '待办事项',
                  hintText: '例如：水电前确认冰箱预留宽度与插座位置',
                  border: const OutlineInputBorder(),
                  errorText: _err,
                ),
              ),
              const SizedBox(height: 12),
              if (widget.stages.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: widget.stages.any((s) => s.name == _stageName)
                      ? _stageName
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '所属阶段（选填）',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('不限阶段')),
                    for (final s in widget.stages)
                      DropdownMenuItem(value: s.name, child: Text(s.name)),
                  ],
                  onChanged: (v) => setState(() => _stageName = v ?? ''),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _priority,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '优先级',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('紧急')),
                  DropdownMenuItem(value: 2, child: Text('优先')),
                  DropdownMenuItem(value: 3, child: Text('普通')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _priority = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _dueCtrl,
                decoration: const InputDecoration(
                  labelText: '期望日期（选填）',
                  hintText: '例如：2026-12-28',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '备注（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _shared,
                onChanged: (v) => setState(() => _shared = v),
                title: const Text('施工方与访客可见'),
              ),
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

class _AddInspectionDialog extends ConsumerStatefulWidget {
  const _AddInspectionDialog({required this.stages});
  final List<SiteStage> stages;

  @override
  ConsumerState<_AddInspectionDialog> createState() =>
      _AddInspectionDialogState();
}

class _AddInspectionDialogState extends ConsumerState<_AddInspectionDialog> {
  final _titleCtrl = TextEditingController();
  final _roomCtrl = TextEditingController();
  final _wallCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _stageName = '';
  String _result = 'pending';
  String _recordId = '';
  bool _saving = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    if (widget.stages.isNotEmpty) {
      _stageName = widget.stages.first.name;
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _roomCtrl.dispose();
    _wallCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _err = '请输入验收项名称');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref
          .read(siteControllerProvider.notifier)
          .createInspection(
            stageName: _stageName,
            roomName: _roomCtrl.text.trim(),
            wallLabel: _wallCtrl.text.trim(),
            title: title,
            result: _result,
            recordId: _recordId,
            notes: _notesCtrl.text.trim(),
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
    final records = ref.read(recordControllerProvider).records;
    return AlertDialog(
      title: const Text('新增节点验收'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _titleCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: '验收项',
                  hintText: '例如：卫生间 48 小时闭水试验',
                  border: const OutlineInputBorder(),
                  errorText: _err,
                ),
              ),
              const SizedBox(height: 12),
              if (widget.stages.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: widget.stages.any((s) => s.name == _stageName)
                      ? _stageName
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '施工阶段',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('不限阶段')),
                    for (final s in widget.stages)
                      DropdownMenuItem(value: s.name, child: Text(s.name)),
                  ],
                  onChanged: (v) => setState(() => _stageName = v ?? ''),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _result,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '验收结论',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'pending', child: Text('待确认')),
                  DropdownMenuItem(value: 'pass', child: Text('通过')),
                  DropdownMenuItem(value: 'fail', child: Text('不通过')),
                  DropdownMenuItem(value: 'na', child: Text('不适用')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _result = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _roomCtrl,
                decoration: const InputDecoration(
                  labelText: '房间（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _wallCtrl,
                decoration: const InputDecoration(
                  labelText: '墙面（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              if (records.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: records.any((r) => r.id == _recordId)
                      ? _recordId
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '关联现场留证记录（选填）',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('暂不关联')),
                    for (final r in records.take(20))
                      DropdownMenuItem(
                        value: r.id,
                        child: Text(
                          r.content.isNotEmpty
                              ? r.content
                              : '现场照片（${r.attachments.length} 张）',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _recordId = v ?? ''),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _notesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '验收说明（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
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

class _AddIssueDialog extends ConsumerStatefulWidget {
  const _AddIssueDialog({required this.stages, this.fromInspection});
  final List<SiteStage> stages;
  final SiteInspection? fromInspection;

  @override
  ConsumerState<_AddIssueDialog> createState() => _AddIssueDialogState();
}

class _AddIssueDialogState extends ConsumerState<_AddIssueDialog> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _roomCtrl = TextEditingController();
  final _wallCtrl = TextEditingController();
  final _dueCtrl = TextEditingController();
  String _stageName = '';
  String _assigneeId = '';
  String _beforeRecordId = '';
  bool _saving = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    final ins = widget.fromInspection;
    if (ins != null) {
      _titleCtrl.text = '${ins.title} 整改';
      _stageName = ins.stageName;
      _roomCtrl.text = ins.roomName;
      _wallCtrl.text = ins.wallLabel;
      _beforeRecordId = ins.recordId;
    } else if (widget.stages.isNotEmpty) {
      _stageName = widget.stages.first.name;
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _roomCtrl.dispose();
    _wallCtrl.dispose();
    _dueCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _err = '请输入整改标题');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref
          .read(siteControllerProvider.notifier)
          .createIssue(
            inspectionId: widget.fromInspection?.id ?? '',
            stageName: _stageName,
            roomName: _roomCtrl.text.trim(),
            wallLabel: _wallCtrl.text.trim(),
            title: title,
            description: _descCtrl.text.trim(),
            assigneeId: _assigneeId,
            dueDate: _dueCtrl.text.trim(),
            beforeRecordId: _beforeRecordId,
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
    final members = ref.read(projectControllerProvider).members;
    final records = ref.read(recordControllerProvider).records;

    return AlertDialog(
      title: const Text('新增整改事项'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _titleCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: '整改事项',
                  hintText: '例如：主卧北墙冷热水管间距不足需返工',
                  border: const OutlineInputBorder(),
                  errorText: _err,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _descCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '问题描述（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _roomCtrl,
                decoration: const InputDecoration(
                  labelText: '房间（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _wallCtrl,
                decoration: const InputDecoration(
                  labelText: '墙面（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              if (members.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: members.any((m) => m.userId == _assigneeId)
                      ? _assigneeId
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '指派整改人（如工长）',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('暂不指派')),
                    for (final m in members)
                      DropdownMenuItem(
                        value: m.userId,
                        child: Text('${m.name}（${m.roleLabel}）'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _assigneeId = v ?? ''),
                ),
              if (records.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: records.any((r) => r.id == _beforeRecordId)
                      ? _beforeRecordId
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '整改前照片记录（选填）',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('暂不关联')),
                    for (final r in records.take(20))
                      DropdownMenuItem(
                        value: r.id,
                        child: Text(
                          r.content.isNotEmpty
                              ? r.content
                              : '现场照片（${r.attachments.length} 张）',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _beforeRecordId = v ?? ''),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _dueCtrl,
                decoration: const InputDecoration(
                  labelText: '期望完成日期（选填）',
                  hintText: '例如：2026-12-30',
                  border: OutlineInputBorder(),
                ),
              ),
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

class _SubmitFixDialog extends ConsumerStatefulWidget {
  const _SubmitFixDialog({required this.issue});
  final SiteIssue issue;

  @override
  ConsumerState<_SubmitFixDialog> createState() => _SubmitFixDialogState();
}

class _SubmitFixDialogState extends ConsumerState<_SubmitFixDialog> {
  final _noteCtrl = TextEditingController();
  String _afterRecordId = '';
  bool _saving = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _afterRecordId = widget.issue.afterRecordId;
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref
          .read(siteControllerProvider.notifier)
          .updateIssue(
            issueId: widget.issue.id,
            action: 'submit_fix',
            afterRecordId: _afterRecordId,
            feedbackNote: _noteCtrl.text.trim(),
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
    final records = ref.read(recordControllerProvider).records;
    return AlertDialog(
      title: const Text('提交整改反馈'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('整改后照片单独保存，不会覆盖整改前照片。'),
              const SizedBox(height: 12),
              if (records.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: records.any((r) => r.id == _afterRecordId)
                      ? _afterRecordId
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '选择整改后照片记录',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('暂不关联记录')),
                    for (final r in records.take(20))
                      DropdownMenuItem(
                        value: r.id,
                        child: Text(
                          r.content.isNotEmpty
                              ? r.content
                              : '现场照片（${r.attachments.length} 张）',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _afterRecordId = v ?? ''),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: '整改说明',
                  hintText: '例如：已调整管间距并重新打压',
                  border: const OutlineInputBorder(),
                  errorText: _err,
                ),
              ),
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
          child: const Text('提交待复验'),
        ),
      ],
    );
  }
}

class _ReinspectDialog extends ConsumerStatefulWidget {
  const _ReinspectDialog({
    required this.issue,
    required this.action,
    required this.title,
  });

  final SiteIssue issue;
  final String action;
  final String title;

  @override
  ConsumerState<_ReinspectDialog> createState() => _ReinspectDialogState();
}

class _ReinspectDialogState extends ConsumerState<_ReinspectDialog> {
  final _noteCtrl = TextEditingController();
  bool _saving = false;
  String? _err;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref
          .read(siteControllerProvider.notifier)
          .updateIssue(
            issueId: widget.issue.id,
            action: widget.action,
            reinspectionNote: _noteCtrl.text.trim(),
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
      title: Text(widget.title),
      content: TextField(
        controller: _noteCtrl,
        maxLines: 3,
        autofocus: true,
        decoration: InputDecoration(
          labelText: '复验备注（选填）',
          hintText: '写明现场复测结果或接受说明',
          border: const OutlineInputBorder(),
          errorText: _err,
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: const Text('确认'),
        ),
      ],
    );
  }
}
