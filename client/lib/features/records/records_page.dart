import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/compose_record_page.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/records/record_detail_view.dart';
import 'package:renojot/features/site/site_page.dart';

class RecordsPage extends ConsumerWidget {
  const RecordsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectState = ref.watch(projectControllerProvider);
    final recState = ref.watch(recordControllerProvider);
    final activeProject = projectState.activeProject;
    final canWrite = activeProject?.canWriteRecords ?? false;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMasterDetail = constraints.maxWidth >= 960;
        void openSite() {
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => const SitePage()));
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(
              activeProject == null
                  ? '记录'
                  : constraints.maxWidth < 600
                  ? activeProject.name
                  : '记录 · ${activeProject.name}',
            ),
            actions: [
              if (constraints.maxWidth < 600)
                IconButton(
                  onPressed: openSite,
                  tooltip: '施工与验收',
                  icon: const Icon(Icons.fact_check_outlined),
                )
              else
                TextButton.icon(
                  onPressed: openSite,
                  icon: const Icon(Icons.fact_check_outlined, size: 18),
                  label: const Text('施工与验收'),
                ),
              IconButton(
                tooltip: '刷新记录',
                onPressed: () =>
                    ref.read(recordControllerProvider.notifier).refresh(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          floatingActionButton: canWrite
              ? FloatingActionButton.extended(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ComposeRecordPage(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: const Text('随手拍'),
                )
              : null,
          body: isMasterDetail
              ? Row(
                  children: [
                    SizedBox(
                      width: 400,
                      child: _RecordTimelineList(
                        recState: recState,
                        members: projectState.members,
                        isMasterDetail: true,
                        canWrite: canWrite,
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: recState.selectedRecord == null
                          ? const Center(child: Text('选择左侧一条记录查看详情与原图'))
                          : RecordDetailView(
                              key: ValueKey(recState.selectedRecord!.id),
                              record: recState.selectedRecord!,
                            ),
                    ),
                  ],
                )
              : _RecordTimelineList(
                  recState: recState,
                  members: projectState.members,
                  isMasterDetail: false,
                  canWrite: canWrite,
                ),
        );
      },
    );
  }
}

class _RecordTimelineList extends ConsumerStatefulWidget {
  const _RecordTimelineList({
    required this.recState,
    required this.members,
    required this.isMasterDetail,
    required this.canWrite,
  });

  final RecordListState recState;
  final List<ProjectMember> members;
  final bool isMasterDetail;
  final bool canWrite;

  @override
  ConsumerState<_RecordTimelineList> createState() =>
      _RecordTimelineListState();
}

class _RecordTimelineListState extends ConsumerState<_RecordTimelineList> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: widget.recState.searchQuery,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final recState = widget.recState;
    final pending = recState.currentProjectPending;
    final visible = recState.visibleRecords;
    final rooms = recState.availableRooms;
    final walls = recState.availableWalls;
    final stages = recState.availableStages;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return RefreshIndicator(
      onRefresh: () => ref.read(recordControllerProvider.notifier).refresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          // 关键词检索（支持按内容、房间、墙面、阶段检索）
          TextField(
            controller: _searchController,
            onChanged: (v) =>
                ref.read(recordControllerProvider.notifier).setSearchQuery(v),
            decoration: InputDecoration(
              hintText: '搜索房间、墙面、阶段或内容',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: recState.hasActiveFilters
                  ? IconButton(
                      tooltip: '清除全部筛选',
                      onPressed: () {
                        _searchController.clear();
                        ref
                            .read(recordControllerProvider.notifier)
                            .clearFilters();
                      },
                      icon: const Icon(Icons.clear),
                    )
                  : null,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          // 房间 / 墙面 / 阶段组合筛选
          if (rooms.isNotEmpty || walls.isNotEmpty || stages.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final r in rooms)
                  FilterChip(
                    label: Text(r),
                    selected: recState.filterRoom == r,
                    onSelected: (_) => ref
                        .read(recordControllerProvider.notifier)
                        .setFilterRoom(recState.filterRoom == r ? null : r),
                  ),
                for (final w in walls)
                  FilterChip(
                    label: Text(w),
                    selected: recState.filterWall == w,
                    onSelected: (_) => ref
                        .read(recordControllerProvider.notifier)
                        .setFilterWall(recState.filterWall == w ? null : w),
                  ),
                for (final s in stages)
                  FilterChip(
                    label: Text(s),
                    selected: recState.filterStage == s,
                    onSelected: (_) => ref
                        .read(recordControllerProvider.notifier)
                        .setFilterStage(recState.filterStage == s ? null : s),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          // 按记录人筛选
          if (widget.members.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilterChip(
                  label: const Text('全部成员'),
                  selected: recState.filterAuthorId == null,
                  onSelected: (_) => ref
                      .read(recordControllerProvider.notifier)
                      .setFilterAuthor(null),
                ),
                for (final m in widget.members)
                  FilterChip(
                    label: Text(m.name),
                    selected: recState.filterAuthorId == m.userId,
                    onSelected: (_) => ref
                        .read(recordControllerProvider.notifier)
                        .setFilterAuthor(
                          recState.filterAuthorId == m.userId ? null : m.userId,
                        ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (recState.draftError != null)
            ListTile(
              title: Text(recState.draftError!),
              trailing: TextButton(
                onPressed: () =>
                    ref.read(recordControllerProvider.notifier).restoreDrafts(),
                child: const Text('重试'),
              ),
            ),
          if (recState.errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card.outlined(
                child: ListTile(
                  leading: Icon(Icons.cloud_off_outlined, color: cs.error),
                  title: Text(recState.errorMessage!),
                  trailing: TextButton(
                    onPressed: () =>
                        ref.read(recordControllerProvider.notifier).refresh(),
                    child: const Text('重试'),
                  ),
                ),
              ),
            ),
          // 断网未同步记录（显式标明未同步，支持单条或一键全部重发）
          if (pending.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '本机暂存 ${pending.length} 条待发记录',
                      style: tt.labelLarge?.copyWith(color: cs.error),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final res = await ref
                          .read(recordControllerProvider.notifier)
                          .retryAllPendingDrafts();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '重发完成：成功 ${res.succeeded} 条，失败 ${res.failed} 条',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.sync),
                    label: const Text('全部重发'),
                  ),
                ],
              ),
            ),
          for (final draft in pending)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card.outlined(
                color: cs.errorContainer.withValues(alpha: 0.35),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Icon(
                            Icons.cloud_off_outlined,
                            size: 18,
                            color: cs.error,
                          ),
                          Text(
                            '暂未发出 · 保存在本机',
                            style: tt.labelLarge?.copyWith(color: cs.error),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (draft.content.isNotEmpty)
                        Text(draft.content, style: tt.bodyMedium),
                      if (draft.files.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '包含 ${draft.files.length} 个待发附件',
                            style: tt.bodySmall,
                          ),
                        ),
                      const SizedBox(height: 6),
                      Text(
                        draft.errorMessage,
                        style: tt.bodySmall?.copyWith(color: cs.error),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: draft.isRetrying
                                ? null
                                : () async {
                                    final err = await ref
                                        .read(recordControllerProvider.notifier)
                                        .retryPendingDraft(draft.clientOpId);
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            err == null ? '已发送成功' : '重发失败：$err',
                                          ),
                                        ),
                                      );
                                    }
                                  },
                            icon: const Icon(Icons.refresh),
                            label: Text(draft.isRetrying ? '正在重发...' : '重新发送'),
                          ),
                          TextButton(
                            onPressed: draft.isRetrying
                                ? null
                                : () async {
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text('放弃这条待发记录？'),
                                        content: const Text(
                                          '这条记录和所附照片会从本机删除，无法撤销。',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: const Text('保留'),
                                          ),
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            child: const Text('放弃记录'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirmed != true || !context.mounted) {
                                      return;
                                    }
                                    final error = await ref
                                        .read(recordControllerProvider.notifier)
                                        .discardPendingDraft(draft.clientOpId);
                                    if (context.mounted && error != null) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                            SnackBar(content: Text(error)),
                                          );
                                    }
                                  },
                            child: const Text('放弃'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (recState.isLoading && visible.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Column(
                children: [
                  Icon(
                    Icons.photo_camera_back_outlined,
                    size: 48,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    recState.hasActiveFilters ? '没有符合条件的记录' : '还没有现场记录',
                    style: tt.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (recState.hasActiveFilters)
                    OutlinedButton(
                      onPressed: () {
                        _searchController.clear();
                        ref
                            .read(recordControllerProvider.notifier)
                            .clearFilters();
                      },
                      child: const Text('清除筛选条件'),
                    )
                  else if (widget.canWrite)
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const ComposeRecordPage(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.add_a_photo_outlined),
                      label: const Text('随手拍记一条'),
                    ),
                ],
              ),
            )
          else
            for (final rec in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: RecordSummaryCard(
                  record: rec,
                  selected:
                      widget.isMasterDetail &&
                      recState.selectedRecord?.id == rec.id,
                  onTap: () {
                    ref
                        .read(recordControllerProvider.notifier)
                        .selectRecord(rec.id);
                    if (!widget.isMasterDetail) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RecordDetailPage(recordId: rec.id),
                        ),
                      );
                    }
                  },
                ),
              ),
        ],
      ),
    );
  }
}

class RecordSummaryCard extends ConsumerWidget {
  const RecordSummaryCard({
    super.key,
    required this.record,
    required this.onTap,
    this.selected = false,
  });

  final SiteRecord record;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final ctrl = ref.read(recordControllerProvider.notifier);
    ref.watch(recordControllerProvider.select((s) => s.fileToken));

    final imageAtts = record.attachments
        .where((a) => a.isImage)
        .take(3)
        .toList();

    return Card.outlined(
      color: selected ? cs.secondaryContainer.withValues(alpha: 0.45) : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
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
                  Text(record.authorName, style: tt.labelLarge),
                  Text(
                    formatLocalDateTime(record.created),
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  if (record.roomName.isNotEmpty)
                    Text(
                      '· ${record.roomName}',
                      style: tt.bodySmall?.copyWith(color: cs.primary),
                    ),
                  if (record.wallLabel.isNotEmpty)
                    Text(
                      '· ${record.wallLabel}',
                      style: tt.bodySmall?.copyWith(color: cs.primary),
                    ),
                  if (record.stageName.isNotEmpty)
                    Text(
                      '· ${record.stageName}',
                      style: tt.bodySmall?.copyWith(color: cs.tertiary),
                    ),
                  if (record.visibility == 'shared')
                    Text(
                      '· 共享',
                      style: tt.bodySmall?.copyWith(color: cs.secondary),
                    ),
                ],
              ),
              if (record.content.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  record.content,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyLarge,
                ),
              ],
              if (imageAtts.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final att in imageAtts)
                      _SmallThumb(
                        url: ctrl.buildFileUrl(att, thumb: '320x320'),
                      ),
                    if (record.attachments.length > imageAtts.length)
                      Container(
                        width: 72,
                        height: 72,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '+${record.attachments.length - imageAtts.length}',
                          style: tt.labelLarge,
                        ),
                      ),
                  ],
                ),
              ] else if (record.attachments.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  '附件 ${record.attachments.length} 个',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallThumb extends StatelessWidget {
  const _SmallThumb({required this.url});
  final String? url;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 72,
        height: 72,
        color: cs.surfaceContainerHighest,
        child: url == null
            ? const Icon(Icons.image_outlined)
            : Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.broken_image_outlined),
              ),
      ),
    );
  }
}
