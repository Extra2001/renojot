import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/core/widgets/app_sheet.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/site/site_common.dart';
import 'package:renojot/features/site/site_controller.dart';
import 'package:renojot/features/site/site_evidence_preview.dart';
import 'package:renojot/features/site/site_form_pages.dart';

Future<void> openIssueDetailPage(BuildContext context, SiteIssue issue) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      builder: (_) => IssueDetailPage(issueId: issue.id, initialIssue: issue),
    ),
  );
}

class IssueDetailPage extends ConsumerStatefulWidget {
  const IssueDetailPage({
    super.key,
    required this.issueId,
    required this.initialIssue,
  });

  final String issueId;
  final SiteIssue initialIssue;

  @override
  ConsumerState<IssueDetailPage> createState() => _IssueDetailPageState();
}

class _IssueDetailPageState extends ConsumerState<IssueDetailPage> {
  SiteIssue? _findCurrent() {
    final site = ref.watch(siteControllerProvider);
    for (final issue in site.issues) {
      if (issue.id == widget.issueId) return issue;
    }
    if (site.projectId == null) return widget.initialIssue;
    return null;
  }

  Future<void> _edit(SiteIssue current, List<SiteStage> stages) async {
    final saved = await openIssueFormPage(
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

  Future<void> _delete(SiteIssue current) async {
    final navigator = Navigator.of(context);
    final deleted = await confirmAndDeleteSiteItem(
      context,
      title: '删除这条整改事项？',
      content: '将删除「${current.title}」，不可恢复。',
      onDelete: () =>
          ref.read(siteControllerProvider.notifier).deleteIssue(current.id),
      doneMessage: '已删除整改事项',
    );
    if (deleted && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final current = _findCurrent();
    final site = ref.watch(siteControllerProvider);
    final activeProject = ref.watch(projectControllerProvider).activeProject;
    final isFamily = activeProject?.isFamilyMember ?? false;
    final isCollaborator = activeProject?.isCollaborator ?? false;
    final currentUserId = ref.watch(authControllerProvider).user?.id ?? '';
    final cs = Theme.of(context).colorScheme;

    SiteInspection? linkedInspection;
    if (current != null && current.inspectionId.isNotEmpty) {
      for (final ins in site.inspections) {
        if (ins.id == current.inspectionId) {
          linkedInspection = ins;
          break;
        }
      }
    }

    final canSubmitFix =
        current != null &&
        (isFamily ||
            (isCollaborator &&
                current.assigneeId == currentUserId &&
                current.isUnresolved));
    final canVerify = current != null && isFamily && current.isUnresolved;

    return Scaffold(
      appBar: AppBar(
        title: const Text('整改详情'),
        actions: current == null || !isFamily
            ? null
            : [
                IconButton(
                  tooltip: '编辑整改',
                  onPressed: () => _edit(current, site.stages),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: '删除整改',
                  onPressed: () => _delete(current),
                  icon: Icon(Icons.delete_outline, color: cs.error),
                ),
              ],
      ),
      body: current == null
          ? const Center(child: Text('未找到该整改事项或已删除'))
          : SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      _IssueSummaryCard(issue: current),
                      const SizedBox(height: 16),
                      _IssueDetailCard(
                        issue: current,
                        linkedInspection: linkedInspection,
                      ),
                      if (current.beforeEvidence != null &&
                          current.beforeEvidence!.hasVisibleContent) ...[
                        const SizedBox(height: 16),
                        SiteEvidencePreview(
                          label: '整改前记录',
                          evidence: current.beforeEvidence!,
                        ),
                      ],
                      if (current.afterEvidence != null &&
                          current.afterEvidence!.hasVisibleContent) ...[
                        const SizedBox(height: 16),
                        SiteEvidencePreview(
                          label: '整改后记录',
                          evidence: current.afterEvidence!,
                        ),
                      ],
                      if (current.history.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text(
                          '处理轨迹',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Card.outlined(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                            child: Column(
                              children: [
                                for (
                                  var i = 0;
                                  i < current.history.length;
                                  i++
                                ) ...[
                                  if (i > 0) const Divider(height: 1),
                                  _IssueHistoryRow(item: current.history[i]),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (canSubmitFix || canVerify) ...[
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (canSubmitFix)
                              OutlinedButton.icon(
                                onPressed: () => showAppSheet<void>(
                                  context: context,
                                  builder: (_) =>
                                      _IssueFixSheet(issue: current),
                                ),
                                icon: const Icon(Icons.upload_outlined),
                                label: const Text('提交整改反馈'),
                              ),
                            if (canVerify) ...[
                              FilledButton.tonalIcon(
                                onPressed: () => showAppSheet<void>(
                                  context: context,
                                  builder: (_) => _IssueReinspectSheet(
                                    issue: current,
                                    action: 'verify_pass',
                                    title: '复验通过',
                                  ),
                                ),
                                icon: const Icon(Icons.check_circle_outline),
                                label: const Text('复验通过'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => showAppSheet<void>(
                                  context: context,
                                  builder: (_) => _IssueReinspectSheet(
                                    issue: current,
                                    action: 'verify_fail',
                                    title: '退回重改',
                                  ),
                                ),
                                icon: const Icon(Icons.replay),
                                label: const Text('退回重改'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => showAppSheet<void>(
                                  context: context,
                                  builder: (_) => _IssueReinspectSheet(
                                    issue: current,
                                    action: 'accept_with_defect',
                                    title: '带遗留项交付',
                                  ),
                                ),
                                icon: const Icon(Icons.done_all),
                                label: const Text('带遗留项交付'),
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
    );
  }
}

class _IssueSummaryCard extends StatelessWidget {
  const _IssueSummaryCard({required this.issue});

  final SiteIssue issue;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                issue.title,
                style: tt.titleMedium,
                maxLines: 3,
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
      ),
    );
  }
}

class _IssueDetailCard extends StatelessWidget {
  const _IssueDetailCard({required this.issue, this.linkedInspection});

  final SiteIssue issue;
  final SiteInspection? linkedInspection;

  @override
  Widget build(BuildContext context) {
    final locationParts = <String>[
      if (issue.roomName.trim().isNotEmpty) issue.roomName.trim(),
      if (issue.wallLabel.trim().isNotEmpty) issue.wallLabel.trim(),
    ];
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _IssueInfoRow(
              label: '施工阶段',
              value: issue.stageName.trim().isEmpty
                  ? '未填写'
                  : issue.stageName.trim(),
            ),
            _IssueInfoRow(
              label: '位置',
              value: locationParts.isEmpty ? '未填写' : locationParts.join(' · '),
            ),
            if (issue.assigneeName.trim().isNotEmpty)
              _IssueInfoRow(label: '负责人', value: issue.assigneeName.trim()),
            if (issue.dueDate.trim().isNotEmpty)
              _IssueInfoRow(label: '期限', value: issue.dueDate.trim()),
            if (linkedInspection != null)
              _IssueInfoRow(label: '关联验收', value: linkedInspection!.title),
            _IssueInfoRow(
              label: '记录时间',
              value: formatLocalDateTimeFull(issue.created),
            ),
            _IssueInfoRow(
              label: '问题描述',
              value: issue.description.trim().isEmpty
                  ? '无'
                  : issue.description.trim(),
            ),
            if (issue.feedbackNote.trim().isNotEmpty)
              _IssueInfoRow(label: '整改反馈', value: issue.feedbackNote.trim()),
            if (issue.reinspectionNote.trim().isNotEmpty)
              _IssueInfoRow(
                label: '复验说明',
                value: issue.reinspectionNote.trim(),
              ),
          ],
        ),
      ),
    );
  }
}

class _IssueHistoryRow extends StatelessWidget {
  const _IssueHistoryRow({required this.item});

  final IssueHistoryItem item;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final muted = tt.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${item.actorName} · ${_historyActionLabel(item.action)}',
                  style: tt.bodyMedium,
                ),
              ),
              if (item.at.trim().isNotEmpty)
                Text(formatLocalDateTime(item.at), style: muted),
            ],
          ),
          if (item.note.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(item.note.trim(), style: muted),
          ],
        ],
      ),
    );
  }
}

class _IssueInfoRow extends StatelessWidget {
  const _IssueInfoRow({required this.label, required this.value});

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

String _historyActionLabel(String action) {
  switch (action) {
    case 'created':
      return '发起整改';
    case 'edited':
      return '编辑整改';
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

class _IssueFixSheet extends ConsumerStatefulWidget {
  const _IssueFixSheet({required this.issue});
  final SiteIssue issue;

  @override
  ConsumerState<_IssueFixSheet> createState() => _IssueFixSheetState();
}

class _IssueFixSheetState extends ConsumerState<_IssueFixSheet> {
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
    return AppSheetBody(
      title: '提交整改反馈',
      subtitle: '整改后记录单独保存，不会覆盖整改前记录。',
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (records.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: records.any((r) => r.id == _afterRecordId)
                  ? _afterRecordId
                  : '',
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: '选择整改后记录',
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
          if (records.isNotEmpty) const SizedBox(height: 12),
          TextField(
            controller: _noteCtrl,
            maxLines: 3,
            decoration: InputDecoration(labelText: '整改说明', errorText: _err),
          ),
        ],
      ),
    );
  }
}

class _IssueReinspectSheet extends ConsumerStatefulWidget {
  const _IssueReinspectSheet({
    required this.issue,
    required this.action,
    required this.title,
  });

  final SiteIssue issue;
  final String action;
  final String title;

  @override
  ConsumerState<_IssueReinspectSheet> createState() =>
      _IssueReinspectSheetState();
}

class _IssueReinspectSheetState extends ConsumerState<_IssueReinspectSheet> {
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
    return AppSheetBody(
      title: widget.title,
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
      child: TextField(
        controller: _noteCtrl,
        maxLines: 3,
        autofocus: true,
        decoration: InputDecoration(labelText: '复验备注', errorText: _err),
      ),
    );
  }
}
