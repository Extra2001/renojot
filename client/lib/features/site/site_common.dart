import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';

Future<bool> confirmAndDeleteSiteItem(
  BuildContext context, {
  required String title,
  required String content,
  required Future<void> Function() onDelete,
  required String doneMessage,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(content),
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
  if (ok != true || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await onDelete();
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(doneMessage)));
    return true;
  } on AppError catch (e) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}
