import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/widgets/app_form_page.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/site/site_controller.dart';

Future<void> openAddInspectionPage(
  BuildContext context, {
  required List<SiteStage> stages,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => AddInspectionPage(stages: stages)),
  );
}

Future<void> openAddIssuePage(
  BuildContext context, {
  required List<SiteStage> stages,
  SiteInspection? fromInspection,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) =>
          AddIssuePage(stages: stages, fromInspection: fromInspection),
    ),
  );
}

class AddInspectionPage extends ConsumerStatefulWidget {
  const AddInspectionPage({super.key, required this.stages});

  final List<SiteStage> stages;

  @override
  ConsumerState<AddInspectionPage> createState() => _AddInspectionPageState();
}

class _AddInspectionPageState extends ConsumerState<AddInspectionPage> {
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
    return AppFormPage(
      title: '新增节点验收',
      error: _err,
      submitLabel: '保存',
      submitting: _saving,
      onSubmit: _submit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _titleCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '验收项（必填）',
              hintText: '例如：卫生间 48 小时闭水试验',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          if (widget.stages.isNotEmpty) ...[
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
          ],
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
    );
  }
}

class AddIssuePage extends ConsumerStatefulWidget {
  const AddIssuePage({super.key, required this.stages, this.fromInspection});

  final List<SiteStage> stages;
  final SiteInspection? fromInspection;

  @override
  ConsumerState<AddIssuePage> createState() => _AddIssuePageState();
}

class _AddIssuePageState extends ConsumerState<AddIssuePage> {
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

    return AppFormPage(
      title: '新增整改事项',
      error: _err,
      submitLabel: '保存',
      submitting: _saving,
      onSubmit: _submit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _titleCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '整改事项（必填）',
              hintText: '例如：主卧北墙冷热水管间距不足需返工',
              border: OutlineInputBorder(),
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
          if (members.isNotEmpty) ...[
            const SizedBox(height: 12),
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
          ],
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
    );
  }
}
