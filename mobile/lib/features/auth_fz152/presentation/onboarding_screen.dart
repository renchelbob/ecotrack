import 'dart:async';
import 'dart:math' as math;

import 'package:ecotrack_mobile/core/analytics/analytics_service.dart';
import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/widgets/eco_points_text.dart';
import 'package:ecotrack_mobile/features/auth_fz152/domain/auth_models.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/auth_bloc.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/fz152_consent_modal.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

typedef MascotWidgetBuilder = Widget Function(
  String moodWire, {
  String? accessoryCode,
});

final class const OnboardingScreen({
  final int initialStep = 1,
  final String? entrySource,
  final MascotWidgetBuilder? mascotBuilder,
  final Future<bool> Function()? onRequestStepsPermission,
  final Future<bool> Function()? onRequestGpsPermission,
  super.key,
}) extends StatefulWidget {
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

final class _OnboardingScreenState() extends State<OnboardingScreen> {
  late final PageController _pageController;
  int _currentPage = 0;
  bool _stepsPermissionGranted = false;
  String? _stepsPermissionError;
  bool _gpsTrackingConsent = false;
  bool _fz152ConsentAccepted = false;
  bool _initialAnalyticsTracked = false;

  AnalyticsService? get _analytics {
    try {
      return context.read<AnalyticsService>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  String _resolvedEntrySource() => switch (widget.entrySource) {
    'qr_coffee' || 'telegram' || 'organic' => widget.entrySource ?? 'organic',
    _ => 'organic',
  };

  @override
  void initState() {
    super.initState();
    _currentPage = (widget.initialStep - 1).clamp(0, 2);
    _pageController = PageController(initialPage: _currentPage);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialAnalyticsTracked) {
      _initialAnalyticsTracked = true;
      _analytics?.trackOnboardingStarted(source: _resolvedEntrySource());
      _analytics?.trackOnboardingStepViewed(_currentPage + 1);
    }
  }

  @override
  void didUpdateWidget(covariant OnboardingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = (widget.initialStep - 1).clamp(0, 2);
    if (oldWidget.initialStep != widget.initialStep && target != _currentPage) {
      _currentPage = target;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(target);
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Duration _transitionDuration(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return disableAnimations ? Duration.zero : EcoTheme.motionDuration;
  }

  void _nextPage() {
    if (_currentPage < 2 && _pageController.hasClients) {
      final duration = _transitionDuration(context);
      if (duration == Duration.zero) {
        _pageController.jumpToPage(_currentPage + 1);
      } else {
        _pageController.nextPage(
          duration: duration,
          curve: EcoTheme.motionCurve,
        );
      }
    }
  }

  void _jumpToStep3() {
    if (_pageController.hasClients) {
      final duration = _transitionDuration(context);
      if (duration == Duration.zero) {
        _pageController.jumpToPage(2);
      } else {
        _pageController.animateToPage(
          2,
          duration: duration,
          curve: EcoTheme.motionCurve,
        );
      }
    }
  }

  Future<void> _requestStepAccess() async {
    final callback = widget.onRequestStepsPermission;
    final granted = callback == null || await callback();
    if (granted) {
      final sensorType = defaultTargetPlatform == TargetPlatform.android
          ? 'health_connect'
          : 'pedometer';
      _analytics?.trackSensorPermissionGranted(
        sensorType: sensorType,
        gpsOptIn: _gpsTrackingConsent,
      );
    }
    if (mounted) {
      setState(() {
        _stepsPermissionGranted = granted;
        _stepsPermissionError = granted ? null : 'Доступ не выдан. Разрешите доступ к физической активности и Health Connect.';
      });
    }
  }

  Future<void> _toggleGps(bool enabled) async {
    final callback = widget.onRequestGpsPermission;
    if (enabled && callback != null) {
      final granted = await callback();
      if (mounted) {
        setState(() => _gpsTrackingConsent = granted);
      }
      return;
    }
    setState(() => _gpsTrackingConsent = enabled);
  }

  void _signInWithProvider(AuthProviderType provider) {
    if (!_fz152ConsentAccepted) {
      return;
    }
    context.read<AuthBloc>().add(
      AuthOAuthRequested(
        provider,
        ConsentScopeObject(
          personalData152fz: _fz152ConsentAccepted,
          healthStepsSensor: _stepsPermissionGranted,
          backgroundGeolocation: _gpsTrackingConsent,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BlocListener<AuthBloc, AuthState>(
    listener: (context, state) {
      if (state case AuthError(:final error)) {
        EcoErrorBannerPresenter.show(context, error);
      }
    },
    child: Scaffold(
      backgroundColor: EcoColors.canvas,
      body: PageView(
        controller: _pageController,
        onPageChanged: (idx) {
          setState(() => _currentPage = idx);
          _analytics?.trackOnboardingStepViewed(idx + 1);
        },
        children: [
          _OnboardingStepOne(
            mascotBuilder: widget.mascotBuilder,
            onNext: _nextPage,
            onSkip: _jumpToStep3,
          ),
          _OnboardingStepTwo(
            mascotBuilder: widget.mascotBuilder,
            stepsGranted: _stepsPermissionGranted,
            stepsError: _stepsPermissionError,
            gpsEnabled: _gpsTrackingConsent,
            onRequestSteps: () => unawaited(_requestStepAccess()),
            onGpsChanged: (val) => unawaited(_toggleGps(val)),
            onNext: _nextPage,
            onSkip: _jumpToStep3,
          ),
          _OnboardingStepThree(
            mascotBuilder: widget.mascotBuilder,
            consentAccepted: _fz152ConsentAccepted,
            onConsentChanged: (val) {
              final wasAccepted = _fz152ConsentAccepted;
              setState(() => _fz152ConsentAccepted = val);
              if (_analytics case final analytics?) {
                unawaited(analytics.setConsentActive(val));
                if (val && !wasAccepted) {
                  analytics.trackConsent152FzAccepted(
                    gpsEnabled: _gpsTrackingConsent,
                  );
                }
              }
            },
            onReadPolicy: () => unawaited(Fz152PolicySheet.show(context)),
            onSelectProvider: _signInWithProvider,
          ),
        ],
      ),
    ),
  );
}

final class const _MascotArt({
  required final MascotWidgetBuilder? mascotBuilder,
  required final String moodWire,
  required final double size,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final child = mascotBuilder?.call(moodWire);
    if (child != null) {
      return SizedBox(
        width: size,
        height: size,
        child: FittedBox(child: child),
      );
    }
    return Icon(
      PhosphorIconsRegular.pawPrint,
      size: size * 0.44,
      color: EcoStage.stage0.primary,
    );
  }
}

final class const _OnboardingStepOne({
  required final MascotWidgetBuilder? mascotBuilder,
  required final VoidCallback onNext,
  required final VoidCallback onSkip,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: EcoColors.canvas,
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const .fromLTRB(20, 16, 20, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0.0, constraints.maxHeight - 36),
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'EcoTrack',
                          style: EcoTypography.displayHero.copyWith(
                            color: EcoStage.stage0.primary,
                          ),
                        ),
                      ),
                      _SkipStepButton(onPressed: onSkip),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: SizedBox(
                      width: 204,
                      height: 204,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: EcoStage.stage0.softTint,
                          shape: .circle,
                        ),
                        child: Center(
                          child: _MascotArt(
                            mascotBuilder: mascotBuilder,
                            moodWire: 'happy',
                            size: 178,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Шагайте по городу — копите эко-вклад',
                    textAlign: .center,
                    style: EcoTypography.headline,
                  ),
                  const SizedBox(height: 24),
                  const _BenefitsSection(),
                  const Spacer(),
                  const SizedBox(height: 20),
                  const _OnboardingDots(activeIndex: 0),
                  const SizedBox(height: 16),
                  _OnboardingPrimaryButton(label: 'Далее', onPressed: onNext),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

final class const _BenefitsSection() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: .stretch,
    children: [
      _BenefitRow(
        icon: PhosphorIconsRegular.leaf,
        title: 'Сокращайте углеродный след',
      ),
      SizedBox(height: 14),
      _BenefitRow(
        icon: PhosphorIconsRegular.footprints,
        title: 'Закрепляйте экопривычки',
      ),
      SizedBox(height: 14),
      _BenefitRow(
        icon: PhosphorIconsRegular.ticket,
        title: 'Получайте бонусы от партнёров',
      ),
    ],
  );
}

final class const _BenefitRow({
  required final IconData icon,
  required final String title,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const .symmetric(horizontal: 4, vertical: 2),
    child: Row(
      children: [
        SizedBox(
          width: 40,
          height: 40,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: EcoStage.stage0.softTint,
              shape: .circle,
            ),
            child: Center(
              child: Icon(icon, size: 20, color: EcoStage.stage0.primary),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(child: Text(title, style: EcoTypography.bodyStrong)),
      ],
    ),
  );
}

const Color _sagePanelFill = Color(0xFFE0EAE3);
const Color _sagePanelBorder = Color(0xFFCEDCD2);
const Color _oauthDisabledFill = Color(0xFFF3F6F4);

final class const _HalfCapsuleBlock({
  required final bool anchorRight,
  required final Color backgroundColor,
  required final Widget child,
  final Color borderColor = EcoColors.borderHairline,
  final EdgeInsets padding = const .symmetric(horizontal: 20, vertical: 16),
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final radius = anchorRight
        ? const BorderRadius.horizontal(left: .circular(28))
        : const BorderRadius.horizontal(right: .circular(28));
    final margin = anchorRight
        ? const EdgeInsets.only(left: 24)
        : const EdgeInsets.only(right: 24);

    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: radius,
          border: .fromBorderSide(BorderSide(color: borderColor)),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

final class const _OnboardingStepTwo({
  required final MascotWidgetBuilder? mascotBuilder,
  required final bool stepsGranted,
  required final String? stepsError,
  required final bool gpsEnabled,
  required final VoidCallback onRequestSteps,
  required final ValueChanged<bool> onGpsChanged,
  required final VoidCallback onNext,
  required final VoidCallback onSkip,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: EcoColors.canvas,
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const .fromLTRB(0, 16, 0, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0.0, constraints.maxHeight - 36),
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  Padding(
                    padding: const .symmetric(horizontal: 20),
                    child: Row(
                      mainAxisAlignment: .spaceBetween,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: EcoStage.stage0.softTint,
                            borderRadius: const .all(.circular(999)),
                          ),
                          child: Padding(
                            padding: const .symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: .min,
                              children: [
                                Icon(
                                  PhosphorIconsRegular.footprints,
                                  size: 15,
                                  color: EcoStage.stage0.primary,
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  PhosphorIconsRegular.path,
                                  size: 15,
                                  color: EcoStage.stage0.primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                        _SkipStepButton(onPressed: onSkip),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: SizedBox(
                      width: 204,
                      height: 204,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: EcoStage.stage0.softTint,
                          shape: .circle,
                        ),
                        child: Center(
                          child: _MascotArt(
                            mascotBuilder: mascotBuilder,
                            moodWire: 'neutral',
                            size: 178,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Padding(
                    padding: .symmetric(horizontal: 20),
                    child: Text(
                      'Точный учёт без ручного ввода',
                      style: EcoTypography.headline,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _HalfCapsuleBlock(
                    anchorRight: true,
                    backgroundColor: EcoColors.surfacePrimary,
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              width: 34,
                              height: 34,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: EcoStage.stage0.softTint,
                                  shape: .circle,
                                ),
                                child: Center(
                                  child: Icon(
                                    PhosphorIconsRegular.footprints,
                                    size: 18,
                                    color: EcoStage.stage0.primary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Учёт шагов с датчиков',
                                style: EcoTypography.sectionTitle,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Шаги считываются автоматически и сразу начисляют эко-баллы.',
                          style: EcoTypography.caption.copyWith(
                            color: EcoColors.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Align(
                          alignment: .centerLeft,
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton.icon(
                              onPressed: onRequestSteps,
                              style: OutlinedButton.styleFrom(
                                backgroundColor: stepsGranted
                                    ? EcoStage.stage0.softTint
                                    : EcoColors.surfaceMuted,
                                foregroundColor: stepsGranted
                                    ? EcoStage.stage0.primary
                                    : EcoColors.inkPrimary,
                                side: .none,
                                padding: const .symmetric(horizontal: 16),
                                shape: const RoundedRectangleBorder(
                                  borderRadius: .all(.circular(999)),
                                ),
                              ),
                              icon: Icon(
                                stepsGranted
                                    ? PhosphorIconsFill.checkCircle
                                    : PhosphorIconsRegular.footprints,
                                size: 17,
                              ),
                              label: Text(
                                stepsGranted
                                    ? 'Доступ разрешён'
                                    : 'Подключить шагомер',
                              ),
                            ),
                          ),
                        ),
                        if (stepsError case final err? when !stepsGranted)
                          Padding(
                            padding: const .only(top: 8),
                            child: Text(
                              err,
                              style: EcoTypography.caption.copyWith(
                                color: EcoColors.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _HalfCapsuleBlock(
                    anchorRight: false,
                    backgroundColor: _sagePanelFill,
                    borderColor: _sagePanelBorder,
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              width: 34,
                              height: 34,
                              child: DecoratedBox(
                                decoration: const BoxDecoration(
                                  color: EcoColors.surfacePrimary,
                                  shape: .circle,
                                ),
                                child: Center(
                                  child: Icon(
                                    PhosphorIconsRegular.path,
                                    size: 18,
                                    color: EcoStage.stage0.primary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Маршруты и транспорт',
                                style: EcoTypography.sectionTitle,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Отмечайте заменённый транспорт точнее. Без GPS расчёт идёт по шагам.',
                          style: EcoTypography.caption.copyWith(
                            color: EcoColors.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Записывать GPS',
                                style: EcoTypography.bodyStrong,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Switch(
                              value: gpsEnabled,
                              onChanged: onGpsChanged,
                              activeThumbColor: EcoColors.surfacePrimary,
                              activeTrackColor: EcoStage.stage0.primary,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  const SizedBox(height: 16),
                  const _OnboardingDots(activeIndex: 1),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const .symmetric(horizontal: 20),
                    child: _OnboardingPrimaryButton(
                      label: 'Далее',
                      onPressed: onNext,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

final class const _SkipStepButton({required final VoidCallback onPressed})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    child: TextButton(
      onPressed: onPressed,
      child: Text(
        'Пропустить',
        style: EcoTypography.bodyStrong.copyWith(color: EcoColors.inkSecondary),
      ),
    ),
  );
}

final class const _OnboardingStepThree({
  required final MascotWidgetBuilder? mascotBuilder,
  required final bool consentAccepted,
  required final ValueChanged<bool> onConsentChanged,
  required final VoidCallback onReadPolicy,
  required final ValueChanged<AuthProviderType> onSelectProvider,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => BlocBuilder<AuthBloc, AuthState>(
    builder: (context, authState) {
      final loadingProvider = switch (authState) {
        AuthAuthenticating(:final activeProvider) => activeProvider,
        AuthInitial() ||
        AuthOnboardingRequired() ||
        AuthUnauthenticated() ||
        AuthGooglePhoneRequired() ||
        AuthConsentResolutionRequired() ||
        AuthAuthenticated() ||
        AuthError() => null,
      };
      final anyLoading = authState is AuthAuthenticating;
      final bottomInset = MediaQuery.paddingOf(context).bottom;

      return ColoredBox(
        color: EcoColors.canvas,
        child: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      const SizedBox(height: 20),
                      const Padding(
                        padding: .symmetric(horizontal: 20),
                        child: Text(
                          'Забота о природе приносит пользу и подарки',
                          style: EcoTypography.headline,
                        ),
                      ),
                      const SizedBox(height: 20),
                      const _HalfCapsuleBlock(
                        anchorRight: false,
                        backgroundColor: EcoColors.surfacePrimary,
                        padding: .fromLTRB(20, 20, 24, 20),
                        child: Text(
                          'Виртуальный зверёк растёт и развивается вместе с вашими успехами',
                          style: EcoTypography.bodyStrong,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const _HalfCapsuleBlock(
                        anchorRight: true,
                        backgroundColor: _sagePanelFill,
                        borderColor: _sagePanelBorder,
                        padding: .fromLTRB(24, 20, 20, 20),
                        child: Text(
                          'Обменивайте накопленные баллы на скидки и промокоды от наших партнёров',
                          style: EcoTypography.bodyStrong,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Expanded(
                        child: _StepThreeLowerZone(
                          mascotBuilder: mascotBuilder,
                          consentAccepted: consentAccepted,
                          anyLoading: anyLoading,
                          loadingProvider: loadingProvider,
                          bottomInset: bottomInset,
                          onConsentChanged: onConsentChanged,
                          onReadPolicy: onReadPolicy,
                          onSelectProvider: onSelectProvider,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

final class const _StepThreeLowerZone({
  required final MascotWidgetBuilder? mascotBuilder,
  required final bool consentAccepted,
  required final bool anyLoading,
  required final AuthProviderType? loadingProvider,
  required final double bottomInset,
  required final ValueChanged<bool> onConsentChanged,
  required final VoidCallback onReadPolicy,
  required final ValueChanged<AuthProviderType> onSelectProvider,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const Positioned.fill(
        child: CustomPaint(painter: _StepThreeBackdropPainter()),
      ),
      Column(
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const .symmetric(horizontal: 20),
            child: Row(
              crossAxisAlignment: .start,
              children: [
                _StepThreeMascotCircle(mascotBuilder: mascotBuilder),
                const SizedBox(width: 14),
                const Expanded(
                  child: Padding(
                    padding: .only(top: 76),
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        _StartBonusBadge(),
                        SizedBox(height: 6),
                        Text(
                          'После входа и первых шагов',
                          style: EcoTypography.caption,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Spacer(flex: 2),
          Padding(
            padding: const .symmetric(horizontal: 20),
            child: _ConsentBox(
              accepted: consentAccepted,
              onChanged: onConsentChanged,
              onReadPolicy: onReadPolicy,
            ),
          ),
          const SizedBox(height: 16),
          const Spacer(),
          const _OnboardingDots(
            activeIndex: 2,
            inactiveColor: EcoColors.surfacePrimary,
          ),
          const SizedBox(height: 16),
          const Spacer(),
          Padding(
            padding: const .symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                _OAuthProviderButton(
                  label: 'Войти через VK ID',
                  logo: .vk,
                  enabled: consentAccepted && !anyLoading,
                  isLoading: loadingProvider == .vk,
                  onPressed: () => onSelectProvider(.vk),
                ),
                const SizedBox(height: 10),
                _OAuthProviderButton(
                  label: 'Войти через Google',
                  logo: .google,
                  enabled: consentAccepted && !anyLoading,
                  isLoading: loadingProvider == .google,
                  onPressed: () => onSelectProvider(.google),
                ),
              ],
            ),
          ),
          SizedBox(height: 20 + bottomInset),
        ],
      ),
    ],
  );
}

final class const _StepThreeBackdropPainter() extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const leftY = 92.0;
    const rightY = 28.0;
    final curveStart = math.min(w * 0.28, 112.0);
    final curveEnd = math.min(w, 330.0);
    final cp1X = curveStart + (curveEnd - curveStart) * 0.32;
    final cp2X = curveStart + (curveEnd - curveStart) * 0.42;

    final topCurve = Path()
      ..moveTo(0, leftY)
      ..lineTo(curveStart, leftY)
      ..cubicTo(cp1X, leftY, cp2X, rightY, curveEnd, rightY)
      ..lineTo(w, rightY);

    final fillPath = Path.from(topCurve)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas
      ..drawPath(fillPath, Paint()..color = _sagePanelFill)
      ..drawPath(
        topCurve,
        Paint()
          ..color = _sagePanelBorder
          ..style = .stroke
          ..strokeWidth = 1,
      );
  }

  @override
  bool shouldRepaint(covariant _StepThreeBackdropPainter oldDelegate) => false;
}

final class const _StepThreeMascotCircle({
  required final MascotWidgetBuilder? mascotBuilder,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 160,
    height: 160,
    child: DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        shape: .circle,
        border: .fromBorderSide(
          BorderSide(color: _sagePanelBorder, width: 1.5),
        ),
      ),
      child: Stack(
        alignment: .center,
        children: [
          _MascotArt(
            mascotBuilder: mascotBuilder,
            moodWire: 'happy',
            size: 134,
          ),
          const Positioned(right: 10, bottom: 14, child: _PercentGiftBadge()),
        ],
      ),
    ),
  );
}

final class const _StartBonusBadge() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: EcoColors.surfacePrimary,
      borderRadius: .all(.circular(999)),
      border: .fromBorderSide(BorderSide(color: _sagePanelBorder)),
    ),
    child: Padding(
      padding: const .symmetric(horizontal: 11, vertical: 6),
      child: EcoPointsText(
        amount: 100,
        showPlus: true,
        suffix: 'за старт',
        glyphSize: 14,
        glyphColor: EcoStage.stage0.primary,
        style: EcoTypography.caption.copyWith(
          color: EcoStage.stage0.primary,
          fontWeight: .w700,
        ),
      ),
    ),
  );
}

final class const _PercentGiftBadge() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 40,
    height: 32,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: EcoStage.stage0.softTint,
        borderRadius: const .all(.circular(10)),
        border: .fromBorderSide(
          BorderSide(color: EcoStage.stage0.primary, width: 1.2),
        ),
      ),
      child: Row(
        mainAxisAlignment: .center,
        children: [
          Icon(
            PhosphorIconsRegular.gift,
            size: 14,
            color: EcoStage.stage0.primary,
          ),
          const SizedBox(width: 2),
          Text(
            '%',
            style: EcoTypography.caption.copyWith(
              color: EcoStage.stage0.primary,
              fontWeight: .w700,
              height: 1.0,
            ),
          ),
        ],
      ),
    ),
  );
}

final class const _ConsentBox({
  required final bool accepted,
  required final ValueChanged<bool> onChanged,
  required final VoidCallback onReadPolicy,
}) extends StatefulWidget {
  @override
  State<_ConsentBox> createState() => _ConsentBoxState();
}

final class _ConsentBoxState() extends State<_ConsentBox> {
  late final TapGestureRecognizer _policyTap;

  @override
  void initState() {
    super.initState();
    _policyTap = TapGestureRecognizer()..onTap = widget.onReadPolicy;
  }

  @override
  void didUpdateWidget(covariant _ConsentBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    _policyTap.onTap = widget.onReadPolicy;
  }

  @override
  void dispose() {
    _policyTap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: EcoColors.surfacePrimary,
    shape: const RoundedRectangleBorder(
      borderRadius: .all(.circular(14)),
      side: BorderSide(color: _sagePanelBorder),
    ),
    clipBehavior: .antiAlias,
    child: InkWell(
      onTap: () => widget.onChanged(!widget.accepted),
      child: Padding(
        padding: const .fromLTRB(4, 2, 14, 2),
        child: Row(
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: Checkbox(
                value: widget.accepted,
                activeColor: EcoStage.stage0.primary,
                onChanged: (v) => widget.onChanged(v ?? false),
              ),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: EcoTypography.caption.copyWith(
                    color: EcoColors.inkPrimary,
                  ),
                  children: [
                    const TextSpan(text: 'Я согласен на '),
                    TextSpan(
                      text: 'обработку персональных данных',
                      recognizer: _policyTap,
                      style: EcoTypography.caption.copyWith(
                        color: EcoStage.stage0.primary,
                        fontWeight: .w600,
                        decoration: TextDecoration.underline,
                        decorationColor: EcoStage.stage0.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

final class const _OnboardingDots({
  required final int activeIndex,
  final Color inactiveColor = EcoColors.borderHairline,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = disableAnimations
        ? Duration.zero
        : EcoTheme.motionDuration;
    return Row(
      mainAxisAlignment: .center,
      children: List.generate(3, (idx) {
        final active = idx == activeIndex;
        return Padding(
          padding: const .symmetric(horizontal: 4),
          child: AnimatedContainer(
            duration: duration,
            curve: EcoTheme.motionCurve,
            width: active ? 24 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: active ? EcoStage.stage0.primary : inactiveColor,
              borderRadius: const .all(.circular(4)),
            ),
          ),
        );
      }),
    );
  }
}

final class const _OnboardingPrimaryButton({
  required final String label,
  required final VoidCallback onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 52,
    width: double.infinity,
    child: ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: EcoColors.inkPrimary,
        foregroundColor: EcoColors.surfacePrimary,
        shape: const RoundedRectangleBorder(borderRadius: .all(.circular(999))),
      ),
      child: Row(
        mainAxisAlignment: .center,
        mainAxisSize: .min,
        children: [
          Text(
            label,
            style: EcoTypography.bodyStrong.copyWith(
              color: EcoColors.surfacePrimary,
            ),
          ),
          const SizedBox(width: 6),
          const Icon(
            PhosphorIconsRegular.caretRight,
            size: 16,
            color: EcoColors.surfacePrimary,
          ),
        ],
      ),
    ),
  );
}

enum _OAuthLogo() {
  vk,
  google,
}

final class const _OAuthProviderButton({
  required final String label,
  required final _OAuthLogo logo,
  required final bool enabled,
  required final bool isLoading,
  required final VoidCallback onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final bgColor = !enabled ? _oauthDisabledFill : EcoColors.surfacePrimary;
    final fgColor = !enabled ? EcoColors.inkTertiary : EcoColors.inkPrimary;

    return SizedBox(
      height: 52,
      child: OutlinedButton(
        onPressed: enabled ? onPressed : null,
        style: OutlinedButton.styleFrom(
          backgroundColor: bgColor,
          foregroundColor: fgColor,
          disabledBackgroundColor: _oauthDisabledFill,
          disabledForegroundColor: EcoColors.inkTertiary,
          side: const BorderSide(color: _sagePanelBorder),
          shape: const RoundedRectangleBorder(
            borderRadius: .all(.circular(16)),
          ),
        ),
        child: isLoading
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: fgColor,
                ),
              )
            : Row(
                mainAxisAlignment: .center,
                children: [
                  _ProviderLogoBadge(logo: logo, enabled: enabled),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: EcoTypography.bodyStrong.copyWith(color: fgColor),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

final class const _ProviderLogoBadge({
  required final _OAuthLogo logo,
  required final bool enabled,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final mutedOpacity = enabled ? 1.0 : 0.45;
    return Opacity(
      opacity: mutedOpacity,
      child: switch (logo) {
        .vk => SizedBox(
          width: 22,
          height: 22,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: Color(0xFF0077FF),
              borderRadius: .all(.circular(6)),
            ),
            child: Center(
              child: Text(
                'VK',
                style: EcoTypography.micro.copyWith(
                  color: EcoColors.surfacePrimary,
                  fontSize: 10,
                  fontWeight: .w700,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ),
        .google => const SizedBox(
          width: 20,
          height: 20,
          child: CustomPaint(painter: _GoogleLogoPainter()),
        ),
      },
    );
  }
}

final class const _GoogleLogoPainter() extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = size.width * 0.20;
    final arcRect = rect.deflate(stroke * 0.5);
    Paint arcPaint(Color c) => Paint()
      ..color = c
      ..style = .stroke
      ..strokeWidth = stroke
      ..strokeCap = .butt;

    canvas
      ..drawArc(arcRect, -0.5, -1.6, false, arcPaint(const Color(0xFFEA4335)))
      ..drawArc(arcRect, -2.1, -1.55, false, arcPaint(const Color(0xFFFBBC05)))
      ..drawArc(arcRect, 2.63, -1.65, false, arcPaint(const Color(0xFF34A853)))
      ..drawArc(arcRect, 0.98, -1.05, false, arcPaint(const Color(0xFF4285F4)))
      ..drawLine(
        Offset(size.width * 0.52, size.height * 0.5),
        Offset(size.width * 0.94, size.height * 0.5),
        Paint()
          ..color = const Color(0xFF4285F4)
          ..strokeWidth = stroke,
      );
  }

  @override
  bool shouldRepaint(covariant _GoogleLogoPainter oldDelegate) => false;
}
