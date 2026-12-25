import 'package:material_ui/material_ui.dart';

/// 独立表单页面骨架：信息量较大的录入不再塞进窄弹窗。
class AppFormPage extends StatelessWidget {
  const AppFormPage({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.submitLabel,
    this.onSubmit,
    this.submitting = false,
    this.error,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final String? submitLabel;
  final VoidCallback? onSubmit;
  final bool submitting;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                if (subtitle != null) ...[
                  Text(
                    subtitle!,
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                ],
                child,
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(error!, style: tt.bodySmall?.copyWith(color: cs.error)),
                ],
                if (submitLabel != null) ...[
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: submitting || onSubmit == null ? null : onSubmit,
                    child: submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(submitLabel!),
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
