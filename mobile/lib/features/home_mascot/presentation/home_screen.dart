import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/utils/eco_formatters.dart';
import 'package:ecotrack_mobile/core/widgets/eco_points_text.dart';
import 'package:ecotrack_mobile/core/widgets/eco_shimmer.dart';
import 'package:ecotrack_mobile/features/home_mascot/domain/home_models.dart';
import 'package:ecotrack_mobile/features/home_mascot/presentation/home_cubit.dart';
import 'package:ecotrack_mobile/features/home_mascot/presentation/widgets/fox_mascot_widget.dart';
import 'package:ecotrack_mobile/features/map_activity/domain/map_models.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final class const HomeScreen({super.key}) extends StatefulWidget {
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

final class _HomeScreenState() extends State<HomeScreen> {
  bool _activityExpanded = false;
  bool _co2Expanded = false;

  @override
  void initState() {
    super.initState();
    context.read<HomeCubit>().onScreenEntered();
  }

  void _openLedger(BuildContext context, UserProfile profile) {
    final router = GoRouter.maybeOf(context);
    final hasLedgerRoute =
        router?.configuration.routes.any(
          (route) => route is GoRoute && route.path == '/ledger',
        ) ??
        false;
    if (hasLedgerRoute && router != null) {
      router.push('/ledger');
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: EcoColors.surfacePrimary,
      builder: (_) => _PointsSummarySheet(profile: profile),
    );
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return BlocListener<HomeCubit, HomeState>(
      listenWhen: (previous, current) {
        if (current is! HomeReady || current.bannerError == null) {
          return false;
        }
        if (previous is HomeReady) {
          return previous.bannerError != current.bannerError;
        }
        return true;
      },
      listener: (context, state) {
        if (state case HomeReady(:final bannerError?)) {
          EcoErrorBannerPresenter.show(context, bannerError);
        }
      },
      child: Scaffold(
        backgroundColor: EcoColors.canvas,
        body: BlocBuilder<HomeCubit, HomeState>(
          builder: (context, state) => AnimatedSwitcher(
            duration: disableAnimations
                ? Duration.zero
                : EcoTheme.motionDuration,
            switchInCurve: EcoTheme.motionCurve,
            child: switch (state) {
              HomeLoading() => const _HomeSkeletonView(key: ValueKey('load')),
              HomeReady() => _HomeReadyBody(
                key: const ValueKey('ready'),
                ready: state,
                activityExpanded: _activityExpanded,
                co2Expanded: _co2Expanded,
                onToggleActivity: () =>
                    setState(() => _activityExpanded = !_activityExpanded),
                onToggleCo2: () => setState(() => _co2Expanded = !_co2Expanded),
                onOpenLedger: () => _openLedger(context, state.profile),
              ),
            },
          ),
        ),
      ),
    );
  }
}

final class const _HomeReadyBody({
  required final HomeReady ready,
  required final bool activityExpanded,
  required final bool co2Expanded,
  required final VoidCallback onToggleActivity,
  required final VoidCallback onToggleCo2,
  required final VoidCallback onOpenLedger,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final snapshot = ready.mascotSnapshot;
    final metrics = ready.todayMetrics;
    return RefreshIndicator(
      color: stage.primary,
      backgroundColor: EcoColors.surfacePrimary,
      onRefresh: () => context.read<HomeCubit>().refreshSensors(),
      child: ListView(
        padding: EdgeInsets.zero,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          _MascotHeroStage(
            profile: ready.profile,
            snapshot: snapshot,
            onOpenLedger: onOpenLedger,
          ),
          Padding(
            padding: const .fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                if (ready.showGroupBImpactCard) ...[
                  _GroupBInstantImpactCard(
                    profile: ready.profile,
                    summary: ready.todaySummary,
                    snapshot: snapshot,
                  ),
                  const SizedBox(height: 16),
                ],
                if (metrics.isEmptyDay) ...[
                  _EmptyDayPromptCard(
                    isRefreshing: ready.isRefreshing,
                    onRefresh: () => context.read<HomeCubit>().refreshSensors(),
                  ),
                  const SizedBox(height: 16),
                ],
                const Text('Сегодня', style: EcoTypography.headline),
                const SizedBox(height: 12),
                _ActivityTodayCard(
                  metrics: metrics,
                  expanded: activityExpanded,
                  onToggle: onToggleActivity,
                ),
                const SizedBox(height: 12),
                _Co2TodayCard(
                  metrics: metrics,
                  expanded: co2Expanded,
                  onToggle: onToggleCo2,
                ),
              ],
            ),
          ),
          const _AddRouteCtaButton(),
          const SizedBox(height: 112),
        ],
      ),
    );
  }
}

final class const _MascotHeroStage({
  required final UserProfile profile,
  required final MascotVisualSnapshot snapshot,
  required final VoidCallback onOpenLedger,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final backdropColor = stage.heroBackdropForDailyProgress(
      snapshot.dailyGoalProgressRatio,
    );

    return AnimatedContainer(
      duration: disableAnimations ? Duration.zero : EcoTheme.motionDuration,
      curve: EcoTheme.motionCurve,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: .topCenter,
          end: .bottomCenter,
          colors: [backdropColor, EcoColors.canvas],
          stops: const [0.72, 1.0],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const .fromLTRB(16, 10, 16, 12),
          child: Column(
            children: [
              _HomeTopBar(profile: profile, onOpenLedger: onOpenLedger),
              const SizedBox(height: 8),
              SizedBox(
                height: 224,
                child: Center(
                  child: FoxMascotWidget(
                    mood: snapshot.mood,
                    size: const Size(216, 216),
                    equippedAccessoryCode: snapshot.equippedAccessoryCode,
                    isPointerSquinting: snapshot.isPointerSquinting,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _HomeTopBar({
  required final UserProfile profile,
  required final VoidCallback onOpenLedger,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: .spaceBetween,
    children: [
      _BalancePill(pointsBalance: profile.pointsBalance, onTap: onOpenLedger),
      _StreakPill(
        streakDays: profile.currentStreakDays,
        freezeCount: profile.streakFreezeCount,
      ),
      _ProfileAvatarButton(onTap: () => context.go('/profile')),
    ],
  );
}

final class const _BalancePill({
  required final int pointsBalance,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return Semantics(
      button: true,
      label:
          'Баланс: ${EcoFormatters.formatInt(pointsBalance)} эко-баллов. Открыть историю баллов',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Center(
          heightFactor: 1,
          child: Material(
            color: EcoColors.surfacePrimary,
            borderRadius: const .all(.circular(999)),
            child: InkWell(
              onTap: onTap,
              borderRadius: const .all(.circular(999)),
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  borderRadius: .all(.circular(999)),
                  border: .fromBorderSide(
                    BorderSide(color: EcoColors.borderHairline),
                  ),
                ),
                child: Padding(
                  padding: const .symmetric(horizontal: 14, vertical: 10),
                  child: ExcludeSemantics(
                    child: EcoPointsText(
                      amount: pointsBalance,
                      glyphSize: 16,
                      glyphColor: stage.primary,
                      style: EcoTypography.sectionTitle,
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

final class const _StreakPill({
  required final int streakDays,
  required final int freezeCount,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: .all(.circular(999)),
        border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
      ),
      child: Padding(
        padding: const .symmetric(horizontal: 12, vertical: 9),
        child: Row(
          mainAxisSize: .min,
          children: [
            Icon(
              PhosphorIconsFill.flame,
              size: 16,
              color: streakDays > 0 ? stage.primary : EcoColors.inkTertiary,
            ),
            const SizedBox(width: 5),
            Text(
              '${EcoFormatters.formatInt(streakDays)}${EcoFormatters.nbsp}дн.',
              style: EcoTypography.bodyStrong.copyWith(fontSize: 14),
            ),
            if (freezeCount > 0) ...[
              const SizedBox(width: 8),
              const Icon(
                PhosphorIconsRegular.snowflake,
                size: 15,
                color: EcoColors.info,
              ),
              const SizedBox(width: 3),
              Text(
                EcoFormatters.formatInt(freezeCount),
                style: EcoTypography.bodyStrong.copyWith(fontSize: 14),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

final class const _ProfileAvatarButton({required final VoidCallback onTap})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Профиль',
    child: Tooltip(
      message: 'Профиль',
      child: SizedBox(
        width: 48,
        height: 48,
        child: Material(
          color: EcoColors.surfacePrimary,
          shape: const CircleBorder(
            side: BorderSide(color: EcoColors.borderHairline),
          ),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: const Center(
              child: Icon(
                PhosphorIconsRegular.user,
                size: 21,
                color: EcoColors.inkPrimary,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

final class const _EmptyDayPromptCard({
  required final bool isRefreshing,
  required final VoidCallback onRefresh,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: .all(.circular(16)),
        border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
      ),
      child: Padding(
        padding: const .all(16),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            const Text(
              'Сегодня шагов пока нет',
              style: EcoTypography.sectionTitle,
            ),
            const SizedBox(height: 6),
            Text(
              'Прогуляйтесь со смартфоном в кармане. Шаги синхронизируются автоматически с датчиков устройства.',
              style: EcoTypography.body.copyWith(color: EcoColors.inkSecondary),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: isRefreshing ? null : onRefresh,
              style: OutlinedButton.styleFrom(
                backgroundColor: EcoColors.surfaceMuted,
                foregroundColor: EcoColors.inkPrimary,
                side: .none,
                shape: const RoundedRectangleBorder(
                  borderRadius: .all(.circular(12)),
                ),
              ),
              icon: isRefreshing
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: stage.primary,
                      ),
                    )
                  : const Icon(PhosphorIconsRegular.arrowsClockwise, size: 16),
              label: const Text('Обновить датчики сейчас'),
            ),
          ],
        ),
      ),
    );
  }
}

final class const _ActivityTodayCard({
  required final TodayCardMetrics metrics,
  required final bool expanded,
  required final VoidCallback onToggle,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => _CollapsibleHomeCard(
    expanded: expanded,
    onToggle: onToggle,
    header: _ActivityCardHeader(metrics: metrics, expanded: expanded),
    expandedBody: _ActivityCardExpanded(metrics: metrics),
  );
}

final class const _ActivityCardHeader({
  required final TodayCardMetrics metrics,
  required final bool expanded,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return Column(
      crossAxisAlignment: .start,
      children: [
        Row(
          mainAxisAlignment: .spaceBetween,
          children: [
            const Expanded(
              child: Text(
                'Активность сегодня',
                style: EcoTypography.sectionTitle,
              ),
            ),
            _ExpandCornerBadge(expanded: expanded),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: .end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Row(
                    crossAxisAlignment: .baseline,
                    textBaseline: .alphabetic,
                    children: [
                      Flexible(
                        child: Text(
                          EcoFormatters.formatInt(metrics.validatedSteps),
                          style: EcoTypography.displayHero,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '/ ${EcoFormatters.formatStepsLabel(metrics.dailyStepGoal)}',
                          style: EcoTypography.caption,
                          overflow: .ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  EcoPointsText(
                    amount: metrics.pointsAwardedForDay,
                    showPlus: true,
                    glyphSize: 14,
                    glyphColor: stage.primary,
                    style: EcoTypography.caption.copyWith(
                      color: stage.primary,
                      fontWeight: .w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _MetricCapsuleProgress(
              icon: PhosphorIconsRegular.footprints,
              progress: metrics.stepGoalProgress,
              stage: stage,
            ),
          ],
        ),
      ],
    );
  }
}

final class const _ActivityCardExpanded({
  required final TodayCardMetrics metrics,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: const .all(.circular(999)),
          child: LinearProgressIndicator(
            value: metrics.stepGoalProgress,
            minHeight: 8,
            backgroundColor: EcoColors.surfaceMuted,
            valueColor: AlwaysStoppedAnimation<Color>(stage.primary),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _SmallMetricCol(
                label: 'Дистанция',
                value:
                    '${EcoFormatters.formatDecimal(metrics.totalStepDistanceKm, decimals: 2)}${EcoFormatters.nbsp}км',
              ),
            ),
            Expanded(
              child: _SmallMetricCol(
                label: 'Калории',
                value:
                    '${EcoFormatters.formatInt(metrics.estimatedKcal)}${EcoFormatters.nbsp}ккал',
              ),
            ),
            Expanded(
              child: _SmallMetricCol(
                label: 'Длина шага',
                value:
                    '${EcoFormatters.formatInt(metrics.strideLengthCm)}${EcoFormatters.nbsp}см',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

final class const _Co2TodayCard({
  required final TodayCardMetrics metrics,
  required final bool expanded,
  required final VoidCallback onToggle,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => _CollapsibleHomeCard(
    expanded: expanded,
    onToggle: onToggle,
    header: _Co2CardHeader(metrics: metrics, expanded: expanded),
    expandedBody: _Co2CardExpanded(metrics: metrics),
  );
}

final class const _Co2CardHeader({
  required final TodayCardMetrics metrics,
  required final bool expanded,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return Column(
      crossAxisAlignment: .start,
      children: [
        Row(
          mainAxisAlignment: .spaceBetween,
          children: [
            const Expanded(
              child: Text(
                'Экономия CO₂ сегодня',
                style: EcoTypography.sectionTitle,
              ),
            ),
            _ExpandCornerBadge(expanded: expanded),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: .end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Row(
                    crossAxisAlignment: .baseline,
                    textBaseline: .alphabetic,
                    children: [
                      Flexible(
                        child: Text(
                          EcoFormatters.formatInt(metrics.totalCo2SavedGrams),
                          style: EcoTypography.displayHero,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '/ ${EcoFormatters.formatCo2Grams(metrics.dailyCo2GoalGrams)}',
                          style: EcoTypography.caption,
                          overflow: .ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _CalculationModeBadge(
                    isAutoCalculated: metrics.isAutoCalculated,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _MetricCapsuleProgress(
              icon: PhosphorIconsRegular.leaf,
              progress: metrics.dailyCo2GoalGrams > 0
                  ? metrics.totalCo2SavedGrams / metrics.dailyCo2GoalGrams
                  : 0.0,
              stage: stage,
            ),
          ],
        ),
      ],
    );
  }
}

final class const _Co2CardExpanded({required final TodayCardMetrics metrics})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: 14),
        Text(
          'По маршруту GPS: ${EcoFormatters.formatCo2GramsShort(metrics.allocatedCo2SavedGrams)} (${EcoFormatters.formatDistanceMeters(metrics.allocatedGpsDistanceM)})',
          style: EcoTypography.body,
        ),
        const SizedBox(height: 6),
        Text(
          'Авторасчёт по остатку шагов: ${EcoFormatters.formatCo2GramsShort(metrics.autoDefaultCo2SavedGrams)} (${EcoFormatters.formatDistanceMeters(metrics.unallocatedStepDistanceM)})',
          style: EcoTypography.caption,
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 48,
          child: OutlinedButton(
            onPressed: () {
              final now = DateTime.now();
              final y = now.year.toString().padLeft(4, '0');
              final m = now.month.toString().padLeft(2, '0');
              final d = now.day.toString().padLeft(2, '0');
              context.go(
                '/map?mode=routes&date=$y-$m-$d&r=${now.millisecondsSinceEpoch}',
              );
            },
            style: OutlinedButton.styleFrom(
              backgroundColor: stage.softTint,
              foregroundColor: stage.primary,
              side: .none,
              shape: const RoundedRectangleBorder(
                borderRadius: .all(.circular(12)),
              ),
            ),
            child: Row(
              mainAxisAlignment: .center,
              children: [
                Text(
                  'Уточнить транспорт на карте',
                  style: EcoTypography.bodyStrong.copyWith(
                    color: stage.primary,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 16,
                  color: stage.primary,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

final class const _CalculationModeBadge({required final bool isAutoCalculated})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isAutoCalculated ? EcoColors.surfaceMuted : stage.softTint,
        borderRadius: const .all(.circular(999)),
      ),
      child: Padding(
        padding: const .symmetric(horizontal: 10, vertical: 5),
        child: Text(
          isAutoCalculated ? 'Авторасчёт по шагам' : 'Подтверждено по GPS',
          style: EcoTypography.micro.copyWith(
            color: isAutoCalculated ? EcoColors.inkSecondary : stage.primary,
          ),
        ),
      ),
    );
  }
}

final class const _CollapsibleHomeCard({
  required final bool expanded,
  required final VoidCallback onToggle,
  required final Widget header,
  required final Widget expandedBody,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: .all(.circular(16)),
        border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onToggle,
          borderRadius: const .all(.circular(16)),
          child: Padding(
            padding: const .all(16),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                header,
                AnimatedSize(
                  duration: disableAnimations
                      ? Duration.zero
                      : EcoTheme.motionDuration,
                  curve: EcoTheme.motionCurve,
                  child: expanded ? expandedBody : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class const _ExpandCornerBadge({required final bool expanded})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 30,
    height: 30,
    child: DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfaceMuted,
        shape: .circle,
      ),
      child: Center(
        child: Icon(
          expanded
              ? PhosphorIconsRegular.caretUp
              : PhosphorIconsRegular.caretDown,
          size: 15,
          color: EcoColors.inkPrimary,
        ),
      ),
    ),
  );
}

final class const _MetricCapsuleProgress({
  required final IconData icon,
  required final double progress,
  required final EcoStage stage,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final clamped = progress.clamp(0.0, 1.0);
    const totalWidth = 88.0;
    const capsuleHeight = 32.0;
    final fillWidth = clamped <= 0.0
        ? 0.0
        : capsuleHeight + (totalWidth - capsuleHeight) * clamped;

    return SizedBox(
      width: totalWidth,
      height: capsuleHeight,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: EcoColors.surfaceMuted,
          borderRadius: .all(.circular(999)),
          border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
        ),
        child: ClipRRect(
          borderRadius: const .all(.circular(999)),
          child: Stack(
            alignment: .centerLeft,
            children: [
              AnimatedContainer(
                duration: disableAnimations
                    ? Duration.zero
                    : EcoTheme.motionDuration,
                curve: EcoTheme.motionCurve,
                width: fillWidth,
                height: capsuleHeight,
                decoration: BoxDecoration(
                  color: stage.primary,
                  borderRadius: const .all(.circular(999)),
                ),
              ),
              SizedBox(
                width: capsuleHeight,
                height: capsuleHeight,
                child: Center(
                  child: Icon(
                    icon,
                    size: 18,
                    color: clamped > 0.0
                        ? EcoColors.surfacePrimary
                        : EcoColors.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _SmallMetricCol({
  required final String label,
  required final String value,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .start,
    children: [
      Text(label, style: EcoTypography.caption),
      const SizedBox(height: 2),
      Text(value, style: EcoTypography.bodyStrong),
    ],
  );
}

final class const _AddRouteCtaButton() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return SizedBox(
      height: 88,
      child: Stack(
        alignment: .bottomCenter,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _BottomArchBackdropPainter(
                fillColor: stage.softTint,
                borderColor: EcoColors.borderHairline,
              ),
            ),
          ),
          Padding(
            padding: const .only(bottom: 14),
            child: Semantics(
              button: true,
              label: 'Отметить маршрут на карте',
              child: Tooltip(
                message: 'Отметить маршрут на карте',
                child: SizedBox(
                  width: 64,
                  height: 48,
                  child: Material(
                    color: stage.primary,
                    borderRadius: const .all(.circular(999)),
                    child: InkWell(
                      onTap: () => context.go(
                        '/map?mode=routes&r=${DateTime.now().microsecondsSinceEpoch}',
                      ),
                      borderRadius: const .all(.circular(999)),
                      child: const Center(
                        child: Icon(
                          PhosphorIconsRegular.plus,
                          size: 24,
                          color: EcoColors.surfacePrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

final class const _BottomArchBackdropPainter({
  required final Color fillColor,
  required final Color borderColor,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final archTopY = size.height * 0.24;
    final edgeY = size.height * 0.72;
    final fillPath = Path()
      ..moveTo(0, edgeY)
      ..quadraticBezierTo(size.width * 0.5, -archTopY, size.width, edgeY)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final strokePath = Path()
      ..moveTo(0, edgeY)
      ..quadraticBezierTo(size.width * 0.5, -archTopY, size.width, edgeY);

    final fillShader = LinearGradient(
      begin: .topCenter,
      end: .bottomCenter,
      colors: [fillColor, EcoColors.canvas],
      stops: const [0.45, 1.0],
    ).createShader(Offset.zero & size);

    canvas
      ..drawPath(
        fillPath,
        Paint()
          ..shader = fillShader
          ..style = .fill,
      )
      ..drawPath(
        strokePath,
        Paint()
          ..color = borderColor
          ..style = .stroke
          ..strokeWidth = 1.0,
      );
  }

  @override
  bool shouldRepaint(covariant _BottomArchBackdropPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.borderColor != borderColor;
}

final class const _GroupBInstantImpactCard({
  required final UserProfile profile,
  required final DailyActivitySummary summary,
  required final MascotVisualSnapshot snapshot,
}) extends StatelessWidget {
  static const List<int> _bonusMilestones = <int>[100, 250, 500, 1000, 2000];

  int _nextBonusTarget(int currentPoints) {
    for (final tier in _bonusMilestones) {
      if (currentPoints < tier) {
        return tier;
      }
    }
    return ((currentPoints ~/ 500) + 1) * 500;
  }

  String _mascotReactionText(
    MascotMoodState mood,
    int savedCo2Grams,
  ) => switch (mood) {
    .happy || .thriving =>
      'Лисёнок в восторге! Уже сберегли ${EcoFormatters.formatCo2Grams(savedCo2Grams)} за день',
    .sleepy || .squinting => 'Лисёнок ждёт прогулки или отметки транспорта',
    .neutral =>
      'Отличный темп! Сэкономлено ${EcoFormatters.formatCo2Grams(savedCo2Grams)}',
  };

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final totalCo2Grams = summary.totalCo2SavedGrams;
    final nextBonus = _nextBonusTarget(profile.pointsBalance);
    final remainingPoints = (nextBonus - profile.pointsBalance).clamp(
      0,
      nextBonus,
    );
    final bonusProgress = (profile.pointsBalance / nextBonus).clamp(0.0, 1.0);
    final router = GoRouter.maybeOf(context);

    return Container(
      key: const ValueKey('group_b_instant_impact_card'),
      padding: const .all(16),
      decoration: BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: const .all(.circular(20)),
        border: Border.all(color: stage.primary.withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(
            color: stage.primary.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const .symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: stage.softTint,
                  borderRadius: const .all(.circular(999)),
                ),
                child: Text(
                  'Мгновенный эко-вклад',
                  style: EcoTypography.caption.copyWith(
                    color: stage.primary,
                    fontWeight: .w600,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                EcoFormatters.formatCo2Grams(totalCo2Grams),
                style: EcoTypography.sectionTitle.copyWith(
                  color: stage.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: .start,
            children: [
              FoxMascotWidget(
                mood: snapshot.mood,
                size: const Size(44, 44),
                equippedAccessoryCode: snapshot.equippedAccessoryCode,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _mascotReactionText(snapshot.mood, totalCo2Grams),
                  style: EcoTypography.body.copyWith(
                    color: EcoColors.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: .spaceBetween,
            children: [
              Text(
                remainingPoints == 0
                    ? 'Бонус доступен в магазине!'
                    : 'До ближайшего бонуса: ${EcoFormatters.formatInt(remainingPoints)} Б',
                style: EcoTypography.caption.copyWith(
                  color: EcoColors.inkSecondary,
                ),
              ),
              Text(
                '${EcoFormatters.formatInt(profile.pointsBalance)} / ${EcoFormatters.formatInt(nextBonus)}',
                style: EcoTypography.caption.copyWith(
                  color: stage.primary,
                  fontWeight: .w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: const .all(.circular(999)),
            child: LinearProgressIndicator(
              minHeight: 8,
              value: bonusProgress,
              backgroundColor: stage.softTint,
              valueColor: AlwaysStoppedAnimation<Color>(stage.primary),
            ),
          ),
          if (router != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: .centerRight,
              child: TextButton(
                onPressed: () => router.go('/shop'),
                child: Text(
                  'Открыть магазин',
                  style: EcoTypography.caption.copyWith(
                    color: stage.primary,
                    fontWeight: .w600,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

final class const _PointsSummarySheet({required final UserProfile profile})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return SafeArea(
      child: Padding(
        padding: const .fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            const Text('История эко-баллов', style: EcoTypography.sectionTitle),
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: const BoxDecoration(
                color: EcoColors.surfaceMuted,
                borderRadius: .all(.circular(16)),
              ),
              child: Padding(
                padding: const .all(16),
                child: Row(
                  mainAxisAlignment: .spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: .start,
                      children: [
                        const Text(
                          'Текущий баланс',
                          style: EcoTypography.caption,
                        ),
                        const SizedBox(height: 4),
                        EcoPointsText(
                          amount: profile.pointsBalance,
                          glyphSize: 18,
                          glyphColor: stage.primary,
                          style: EcoTypography.headline,
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: .end,
                      children: [
                        const Text(
                          'Всего заработано',
                          style: EcoTypography.caption,
                        ),
                        const SizedBox(height: 4),
                        EcoPointsText(
                          amount: profile.lifetimePointsEarned,
                          glyphSize: 15,
                          glyphColor: stage.primary,
                          style: EcoTypography.sectionTitle,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                context.go('/shop');
              },
              child: const Text('Перейти в магазин наград'),
            ),
          ],
        ),
      ),
    );
  }
}

final class const _HomeSkeletonView({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView(
      padding: const .all(16),
      children: const [
        Row(
          mainAxisAlignment: .spaceBetween,
          children: [
            EcoShimmerBox(
              width: 108,
              height: 44,
              borderRadius: .all(.circular(999)),
            ),
            EcoShimmerBox(
              width: 88,
              height: 40,
              borderRadius: .all(.circular(999)),
            ),
            EcoShimmerBox(
              width: 48,
              height: 48,
              borderRadius: .all(.circular(999)),
            ),
          ],
        ),
        SizedBox(height: 24),
        Center(
          child: EcoShimmerBox(
            width: 210,
            height: 210,
            borderRadius: .all(.circular(105)),
          ),
        ),
        SizedBox(height: 24),
        EcoShimmerBox(width: 120, height: 28, borderRadius: .all(.circular(8))),
        SizedBox(height: 12),
        EcoShimmerBox(height: 112, borderRadius: .all(.circular(16))),
        SizedBox(height: 12),
        EcoShimmerBox(height: 112, borderRadius: .all(.circular(16))),
      ],
    ),
  );
}
