import 'package:material_ui/material_ui.dart';
import '../core/core.dart';

/// Translucent glass medicine card (28px radius, no BackdropFilter for smooth scrolling)
/// featuring upper cream/mint artwork area, solid warning Rx badge, category chip,
/// quick favorite heart toggle, and crisp typography hierarchy.
class PharmaMedicineCard extends StatefulWidget {
  const PharmaMedicineCard({
    super.key,
    required this.name,
    required this.subtitle,
    required this.dosageLabel,
    this.imageUrl,
    this.categoryBadge,
    this.rxLabel = 'Rx',
    this.requiresPrescription = false,
    this.highlighted = false,
    this.showFavoriteButton = true,
    this.onTap,
  });

  final String name;
  final String subtitle;
  final String dosageLabel;
  final String? imageUrl;
  final String? categoryBadge;
  final String rxLabel;
  final bool requiresPrescription;
  final bool highlighted;
  final bool showFavoriteButton;
  final VoidCallback? onTap;

  @override
  State<PharmaMedicineCard> createState() => _PharmaMedicineCardState();
}

class _PharmaMedicineCardState extends State<PharmaMedicineCard> {
  bool _isFavorite = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? (widget.highlighted
            ? AppColors.darkSurfaceElevated
            : AppColors.darkSurface)
        : (widget.highlighted
            ? Color.alphaBlend(
                AppColors.creamHeroTint.withValues(alpha: 0.45),
                AppColors.lightSurface,
              )
            : AppColors.lightSurfaceGlass);
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final imageSurface = isDark
        ? AppColors.darkSurfaceElevated
        : (widget.highlighted
            ? AppColors.creamHeroTint.withValues(alpha: 0.85)
            : AppColors.lightSurfaceVariant);
    final emphasisColor = isDark ? AppColors.darkMintText : AppColors.primary;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
        border: Border.all(color: borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.black : AppColors.primary)
                .withValues(alpha: isDark ? 0.24 : 0.06),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Upper artwork area with category pill, favorite toggle & solid warning Rx badge
                Container(
                  height: 110,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: imageSurface,
                    borderRadius:
                        BorderRadius.circular(AppSpacing.radiusCardMin - 6),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (widget.imageUrl != null &&
                          widget.imageUrl!.isNotEmpty)
                        Image.network(
                          widget.imageUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _MedicineArtwork(
                            highlighted: widget.highlighted,
                          ),
                        )
                      else
                        _MedicineArtwork(highlighted: widget.highlighted),
                      if (widget.categoryBadge != null)
                        PositionedDirectional(
                          top: AppSpacing.xs,
                          start: AppSpacing.xs,
                          end: widget.showFavoriteButton ? 40 : AppSpacing.xs,
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.xs + 2,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.black.withValues(alpha: 0.40)
                                    : Colors.white.withValues(alpha: 0.88),
                                borderRadius: BorderRadius.circular(
                                  AppSpacing.radiusPill,
                                ),
                              ),
                              child: Text(
                                widget.categoryBadge!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      fontSize: 11,
                                      color: isDark
                                          ? Colors.white
                                          : AppColors.lightPrimaryText,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                          ),
                        ),
                      if (widget.showFavoriteButton)
                        PositionedDirectional(
                          top: AppSpacing.xs,
                          end: AppSpacing.xs,
                          child: GestureDetector(
                            onTap: () =>
                                setState(() => _isFavorite = !_isFavorite),
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isDark
                                    ? Colors.black.withValues(alpha: 0.35)
                                    : Colors.white.withValues(alpha: 0.85),
                              ),
                              child: Icon(
                                _isFavorite
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: 16,
                                color: _isFavorite
                                    ? AppColors.danger
                                    : (isDark
                                        ? AppColors.darkPrimaryText
                                        : AppColors.lightPrimaryText),
                              ),
                            ),
                          ),
                        ),
                      if (widget.requiresPrescription)
                        PositionedDirectional(
                          bottom: AppSpacing.xs,
                          end: AppSpacing.xs,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs + 2,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.warning,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusPill,
                              ),
                            ),
                            child: Text(
                              widget.rxLabel,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    fontSize: 11,
                                    color: AppColors.lightPrimaryText,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  widget.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Spacer(),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  widget.dosageLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textDirection:
                      RegExp(r'[\u0600-\u06FF]').hasMatch(widget.dosageLabel)
                          ? null
                          : TextDirection.ltr,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: emphasisColor,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MedicineArtwork extends StatelessWidget {
  const _MedicineArtwork({required this.highlighted});

  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.darkAccent : AppColors.primary;

    return Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: highlighted ? 0.16 : 0.12),
            ),
          ),
          Transform.rotate(
            angle: -0.45,
            child: Icon(
              Icons.medication_rounded,
              size: 46,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}
