import 'package:material_ui/material_ui.dart';

/// 必填字段标签：统一用红色小星号替代啰嗦的「（必填）/（选填）」。
Widget requiredLabel(BuildContext context, String text) {
  final cs = Theme.of(context).colorScheme;
  return Text.rich(
    TextSpan(
      text: text,
      children: [
        TextSpan(
          text: ' *',
          style: TextStyle(color: cs.error),
        ),
      ],
    ),
  );
}

/// 表单中低频选填字段的默认折叠分组，降低首屏填写压力。
class OptionalFormSection extends StatelessWidget {
  const OptionalFormSection({
    super.key,
    this.title = '更多选填',
    this.summary,
    this.initiallyExpanded = false,
    required this.child,
  });

  final String title;
  final String? summary;
  final bool initiallyExpanded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        tilePadding: const EdgeInsets.symmetric(horizontal: 2),
        childrenPadding: const EdgeInsets.only(top: 8, bottom: 4),
        title: Row(
          children: [
            Text(
              title,
              style: tt.titleSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (summary != null && summary!.isNotEmpty) ...[
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  summary!,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ],
        ),
        children: [child],
      ),
    );
  }
}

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
        bottom: submitLabel == null,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                if (subtitle != null && subtitle!.isNotEmpty) ...[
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
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: submitLabel == null
          ? null
          : SafeArea(
              top: false,
              child: Container(
                decoration: BoxDecoration(
                  color: cs.surface,
                  border: Border(
                    top: BorderSide(color: cs.outlineVariant, width: 0.5),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: submitting || onSubmit == null
                            ? null
                            : onSubmit,
                        child: submitting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(submitLabel!),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
