part of 'me_page.dart';

class _TransferOwnershipDialog extends ConsumerStatefulWidget {
  const _TransferOwnershipDialog({
    required this.project,
    required this.familyAdmins,
  });

  final ProjectSummary project;
  final List<ProjectMember> familyAdmins;

  @override
  ConsumerState<_TransferOwnershipDialog> createState() =>
      _TransferOwnershipDialogState();
}

class _TransferOwnershipDialogState
    extends ConsumerState<_TransferOwnershipDialog> {
  String _selectedMemberId = '';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.familyAdmins.isNotEmpty) {
      _selectedMemberId = widget.familyAdmins.first.id;
    }
  }

  Future<void> _submit() async {
    if (_selectedMemberId.isEmpty) {
      setState(() => _error = '请先邀请至少一位家庭管理员加入项目');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(opsRepositoryProvider)
          .transferOwnership(
            projectId: widget.project.id,
            targetMemberId: _selectedMemberId,
          );
      await ref
          .read(projectControllerProvider.notifier)
          .loadProjects(preferProjectId: widget.project.id);
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('项目所有权已转让')));
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('转让项目'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: widget.familyAdmins.isEmpty
              ? const Text('暂无其他家庭管理员，请先邀请家人加入。')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.project.name,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text('转让后对方成为所有者，你转为家庭管理员。'),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _selectedMemberId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: '接收人（家庭管理员）',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final m in widget.familyAdmins)
                          DropdownMenuItem(value: m.id, child: Text(m.name)),
                      ],
                      onChanged: (v) =>
                          setState(() => _selectedMemberId = v ?? ''),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        if (widget.familyAdmins.isNotEmpty)
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? '处理中...' : '确认转让'),
          ),
      ],
    );
  }
}

class _DeleteProjectDialog extends ConsumerStatefulWidget {
  const _DeleteProjectDialog({required this.project});
  final ProjectSummary project;

  @override
  ConsumerState<_DeleteProjectDialog> createState() =>
      _DeleteProjectDialogState();
}

class _DeleteProjectDialogState extends ConsumerState<_DeleteProjectDialog> {
  final _confirmCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_confirmCtrl.text.trim() != widget.project.name.trim()) {
      setState(() => _error = '请输入完整的项目名称「${widget.project.name}」以确认');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final dialogRoute = ModalRoute.of(context);
    try {
      await ref
          .read(opsRepositoryProvider)
          .deleteProject(
            projectId: widget.project.id,
            confirmName: _confirmCtrl.text.trim(),
          );
      await ref.read(projectControllerProvider.notifier).loadProjects();
      if (mounted &&
          (dialogRoute?.isActive ?? false) &&
          Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('永久删除项目'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('将永久删除「${widget.project.name}」的全部记录、照片与账本，无法恢复。建议先导出档案。'),
              const SizedBox(height: 12),
              TextField(
                controller: _confirmCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: '请输入项目名称确认',
                  hintText: widget.project.name,
                  border: const OutlineInputBorder(),
                  errorText: _error,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? '删除中...' : '永久删除'),
        ),
      ],
    );
  }
}

class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog();

  @override
  ConsumerState<_DeleteAccountDialog> createState() =>
      _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  final _pwdCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_pwdCtrl.text.isEmpty) {
      setState(() => _error = '请输入当前登录密码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final dialogRoute = ModalRoute.of(context);
    try {
      await ref
          .read(authControllerProvider.notifier)
          .deleteAccount(_pwdCtrl.text);
      if (mounted &&
          (dialogRoute?.isActive ?? false) &&
          Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('注销当前账号'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('注销将清除账号与本机缓存，且无法登录。请先处理名下项目。'),
              const SizedBox(height: 12),
              TextField(
                controller: _pwdCtrl,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: '当前登录密码',
                  border: const OutlineInputBorder(),
                  errorText: _error,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? '处理中...' : '确认注销'),
        ),
      ],
    );
  }
}

class _CreateInvitationDialog extends ConsumerStatefulWidget {
  const _CreateInvitationDialog({required this.isOwner});
  final bool isOwner;

  @override
  ConsumerState<_CreateInvitationDialog> createState() =>
      _CreateInvitationDialogState();
}

class _CreateInvitationDialogState
    extends ConsumerState<_CreateInvitationDialog> {
  late String _role;
  bool _loading = false;
  String? _generatedCode;
  String? _error;

  @override
  void initState() {
    super.initState();
    _role = widget.isOwner ? 'family_admin' : 'collaborator';
  }

  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final inv = await ref
          .read(projectControllerProvider.notifier)
          .createInvitation(role: _role);
      if (mounted) {
        setState(() => _generatedCode = inv.code ?? '');
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final roleDesc = switch (_role) {
      'family_admin' => '可管理预算、采购、验收与外部成员。',
      'collaborator' => '工长或设计师，仅见共享施工，不见价格。',
      _ => '只读查看共享进度与记录。',
    };

    if (_generatedCode != null) {
      return AlertDialog(
        title: const Text('已生成邀请码'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${roleDisplayName(_role)} · 24 小时内有效，仅可使用一次：',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              SelectableText(_generatedCode!, style: tt.headlineSmall),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _generatedCode!));
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('邀请码已复制')));
              }
            },
            icon: const Icon(Icons.copy),
            label: const Text('复制'),
          ),
        ],
      );
    }

    return AlertDialog(
      title: const Text('邀请成员加入项目'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _role,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '成员角色',
                  border: OutlineInputBorder(),
                ),
                items: [
                  if (widget.isOwner)
                    const DropdownMenuItem(
                      value: 'family_admin',
                      child: Text('家庭管理员'),
                    ),
                  const DropdownMenuItem(
                    value: 'collaborator',
                    child: Text('外部协作者'),
                  ),
                  const DropdownMenuItem(value: 'guest', child: Text('访客')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _role = v);
                },
              ),
              const SizedBox(height: 10),
              Text(
                roleDesc,
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
              Text(
                '预算、账本、合同与私密记录仅家人可见。',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: tt.bodySmall?.copyWith(color: cs.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _loading ? null : _generate,
          child: Text(_loading ? '生成中...' : '生成邀请码'),
        ),
      ],
    );
  }
}

class _RenameProjectDialog extends ConsumerStatefulWidget {
  const _RenameProjectDialog({required this.project});

  final ProjectSummary project;

  @override
  ConsumerState<_RenameProjectDialog> createState() =>
      _RenameProjectDialogState();
}

class _RenameProjectDialogState extends ConsumerState<_RenameProjectDialog> {
  late final TextEditingController _nameCtrl;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.project.name);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || name.runes.length > 120) {
      setState(() => _error = '请填写 1 至 120 字的项目名称');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(projectControllerProvider.notifier)
          .renameProject(name, projectId: widget.project.id);
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('项目名称已更新')));
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('重命名项目'),
      content: SizedBox(
        width: 400,
        child: TextField(
          controller: _nameCtrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: '项目名称',
            hintText: '例如：幸福里 1202',
            border: const OutlineInputBorder(),
            errorText: _error,
          ),
          onSubmitted: _busy ? null : (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
