import 'package:material_ui/material_ui.dart';

import '../core/core.dart';

/// Petrol/white glass "Pharmacy prescription label" component with a perforated
/// dashed top edge and rotated outlined Rx stamp (no pink/red filled boxes).
class PharmacyPrescriptionLabel extends StatelessWidget {
  const PharmacyPrescriptionLabel({
    super.key,
    required this.isPsychiatry,
  });

  final bool isPsychiatry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final borderColor = isDark
        ? AppColors.darkAccent.withValues(alpha: 0.42)
        : AppColors.primary.withValues(alpha: 0.28);
    final surfaceColor = isDark
        ? AppColors.darkSurfaceElevated
        : Colors.white.withValues(alpha: 0.94);
    final stampColor = isPsychiatry
        ? (isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309))
        : (isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706));
    final emphasisColor = isDark
        ? const Color(0xFFFCA5A5)
        : const Color(0xFFB42318);
    final iconColor = isDark ? AppColors.darkAccent : AppColors.primary;

    final title = isAr
        ? 'وصفة وإشراف طبي'
        : 'Prescription & supervision';

    final rows = isPsychiatry
        ? [
            (
              Icons.assignment_outlined,
              isAr
                  ? 'يُصرف بوصفة طبية وتحت إشراف الطبيب النفسي فقط.'
                  : 'Dispensed by prescription under psychiatric supervision only.',
              false,
            ),
            (
              Icons.pause_circle_outline_rounded,
              isAr
                  ? 'لا توقف الدواء أو تعدّل الجرعة فجأة.'
                  : 'Do not stop the medicine or change the dose abruptly.',
              false,
            ),
            (
              Icons.emergency_outlined,
              isAr
                  ? 'اطلب مساعدة طبية عاجلة فوراً إذا شعرت أنك قد تؤذي نفسك.'
                  : 'Seek urgent medical help immediately if you feel you might harm yourself.',
              true,
            ),
          ]
        : [
            (
              Icons.assignment_outlined,
              isAr
                  ? 'يُصرف بوصفة طبية معتمدة فقط.'
                  : 'Dispensed with a valid prescription only.',
              false,
            ),
            (
              Icons.medical_information_outlined,
              isAr
                  ? 'التزم بالجرعة والمدة المحددة من الطبيب أو الصيدلي.'
                  : 'Follow the exact dose and duration prescribed by your doctor or pharmacist.',
              false,
            ),
            (
              Icons.report_problem_outlined,
              isAr
                  ? 'أبلغ طبيبك أو الصيدلي فوراً عند ظهور أي أعراض غير معتادة.'
                  : 'Contact your doctor or pharmacist promptly if unusual symptoms occur.',
              false,
            ),
          ];

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CustomPaint(
            size: const Size(double.infinity, 10),
            painter: _PerforatedEdgePainter(
              color: borderColor,
              dashColor: isDark
                  ? AppColors.darkMintText.withValues(alpha: 0.35)
                  : AppColors.primary.withValues(alpha: 0.35),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Transform.rotate(
                      angle: -0.08,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(color: stampColor, width: 1.6),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Rx',
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: stampColor,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? AppColors.darkMintText
                                  : AppColors.primary,
                            ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                ...rows.map(
                  (row) => Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 24,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(
                              row.$1,
                              size: 17,
                              color: row.$3 ? emphasisColor : iconColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            row.$2,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  height: 1.45,
                                  fontWeight:
                                      row.$3 ? FontWeight.w700 : FontWeight.w500,
                                  color: row.$3
                                      ? emphasisColor
                                      : Theme.of(context).colorScheme.onSurface,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PerforatedEdgePainter extends CustomPainter {
  const _PerforatedEdgePainter({
    required this.color,
    required this.dashColor,
  });

  final Color color;
  final Color dashColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = dashColor
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    const dashWidth = 6.0;
    const dashSpace = 5.0;
    double startX = 10.0;
    final y = size.height * 0.7;
    while (startX < size.width - 10) {
      canvas.drawLine(
        Offset(startX, y),
        Offset((startX + dashWidth).clamp(0, size.width - 10), y),
        paint,
      );
      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _PerforatedEdgePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.dashColor != dashColor;
}
