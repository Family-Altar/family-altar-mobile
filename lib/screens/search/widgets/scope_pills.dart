import 'package:family_altar/screens/search/domain/search_scope.dart';
import 'package:family_altar/theme/app_colors.dart';
import 'package:family_altar/theme/app_fonts.dart';
import 'package:flutter/material.dart';

/// Horizontally scrolling row of volume filter pills.
class ScopePills extends StatelessWidget {
  const ScopePills({
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final SearchScope selected;
  final ValueChanged<SearchScope> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          for (final scope in SearchScope.values) ...[
            if (scope != SearchScope.values.first) const SizedBox(width: 8),
            ChoiceChip(
              label: Text(scope.label),
              selected: scope == selected,
              showCheckmark: false,
              onSelected: (_) {
                if (scope != selected) onSelected(scope);
              },
              labelStyle: AppFonts.normal(
                context,
                size: FontSize.small,
              ).copyWith(
                color:
                    scope == selected
                        ? context.backgroundColor
                        : context.textColor,
                fontWeight:
                    scope == selected ? FontWeight.bold : FontWeight.normal,
              ),
              backgroundColor: context.backgroundColor,
              selectedColor: context.accent,
              side: BorderSide(
                color:
                    scope == selected
                        ? context.accent
                        : context.calendarCellBorder.withValues(alpha: 0.5),
              ),
              shape: const StadiumBorder(),
            ),
          ],
        ],
      ),
    );
  }
}
