import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/features/projects/project_controller.dart';

/// 建项目弹窗：仅必填项目名称。
Future<ProjectSummary?> showCreateProjectDialog(
  BuildContext context,
  WidgetRef ref,
) {
  return showDialog<ProjectSummary>(
    context: context,
    builder: (ctx) => _CreateProjectDialog(ref: ref),
  );
}

class _CreateProjectDialog extends StatefulWidget {
  const _CreateProjectDialog({required this.ref});
  final WidgetRef ref;

  @override
  State<_CreateProjectDialog> createState() => _CreateProjectDialogState();
}

class _CreateProjectDialogState extends State<_CreateProjectDialog> {
  final _controller = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请输入项目名称，例如「幸福里 1202」');
      return;
    }
    final dialogRoute = ModalRoute.of(context);
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final created = await widget.ref
          .read(projectControllerProvider.notifier)
          .createProject(name);
      if (mounted &&
          (dialogRoute?.isActive ?? false) &&
          Navigator.of(context).canPop()) {
        Navigator.of(context).pop(created);
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('创建新家项目'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('只需填写项目名称即可开始，预算、房间和施工阶段后续再补充。'),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: 120,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submitting ? null : _submit(),
              decoration: InputDecoration(
                labelText: '项目名称',
                hintText: '例如：幸福里 1202',
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('创建'),
        ),
      ],
    );
  }
}

/// 接受邀请弹窗：粘贴邀请码 → 预览项目与角色 → 确认加入。
Future<ProjectSummary?> showJoinInviteDialog(
  BuildContext context,
  WidgetRef ref, {
  String initialCode = '',
}) {
  return showDialog<ProjectSummary>(
    context: context,
    builder: (ctx) => _JoinInviteDialog(ref: ref, initialCode: initialCode),
  );
}

class _JoinInviteDialog extends StatefulWidget {
  const _JoinInviteDialog({required this.ref, this.initialCode = ''});

  final WidgetRef ref;
  final String initialCode;

  @override
  State<_JoinInviteDialog> createState() => _JoinInviteDialogState();
}

class _JoinInviteDialogState extends State<_JoinInviteDialog> {
  late final TextEditingController _codeController;
  InvitationPreview? _preview;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _codeController = TextEditingController(text: widget.initialCode);
    if (widget.initialCode.trim().isNotEmpty) {
      Future.microtask(_previewCode);
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _previewCode() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      setState(() => _error = '请输入或粘贴邀请码');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _preview = null;
    });
    try {
      final preview = await widget.ref
          .read(projectControllerProvider.notifier)
          .previewInvitation(code);
      if (mounted) {
        setState(() => _preview = preview);
      }
    } on AppError catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _accept() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) return;
    final dialogRoute = ModalRoute.of(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final joined = await widget.ref
          .read(projectControllerProvider.notifier)
          .acceptInvitation(code);
      if (mounted &&
          (dialogRoute?.isActive ?? false) &&
          Navigator.of(context).canPop()) {
        Navigator.of(context).pop(joined);
      }
    } on AppError catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final preview = _preview;

    return AlertDialog(
      title: const Text('输入邀请码加入项目'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _codeController,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: '邀请码',
                hintText: '例如：ABCD-EFGH-IJKL-MNOP',
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
              onChanged: (_) {
                if (_preview != null || _error != null) {
                  setState(() {
                    _preview = null;
                    _error = null;
                  });
                }
              },
            ),
            const SizedBox(height: 12),
            if (preview == null)
              OutlinedButton.icon(
                onPressed: _loading ? null : _previewCode,
                icon: const Icon(Icons.search),
                label: const Text('核对邀请信息'),
              ),
            if (_loading) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (preview != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('邀请预览', style: tt.labelMedium),
                    const SizedBox(height: 6),
                    Text('项目：${preview.projectName}', style: tt.titleMedium),
                    const SizedBox(height: 4),
                    Text('角色：${preview.roleLabel}', style: tt.bodyMedium),
                    Text('邀请人：${preview.inviterName}', style: tt.bodyMedium),
                    Text(
                      '有效期至：${formatLocalDateTime(preview.expiresAt)}',
                      style: tt.bodySmall,
                    ),
                    if (preview.alreadyMember) ...[
                      const SizedBox(height: 8),
                      Text(
                        '你已经是该项目成员，无需重复加入。',
                        style: tt.bodySmall?.copyWith(color: cs.error),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        if (preview != null && !preview.alreadyMember)
          FilledButton(
            onPressed: _loading ? null : _accept,
            child: const Text('确认加入'),
          ),
      ],
    );
  }
}
