import 'dart:async';
import 'dart:ui';

import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:screen_brightness/screen_brightness.dart';

final class const EcoQrDialog({
  required final String title,
  required final String qrData,
  required final String copyCode,
  final String? subtitle,
  final String? partnerLabel,
  final String? statusLabel,
  final String? expiresLabel,
  super.key,
}) extends StatefulWidget {
  static Future<void> show(
    BuildContext context, {
    required String title,
    required String qrData,
    required String copyCode,
    String? subtitle,
    String? partnerLabel,
    String? statusLabel,
    String? expiresLabel,
  }) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Закрыть QR-код',
      barrierColor: Colors.transparent,
      transitionDuration: disableAnimations
          ? Duration.zero
          : EcoTheme.motionDuration,
      pageBuilder: (dialogContext, _, _) => EcoQrDialog(
        title: title,
        qrData: qrData,
        copyCode: copyCode,
        subtitle: subtitle,
        partnerLabel: partnerLabel,
        statusLabel: statusLabel,
        expiresLabel: expiresLabel,
      ),
      transitionBuilder: (context, anim, _, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: EcoTheme.motionCurve,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<EcoQrDialog> createState() => _EcoQrDialogState();
}

final class _EcoQrDialogState() extends State<EcoQrDialog> {
  bool _brightnessBoosted = false;
  bool _isDisposed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_boostBrightness());
  }

  Future<void> _boostBrightness() async {
    try {
      await ScreenBrightness.instance.setApplicationScreenBrightness(1.0);
      if (_isDisposed) {
        await ScreenBrightness.instance.resetApplicationScreenBrightness();
        return;
      }
      _brightnessBoosted = true;
    } on PlatformException {
      _brightnessBoosted = false;
    } on MissingPluginException {
      _brightnessBoosted = false;
    }
  }

  Future<void> _restoreBrightness() async {
    if (!_brightnessBoosted) {
      return;
    }
    _brightnessBoosted = false;
    try {
      await ScreenBrightness.instance.resetApplicationScreenBrightness();
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_restoreBrightness());
    super.dispose();
  }

  Future<void> _copyToClipboard() async {
    await Clipboard.setData(ClipboardData(text: widget.copyCode));
    EcoTopBannerOverlay.instance.showMessage('Скопировано');
  }

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: ColoredBox(
                color: EcoColors.inkPrimary.withValues(alpha: 0.53),
              ),
            ),
          ),
        ),
        Center(
          child: Padding(
            padding: const .symmetric(horizontal: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Material(
                color: EcoColors.surfacePrimary,
                borderRadius: const .all(.circular(24)),
                child: Padding(
                  padding: const .all(24),
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .stretch,
                    children: [
                      Row(
                        crossAxisAlignment: .start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: .start,
                              children: [
                                if (widget.partnerLabel case final partner?)
                                  Padding(
                                    padding: const .only(bottom: 4),
                                    child: Text(
                                      partner.toUpperCase(),
                                      style: EcoTypography.micro.copyWith(
                                        color: stage.primary,
                                      ),
                                    ),
                                  ),
                                Text(
                                  widget.title,
                                  style: EcoTypography.headline,
                                ),
                              ],
                            ),
                          ),
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            child: Semantics(
                              button: true,
                              label: 'Закрыть',
                              child: IconButton(
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(
                                  PhosphorIconsRegular.x,
                                  color: EcoColors.inkSecondary,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (widget.subtitle case final sub?) ...[
                        const SizedBox(height: 4),
                        Text(sub, style: EcoTypography.caption),
                      ],
                      if (widget.statusLabel != null ||
                          widget.expiresLabel != null) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (widget.statusLabel case final status?)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: stage.softTint,
                                  borderRadius: const .all(.circular(999)),
                                ),
                                child: Padding(
                                  padding: const .symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    status,
                                    style: EcoTypography.micro.copyWith(
                                      color: stage.primary,
                                    ),
                                  ),
                                ),
                              ),
                            if (widget.expiresLabel case final expires?)
                              Text(expires, style: EcoTypography.caption),
                          ],
                        ),
                      ],
                      const SizedBox(height: 20),
                      Center(
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            color: EcoColors.surfacePrimary,
                            borderRadius: .all(.circular(16)),
                            border: .fromBorderSide(
                              BorderSide(color: EcoColors.borderHairline),
                            ),
                          ),
                          child: Padding(
                            padding: const .all(16),
                            child: QrImageView(
                              data: widget.qrData,
                              size: 204,
                              padding: .zero,
                              backgroundColor: EcoColors.surfacePrimary,
                              eyeStyle: const QrEyeStyle(
                                eyeShape: .square,
                                color: EcoColors.inkPrimary,
                              ),
                              dataModuleStyle: const QrDataModuleStyle(
                                dataModuleShape: .square,
                                color: EcoColors.inkPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Semantics(
                        button: true,
                        label: 'Скопировать код ${widget.copyCode}',
                        child: Material(
                          color: EcoColors.surfaceMuted,
                          borderRadius: const .all(.circular(12)),
                          child: InkWell(
                            onTap: _copyToClipboard,
                            borderRadius: const .all(.circular(12)),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Padding(
                                padding: const .symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        widget.copyCode,
                                        maxLines: 1,
                                        overflow: .ellipsis,
                                        style: EcoTypography.bodyStrong
                                            .copyWith(
                                              letterSpacing: 0.6,
                                              color: EcoColors.inkPrimary,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Icon(
                                      PhosphorIconsRegular.copy,
                                      size: 18,
                                      color: EcoColors.inkSecondary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
