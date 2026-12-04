import 'dart:async';

import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final class EcoTopBannerOverlay._() {
  static final EcoTopBannerOverlay instance = EcoTopBannerOverlay._();

  final ValueNotifier<AppError?> currentBannerError = ValueNotifier<AppError?>(
    null,
  );
  VoidCallback? _currentOnRetry;

  VoidCallback? get currentOnRetry => _currentOnRetry;

  void show(AppError error, {VoidCallback? onRetry}) {
    _currentOnRetry = onRetry;
    if (currentBannerError.value == error) {
      currentBannerError.value = null;
    }
    currentBannerError.value = error;
  }

  void showMessage(String message) => show(
    AppError(
      code: 'INFO_BANNER',
      httpStatus: 200,
      domain: 'ui',
      retryable: false,
      clientAction: .showBanner,
      uiMessageRu: message,
    ),
  );

  void dismiss() {
    _currentOnRetry = null;
    currentBannerError.value = null;
  }
}

final class const EcoInlineErrorScope({
  required final ValueChanged<AppError> onInlineError,
  required super.child,
  super.key,
}) extends InheritedWidget {
  static ValueChanged<AppError>? maybeHandlerOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<EcoInlineErrorScope>()
      ?.onInlineError;

  @override
  bool updateShouldNotify(covariant EcoInlineErrorScope oldWidget) =>
      oldWidget.onInlineError != onInlineError;
}

final class const EcoInlineErrorCallout({
  required final AppError error,
  final VoidCallback? onRetry,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: .start,
    children: [
      const Padding(
        padding: .only(top: 2),
        child: Icon(
          PhosphorIconsRegular.warningCircle,
          size: 16,
          color: EcoColors.error,
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          error.uiMessageRu,
          style: EcoTypography.caption.copyWith(
            fontWeight: .w500,
            color: EcoColors.error,
          ),
        ),
      ),
      if (onRetry case final retry?) ...[
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: TextButton(
            onPressed: retry,
            child: Text(
              'Повторить',
              style: EcoTypography.caption.copyWith(
                color: EcoColors.inkPrimary,
                fontWeight: .w600,
              ),
            ),
          ),
        ),
      ],
    ],
  );
}

final class EcoErrorBannerPresenter({
  required final BuildContext context,
  required final AppError error,
  final VoidCallback? onForceLogout,
  final VoidCallback? onOpenPhoneModal,
  final VoidCallback? onOpenConsentScreen,
  final VoidCallback? onRetry,
  final ValueChanged<AppError>? onShowInline,
}) {
  static const String offlineQueuedMessageRu =
      'Сохранено офлайн · Синхронизируем при появлении сети';

  void present() {
    switch (error.clientAction) {
      case .none:
      case .refreshToken:
        return;
      case .forceLogout:
        onForceLogout?.call();
        EcoTopBannerOverlay.instance.show(error);
      case .showInline:
        final inlineHandler =
            onShowInline ?? EcoInlineErrorScope.maybeHandlerOf(context);
        if (inlineHandler != null) {
          inlineHandler(error);
          return;
        }
        EcoTopBannerOverlay.instance.show(error, onRetry: onRetry);
      case .showBanner:
        EcoTopBannerOverlay.instance.show(error, onRetry: onRetry);
      case .queueRetry:
        EcoTopBannerOverlay.instance.show(
          AppError(
            code: error.code,
            httpStatus: error.httpStatus,
            domain: error.domain,
            retryable: error.retryable,
            clientAction: error.clientAction,
            uiMessageRu: offlineQueuedMessageRu,
            traceId: error.traceId,
            details: error.details,
          ),
          onRetry: onRetry,
        );
      case .openPhoneModal:
        onOpenPhoneModal?.call();
      case .openConsentScreen:
        onOpenConsentScreen?.call();
    }
  }

  static void show(
    BuildContext context,
    AppError error, {
    VoidCallback? onForceLogout,
    VoidCallback? onOpenPhoneModal,
    VoidCallback? onOpenConsentScreen,
    VoidCallback? onRetry,
    ValueChanged<AppError>? onShowInline,
  }) => EcoErrorBannerPresenter(
    context: context,
    error: error,
    onForceLogout: onForceLogout,
    onOpenPhoneModal: onOpenPhoneModal,
    onOpenConsentScreen: onOpenConsentScreen,
    onRetry: onRetry,
    onShowInline: onShowInline,
  ).present();
}

final class const EcoTopBannerHost({
  required final Widget child,
  final EcoTopBannerOverlay? overlay,
  super.key,
}) extends StatefulWidget {
  @override
  State<EcoTopBannerHost> createState() => _EcoTopBannerHostState();
}

final class _EcoTopBannerHostState()
    extends State<EcoTopBannerHost>
    with SingleTickerProviderStateMixin {
  static const Duration _bannerDuration = .new(milliseconds: 4000);
  static const Duration _animDuration = EcoTheme.motionDuration;

  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  Timer? _dismissTimer;
  AppError? _renderedError;
  late ValueNotifier<AppError?> _listenedNotifier;

  EcoTopBannerOverlay get _overlay =>
      widget.overlay ?? EcoTopBannerOverlay.instance;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _animDuration)
      ..addStatusListener((status) {
        if (status == .dismissed &&
            _listenedNotifier.value == null &&
            mounted) {
          setState(() => _renderedError = null);
        }
      });
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: EcoTheme.motionCurve,
      reverseCurve: Curves.easeInCubic,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, -0.25),
      end: Offset.zero,
    ).animate(_fadeAnimation);

    _listenedNotifier = _overlay.currentBannerError;
    _listenedNotifier.addListener(_handleBannerChanged);
    _renderedError = _listenedNotifier.value;
    if (_renderedError != null) {
      _controller.value = 1.0;
      _scheduleDismiss();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _controller.duration = disableAnimations ? Duration.zero : _animDuration;
  }

  @override
  void didUpdateWidget(covariant EcoTopBannerHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextNotifier = _overlay.currentBannerError;
    if (!identical(_listenedNotifier, nextNotifier)) {
      _listenedNotifier.removeListener(_handleBannerChanged);
      _listenedNotifier = nextNotifier;
      _listenedNotifier.addListener(_handleBannerChanged);
      _handleBannerChanged();
    }
  }

  void _handleBannerChanged() {
    final nextError = _listenedNotifier.value;
    _dismissTimer?.cancel();
    if (!mounted) {
      return;
    }
    if (nextError != null) {
      setState(() => _renderedError = nextError);
      _controller.forward(from: 0.0);
      _scheduleDismiss();
      return;
    }
    if (_renderedError != null) {
      if (_controller.duration == Duration.zero) {
        _controller.reset();
        setState(() => _renderedError = null);
      } else {
        _controller.reverse();
      }
    }
  }

  void _scheduleDismiss() {
    _dismissTimer?.cancel();
    _dismissTimer = Timer(_bannerDuration, _overlay.dismiss);
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _listenedNotifier.removeListener(_handleBannerChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rendered = _renderedError;
    return Stack(
      children: [
        widget.child,
        if (rendered != null)
          Positioned(
            top: 8,
            left: 16,
            right: 16,
            child: SafeArea(
              bottom: false,
              child: SlideTransition(
                position: _slideAnimation,
                child: FadeTransition(
                  opacity: _fadeAnimation,
                  child: _EcoTopBannerCard(
                    error: rendered,
                    onDismiss: _overlay.dismiss,
                    onRetry: _overlay.currentOnRetry,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

final class const _EcoTopBannerCard({
  required final AppError error,
  required final VoidCallback onDismiss,
  final VoidCallback? onRetry,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isOfflinePill = error.clientAction == ClientErrorAction.queueRetry;
    final isInfoPill = error.code == 'INFO_BANNER';
    final stage = EcoStageTheme.stageOf(context);
    final bgColor = isInfoPill
        ? EcoColors.surfacePrimary
        : (isOfflinePill ? EcoColors.surfaceMuted : EcoColors.errorTint);
    final borderColor = isInfoPill
        ? stage.primary
        : (isOfflinePill ? EcoColors.borderHairline : EcoColors.error);
    final accentColor = isInfoPill
        ? stage.primary
        : (isOfflinePill ? EcoColors.inkPrimary : EcoColors.error);
    final icon = isInfoPill
        ? PhosphorIconsFill.checkCircle
        : (isOfflinePill
              ? PhosphorIconsRegular.cloudSlash
              : PhosphorIconsRegular.warningCircle);

    return Semantics(
      liveRegion: true,
      container: true,
      child: Material(
        color: Colors.transparent,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: const .all(.circular(16)),
            border: .fromBorderSide(BorderSide(color: borderColor)),
          ),
          child: Padding(
            padding: const .symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(icon, color: accentColor, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    error.uiMessageRu,
                    style: EcoTypography.bodyStrong.copyWith(
                      color: EcoColors.inkPrimary,
                      fontSize: 14,
                    ),
                  ),
                ),
                if (onRetry case final retry?) ...[
                  const SizedBox(width: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    child: TextButton(
                      onPressed: () {
                        onDismiss();
                        retry();
                      },
                      child: Text(
                        'Повторить',
                        style: EcoTypography.caption.copyWith(
                          color: accentColor,
                          fontWeight: .w600,
                        ),
                      ),
                    ),
                  ),
                ],
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  child: Semantics(
                    button: true,
                    label: 'Закрыть уведомление',
                    child: IconButton(
                      onPressed: onDismiss,
                      icon: const Icon(
                        PhosphorIconsRegular.x,
                        color: EcoColors.inkSecondary,
                        size: 18,
                      ),
                    ),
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
