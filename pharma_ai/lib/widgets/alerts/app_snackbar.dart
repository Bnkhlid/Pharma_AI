import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'app_alert_theme.dart';

/// Modern top-sliding, glass-styled notification toast with auto-dismiss and
/// swipe-to-dismiss (up or horizontal) that renders cleanly above modals and
/// never blocks taps underneath once dismissed.
class AppSnackBar {
  const AppSnackBar._();

  static OverlayEntry? _activeEntry;
  static void Function()? _dismissActive;

  static void dismissCurrent() {
    _dismissActive?.call();
    _dismissActive = null;
    try {
      _activeEntry?.remove();
    } catch (_) {}
    _activeEntry = null;
  }

  static void show(
    BuildContext context, {
    required String message,
    AppAlertType type = AppAlertType.info,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 4),
    bool aboveBottomNav = false,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    dismissCurrent();

    final palette = AppAlertPalette.resolve(context, type);
    final effectiveIcon = icon ?? palette.icon;
    late final OverlayEntry entry;

    entry = OverlayEntry(
      builder: (overlayContext) {
        final topInset = MediaQuery.viewPaddingOf(overlayContext).top;
        return Positioned(
          top: topInset + 10,
          left: 14,
          right: 14,
          child: _TopToastBanner(
            message: message,
            palette: palette,
            icon: effectiveIcon,
            actionLabel: actionLabel,
            onAction: onAction,
            duration: duration,
            onRegisterDismiss: (fn) => _dismissActive = fn,
            onDismissed: () {
              if (identical(_activeEntry, entry)) {
                _activeEntry = null;
                _dismissActive = null;
              }
              try {
                entry.remove();
              } catch (_) {}
            },
          ),
        );
      },
    );

    _activeEntry = entry;
    overlay.insert(entry);
  }
}

class _TopToastBanner extends StatefulWidget {
  const _TopToastBanner({
    required this.message,
    required this.palette,
    required this.icon,
    required this.duration,
    required this.onDismissed,
    required this.onRegisterDismiss,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final AppAlertPalette palette;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
  final VoidCallback onDismissed;
  final void Function(VoidCallback) onRegisterDismiss;

  @override
  State<_TopToastBanner> createState() => _TopToastBannerState();
}

class _TopToastBannerState extends State<_TopToastBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;
  Timer? _autoTimer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 180),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -1.1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);

    widget.onRegisterDismiss(_immediateCancel);
    _controller.forward();
    _autoTimer = Timer(widget.duration, _animateOutAndRemove);
  }

  void _immediateCancel() {
    _autoTimer?.cancel();
    _closing = true;
  }

  Future<void> _animateOutAndRemove() async {
    if (_closing || !mounted) return;
    _closing = true;
    _autoTimer?.cancel();
    try {
      await _controller.reverse();
    } catch (_) {}
    if (mounted) widget.onDismissed();
  }

  void _handleSwipeDismiss(DismissDirection _) {
    if (_closing) return;
    _closing = true;
    _autoTimer?.cancel();
    widget.onDismissed();
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SlideTransition(
      position: _slide,
      child: FadeTransition(
        opacity: _fade,
        child: Material(
          type: MaterialType.transparency,
          child: Dismissible(
            key: ValueKey<int>(hashCode),
            direction: DismissDirection.up,
            onDismissed: _handleSwipeDismiss,
            child: Dismissible(
              key: ValueKey<String>('h_$hashCode'),
              direction: DismissDirection.horizontal,
              onDismissed: _handleSwipeDismiss,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Color.alphaBlend(
                              p.accent.withValues(alpha: 0.14),
                              const Color(0xEE132732),
                            )
                          : Color.alphaBlend(
                              p.accent.withValues(alpha: 0.08),
                              const Color(0xF5FFFFFF),
                            ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.34),
                        width: 1.1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isDark ? 0.32 : 0.10,
                          ),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: p.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(widget.icon, color: p.accent, size: 19),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.message,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                        ),
                        if (widget.actionLabel != null &&
                            widget.onAction != null) ...[
                          const SizedBox(width: 6),
                          TextButton(
                            onPressed: () {
                              widget.onAction!.call();
                              _animateOutAndRemove();
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: p.accent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: const Size(0, 36),
                            ),
                            child: Text(
                              widget.actionLabel!,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                        IconButton(
                          tooltip: 'Dismiss',
                          onPressed: _animateOutAndRemove,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
