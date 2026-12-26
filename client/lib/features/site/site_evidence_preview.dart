import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/records/record_detail_view.dart';

class SiteEvidencePreview extends ConsumerWidget {
  const SiteEvidencePreview({
    super.key,
    required this.label,
    required this.evidence,
  });

  final String label;
  final EvidenceRecordSummary evidence;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final recCtrl = ref.read(recordControllerProvider.notifier);
    ref.watch(recordControllerProvider.select((s) => s.fileToken));
    final images = evidence.attachments
        .where((a) => a.isImage)
        .take(4)
        .toList();
    final metaParts = <String>[
      label,
      if (evidence.authorName.trim().isNotEmpty) evidence.authorName.trim(),
      if (evidence.created.trim().isNotEmpty)
        formatLocalDateTimeFull(evidence.created),
    ];

    final body = Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            metaParts.join(' · '),
            style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          if (evidence.content.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(evidence.content.trim(), style: tt.bodySmall),
          ],
          if (images.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final att in images)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 64,
                      height: 64,
                      color: cs.surfaceContainerHighest,
                      child: () {
                        final url = recCtrl.buildFileUrl(att, thumb: '320x320');
                        if (url == null) {
                          return const Icon(Icons.image_outlined);
                        }
                        return Image.network(
                          url,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.broken_image_outlined),
                        );
                      }(),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );

    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: evidence.id.isEmpty
            ? null
            : () {
                recCtrl.selectRecord(evidence.id);
                Navigator.of(context, rootNavigator: true).push<void>(
                  MaterialPageRoute(
                    builder: (_) => RecordDetailPage(recordId: evidence.id),
                  ),
                );
              },
        child: body,
      ),
    );
  }
}
