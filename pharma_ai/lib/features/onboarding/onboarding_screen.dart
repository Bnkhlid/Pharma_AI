import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';

/// 3-step Pharma AI Onboarding carousel with deep teal cards and generous spacing.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _controller = PageController();
  int _pageIndex = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finishOnboarding() {
    context.read<AppAuthProvider>().setPreAuthStep(PreAuthStep.accountType);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final slides = [
      (
        icon: Icons.medication_liquid_rounded,
        title: l10n.get('onboarding1Title'),
        body: l10n.get('onboarding1Body'),
      ),
      (
        icon: Icons.document_scanner_rounded,
        title: l10n.get('onboarding2Title'),
        body: l10n.get('onboarding2Body'),
      ),
      (
        icon: Icons.auto_awesome_rounded,
        title: l10n.get('onboarding3Title'),
        body: l10n.get('onboarding3Body'),
      ),
    ];

    final isLast = _pageIndex == slides.length - 1;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _finishOnboarding,
                    child: Text(l10n.skip),
                  ),
                ],
              ),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: slides.length,
                  onPageChanged: (value) => setState(() => _pageIndex = value),
                  itemBuilder: (context, index) {
                    final slide = slides[index];
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        PharmaGlassSurface(
                          useBlur: true,
                          creamTint: true,
                          borderRadius: AppSpacing.radiusCardXl,
                          child: SizedBox(
                            width: double.infinity,
                            height: 260,
                            child: Center(
                              child: Container(
                                width: 120,
                                height: 120,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.14),
                                ),
                                child: Icon(
                                  slide.icon,
                                  size: 62,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xl),
                        Text(
                          slide.title,
                          style: Theme.of(context).textTheme.headlineMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          slide.body,
                          style: Theme.of(context).textTheme.bodyLarge,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    );
                  },
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(slides.length, (index) {
                  final active = index == _pageIndex;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 28 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: active
                          ? Theme.of(context).colorScheme.secondary
                          : Theme.of(context).colorScheme.outline,
                      borderRadius:
                          BorderRadius.circular(AppSpacing.radiusPill),
                    ),
                  );
                }),
              ),
              const SizedBox(height: AppSpacing.lg),
              PharmaPrimaryButton(
                label: isLast ? l10n.getStarted : l10n.next,
                onPressed: () {
                  if (isLast) {
                    _finishOnboarding();
                  } else {
                    _controller.nextPage(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
