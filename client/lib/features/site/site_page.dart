import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/core/widgets/app_sheet.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/site/inspection_detail_page.dart';
import 'package:renojot/features/site/issue_detail_page.dart';
import 'package:renojot/features/site/site_common.dart';
import 'package:renojot/features/site/site_controller.dart';
import 'package:renojot/features/site/site_form_pages.dart';
import 'package:renojot/features/site/stage_detail_page.dart';

class SitePage extends ConsumerStatefulWidget {
  const SitePage({super.key, this.initialTab = 0, this.isTabRoot = false});

  final int initialTab; // 0=阶段与待办, 1=验收记录, 2=整改与复验
  final bool isTabRoot;

  @override
  ConsumerState<SitePage> createState() => _SitePageState();
}

class _SitePageState extends ConsumerState<SitePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging && mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant SitePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initialTab.clamp(0, 2);
    if (next != oldWidget.initialTab && next != _tabController.index) {
      _tabController.animateTo(next);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _exportStageReport() async {
    try {
      final csv = await ref
          .read(siteControllerProvider.notifier)
          .exportStageReportCsv();
      if (!mounted) return;
      await showAppSheet<void>(
        context: context,
        builder: (ctx) => AppSheetBody(
          title: '阶段施工报告（CSV）',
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
          child: SelectableText(csv, style: Theme.of(ctx).textTheme.bodySmall),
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
    final isNarrow = MediaQuery.sizeOf(context).width < 600;

    final tabIndex = _tabController.index;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isTabRoot
              ? (isNarrow || activeProject == null
                    ? '施工'
                    : '施工 · ${activeProject.name}')
              : (isNarrow || activeProject == null
                    ? '施工与验收'
                    : '施工与验收 · ${activeProject.name}'),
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
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            const Tab(text: '阶段'),
            const Tab(text: '验收'),
            Tab(
              text: site.unresolvedIssueCount > 0
                  ? '整改 ${site.unresolvedIssueCount}'
                  : '整改',
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(siteControllerProvider.notifier).refresh(),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
              children: [
                if (site.errorMessage != null) ...[
                  Card.outlined(
                    margin: EdgeInsets.zero,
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
                else if (tabIndex == 0)
                  _StagesAndTasksTab(site: site, isFamily: isFamily)
                else if (tabIndex == 1)
                  _InspectionsTab(site: site, isFamily: isFamily)
                else
                  _IssuesTab(site: site, isFamily: isFamily),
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
  await confirmAndDeleteSiteItem(
    context,
    title: title,
    content: content,
    onDelete: onDelete,
    doneMessage: doneMessage,
  );
}

class _StagesAndTasksTab extends ConsumerWidget {
  const _StagesAndTasksTab({required this.site, required this.isFamily});

  final SiteState site;
  final bool isFamily;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final records = ref.watch(recordControllerProvider).records;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('施工阶段', style: tt.titleMedium)),
            if (isFamily)
              IconButton.filledTonal(
                tooltip: '新增阶段',
                onPressed: () => showAppSheet<void>(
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
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    isFamily ? '暂无施工阶段，可加载常用 8 阶段。' : '暂未配置公开的施工阶段。',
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
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (int i = 0; i < site.stages.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, indent: 46, endIndent: 12),
                  _StageRow(
                    index: i + 1,
                    stage: site.stages[i],
                    recordCount: records
                        .where((r) => r.stageName == site.stages[i].name)
                        .length,
                    openTaskCount: site.tasks
                        .where(
                          (t) =>
                              t.stageName == site.stages[i].name && !t.isDone,
                        )
                        .length,
                    inspectionCount: site.inspections
                        .where((ins) => ins.stageName == site.stages[i].name)
                        .length,
                    issueCount: site.issues
                        .where(
                          (iss) =>
                              iss.stageName == site.stages[i].name &&
                              iss.isUnresolved,
                        )
                        .length,
                    isFamily: isFamily,
                    onTap: () => openStageDetailPage(context, site.stages[i]),
                    onStatusChanged: (status) => ref
                        .read(siteControllerProvider.notifier)
                        .updateStageStatus(site.stages[i].id, status),
                    onEdit: () => showAppSheet<void>(
                      context: context,
                      builder: (_) => _EditStageDialog(stage: site.stages[i]),
                    ),
                    onDelete: () => ref
                        .read(siteControllerProvider.notifier)
                        .deleteStage(site.stages[i].id),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(child: Text('施工待办', style: tt.titleMedium)),
            if (isFamily)
              IconButton.filledTonal(
                tooltip: '新增待办',
                onPressed: () => openTaskFormPage(context, stages: site.stages),
                icon: const Icon(Icons.add_task),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (site.tasks.isEmpty)
          Card.outlined(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '暂无待办',
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          )
        else
          Card.outlined(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (int i = 0; i < site.tasks.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, indent: 48, endIndent: 12),
                  _TaskRow(
                    task: site.tasks[i],
                    isFamily: isFamily,
                    onToggle: () => ref
                        .read(siteControllerProvider.notifier)
                        .toggleTask(site.tasks[i]),
                    onEdit: () => openTaskFormPage(
                      context,
                      stages: site.stages,
                      editing: site.tasks[i],
                    ),
                    onDelete: () => _confirmAndDelete(
                      context,
                      title: '删除这条待办？',
                      content: '将删除「${site.tasks[i].title}」，不可恢复。',
                      onDelete: () => ref
                          .read(siteControllerProvider.notifier)
                          .deleteTask(site.tasks[i].id),
                      doneMessage: '已删除待办',
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _StageRow extends StatelessWidget {
  const _StageRow({
    required this.index,
    required this.stage,
    required this.recordCount,
    required this.openTaskCount,
    required this.inspectionCount,
    required this.issueCount,
    required this.isFamily,
    required this.onTap,
    required this.onStatusChanged,
    required this.onEdit,
    required this.onDelete,
  });

  final int index;
  final SiteStage stage;
  final int recordCount;
  final int openTaskCount;
  final int inspectionCount;
  final int issueCount;
  final bool isFamily;
  final VoidCallback onTap;
  final ValueChanged<String> onStatusChanged;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final statusLabel = stageStatusLabel(stage.status);
    final isDone = stage.status == 'done';
    final isInProgress = stage.status == 'in_progress';
    final isSkipped = stage.status == 'skipped';

    final linkedParts = <String>[
      if (recordCount > 0) '$recordCount 记录',
      if (openTaskCount > 0) '$openTaskCount 待办',
      if (inspectionCount > 0) '$inspectionCount 验收',
      if (issueCount > 0) '$issueCount 待整改',
    ];
    final subtitleText = linkedParts.isEmpty ? '暂无关联' : linkedParts.join(' · ');

    final Color dotBg = isDone
        ? cs.primary
        : isInProgress
        ? cs.primaryContainer
        : cs.surfaceContainerHighest;
    final Color dotFg = isDone
        ? cs.onPrimary
        : isInProgress
        ? cs.onPrimaryContainer
        : cs.onSurfaceVariant;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: dotBg, shape: BoxShape.circle),
              child: isDone
                  ? Icon(Icons.check, size: 14, color: dotFg)
                  : Text(
                      '$index',
                      style: tt.labelSmall?.copyWith(
                        color: dotFg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stage.name,
                    style: tt.titleSmall?.copyWith(
                      color: isSkipped ? cs.onSurfaceVariant : cs.onSurface,
                      decoration: isSkipped ? TextDecoration.lineThrough : null,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitleText,
                    style: tt.bodySmall?.copyWith(
                      color: issueCount > 0 ? cs.error : cs.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (isFamily)
              PopupMenuButton<String>(
                tooltip: '切换阶段状态',
                onSelected: onStatusChanged,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'pending', child: Text('待开始')),
                  PopupMenuItem(value: 'in_progress', child: Text('进行中')),
                  PopupMenuItem(value: 'done', child: Text('已完成')),
                  PopupMenuItem(value: 'skipped', child: Text('已跳过')),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Text(
                    statusLabel,
                    style: tt.labelMedium?.copyWith(
                      color: isInProgress || isDone
                          ? cs.primary
                          : cs.onSurfaceVariant,
                      fontWeight: isInProgress
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  statusLabel,
                  style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            if (isFamily)
              PopupMenuButton<String>(
                tooltip: '阶段操作',
                icon: const Icon(Icons.more_vert, size: 18),
                padding: EdgeInsets.zero,
                onSelected: (v) {
                  if (v == 'edit') {
                    onEdit();
                  } else if (v == 'delete') {
                    onDelete();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('编辑阶段')),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('删除阶段', style: TextStyle(color: cs.error)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    required this.task,
    required this.isFamily,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final SiteTask task;
  final bool isFamily;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final meta = [
      if (task.stageName.isNotEmpty) task.stageName,
      if (task.dueDate.isNotEmpty) '截止 ${task.dueDate}',
      task.visibility == 'shared' ? '施工方与访客可见' : '仅家庭可见',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            value: task.isDone,
            semanticLabel: task.title,
            onChanged: isFamily ? (_) => onToggle() : null,
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          task.title,
                          style: task.isDone
                              ? TextStyle(
                                  decoration: TextDecoration.lineThrough,
                                  color: cs.onSurfaceVariant,
                                )
                              : null,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isFamily) ...[
                        _CompactIconButton(
                          tooltip: '编辑待办',
                          icon: Icons.edit_outlined,
                          onPressed: onEdit,
                        ),
                        _CompactIconButton(
                          tooltip: '删除待办',
                          icon: Icons.delete_outline,
                          onPressed: onDelete,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  if (task.notes.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      '备注：${task.notes}',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactIconButton extends StatelessWidget {
  const _CompactIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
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
                onPressed: () =>
                    openInspectionFormPage(context, stages: site.stages),
                icon: const Icon(Icons.add),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (site.inspections.isEmpty)
          Card.outlined(
            margin: EdgeInsets.zero,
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
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => openInspectionDetailPage(context, ins),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                ins.title,
                                style: tt.titleSmall,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Chip(
                              label: Text(inspectionResultLabel(ins.result)),
                              backgroundColor: ins.result == 'fail'
                                  ? cs.errorContainer
                                  : (ins.result == 'pass'
                                        ? cs.primaryContainer
                                        : null),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (ins.isReinspection) '复验记录',
                            if (ins.stageName.isNotEmpty) ins.stageName,
                            if (ins.roomName.isNotEmpty) ins.roomName,
                            if (ins.wallLabel.isNotEmpty) ins.wallLabel,
                            if (ins.authorName.isNotEmpty) ins.authorName,
                            formatLocalDateTime(ins.created),
                          ].join(' · '),
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        if (ins.notes.trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            ins.notes.trim(),
                            style: tt.bodyMedium,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _IssuesTab extends ConsumerWidget {
  const _IssuesTab({required this.site, required this.isFamily});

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
            Expanded(
              child: Text(
                '整改与复验（未解决 ${site.unresolvedIssueCount} 项）',
                style: tt.titleMedium,
              ),
            ),
            if (isFamily)
              IconButton.filledTonal(
                tooltip: '新增整改',
                onPressed: () =>
                    openIssueFormPage(context, stages: site.stages),
                icon: const Icon(Icons.add),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (site.issues.isEmpty)
          Card.outlined(
            margin: EdgeInsets.zero,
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
              padding: const EdgeInsets.only(bottom: 10),
              child: Card.outlined(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => openIssueDetailPage(context, issue),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                issue.title,
                                style: tt.titleSmall,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Chip(
                              label: Text(issueStatusLabel(issue.status)),
                              backgroundColor: issue.isUnresolved
                                  ? cs.errorContainer
                                  : cs.primaryContainer,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (issue.stageName.isNotEmpty) issue.stageName,
                            if (issue.roomName.isNotEmpty) issue.roomName,
                            if (issue.wallLabel.isNotEmpty) issue.wallLabel,
                            if (issue.assigneeName.isNotEmpty)
                              '负责人 ${issue.assigneeName}',
                            if (issue.dueDate.isNotEmpty) '期限 ${issue.dueDate}',
                          ].join(' · '),
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        if (issue.description.trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            issue.description.trim(),
                            style: tt.bodyMedium,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ],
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
    return AppSheetBody(
      title: '新增施工阶段',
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
      child: TextField(
        controller: _nameCtrl,
        autofocus: true,
        decoration: InputDecoration(labelText: '阶段名称', errorText: _err),
      ),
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
    return AppSheetBody(
      title: '编辑施工阶段',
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
      child: TextField(
        controller: _nameCtrl,
        autofocus: true,
        decoration: InputDecoration(labelText: '阶段名称', errorText: _err),
      ),
    );
  }
}
