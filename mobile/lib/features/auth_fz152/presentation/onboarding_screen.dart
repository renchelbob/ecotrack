import 'dart:async';
import 'dart:math' as math;

import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/widgets/eco_grouped_section.dart';
import 'package:ecotrack_mobile/core/widgets/eco_points_text.dart';
import 'package:ecotrack_mobile/features/auth_fz152/domain/auth_models.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/auth_bloc.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/fz152_consent_modal.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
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

  @override
  void initState() {
    super.initState();
    _currentPage = (widget.initialStep - 1).clamp(0, 2);
    _pageController = PageController(initialPage: _currentPage);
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
        onPageChanged: (idx) => setState(() => _currentPage = idx),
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
            onConsentChanged: (val) =>
                setState(() => _fz152ConsentAccepted = val),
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
          padding: const .fromLTRB(16, 16, 16, 20),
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
                          style: EcoTypography.sectionTitle.copyWith(
                            color: EcoStage.stage0.primary,
                          ),
                        ),
                      ),
                      _SkipStepButton(onPressed: onSkip),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: SizedBox(
                      width: 210,
                      height: 210,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: EcoStage.stage0.softTint,
                          shape: .circle,
                        ),
                        child: Center(
                          child: _MascotArt(
                            mascotBuilder: mascotBuilder,
                            moodWire: 'happy',
                            size: 184,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Шагайте по городу —\nкопите эко-вклад',
                    style: EcoTypography.displayHero,
                  ),
                  const SizedBox(height: 16),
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
  Widget build(BuildContext context) => const EcoGroupedSection(
    children: [
      _BenefitRow(
        icon: PhosphorIconsRegular.plant,
        title: 'Сокращайте углеродный след',
      ),
      _BenefitRow(
        icon: PhosphorIconsRegular.footprints,
        title: 'Закрепляйте экопривычки',
      ),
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
    padding: const .symmetric(horizontal: 16, vertical: 14),
    child: Row(
      children: [
        SizedBox(
          width: 34,
          height: 34,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: EcoStage.stage0.softTint,
              borderRadius: const .all(.circular(10)),
            ),
            child: Icon(icon, size: 18, color: EcoStage.stage0.primary),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(title, style: EcoTypography.bodyStrong)),
      ],
    ),
  );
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
          padding: const .fromLTRB(16, 16, 16, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0.0, constraints.maxHeight - 36),
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  Row(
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
                  const SizedBox(height: 12),
                  Center(
                    child: SizedBox(
                      width: 148,
                      height: 148,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: EcoStage.stage0.softTint,
                          shape: .circle,
                        ),
                        child: Center(
                          child: _MascotArt(
                            mascotBuilder: mascotBuilder,
                            moodWire: 'neutral',
                            size: 128,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Точный учёт без ручного ввода',
                    style: EcoTypography.headline,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Шаги считываются автоматически с датчиков смартфона. Включите GPS, чтобы отмечать заменённый транспорт на карте с максимальной точностью.',
                    style: EcoTypography.body.copyWith(
                      color: EcoColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 18),
                  EcoGroupedSection(
                    children: [
                      Padding(
                        padding: const .all(16),
                        child: Column(
                          crossAxisAlignment: .stretch,
                          children: [
                            const Text(
                              'Доступ к датчику шагов',
                              style: EcoTypography.bodyStrong,
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Нужен для автоматического начисления эко-баллов',
                              style: EcoTypography.caption,
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 48,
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
                                  shape: const RoundedRectangleBorder(
                                    borderRadius: .all(.circular(12)),
                                  ),
                                ),
                                icon: Icon(
                                  stepsGranted
                                      ? PhosphorIconsFill.checkCircle
                                      : PhosphorIconsRegular.footprints,
                                  size: 18,
                                ),
                                label: Text(
                                  stepsGranted
                                      ? 'Доступ разрешён'
                                      : 'Запросить доступ',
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
                      Padding(
                        padding: const .all(16),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: .start,
                                children: [
                                  Text(
                                    'Фоновая запись маршрута GPS (опционально)',
                                    style: EcoTypography.bodyStrong,
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    'Без GPS эковклад рассчитывается по базовому профилю пеших прогулок',
                                    style: EcoTypography.caption,
                                  ),
                                ],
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
                      ),
                    ],
                  ),
                  const Spacer(),
                  const SizedBox(height: 18),
                  const _OnboardingDots(activeIndex: 1),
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

      return ColoredBox(
        color: EcoColors.canvas,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const .fromLTRB(16, 16, 16, 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0.0, constraints.maxHeight - 36),
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      const Text(
                        'Забота о природе приносит пользу и подарки',
                        style: EcoTypography.headline,
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _StepThreeMascotCircle(mascotBuilder: mascotBuilder),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: .start,
                              children: [
                                _StartBonusBadge(),
                                SizedBox(height: 10),
                                Text(
                                  'Бонусы начисляются сразу после входа и первых шагов.',
                                  style: EcoTypography.caption,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const EcoGroupedSection(
                        children: [
                          _BenefitRow(
                            icon: PhosphorIconsRegular.pawPrint,
                            title: 'Виртуальный зверёк растёт и развивается вместе с вашими успехами',
                          ),
                          _BenefitRow(
                            icon: PhosphorIconsRegular.gift,
                            title: 'Обменивайте накопленные баллы на скидки и промокоды от наших партнёров',
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _ConsentBox(
                        accepted: consentAccepted,
                        onChanged: onConsentChanged,
                        onReadPolicy: onReadPolicy,
                      ),
                      const Spacer(),
                      const SizedBox(height: 14),
                      const _OnboardingDots(activeIndex: 2),
                      const SizedBox(height: 14),
                      _OAuthProviderButton(
                        label: 'Войти через Яндекс ID',
                        provider: .yandex,
                        enabled: consentAccepted && !anyLoading,
                        isLoading: loadingProvider == .yandex,
                        onPressed: () => onSelectProvider(.yandex),
                      ),
                      const SizedBox(height: 8),
                      _OAuthProviderButton(
                        label: 'Войти через VK ID',
                        provider: .vk,
                        enabled: consentAccepted && !anyLoading,
                        isLoading: loadingProvider == .vk,
                        onPressed: () => onSelectProvider(.vk),
                      ),
                      const SizedBox(height: 8),
                      _OAuthProviderButton(
                        label: 'Войти через Google',
                        provider: .google,
                        enabled: consentAccepted && !anyLoading,
                        isLoading: loadingProvider == .google,
                        onPressed: () => onSelectProvider(.google),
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

final class const _StepThreeMascotCircle({
  required final MascotWidgetBuilder? mascotBuilder,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 132,
    height: 132,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: EcoStage.stage0.softTint,
        shape: .circle,
      ),
      child: Stack(
        alignment: .center,
        children: [
          Positioned(
            left: 8,
            bottom: 4,
            child: _MascotArt(
              mascotBuilder: mascotBuilder,
              moodWire: 'happy',
              size: 112,
            ),
          ),
          const Positioned(right: 8, bottom: 10, child: _PercentGiftBadge()),
        ],
      ),
    ),
  );
}

final class const _StartBonusBadge() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: EcoStage.stage0.softTint,
      borderRadius: const .all(.circular(999)),
    ),
    child: Padding(
      padding: const .symmetric(horizontal: 12, vertical: 7),
      child: EcoPointsText(
        amount: 100,
        showPlus: true,
        suffix: 'за старт',
        glyphSize: 15,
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
    width: 36,
    height: 36,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: const .all(.circular(10)),
        border: .fromBorderSide(BorderSide(color: EcoStage.stage0.primary)),
      ),
      child: Center(
        child: Text(
          '%',
          style: EcoTypography.bodyStrong.copyWith(
            color: EcoStage.stage0.primary,
            fontWeight: .w700,
          ),
        ),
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
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: EcoColors.surfacePrimary,
      borderRadius: const .all(.circular(16)),
      border: .fromBorderSide(
        BorderSide(
          color: widget.accepted
              ? EcoStage.stage0.primary
              : EcoColors.borderHairline,
        ),
      ),
    ),
    child: InkWell(
      onTap: () => widget.onChanged(!widget.accepted),
      borderRadius: const .all(.circular(16)),
      child: Padding(
        padding: const .fromLTRB(6, 10, 14, 10),
        child: Row(
          crossAxisAlignment: .start,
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
            const SizedBox(width: 4),
            Expanded(
              child: Padding(
                padding: const .only(top: 6),
                child: Text.rich(
                  TextSpan(
                    style: EcoTypography.caption.copyWith(
                      color: EcoColors.inkPrimary,
                    ),
                    children: [
                      const TextSpan(text: 'Я принимаю '),
                      TextSpan(
                        text: 'Политику конфиденциальности',
                        recognizer: _policyTap,
                        style: EcoTypography.caption.copyWith(
                          color: EcoStage.stage0.primary,
                          fontWeight: .w600,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      const TextSpan(
                        text: ' и даю согласие на обработку персональных данных согласно 152-ФЗ РФ.',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

final class const _OnboardingDots({required final int activeIndex})
    extends StatelessWidget {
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
              color: active
                  ? EcoStage.stage0.primary
                  : EcoColors.borderHairline,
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
        shape: const RoundedRectangleBorder(borderRadius: .all(.circular(16))),
      ),
      child: Text(
        label,
        style: EcoTypography.bodyStrong.copyWith(
          color: EcoColors.surfacePrimary,
        ),
      ),
    ),
  );
}

final class const _OAuthProviderButton({
  required final String label,
  required final AuthProviderType provider,
  required final bool enabled,
  required final bool isLoading,
  required final VoidCallback onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isPrimaryDark = provider == .yandex;
    final bgColor = !enabled
        ? EcoColors.surfaceMuted
        : (isPrimaryDark ? EcoColors.inkPrimary : EcoColors.surfacePrimary);
    final fgColor = !enabled
        ? EcoColors.inkTertiary
        : (isPrimaryDark ? EcoColors.surfacePrimary : EcoColors.inkPrimary);
    final side = !enabled || isPrimaryDark
        ? BorderSide.none
        : const BorderSide(color: EcoColors.borderHairline);

    return SizedBox(
      height: 52,
      child: OutlinedButton(
        onPressed: enabled ? onPressed : null,
        style: OutlinedButton.styleFrom(
          backgroundColor: bgColor,
          foregroundColor: fgColor,
          disabledBackgroundColor: EcoColors.surfaceMuted,
          disabledForegroundColor: EcoColors.inkTertiary,
          side: side,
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
                  _ProviderLogoBadge(provider: provider, enabled: enabled),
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
  required final AuthProviderType provider,
  required final bool enabled,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final mutedOpacity = enabled ? 1.0 : 0.45;
    return Opacity(
      opacity: mutedOpacity,
      child: switch (provider) {
        .yandex => SizedBox(
          width: 22,
          height: 22,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: Color(0xFFFC3F1D),
              shape: .circle,
            ),
            child: Center(
              child: Text(
                'Я',
                style: EcoTypography.caption.copyWith(
                  color: EcoColors.surfacePrimary,
                  fontWeight: .w700,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ),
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
