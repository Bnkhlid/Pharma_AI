import 'alerts/alerts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/core.dart';

/// Large, readable, scrollable result box shared by AI Assistant replies,
/// Drug Interaction Checker results, and Prescription OCR drafts.
/// Includes Save, Copy, Share (system share sheet, text-only), and full-screen Expand.
class PharmaResultBox extends StatelessWidget {
  const PharmaResultBox({
    super.key,
    this.title,
    this.header,
    required this.markdownBody,
    this.shareText,
    this.maxHeight = 420,
    this.providerBadge,
    this.isSaved = false,
    this.onSave,
    this.borderColor,
    this.backgroundColor,
    this.footer,
    this.isExpandedView = false,
  });

  final String? title;
  final Widget? header;
  final String markdownBody;
  final String? shareText;
  final double maxHeight;
  final String? providerBadge;
  final bool isSaved;
  final VoidCallback? onSave;
  final Color? borderColor;
  final Color? backgroundColor;
  final Widget? footer;
  final bool isExpandedView;

  static final RegExp _arabicRe = RegExp(r'[\u0600-\u06FF]');

  static Future<void> copyText(BuildContext context, String text) async {
    final l10n = AppLocalizations.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    AppSnackBar.show(
      context,
      type: AppAlertType.success,
      icon: Icons.check_rounded,
      message: l10n.isArabic ? 'تم النسخ' : 'Copied',
      duration: const Duration(seconds: 2),
      aboveBottomNav: true,
    );
  }

  static Future<void> sharePlainText(BuildContext context, String text) async {
    try {
      await SharePlus.instance.share(ShareParams(text: text));
    } catch (_) {
      if (context.mounted) await copyText(context, text);
    }
  }

  MarkdownStyleSheet _mdStyle(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final onSurface = theme.colorScheme.onSurface;
    final accent = isDark ? AppColors.darkAccent : AppColors.primary;
    final codeBg =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceVariant;
    final base = (theme.textTheme.bodyLarge ?? const TextStyle(fontSize: 15.5))
        .copyWith(color: onSurface, height: 1.55);

    return MarkdownStyleSheet(
      p: base,
      pPadding: const EdgeInsets.only(bottom: 8),
      strong: base.copyWith(fontWeight: FontWeight.w700, color: onSurface),
      h1: (theme.textTheme.titleLarge ?? const TextStyle(fontSize: 20))
          .copyWith(color: accent, fontWeight: FontWeight.w700, height: 1.35),
      h2: (theme.textTheme.titleMedium ?? const TextStyle(fontSize: 17))
          .copyWith(color: accent, fontWeight: FontWeight.w700, height: 1.35),
      h3: (theme.textTheme.titleMedium ?? const TextStyle(fontSize: 15.5))
          .copyWith(color: accent, fontWeight: FontWeight.w700, height: 1.35),
      listBullet: base.copyWith(color: accent, fontWeight: FontWeight.w700),
      listIndent: 18,
      blockSpacing: 8,
      code: base.copyWith(
        fontFamily: 'monospace',
        fontSize: 13.5,
        backgroundColor: codeBg,
      ),
      blockquoteDecoration: BoxDecoration(
        color: codeBg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
    );
  }

  void _openExpanded(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(
            title: Text(title ?? (l10n.isArabic ? 'النتيجة الكاملة' : 'Full Result')),
            actions: [
              IconButton(
                tooltip: l10n.isArabic ? 'نسخ' : 'Copy',
                icon: const Icon(Icons.copy_rounded),
                onPressed: () => copyText(ctx, shareText ?? markdownBody),
              ),
              IconButton(
                tooltip: l10n.isArabic ? 'مشاركة' : 'Share',
                icon: const Icon(Icons.share_outlined),
                onPressed: () => sharePlainText(ctx, shareText ?? markdownBody),
              ),
            ],
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: PharmaResultBox(
                title: title,
                header: header,
                markdownBody: markdownBody,
                shareText: shareText,
                providerBadge: providerBadge,
                isSaved: isSaved,
                onSave: onSave,
                borderColor: borderColor,
                backgroundColor: backgroundColor,
                footer: footer,
                isExpandedView: true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = backgroundColor ??
        (isDark
            ? AppColors.darkSurfaceElevated
            : Colors.white.withValues(alpha: 0.94));
    final border = borderColor ??
        (isDark ? AppColors.darkBorder : AppColors.lightBorder);
    final isRtlContent = _arabicRe.hasMatch(markdownBody);
    final textToExport = shareText ?? markdownBody;

    final bodyContent = Directionality(
      textDirection: isRtlContent ? TextDirection.rtl : TextDirection.ltr,
      child: MarkdownBody(
        data: markdownBody,
        selectable: true,
        styleSheet: _mdStyle(context),
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
        border: Border.all(color: border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(AppSpacing.md + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (header != null) ...[
            header!,
            const SizedBox(height: AppSpacing.sm),
          ] else if (title != null && title!.isNotEmpty) ...[
            Text(
              title!,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          if (isExpandedView)
            bodyContent
          else
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: SingleChildScrollView(child: bodyContent),
            ),
          if (footer != null) ...[
            const SizedBox(height: AppSpacing.sm),
            footer!,
          ],
          const SizedBox(height: AppSpacing.sm),
          const Divider(height: 1),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              Wrap(
                spacing: 2,
                runSpacing: 2,
                children: [
                  if (onSave != null)
                    _ResultActionButton(
                      icon: isSaved
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      label: isSaved
                          ? (l10n.isArabic ? 'محفوظ' : 'Saved')
                          : l10n.save,
                      active: isSaved,
                      onTap: onSave!,
                    ),
                  _ResultActionButton(
                    icon: Icons.copy_rounded,
                    label: l10n.isArabic ? 'نسخ' : 'Copy',
                    onTap: () => copyText(context, textToExport),
                  ),
                  _ResultActionButton(
                    icon: Icons.share_outlined,
                    label: l10n.isArabic ? 'مشاركة' : 'Share',
                    onTap: () => sharePlainText(context, textToExport),
                  ),
                  if (!isExpandedView)
                    _ResultActionButton(
                      icon: Icons.open_in_full_rounded,
                      label: l10n.isArabic ? 'توسيع' : 'Expand',
                      onTap: () => _openExpanded(context),
                    ),
                ],
              ),
              if (providerBadge != null && providerBadge!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                  ),
                  child: Text(
                    providerBadge!,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? AppColors.darkMintText
                              : AppColors.primary,
                        ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResultActionButton extends StatelessWidget {
  const _ResultActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = active
        ? AppColors.success
        : (isDark ? AppColors.darkMintText : AppColors.primary);

    return InkWell(
      borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
