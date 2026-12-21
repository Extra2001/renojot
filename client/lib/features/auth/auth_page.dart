import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/config/app_config.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/features/auth/auth_controller.dart';

class AuthPage extends ConsumerStatefulWidget {
  const AuthPage({super.key});

  @override
  ConsumerState<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends ConsumerState<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _inviteController = TextEditingController();

  bool _isRegister = false;
  bool _obscurePassword = true;
  bool _showInviteField = false;

  @override
  void initState() {
    super.initState();
    final pending = ref.read(authControllerProvider).pendingInviteCode;
    if (pending.isNotEmpty) {
      _inviteController.text = pending;
      _showInviteField = true;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    _inviteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final authCtrl = ref.read(authControllerProvider.notifier);

    final inviteCode = _inviteController.text.trim();
    if (inviteCode.isNotEmpty) {
      await authCtrl.setPendingInviteCode(inviteCode);
    }

    if (_isRegister) {
      await authCtrl.register(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        name: _nameController.text.trim(),
        inviteCode: inviteCode,
      );
    } else {
      await authCtrl.login(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) =>
          _ForgotPasswordDialog(initialEmail: _emailController.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('${AppConfig.appNameZh} · ${AppConfig.appNameEn}'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(AppConfig.appNameZh, style: tt.headlineMedium),
                    const SizedBox(height: 4),
                    Text(
                      AppConfig.slogan,
                      style: tt.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment<bool>(value: false, label: Text('登录')),
                        ButtonSegment<bool>(value: true, label: Text('注册')),
                      ],
                      selected: {_isRegister},
                      onSelectionChanged: (v) {
                        setState(() => _isRegister = v.first);
                      },
                    ),
                    const SizedBox(height: 20),
                    if (_isRegister) ...[
                      TextFormField(
                        controller: _nameController,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: '称呼 / 昵称',
                          hintText: '例如：家人甲',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (!_isRegister) return null;
                          if (value == null || value.trim().isEmpty) {
                            return '请输入称呼，方便家人识别记录人';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: '邮箱',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        final v = value?.trim() ?? '';
                        if (v.isEmpty || !v.contains('@')) {
                          return '请输入有效邮箱地址';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      autofillHints: _isRegister
                          ? const [AutofillHints.newPassword]
                          : const [AutofillHints.password],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) =>
                          authState.isBusy ? null : _submit(),
                      decoration: InputDecoration(
                        labelText: '密码',
                        helperText: _isRegister ? '至少 8 位字符' : null,
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                          onPressed: () {
                            setState(
                              () => _obscurePassword = !_obscurePassword,
                            );
                          },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (value) {
                        final v = value ?? '';
                        if (v.length < 8) {
                          return '密码长度至少为 8 位';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    if (!_showInviteField)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () =>
                              setState(() => _showInviteField = true),
                          icon: const Icon(Icons.key_outlined),
                          label: const Text('我有项目邀请码'),
                        ),
                      )
                    else ...[
                      const SizedBox(height: 4),
                      TextFormField(
                        controller: _inviteController,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: '项目邀请码（选填）',
                          hintText: '登录或注册后将自动进入邀请确认',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    if (authState.errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        authState.errorMessage!,
                        style: tt.bodyMedium?.copyWith(color: cs.error),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: authState.isBusy ? null : _submit,
                      child: authState.isBusy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_isRegister ? '注册并登录' : '登录'),
                    ),
                    if (!_isRegister) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: authState.isBusy
                              ? null
                              : _showForgotPasswordDialog,
                          child: const Text('忘记密码？'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ForgotPasswordDialog extends ConsumerStatefulWidget {
  const _ForgotPasswordDialog({required this.initialEmail});
  final String initialEmail;

  @override
  ConsumerState<_ForgotPasswordDialog> createState() =>
      _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends ConsumerState<_ForgotPasswordDialog> {
  late final TextEditingController _emailCtrl;
  bool _submitting = false;
  String? _resultMessage;
  String? _error;

  @override
  void initState() {
    super.initState();
    _emailCtrl = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = '请输入有效的注册邮箱');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final msg = await ref
          .read(authControllerProvider.notifier)
          .requestPasswordReset(email);
      if (mounted) setState(() => _resultMessage = msg);
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('找回密码'),
      content: SizedBox(
        width: 400,
        child: _resultMessage != null
            ? Text(_resultMessage!)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('请输入注册时使用的邮箱，系统将按当前环境配置发送或引导密码重置。'),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: '注册邮箱',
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
          child: Text(_resultMessage != null ? '关闭' : '取消'),
        ),
        if (_resultMessage == null)
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: Text(_submitting ? '提交中...' : '申请重置'),
          ),
      ],
    );
  }
}
