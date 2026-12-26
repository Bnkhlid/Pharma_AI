import 'package:material_ui/material_ui.dart';
import '../core/core.dart';

/// Horizontal scrollable row of translucent glass pill filter chips.
class PharmaFilterChips extends StatelessWidget {
  const PharmaFilterChips({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<String> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Warm brown selected chip accent for category chips (petrol + mint + brown harmony)
    final selectedBg = isDark ? AppColors.darkAccent : AppColors.primary;
    final selectedFg = isDark ? AppColors.darkBackground : Colors.white;
    final unselectedBg =
        isDark ? AppColors.darkSurface : AppColors.lightSurfaceGlass;
    final unselectedBorder =
        isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return SizedBox(
      height: AppSpacing.minTouchTarget,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
        itemBuilder: (context, index) {
          final isSelected = index == selectedIndex;
          return Material(
            color: isSelected ? selectedBg : unselectedBg,
            borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
            child: InkWell(
              onTap: () => onSelected(index),
              borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
              child: Container(
                alignment: Alignment.center,
                padding:
                    const EdgeInsets.symmetric(horizontal: AppSpacing.md + 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                  border: isSelected
                      ? null
                      : Border.all(color: unselectedBorder, width: 1),
                ),
                child: Text(
                  items[index],
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: isSelected
                            ? selectedFg
                            : Theme.of(context).colorScheme.onSurface,
                      ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
