import 'package:material_ui/material_ui.dart';

class TagItem<T> {
  const TagItem(this.value, this.label, {this.tooltip});

  final T value;
  final String label;
  final String? tooltip;
}

/// 横向滚动的标签选择器；用于顶部标签页与筛选条，避免窄屏换行挤占高度。
class HorizontalTagSelector<T> extends StatelessWidget {
  const HorizontalTagSelector({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.deselectable = false,
  });

  final List<TagItem<T>> items;
  final T? selected;
  final ValueChanged<T?> onSelected;
  final bool deselectable;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            _buildChip(items[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildChip(TagItem<T> item) {
    final isSelected = selected == item.value;
    final key = ValueKey<String>('tag:${item.value ?? '__all__'}');
    final label = Text(item.label, softWrap: false, maxLines: 1);
    final Widget chip = deselectable
        ? FilterChip(
            key: key,
            label: label,
            selected: isSelected,
            showCheckmark: false,
            onSelected: (_) => onSelected(isSelected ? null : item.value),
          )
        : ChoiceChip(
            key: key,
            label: label,
            selected: isSelected,
            showCheckmark: false,
            onSelected: (_) => onSelected(item.value),
          );
    final tooltip = item.tooltip;
    return tooltip == null ? chip : Tooltip(message: tooltip, child: chip);
  }
}

/// 自定义横向标签行：用于需要混合多种筛选维度的筛选条。
class HorizontalTagBar extends StatelessWidget {
  const HorizontalTagBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}
