import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/core.dart';
import '../../models/invite_code_model.dart';
import '../../widgets/widgets.dart';

/// Camera + gallery QR scanner that returns a strictly validated 8-character
/// pharmacist invite code (or `null` when cancelled).
class InviteQrScannerScreen extends StatefulWidget {
  const InviteQrScannerScreen({super.key});

  @override
  State<InviteQrScannerScreen> createState() => _InviteQrScannerScreenState();
}

class _InviteQrScannerScreenState extends State<InviteQrScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    formats: const [BarcodeFormat.qrCode],
  );
  final ImagePicker _picker = ImagePicker();
  bool _handled = false;
  bool _picking = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleRawValue(String? raw) {
    if (_handled) return;
    final l10n = AppLocalizations.of(context);
    final parsed = InviteCode.parseQrPayload(raw);
    if (parsed == null) {
      if (mounted) {
        setState(() => _error = l10n.get('qrInvalidError'));
      }
      return;
    }
    _handled = true;
    Navigator.of(context).pop(parsed);
  }

  Future<void> _pickFromGallery() async {
    if (_picking || _handled) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final file = await _picker.pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return;
      final capture = await _controller.analyzeImage(file.path);
      if (!mounted) return;
      final barcodes = capture?.barcodes ?? const <Barcode>[];
      if (barcodes.isEmpty) {
        setState(() => _error = l10n.get('qrNotFoundInImage'));
        return;
      }
      final raw = barcodes.first.rawValue;
      _handleRawValue(raw);
    } catch (_) {
      if (mounted) {
        setState(() => _error = l10n.get('qrNotFoundInImage'));
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final bottomPad = AppSpacing.sheetBottomPadding(context, extra: AppSpacing.md);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.65),
        foregroundColor: Colors.white,
        title: Text(l10n.get('qrScanTitle')),
        actions: [
          IconButton(
            tooltip: 'Torch',
            onPressed: () => _controller.toggleTorch(),
            icon: ValueListenableBuilder<MobileScannerState>(
              valueListenable: _controller,
              builder: (_, state, _) {
                final on = state.torchState == TorchState.on;
                return Icon(
                  on ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                );
              },
            ),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              if (_handled || capture.barcodes.isEmpty) return;
              _handleRawValue(capture.barcodes.first.rawValue);
            },
            errorBuilder: (ctx, error) {
              return Container(
                color: AppColors.darkBackground,
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.no_photography_outlined,
                        size: 56,
                        color: AppColors.darkAccent,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        l10n.get('qrCameraDeniedTitle'),
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(color: Colors.white),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        l10n.get('qrCameraDeniedBody'),
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: AppColors.darkMintText),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      PharmaPrimaryButton(
                        label: l10n.get('qrPickGallery'),
                        icon: Icons.photo_library_outlined,
                        isLoading: _picking,
                        onPressed: _pickFromGallery,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(
                          l10n.get('qrUseManualEntry'),
                          style: const TextStyle(color: AppColors.darkMintText),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          // Clear centered rounded scan frame guidance
          IgnorePointer(
            child: Center(
              child: Container(
                width: 248,
                height: 248,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
                  border: Border.all(
                    color: AppColors.darkAccent,
                    width: 3,
                  ),
                ),
              ),
            ),
          ),
          // Bottom hint + gallery + cancel controls above system navigation inset
          Positioned(
            left: AppSpacing.md,
            right: AppSpacing.md,
            bottom: bottomPad,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  MedicalSafetyBanner(
                    message: _error!,
                    icon: Icons.error_outline_rounded,
                    type: AppAlertType.error,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.darkBackground.withValues(alpha: 0.84),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
                    border: Border.all(color: AppColors.darkBorder),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.get('qrScanHint'),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: Colors.white),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: AppColors.darkAccent),
                                minimumSize: const Size.fromHeight(48),
                              ),
                              onPressed: _picking ? null : _pickFromGallery,
                              icon: const Icon(Icons.photo_library_outlined, size: 18),
                              label: Text(
                                l10n.get('gallery'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                minimumSize: const Size.fromHeight(48),
                              ),
                              onPressed: () => Navigator.of(context).pop(),
                              child: Text(l10n.cancel),
                            ),
                          ),
                        ],
                      ),
                    ],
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
