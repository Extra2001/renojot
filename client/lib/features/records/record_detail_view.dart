import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/core/widgets/app_sheet.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/site/site_controller.dart';

class RecordDetailPage extends ConsumerWidget {
  const RecordDetailPage({super.key, required this.recordId});

  final String recordId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recState = ref.watch(recordControllerProvider);
    SiteRecord? record;
    for (final r in recState.records) {
      if (r.id == recordId) {
        record = r;
        break;
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('记录详情')),
      body: record == null
          ? const Center(child: Text('未找到该记录或已无访问权限'))
          : RecordDetailView(record: record),
    );
  }
}

class RecordDetailView extends ConsumerStatefulWidget {
  const RecordDetailView({super.key, required this.record});

  final SiteRecord record;

  @override
  ConsumerState<RecordDetailView> createState() => _RecordDetailViewState();
}

class _RecordDetailViewState extends ConsumerState<RecordDetailView> {
  final _noteController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _appendNote() async {
    final note = _noteController.text.trim();
    if (note.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(recordControllerProvider.notifier)
          .updateRecord(
            recordId: widget.record.id,
            expectedRevision: widget.record.revision,
            appendNote: note,
          );
      _noteController.clear();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('备注已保存')));
      }
    } on AppError catch (e) {
      if (e.isConflict && e.latestRecord != null && mounted) {
        await _showConflictDialog(
          localDraft: note,
          latest: e.latestRecord!,
          isAppend: true,
        );
      } else if (mounted) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editContentDialog() async {
    final controller = TextEditingController(text: widget.record.content);
    final saved = await showAppSheet<String>(
      context: context,
      builder: (ctx) => AppSheetBody(
        title: '编辑记录正文',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
        child: TextField(
          controller: controller,
          maxLines: 6,
          minLines: 3,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '正文内容',
            border: OutlineInputBorder(),
          ),
        ),
      ),
    );
    controller.dispose();
    if (saved == null || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(recordControllerProvider.notifier)
          .updateRecord(
            recordId: widget.record.id,
            expectedRevision: widget.record.revision,
            content: saved,
          );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已保存更新')));
      }
    } on AppError catch (e) {
      if (e.isConflict && e.latestRecord != null && mounted) {
        await _showConflictDialog(
          localDraft: saved,
          latest: e.latestRecord!,
          isAppend: false,
        );
      } else if (mounted) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editMetadataDialog() async {
    final roomCtrl = TextEditingController(text: widget.record.roomName);
    final wallCtrl = TextEditingController(text: widget.record.wallLabel);
    final stageCtrl = TextEditingController(text: widget.record.stageName);
    final stages = ref.read(siteControllerProvider).stages;
    final stageNames = [for (final s in stages) s.name];
    var selectedStage = widget.record.stageName.trim();
    if (selectedStage.isNotEmpty && !stageNames.contains(selectedStage)) {
      stageNames.add(selectedStage);
    }

    final saved =
        await showAppSheet<
          ({String roomName, String wallLabel, String stageName})
        >(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setSheetState) => AppSheetBody(
              title: '编辑房间、墙面与阶段',
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop((
                    roomName: roomCtrl.text.trim(),
                    wallLabel: wallCtrl.text.trim(),
                    stageName: stageNames.isNotEmpty
                        ? selectedStage
                        : stageCtrl.text.trim(),
                  )),
                  child: const Text('保存'),
                ),
              ],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: roomCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: '房间'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: wallCtrl,
                    decoration: const InputDecoration(labelText: '墙面'),
                  ),
                  const SizedBox(height: 16),
                  if (stageNames.isNotEmpty)
                    DropdownButtonFormField<String>(
                      initialValue: selectedStage,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: '施工阶段'),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('不限阶段')),
                        for (final name in stageNames)
                          DropdownMenuItem(value: name, child: Text(name)),
                      ],
                      onChanged: (v) =>
                          setSheetState(() => selectedStage = v ?? ''),
                    )
                  else
                    TextField(
                      controller: stageCtrl,
                      decoration: const InputDecoration(labelText: '施工阶段'),
                    ),
                ],
              ),
            ),
          ),
        );
    roomCtrl.dispose();
    wallCtrl.dispose();
    stageCtrl.dispose();
    if (saved == null || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(recordControllerProvider.notifier)
          .updateRecord(
            recordId: widget.record.id,
            expectedRevision: widget.record.revision,
            roomName: saved.roomName,
            wallLabel: saved.wallLabel,
            stageName: saved.stageName,
          );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已保存位置与阶段')));
      }
    } on AppError catch (e) {
      if (e.isConflict && e.latestRecord != null && mounted) {
        ref
            .read(recordControllerProvider.notifier)
            .applyServerLatest(e.latestRecord!);
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('记录刚被家人更新'),
            content: const Text('记录刚被家人更新，已加载最新内容，请重新编辑。'),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
      } else if (mounted) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showConflictDialog({
    required String localDraft,
    required SiteRecord latest,
    required bool isAppend,
  }) async {
    ref.read(recordControllerProvider.notifier).applyServerLatest(latest);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('内容刚被家人更新'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('记录刚被家人更新，本地草稿已保留，请选择：'),
              const SizedBox(height: 12),
              Text('家人刚保存的内容：', style: Theme.of(ctx).textTheme.labelLarge),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(latest.content.isEmpty ? '（无文字）' : latest.content),
              ),
              const SizedBox(height: 12),
              Text('你的草稿：', style: Theme.of(ctx).textTheme.labelLarge),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(localDraft),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('keep_latest'),
            child: const Text('采用最新内容'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('retry_latest'),
            child: Text(isAppend ? '基于最新版本追加' : '以草稿覆盖最新版'),
          ),
        ],
      ),
    );
    if (action == 'retry_latest' && mounted) {
      try {
        await ref
            .read(recordControllerProvider.notifier)
            .updateRecord(
              recordId: latest.id,
              expectedRevision: latest.revision,
              content: isAppend ? null : localDraft,
              appendNote: isAppend ? localDraft : null,
            );
        if (isAppend) _noteController.clear();
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('已基于最新版本保存')));
        }
      } on AppError catch (e) {
        if (mounted) setState(() => _error = e.message);
      }
    }
  }

  Future<void> _addPhotos() async {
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
    if (res == null || res.files.isEmpty || !mounted) return;
    final picked = <PickedAttachment>[];
    for (final f in res.files) {
      if (f.bytes != null && f.bytes!.isNotEmpty) {
        picked.add(PickedAttachment(name: f.name, bytes: f.bytes!));
      }
    }
    if (picked.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(recordControllerProvider.notifier)
          .addAttachments(recordId: widget.record.id, files: picked);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已补充附件')));
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDeleteRecord() async {
    final count = widget.record.attachments.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条现场记录？'),
        content: Text(count > 0 ? '删除后不可恢复，含 $count 个附件。' : '删除后不可恢复。'),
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
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(recordControllerProvider.notifier)
          .deleteRecord(widget.record.id);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已删除记录')));
        if (ModalRoute.of(context)?.canPop ?? false) {
          Navigator.of(context).pop();
        }
      }
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDeleteAttachment(RecordAttachment att) async {
    final name = att.originalName.isEmpty ? att.fileName : att.originalName;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这个附件？'),
        content: Text('将删除「$name」，不可恢复。'),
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
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(recordControllerProvider.notifier)
          .deleteAttachment(recordId: widget.record.id, attachmentId: att.id);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已删除附件')));
      }
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _linkToItemDialog() async {
    final items = ref.read(itemControllerProvider).items;
    if (items.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('还没有采购物品，请先在「物品」页新建。')));
      }
      return;
    }
    await showAppSheet<void>(
      context: context,
      builder: (ctx) => AppSheetBody(
        title: '关联到采购物品',
        subtitle: '关联不会复制照片，也不会记入支出。',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
        ],
        child: Column(
          children: [
            for (final it in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(it.name),
                subtitle: it.roomName.isNotEmpty ? Text(it.roomName) : null,
                onTap: () async {
                  await ref
                      .read(itemControllerProvider.notifier)
                      .linkRecord(
                        recordId: widget.record.id,
                        targetType: 'item',
                        targetId: it.id,
                        refreshItemId: it.id,
                      );
                  if (ctx.mounted) {
                    Navigator.of(ctx).pop();
                  }
                  if (mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('已关联到「${it.name}」')));
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  void _openOriginalImage(RecordAttachment att, String originalUrl) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(
            title: Text(att.originalName.isEmpty ? '查看原图' : att.originalName),
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 5.0,
              child: Image.network(
                originalUrl,
                fit: BoxFit.contain,
                loadingBuilder: (_, child, progress) {
                  if (progress == null) return child;
                  return const Center(child: CircularProgressIndicator());
                },
                errorBuilder: (_, _, _) => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('暂时无法打开原图，请稍后再试'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final ctrl = ref.read(recordControllerProvider.notifier);
    final activeProject = ref.watch(projectControllerProvider).activeProject;
    final currentUserId = ref.watch(authControllerProvider).user?.id ?? '';
    final isFamily = activeProject?.isFamilyMember ?? false;
    final canEditThisRecord =
        isFamily ||
        ((activeProject?.isCollaborator ?? false) &&
            record.createdBy == currentUserId);
    // 监听 fileToken 变化以在令牌刷新后重新加载受保护图片
    ref.watch(recordControllerProvider.select((s) => s.fileToken));
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    final metaLine = [
      record.authorName,
      formatLocalDateTime(record.created),
      if (record.visibility == 'shared') '共享可见' else '仅家庭可见',
    ].join(' · ');
    final locationParts = [
      if (record.roomName.isNotEmpty) record.roomName,
      if (record.wallLabel.isNotEmpty) record.wallLabel,
      if (record.stageName.isNotEmpty) record.stageName,
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Text(
          metaLine,
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        if (locationParts.isNotEmpty) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(Icons.place_outlined, size: 15, color: cs.onSurfaceVariant),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  locationParts.join(' · '),
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        if (record.content.isNotEmpty)
          SelectableText(record.content, style: tt.bodyLarge)
        else
          Text(
            '（仅包含图片或附件）',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
        const SizedBox(height: 16),
        if (record.attachments.isNotEmpty) ...[
          Text(
            record.attachments.any((a) => a.isImage)
                ? '附件（${record.attachments.length}）· 点击图片查看原图'
                : '附件（${record.attachments.length}）',
            style: tt.titleSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final att in record.attachments.where((a) => a.isImage))
                _ImageAttachmentTile(
                  attachment: att,
                  thumbUrl: ctrl.buildFileUrl(att, thumb: '320x320'),
                  originalUrl: ctrl.buildFileUrl(att),
                  onOpenImage: (url) => _openOriginalImage(att, url),
                  onDelete: canEditThisRecord && !_busy
                      ? () => _confirmDeleteAttachment(att)
                      : null,
                ),
            ],
          ),
          for (final att in record.attachments.where((a) => !a.isImage)) ...[
            const SizedBox(height: 8),
            _FileAttachmentTile(
              attachment: att,
              onDelete: canEditThisRecord && !_busy
                  ? () => _confirmDeleteAttachment(att)
                  : null,
            ),
          ],
          const SizedBox(height: 16),
        ],
        if (canEditThisRecord) ...[
          Wrap(
            spacing: 0,
            runSpacing: 0,
            children: [
              IconButton(
                tooltip: '编辑正文',
                onPressed: _busy ? null : _editContentDialog,
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: '编辑位置与阶段',
                onPressed: _busy ? null : _editMetadataDialog,
                icon: const Icon(Icons.edit_location_alt_outlined),
              ),
              IconButton(
                tooltip: '补充附件',
                onPressed: _busy ? null : _addPhotos,
                icon: const Icon(Icons.add_photo_alternate_outlined),
              ),
              if (isFamily)
                IconButton(
                  tooltip: '关联物品',
                  onPressed: _busy ? null : _linkToItemDialog,
                  icon: const Icon(Icons.link),
                ),
              IconButton(
                tooltip: '删除记录',
                onPressed: _busy ? null : _confirmDeleteRecord,
                icon: Icon(Icons.delete_outline, color: cs.error),
              ),
            ],
          ),
          const Divider(height: 32),
          Text('追加备注', style: tt.titleSmall),
          const SizedBox(height: 8),
          TextField(
            controller: _noteController,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(hintText: '补充说明...'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: tt.bodySmall?.copyWith(color: cs.error)),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _busy ? null : _appendNote,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_outlined),
              label: const Text('保存备注'),
            ),
          ),
        ],
      ],
    );
  }
}

class _ImageAttachmentTile extends StatelessWidget {
  const _ImageAttachmentTile({
    required this.attachment,
    required this.thumbUrl,
    required this.originalUrl,
    required this.onOpenImage,
    this.onDelete,
  });

  final RecordAttachment attachment;
  final String? thumbUrl;
  final String? originalUrl;
  final void Function(String url) onOpenImage;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final url = originalUrl;
    return Stack(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: url == null ? null : () => onOpenImage(url),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 140,
              height: 140,
              color: cs.surfaceContainerHighest,
              child: thumbUrl == null
                  ? const Center(child: Icon(Icons.broken_image_outlined))
                  : Image.network(
                      thumbUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(Icons.broken_image_outlined),
                      ),
                    ),
            ),
          ),
        ),
        if (onDelete != null)
          Positioned(
            top: 4,
            right: 4,
            child: Material(
              color: cs.surface.withValues(alpha: 0.85),
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: '删除附件',
                visualDensity: VisualDensity.compact,
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
            ),
          ),
      ],
    );
  }
}

class _FileAttachmentTile extends StatelessWidget {
  const _FileAttachmentTile({required this.attachment, this.onDelete});

  final RecordAttachment attachment;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Card.outlined(
      child: ListTile(
        leading: const Icon(Icons.picture_as_pdf_outlined),
        title: Text(
          attachment.originalName.isEmpty
              ? attachment.fileName
              : attachment.originalName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text('${(attachment.sizeBytes / 1024).ceil()} KB'),
        trailing: onDelete == null
            ? null
            : IconButton(
                tooltip: '删除附件',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline),
              ),
      ),
    );
  }
}
