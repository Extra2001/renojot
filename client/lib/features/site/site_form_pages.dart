import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/widgets/app_form_page.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/site/site_controller.dart';

Future<bool?> openInspectionFormPage(
  BuildContext context, {
  required List<SiteStage> stages,
  SiteInspection? editing,
  String initialStageName = '',
}) {
  return Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute(
      builder: (_) => InspectionFormPage(
        stages: stages,
        editing: editing,
        initialStageName: initialStageName,
      ),
    ),
  );
}

Future<bool?> openIssueFormPage(
  BuildContext context, {
  required List<SiteStage> stages,
  SiteIssue? editing,
  SiteInspection? fromInspection,
  String initialStageName = '',
}) {
  return Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute(
      builder: (_) => IssueFormPage(
        stages: stages,
        editing: editing,
        fromInspection: fromInspection,
        initialStageName: initialStageName,
      ),
    ),
  );
}

Future<void> openTaskFormPage(
  BuildContext context, {
  required List<SiteStage> stages,
  SiteTask? editing,
  String initialStageName = '',
}) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      builder: (_) => TaskFormPage(
        stages: stages,
        editing: editing,
        initialStageName: initialStageName,
      ),
    ),
  );
}

class TaskFormPage extends ConsumerStatefulWidget {
  const TaskFormPage({
    super.key,
    required this.stages,
    this.editing,
    this.initialStageName = '',
  });

  final List<SiteStage> stages;
  final SiteTask? editing;
  final String initialStageName;

  @override
  ConsumerState<TaskFormPage> createState() => _TaskFormPageState();
}

class _TaskFormPageState extends ConsumerState<TaskFormPage> {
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
    final task = widget.editing;
    _titleCtrl = TextEditingController(text: task?.title ?? '');
    _dueCtrl = TextEditingController(text: task?.dueDate ?? '');
    _notesCtrl = TextEditingController(text: task?.notes ?? '');
    _stageName = task != null
        ? task.stageName
        : widget.initialStageName.isNotEmpty
        ? widget.initialStageName
        : (widget.stages.isNotEmpty ? widget.stages.first.name : '');
    _priority = (task?.priority ?? 2).clamp(1, 3);
    _shared = task == null ? true : task.visibility == 'shared';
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
      setState(() => _err = '请输入待办事项');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      final editing = widget.editing;
      if (editing == null) {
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
      } else {
        await ref
            .read(siteControllerProvider.notifier)
            .updateTask(
              taskId: editing.id,
              title: title,
              stageName: _stageName,
              dueDate: _dueCtrl.text.trim(),
              priority: _priority,
              visibility: _shared ? 'shared' : 'family',
              notes: _notesCtrl.text.trim(),
            );
      }
      if (mounted) Navigator.of(context).pop();
    } on AppError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    final stageNames = [for (final s in widget.stages) s.name];
    if (_stageName.isNotEmpty && !stageNames.contains(_stageName)) {
      stageNames.add(_stageName);
    }
    final hasExtra =
        editing != null &&
        (editing.dueDate.isNotEmpty || editing.notes.isNotEmpty || !_shared);

    return AppFormPage(
      title: editing == null ? '新增待办' : '编辑待办',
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
            decoration: InputDecoration(label: requiredLabel(context, '待办事项')),
          ),
          if (stageNames.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _stageName,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '所属阶段'),
              items: [
                const DropdownMenuItem(value: '', child: Text('不限阶段')),
                for (final name in stageNames)
                  DropdownMenuItem(value: name, child: Text(name)),
              ],
              onChanged: (v) => setState(() => _stageName = v ?? ''),
            ),
          ],
          const SizedBox(height: 12),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: Text('紧急')),
              ButtonSegment(value: 2, label: Text('优先')),
              ButtonSegment(value: 3, label: Text('普通')),
            ],
            selected: {_priority},
            onSelectionChanged: (s) => setState(() => _priority = s.first),
          ),
          const SizedBox(height: 8),
          OptionalFormSection(
            title: '日期、备注与可见范围',
            initiallyExpanded: hasExtra,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _dueCtrl,
                  decoration: const InputDecoration(
                    labelText: '期望日期',
                    hintText: 'YYYY-MM-DD',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _notesCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: '备注'),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  value: _shared,
                  onChanged: (v) => setState(() => _shared = v),
                  title: const Text('施工方与访客可见'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class InspectionFormPage extends ConsumerStatefulWidget {
  const InspectionFormPage({
    super.key,
    required this.stages,
    this.editing,
    this.initialStageName = '',
  });

  final List<SiteStage> stages;
  final SiteInspection? editing;
  final String initialStageName;

  @override
  ConsumerState<InspectionFormPage> createState() => _InspectionFormPageState();
}

class _InspectionFormPageState extends ConsumerState<InspectionFormPage> {
  final _titleCtrl = TextEditingController();
  final _stageCtrl = TextEditingController();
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
    final editing = widget.editing;
    if (editing != null) {
      _titleCtrl.text = editing.title;
      _stageName = editing.stageName;
      _roomCtrl.text = editing.roomName;
      _wallCtrl.text = editing.wallLabel;
      _notesCtrl.text = editing.notes;
      _result = editing.result;
      _recordId = editing.recordId;
    } else if (widget.initialStageName.isNotEmpty) {
      _stageName = widget.initialStageName;
    } else if (widget.stages.isNotEmpty) {
      _stageName = widget.stages.first.name;
    }
    _stageCtrl.text = _stageName;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _stageCtrl.dispose();
    _roomCtrl.dispose();
    _wallCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    final stageName = _stageName.trim();
    if (title.isEmpty) {
      setState(() => _err = '请输入验收项名称');
      return;
    }
    if (stageName.isEmpty) {
      setState(() => _err = '请选择或填写施工阶段');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      final editing = widget.editing;
      if (editing == null) {
        await ref
            .read(siteControllerProvider.notifier)
            .createInspection(
              stageName: stageName,
              roomName: _roomCtrl.text.trim(),
              wallLabel: _wallCtrl.text.trim(),
              title: title,
              result: _result,
              recordId: _recordId,
              notes: _notesCtrl.text.trim(),
            );
      } else {
        await ref
            .read(siteControllerProvider.notifier)
            .updateInspection(
              inspectionId: editing.id,
              stageName: stageName,
              roomName: _roomCtrl.text.trim(),
              wallLabel: _wallCtrl.text.trim(),
              title: title,
              result: _result,
              recordId: _recordId,
              notes: _notesCtrl.text.trim(),
            );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on AppError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    final records = ref.read(recordControllerProvider).records;
    final stageNames = [for (final s in widget.stages) s.name];
    if (_stageName.isNotEmpty && !stageNames.contains(_stageName)) {
      stageNames.add(_stageName);
    }
    final recordOptions = records.take(20).toList();
    if (_recordId.isNotEmpty && !recordOptions.any((r) => r.id == _recordId)) {
      final selected = records.where((r) => r.id == _recordId);
      if (selected.isNotEmpty) recordOptions.add(selected.first);
    }
    final missingRecord =
        _recordId.isNotEmpty && !recordOptions.any((r) => r.id == _recordId);

    return AppFormPage(
      title: editing == null ? '新增节点验收' : '编辑节点验收',
      error: _err,
      submitLabel: '保存',
      submitting: _saving,
      onSubmit: _submit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _titleCtrl,
            autofocus: editing == null,
            decoration: InputDecoration(label: requiredLabel(context, '验收项')),
          ),
          const SizedBox(height: 12),
          if (stageNames.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: _stageName.isNotEmpty ? _stageName : null,
              isExpanded: true,
              decoration: InputDecoration(
                label: requiredLabel(context, '施工阶段'),
              ),
              items: [
                for (final name in stageNames)
                  DropdownMenuItem(value: name, child: Text(name)),
              ],
              onChanged: (v) => setState(() => _stageName = v ?? ''),
            )
          else
            TextField(
              controller: _stageCtrl,
              decoration: InputDecoration(
                label: requiredLabel(context, '施工阶段'),
              ),
              onChanged: (v) => _stageName = v,
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _result,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '验收结论'),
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
          const SizedBox(height: 8),
          OptionalFormSection(
            title: '位置、记录与说明',
            initiallyExpanded: editing != null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _roomCtrl,
                  decoration: const InputDecoration(labelText: '房间'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _wallCtrl,
                  decoration: const InputDecoration(labelText: '墙面'),
                ),
                if (records.isNotEmpty || missingRecord) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _recordId.isNotEmpty ? _recordId : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: '关联现场记录'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('暂不关联')),
                      for (final r in recordOptions)
                        DropdownMenuItem(
                          value: r.id,
                          child: Text(
                            r.content.isNotEmpty
                                ? r.content
                                : '现场照片（${r.attachments.length} 张）',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      if (missingRecord)
                        DropdownMenuItem(
                          value: _recordId,
                          child: Text(
                            editing?.evidence?.content.isNotEmpty == true
                                ? editing!.evidence!.content
                                : '原关联记录',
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
                  decoration: const InputDecoration(labelText: '说明'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class IssueFormPage extends ConsumerStatefulWidget {
  const IssueFormPage({
    super.key,
    required this.stages,
    this.editing,
    this.fromInspection,
    this.initialStageName = '',
  });

  final List<SiteStage> stages;
  final SiteIssue? editing;
  final SiteInspection? fromInspection;
  final String initialStageName;

  @override
  ConsumerState<IssueFormPage> createState() => _IssueFormPageState();
}

class _IssueFormPageState extends ConsumerState<IssueFormPage> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _stageCtrl = TextEditingController();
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
    final editing = widget.editing;
    final ins = widget.fromInspection;
    if (editing != null) {
      _titleCtrl.text = editing.title;
      _descCtrl.text = editing.description;
      _stageName = editing.stageName;
      _roomCtrl.text = editing.roomName;
      _wallCtrl.text = editing.wallLabel;
      _assigneeId = editing.assigneeId;
      _beforeRecordId = editing.beforeRecordId;
      _dueCtrl.text = editing.dueDate;
    } else if (ins != null) {
      _titleCtrl.text = '${ins.title} 整改';
      _stageName = ins.stageName;
      _roomCtrl.text = ins.roomName;
      _wallCtrl.text = ins.wallLabel;
      _beforeRecordId = ins.recordId;
    } else if (widget.initialStageName.isNotEmpty) {
      _stageName = widget.initialStageName;
    } else if (widget.stages.isNotEmpty) {
      _stageName = widget.stages.first.name;
    }
    _stageCtrl.text = _stageName;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _stageCtrl.dispose();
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
      final editing = widget.editing;
      if (editing == null) {
        await ref
            .read(siteControllerProvider.notifier)
            .createIssue(
              inspectionId: widget.fromInspection?.id ?? '',
              stageName: _stageName.trim(),
              roomName: _roomCtrl.text.trim(),
              wallLabel: _wallCtrl.text.trim(),
              title: title,
              description: _descCtrl.text.trim(),
              assigneeId: _assigneeId,
              dueDate: _dueCtrl.text.trim(),
              beforeRecordId: _beforeRecordId,
            );
      } else {
        await ref
            .read(siteControllerProvider.notifier)
            .updateIssueDetails(
              issueId: editing.id,
              title: title,
              description: _descCtrl.text.trim(),
              stageName: _stageName.trim(),
              roomName: _roomCtrl.text.trim(),
              wallLabel: _wallCtrl.text.trim(),
              assigneeId: _assigneeId,
              dueDate: _dueCtrl.text.trim(),
              beforeRecordId: _beforeRecordId,
            );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on AppError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    final members = ref.read(projectControllerProvider).members;
    final records = ref.read(recordControllerProvider).records;
    final stageNames = [for (final s in widget.stages) s.name];
    if (_stageName.isNotEmpty && !stageNames.contains(_stageName)) {
      stageNames.add(_stageName);
    }
    final missingAssignee =
        _assigneeId.isNotEmpty && !members.any((m) => m.userId == _assigneeId);
    final recordOptions = records.take(20).toList();
    if (_beforeRecordId.isNotEmpty &&
        !recordOptions.any((r) => r.id == _beforeRecordId)) {
      final selected = records.where((r) => r.id == _beforeRecordId);
      if (selected.isNotEmpty) recordOptions.add(selected.first);
    }
    final missingRecord =
        _beforeRecordId.isNotEmpty &&
        !recordOptions.any((r) => r.id == _beforeRecordId);

    return AppFormPage(
      title: editing == null ? '新增整改事项' : '编辑整改事项',
      error: _err,
      submitLabel: '保存',
      submitting: _saving,
      onSubmit: _submit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _titleCtrl,
            autofocus: editing == null,
            decoration: InputDecoration(label: requiredLabel(context, '整改事项')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descCtrl,
            maxLines: 3,
            decoration: const InputDecoration(labelText: '问题描述'),
          ),
          const SizedBox(height: 12),
          if (stageNames.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: _stageName.isNotEmpty ? _stageName : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '施工阶段'),
              items: [
                for (final name in stageNames)
                  DropdownMenuItem(value: name, child: Text(name)),
              ],
              onChanged: (v) => setState(() => _stageName = v ?? ''),
            )
          else
            TextField(
              controller: _stageCtrl,
              decoration: const InputDecoration(labelText: '施工阶段'),
              onChanged: (v) => _stageName = v,
            ),
          const SizedBox(height: 8),
          OptionalFormSection(
            title: '位置、指派与期限',
            initiallyExpanded: editing != null || widget.fromInspection != null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _roomCtrl,
                  decoration: const InputDecoration(labelText: '房间'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _wallCtrl,
                  decoration: const InputDecoration(labelText: '墙面'),
                ),
                if (members.isNotEmpty || missingAssignee) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _assigneeId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: '负责人'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('暂不指派')),
                      for (final m in members)
                        DropdownMenuItem(
                          value: m.userId,
                          child: Text('${m.name}（${m.roleLabel}）'),
                        ),
                      if (missingAssignee)
                        DropdownMenuItem(
                          value: _assigneeId,
                          child: Text(
                            editing?.assigneeName.isNotEmpty == true
                                ? editing!.assigneeName
                                : '原负责人',
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _assigneeId = v ?? ''),
                  ),
                ],
                if (records.isNotEmpty || missingRecord) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _beforeRecordId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: '整改前记录'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('暂不关联')),
                      for (final r in recordOptions)
                        DropdownMenuItem(
                          value: r.id,
                          child: Text(
                            r.content.isNotEmpty
                                ? r.content
                                : '现场照片（${r.attachments.length} 张）',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      if (missingRecord)
                        DropdownMenuItem(
                          value: _beforeRecordId,
                          child: Text(
                            editing?.beforeEvidence?.content.isNotEmpty == true
                                ? editing!.beforeEvidence!.content
                                : '原关联记录',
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
                    labelText: '期望完成日期',
                    hintText: 'YYYY-MM-DD',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
