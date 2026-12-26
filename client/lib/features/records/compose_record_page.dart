import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/site/site_controller.dart';
import 'package:uuid/uuid.dart';

class ComposeRecordPage extends ConsumerWidget {
  const ComposeRecordPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (pid, ready, error) = ref.watch(
      recordControllerProvider.select(
        (s) => (s.projectId, s.draftsReady, s.draftError),
      ),
    );
    if (!ready || pid == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('随手拍')),
        body: Center(
          child: error == null
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error),
                    TextButton(
                      onPressed: () => ref
                          .read(recordControllerProvider.notifier)
                          .restoreDrafts(),
                      child: const Text('重试'),
                    ),
                  ],
                ),
        ),
      );
    }
    return _Editor(key: ValueKey(pid), projectId: pid);
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({super.key, required this.projectId});
  final String projectId;
  @override
  ConsumerState<_Editor> createState() => _ComposeRecordPageState();
}

class _ComposeRecordPageState extends ConsumerState<_Editor> {
  static const _uuid = Uuid();
  final _imagePicker = ImagePicker();

  late final TextEditingController _contentController;
  late final TextEditingController _roomController;
  late final TextEditingController _wallController;
  late final TextEditingController _stageController;
  late bool _shareWithExternal;
  late List<PickedAttachment> _files;
  late String _clientOpId;
  bool _submitting = false;
  bool _picking = false;
  bool _saving = false;
  bool _saveFailed = false;
  int _revision = 0;
  bool _showOptionalMeta = false;
  String? _error;

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    final draft = ref.read(recordControllerProvider).composeDraft;
    final activeProject = ref.read(projectControllerProvider).activeProject;
    _contentController = TextEditingController(text: draft.content);
    _roomController = TextEditingController(text: draft.roomName);
    _wallController = TextEditingController(text: draft.wallLabel);
    _stageController = TextEditingController(text: draft.stageName);
    _shareWithExternal =
        (activeProject != null && !activeProject.isFamilyMember) ||
        draft.visibility == 'shared';
    _files = List<PickedAttachment>.from(draft.files);
    _clientOpId = (draft.clientOpId != null && draft.clientOpId!.isNotEmpty)
        ? draft.clientOpId!
        : _uuid.v4();
    _showOptionalMeta =
        draft.roomName.isNotEmpty ||
        draft.wallLabel.isNotEmpty ||
        draft.stageName.isNotEmpty;
  }

  @override
  void dispose() {
    _contentController.dispose();
    _roomController.dispose();
    _wallController.dispose();
    _stageController.dispose();
    super.dispose();
  }

  Future<void> _lastSave = Future.value();
  void _saveDraft() {
    if (_submitting) return;
    _lastSave = _writeDraft();
  }

  Future<void> _writeDraft() async {
    if (!mounted ||
        widget.projectId != ref.read(recordControllerProvider).projectId) {
      return;
    }
    final rev = ++_revision;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await ref
          .read(recordControllerProvider.notifier)
          .updateComposeDraft(
            ComposeDraft(
              content: _contentController.text,
              roomName: _roomController.text,
              wallLabel: _wallController.text,
              stageName: _stageController.text,
              visibility: _shareWithExternal ? 'shared' : 'family',
              files: List.unmodifiable(_files),
              clientOpId: _clientOpId,
            ),
          );
    } catch (_) {
      if (mounted && rev == _revision) setState(() => _saveFailed = true);
    } finally {
      if (mounted && rev == _revision) setState(() => _saving = false);
    }
  }

  Future<void> _pick(Future<void> Function() action) async {
    if (_submitting || _picking) return;
    setState(() => _picking = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _takePhoto() async {
    try {
      final picked = await _imagePicker.pickImage(source: ImageSource.camera);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _files.add(
          PickedAttachment(
            name: picked.name,
            bytes: bytes,
            mimeType: picked.mimeType,
          ),
        );
        _error = null;
      });
      _saveDraft();
    } catch (_) {
      if (mounted) setState(() => _error = '无法打开相机，请尝试从相册或文件选择');
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final picked = await _imagePicker.pickMultiImage();
      if (picked.isEmpty) return;
      final additions = <PickedAttachment>[];
      for (final x in picked) {
        final bytes = await x.readAsBytes();
        additions.add(
          PickedAttachment(name: x.name, bytes: bytes, mimeType: x.mimeType),
        );
      }
      if (!mounted) return;
      setState(() {
        _files.addAll(additions);
        _error = null;
      });
      _saveDraft();
    } catch (_) {
      if (mounted) setState(() => _error = '读取相册失败，请改用文件选择');
    }
  }

  Future<void> _pickFiles() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        withData: true,
        type: FileType.custom,
        allowedExtensions: const [
          'jpg',
          'jpeg',
          'png',
          'webp',
          'gif',
          'heic',
          'heif',
          'pdf',
        ],
      );
      if (res == null || res.files.isEmpty) return;
      final additions = <PickedAttachment>[];
      for (final f in res.files) {
        if (f.bytes == null || f.bytes!.isEmpty) continue;
        additions.add(PickedAttachment(name: f.name, bytes: f.bytes!));
      }
      if (additions.isEmpty) return;
      if (!mounted) return;
      setState(() {
        _files.addAll(additions);
        _error = null;
      });
      _saveDraft();
    } catch (_) {
      if (mounted) setState(() => _error = '选择文件失败，请重试');
    }
  }

  Future<void> _submit() async {
    if (_submitting || _picking || _saving) return;
    FocusScope.of(context).unfocus();
    if (_contentController.text.trim().isEmpty && _files.isEmpty) {
      setState(() => _error = '请填写一句话或至少选择一张照片');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });

    final activeProject = ref.read(projectControllerProvider).activeProject;
    final visibility = (activeProject != null && !activeProject.isFamilyMember)
        ? 'shared'
        : (_shareWithExternal ? 'shared' : 'family');
    final result = await ref
        .read(recordControllerProvider.notifier)
        .submitRecord(
          content: _contentController.text,
          roomName: _roomController.text,
          wallLabel: _wallController.text,
          stageName: _stageController.text,
          visibility: visibility,
          files: List.unmodifiable(_files),
          existingClientOpId: _clientOpId,
        );

    if (!mounted) return;
    setState(() => _submitting = false);

    if (result.synced) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.error ?? '已保存')));
      Navigator.of(context).pop(true);
    } else if (result.queued) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.error!)));
      Navigator.of(context).pop(false);
    } else {
      setState(() => _error = result.error ?? '保存失败');
    }
  }

  void _clearDraft() {
    setState(() {
      _contentController.clear();
      _roomController.clear();
      _wallController.clear();
      _stageController.clear();
      _files.clear();
      _clientOpId = _uuid.v4();
      _error = null;
    });
    _saveDraft();
  }

  @override
  Widget build(BuildContext context) {
    final activeProject = ref.watch(projectControllerProvider).activeProject;
    final issues = ref.watch(
      recordControllerProvider.select((s) => s.draftIssues.length),
    );
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return PopScope(
      canPop: !_submitting && !_picking && !_saving && !_saveFailed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _submitting || _picking) return;
        if (_saveFailed) {
          final discard = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('草稿未保存完整'),
              content: const Text('离开会丢失未保存的内容和照片。'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('继续编辑'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('放弃未保存的修改'),
                ),
              ],
            ),
          );
          if (discard == true && mounted && context.mounted) {
            Navigator.of(context).pop();
          }
        } else if (_saving) {
          final rev = _revision;
          await _lastSave;
          if (context.mounted &&
              rev == _revision &&
              !_saveFailed &&
              !_submitting) {
            Navigator.of(context).pop();
          }
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('随手拍'),
          actions: [
            if (_contentController.text.isNotEmpty || _files.isNotEmpty)
              TextButton(
                onPressed: _submitting || _picking ? null : _clearDraft,
                child: const Text('清空草稿'),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (issues > 0)
                    Text(
                      '有 $issues 条异常草稿，可在记录页查看。',
                      style: tt.bodyMedium?.copyWith(color: cs.error),
                    ),
                  if (_saveFailed) ...[
                    Text(
                      '内容未完整保存，请检查本机空间，暂时别离开。',
                      style: tt.bodyMedium?.copyWith(color: cs.error),
                    ),
                    TextButton(
                      onPressed: _submitting ? null : _saveDraft,
                      child: const Text('重新保存草稿'),
                    ),
                  ],
                  if (activeProject != null && !activeProject.isFamilyMember)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        '${activeProject.name} · 对项目成员共享',
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  TextField(
                    enabled: !_submitting,
                    controller: _contentController,
                    maxLines: 5,
                    minLines: 3,
                    onChanged: (_) => _saveDraft(),
                    decoration: const InputDecoration(
                      labelText: '记录内容',
                      hintText: '写一句话，例如：餐岛 4500（仅拍照也可直接保存）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_isMobilePlatform) ...[
                        FilledButton.tonalIcon(
                          onPressed: _submitting || _picking
                              ? null
                              : () => _pick(_takePhoto),
                          icon: const Icon(Icons.photo_camera_outlined),
                          label: const Text('拍照'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _submitting || _picking
                              ? null
                              : () => _pick(_pickFromGallery),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: const Text('从相册选图'),
                        ),
                      ],
                      FilledButton.tonalIcon(
                        onPressed: _submitting || _picking
                            ? null
                            : () => _pick(_pickFiles),
                        icon: const Icon(Icons.attach_file),
                        label: Text(
                          _isMobilePlatform ? '选文件 / PDF' : '选择图片或 PDF',
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _submitting
                            ? null
                            : () => setState(
                                () => _showOptionalMeta = !_showOptionalMeta,
                              ),
                        icon: Icon(
                          _showOptionalMeta
                              ? Icons.expand_less
                              : Icons.expand_more,
                        ),
                        label: const Text('房间 / 墙面 / 阶段'),
                      ),
                    ],
                  ),
                  if (activeProject?.isFamilyMember == true) ...[
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      value: _shareWithExternal,
                      onChanged: _submitting
                          ? null
                          : (v) {
                              setState(() => _shareWithExternal = v);
                              _saveDraft();
                            },
                      title: const Text('施工方与访客可见'),
                    ),
                  ],
                  if (_showOptionalMeta) ...[
                    const SizedBox(height: 12),
                    Builder(
                      builder: (context) {
                        final stages = ref.watch(siteControllerProvider).stages;
                        final stageNames = [for (final s in stages) s.name];
                        final currentStage = _stageController.text.trim();
                        if (currentStage.isNotEmpty &&
                            stageNames.isNotEmpty &&
                            !stageNames.contains(currentStage)) {
                          stageNames.add(currentStage);
                        }
                        return LayoutBuilder(
                          builder: (context, constraints) {
                            final wide = constraints.maxWidth >= 654;
                            final fieldWidth = wide
                                ? (constraints.maxWidth - 24) / 3
                                : constraints.maxWidth;
                            return Wrap(
                              spacing: 12,
                              runSpacing: 16,
                              children: [
                                SizedBox(
                                  width: fieldWidth,
                                  child: TextField(
                                    enabled: !_submitting,
                                    controller: _roomController,
                                    onChanged: (_) => _saveDraft(),
                                    decoration: const InputDecoration(
                                      labelText: '房间',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: fieldWidth,
                                  child: TextField(
                                    enabled: !_submitting,
                                    controller: _wallController,
                                    onChanged: (_) => _saveDraft(),
                                    decoration: const InputDecoration(
                                      labelText: '墙面',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: fieldWidth,
                                  child: stageNames.isNotEmpty
                                      ? DropdownButtonFormField<String>(
                                          initialValue: currentStage,
                                          isExpanded: true,
                                          decoration: const InputDecoration(
                                            labelText: '施工阶段',
                                            border: OutlineInputBorder(),
                                          ),
                                          items: [
                                            const DropdownMenuItem(
                                              value: '',
                                              child: Text('不限阶段'),
                                            ),
                                            for (final name in stageNames)
                                              DropdownMenuItem(
                                                value: name,
                                                child: Text(name),
                                              ),
                                          ],
                                          onChanged: _submitting
                                              ? null
                                              : (v) {
                                                  setState(
                                                    () =>
                                                        _stageController.text =
                                                            v ?? '',
                                                  );
                                                  _saveDraft();
                                                },
                                        )
                                      : TextField(
                                          enabled: !_submitting,
                                          controller: _stageController,
                                          onChanged: (_) => _saveDraft(),
                                          decoration: const InputDecoration(
                                            labelText: '施工阶段',
                                            border: OutlineInputBorder(),
                                          ),
                                        ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ],
                  if (_files.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('已选附件（${_files.length} 个）', style: tt.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (int i = 0; i < _files.length; i++)
                          _PickedAttachmentPreview(
                            file: _files[i],
                            onRemove: _submitting
                                ? null
                                : () {
                                    setState(() => _files.removeAt(i));
                                    _saveDraft();
                                  },
                          ),
                      ],
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: tt.bodyMedium?.copyWith(color: cs.error),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _submitting || _picking || _saving
                        ? null
                        : _submit,
                    icon: _submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cloud_upload_outlined),
                    label: Text(_submitting ? '正在保存...' : '保存记录'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PickedAttachmentPreview extends StatelessWidget {
  const _PickedAttachmentPreview({required this.file, required this.onRemove});

  final PickedAttachment file;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: 112,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 112,
                  height: 112,
                  color: cs.surfaceContainerHighest,
                  child: file.isImage
                      ? Image.memory(
                          file.bytes,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const Center(child: Icon(Icons.image_outlined)),
                        )
                      : const Center(
                          child: Icon(Icons.picture_as_pdf_outlined, size: 36),
                        ),
                ),
              ),
              if (onRemove != null)
                Positioned(
                  top: 4,
                  right: 4,
                  child: IconButton.filledTonal(
                    visualDensity: VisualDensity.compact,
                    tooltip: '移除附件',
                    onPressed: onRemove,
                    icon: const Icon(Icons.close, size: 16),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            file.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
