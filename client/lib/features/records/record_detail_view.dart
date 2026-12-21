import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/record_controller.dart';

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
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑记录正文'),
        content: SingleChildScrollView(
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
              const Text('其他成员刚更新了这条记录。你的本地草稿已保留，请选择处理方式：'),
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

  Future<void> _linkToItemDialog() async {
    final items = ref.read(itemControllerProvider).items;
    if (items.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('还没有采购物品，先去「物品」页新建一件吧')));
      }
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('关联到采购物品'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('关联不会复制照片，也不会记入支出。'),
                const SizedBox(height: 8),
                for (final it in items)
                  ListTile(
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
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('已关联到「${it.name}」')),
                        );
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }

  void _openOriginalImage(RecordAttachment att, String originalUrl) {
    Navigator.of(context).push(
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

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Chip(
              avatar: const Icon(Icons.person_outline, size: 16),
              label: Text(record.authorName),
            ),
            Text(
              formatLocalDateTime(record.created),
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (record.roomName.isNotEmpty)
              Chip(label: Text('房间：${record.roomName}')),
            if (record.wallLabel.isNotEmpty)
              Chip(label: Text('墙面：${record.wallLabel}')),
            if (record.stageName.isNotEmpty)
              Chip(label: Text('阶段：${record.stageName}')),
            Chip(
              label: Text(record.visibility == 'shared' ? '施工方与访客可见' : '仅家庭可见'),
            ),
          ],
        ),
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
            '附件（${record.attachments.length}）· 点击图片可查看原图',
            style: tt.titleSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final att in record.attachments)
                _AttachmentTile(
                  attachment: att,
                  thumbUrl: ctrl.buildFileUrl(att, thumb: '320x320'),
                  originalUrl: ctrl.buildFileUrl(att),
                  onOpenImage: (url) => _openOriginalImage(att, url),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (canEditThisRecord) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _editContentDialog,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('编辑正文'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _addPhotos,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('补充附件'),
              ),
              if (isFamily)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _linkToItemDialog,
                  icon: const Icon(Icons.link),
                  label: const Text('关联物品'),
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
            decoration: const InputDecoration(
              hintText: '补充尺寸、施工说明或确认结论...',
              border: OutlineInputBorder(),
            ),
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

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({
    required this.attachment,
    required this.thumbUrl,
    required this.originalUrl,
    required this.onOpenImage,
  });

  final RecordAttachment attachment;
  final String? thumbUrl;
  final String? originalUrl;
  final void Function(String url) onOpenImage;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (attachment.isImage && thumbUrl != null && originalUrl != null) {
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onOpenImage(originalUrl!),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 140,
            height: 140,
            color: cs.surfaceContainerHighest,
            child: Image.network(
              thumbUrl!,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const Center(child: Icon(Icons.broken_image_outlined)),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: 180,
      child: Card.outlined(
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
        ),
      ),
    );
  }
}
