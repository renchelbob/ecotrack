import 'dart:async';
import 'dart:math' as math;

import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/utils/eco_formatters.dart';
import 'package:ecotrack_mobile/core/widgets/eco_grouped_section.dart';
import 'package:ecotrack_mobile/core/widgets/eco_points_text.dart';
import 'package:ecotrack_mobile/core/widgets/eco_segmented_control.dart';
import 'package:ecotrack_mobile/core/widgets/eco_shimmer.dart';
import 'package:ecotrack_mobile/features/map_activity/domain/map_models.dart';
import 'package:ecotrack_mobile/features/stats/domain/stats_models.dart';
import 'package:ecotrack_mobile/features/stats/presentation/stats_cubit.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final class const StatsScreen({super.key}) extends StatefulWidget {
  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

final class _StatsScreenState() extends State<StatsScreen> {
  @override
  void initState() {
    super.initState();
    final cubit = context.read<StatsCubit>();
    if (cubit.state is StatsLoading) {
      unawaited(cubit.loadStats());
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return BlocConsumer<StatsCubit, StatsState>(
      listenWhen: (prev, curr) {
        if (curr is! StatsLoaded || curr.bannerError == null) return false;
        if (prev is StatsLoaded) return prev.bannerError != curr.bannerError;
        return true;
      },
      listener: (context, state) {
        if (state case StatsLoaded(:final bannerError?)) {
          EcoErrorBannerPresenter.show(context, bannerError);
          context.read<StatsCubit>().clearBannerError();
        }
      },
      builder: (context, state) => Scaffold(
        backgroundColor: EcoColors.canvas,
        body: SafeArea(
          child: AnimatedSwitcher(
            duration: disableAnimations
                ? Duration.zero
                : EcoTheme.motionDuration,
            switchInCurve: EcoTheme.motionCurve,
            child: switch (state) {
              StatsLoading() => const _StatsSkeletonView(
                key: ValueKey('stats_load'),
              ),
              StatsFailure(:final error) => Center(
                key: const ValueKey('stats_err'),
                child: Padding(
                  padding: const .all(24),
                  child: Column(
                    mainAxisSize: .min,
                    children: [
                      const Icon(
                        PhosphorIconsRegular.warningCircle,
                        size: 40,
                        color: EcoColors.error,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        error.uiMessageRu,
                        textAlign: .center,
                        style: EcoTypography.body,
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () =>
                            unawaited(context.read<StatsCubit>().loadStats()),
                        child: const Text('Повторить загрузку'),
                      ),
                    ],
                  ),
                ),
              ),
              StatsLoaded() => _StatsLoadedBody(
                key: const ValueKey('stats_ready'),
                loaded: state,
              ),
            },
          ),
        ),
      ),
    );
  }
}

final class const _StatsLoadedBody({
  required final StatsLoaded loaded,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<StatsCubit>();
    final stage = EcoStageTheme.stageOf(context);
    final cachedMs = loaded.offlineCachedAtMs;
    return RefreshIndicator(
      color: stage.primary,
      backgroundColor: EcoColors.surfacePrimary,
      onRefresh: cubit.refresh,
      child: ListView(
        padding: const .fromLTRB(16, 12, 16, 112),
        children: [
          const Center(
            child: Text('Статистика', style: EcoTypography.headline),
          ),
          if (cachedMs != null) ...[
            const SizedBox(height: 6),
            Center(
              child: Text(
                'Офлайн-кэш · ${_formatTime(cachedMs)}',
                style: EcoTypography.caption,
              ),
            ),
          ],
          const SizedBox(height: 16),
          _EmissionsOverviewCard(emissions: loaded.overview7DayEmissions),
          const SizedBox(height: 12),
          _HistoryPreviewCard(history: loaded.history),
          const SizedBox(height: 12),
          _EquivalentsBentoGrid(metrics: loaded.equivalents.lifetime),
          const SizedBox(height: 12),
          _LeaderboardCard(leaderboard: loaded.leaderboard),
          if (loaded.sharedForest case final forest?) ...[
            const SizedBox(height: 12),
            _SharedForestCard(challenge: forest),
          ],
        ],
      ),
    );
  }

  static String _formatTime(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}

final class const _EmissionsOverviewCard({
  required final EmissionsStatisticsResponse emissions,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final buckets = emissions.buckets;
    final hasAnyData = buckets.any((b) => b.totalCo2SavedGrams > 0);
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: .all(.circular(16)),
        border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => context.push('/stats/emissions'),
          borderRadius: const .all(.circular(16)),
          child: Padding(
            padding: const .all(16),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        children: [
                          const Text(
                            'Сэкономлено CO₂ за 7 дней',
                            style: EcoTypography.sectionTitle,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            EcoFormatters.formatCo2Grams(
                              _emissionsTotalCo2Grams(emissions),
                            ),
                            style: EcoTypography.headline,
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      PhosphorIconsRegular.caretRight,
                      size: 20,
                      color: EcoColors.inkSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (!hasAnyData)
                  const SizedBox(
                    height: 100,
                    child: Center(
                      child: Text(
                        'Начните шагать, чтобы увидеть графики CO₂',
                        textAlign: .center,
                        style: EcoTypography.body,
                      ),
                    ),
                  )
                else
                  SizedBox(
                    height: 146,
                    child: _StackedEmissionsBarChart(buckets: buckets),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class const _StackedEmissionsBarChart({
  required final List<EmissionsBucketItem> buckets,
  final bool interactive = false,
  final double? averageY,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final baseMaxY = buckets.fold<double>(
      100.0,
      (acc, b) => math.max(acc, b.totalCo2SavedGrams.toDouble() * 1.15),
    );
    final avg = averageY;
    final maxY = avg != null ? math.max(baseMaxY, avg * 1.15) : baseMaxY;
    final todayIso = _todayLocalIso();

    return BarChart(
      BarChartData(
        maxY: maxY,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        extraLinesData: avg == null
            ? const ExtraLinesData()
            : ExtraLinesData(
                horizontalLines: [
                  HorizontalLine(
                    y: avg,
                    color: EcoColors.inkSecondary,
                    strokeWidth: 1.5,
                    dashArray: const [4, 4],
                  ),
                ],
              ),
        barTouchData: BarTouchData(
          enabled: interactive,
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => EcoColors.inkPrimary,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              if (groupIndex < 0 || groupIndex >= buckets.length) return null;
              final b = buckets[groupIndex];
              final label = EcoFormatters.formatRuDateShort(b.startDate);
              return BarTooltipItem(
                '$label: ${EcoFormatters.formatCo2Grams(b.totalCo2SavedGrams)}\n${EcoFormatters.formatStepsLabel(b.validatedSteps)}',
                EcoTypography.micro.copyWith(color: EcoColors.surfacePrimary),
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          leftTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (value, meta) {
                final idx = value.toInt();
                if (idx < 0 || idx >= buckets.length) {
                  return const SizedBox.shrink();
                }
                if (buckets.length > 7 &&
                    idx.isOdd &&
                    idx != buckets.length - 1) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const .only(top: 6),
                  child: Text(
                    _shortBucketAxisLabel(buckets[idx]),
                    style: EcoTypography.micro,
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < buckets.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: buckets[i].totalCo2SavedGrams.toDouble(),
                  width: 18,
                  borderRadius: const .all(.circular(6)),
                  rodStackItems: [
                    BarChartRodStackItem(
                      0,
                      buckets[i].allocatedCo2SavedGrams.toDouble(),
                      buckets[i].startDate == todayIso
                          ? stage.primary
                          : stage.chartFill,
                    ),
                    BarChartRodStackItem(
                      buckets[i].allocatedCo2SavedGrams.toDouble(),
                      buckets[i].totalCo2SavedGrams.toDouble(),
                      buckets[i].startDate == todayIso
                          ? stage.chartFill
                          : stage.softTint,
                    ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }

  static String _shortBucketAxisLabel(EmissionsBucketItem bucket) {
    if (bucket.bucketLabel.length <= 6 && !bucket.bucketLabel.contains('-')) {
      return bucket.bucketLabel;
    }
    return EcoFormatters.formatRuDateShort(bucket.startDate);
  }

  static String _todayLocalIso() => _formatIsoDate(DateTime.now());
}

final class const _HistoryPreviewCard({
  required final PaginatedActivityHistoryResponse history,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final preview = history.items.take(3).toList();
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: .all(.circular(16)),
        border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
      ),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          InkWell(
            onTap: () => context.push('/stats/history'),
            borderRadius: const .vertical(top: .circular(16)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: const Padding(
                padding: .fromLTRB(16, 14, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'История активности',
                        style: EcoTypography.sectionTitle,
                      ),
                    ),
                    Icon(
                      PhosphorIconsRegular.caretRight,
                      size: 18,
                      color: EcoColors.inkSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (preview.isEmpty)
            const Padding(
              padding: .fromLTRB(16, 0, 16, 16),
              child: Text(
                'Пока нет записей активности.',
                style: EcoTypography.body,
              ),
            )
          else
            for (var i = 0; i < preview.length; i++) ...[
              const Divider(
                height: 1,
                thickness: 1,
                indent: 16,
                color: EcoColors.borderHairline,
              ),
              _ActivityRowTile(item: preview[i]),
            ],
        ],
      ),
    );
  }
}

final class const _ActivityRowTile({required final DailyActivitySummary item})
    extends StatelessWidget {
  bool get _isEditable {
    final now = DateTime.now();
    final today = _formatIsoDate(now);
    final yesterday = _formatIsoDate(now.subtract(const Duration(days: 1)));
    return item.activityDate == today || item.activityDate == yesterday;
  }

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final km = EcoFormatters.formatDecimal(item.totalStepDistanceM / 1000.0);
    final dateRu = EcoFormatters.formatRuDate(item.activityDate);
    return InkWell(
      onTap: _isEditable
          ? () => context.go(
              '/map?mode=routes&date=${item.activityDate}&r=${DateTime.now().microsecondsSinceEpoch}',
            )
          : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const .symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: 34,
                height: 34,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: _isEditable
                        ? stage.softTint
                        : EcoColors.surfaceMuted,
                    borderRadius: const .all(.circular(10)),
                  ),
                  child: Icon(
                    _isEditable
                        ? PhosphorIconsRegular.pencilSimple
                        : PhosphorIconsRegular.footprints,
                    size: 17,
                    color: _isEditable ? stage.primary : EcoColors.inkSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      '$dateRu · $km${EcoFormatters.nbsp}км',
                      style: EcoTypography.bodyStrong,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.isAutoCalculated
                          ? 'Авторасчёт по шагам'
                          : 'Подтверждено по GPS',
                      style: EcoTypography.caption.copyWith(
                        color: item.isAutoCalculated
                            ? EcoColors.inkSecondary
                            : stage.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              EcoPointsText(
                amount: item.pointsAwardedForDay,
                showPlus: true,
                glyphSize: 14,
                glyphColor: stage.primary,
                style: EcoTypography.bodyStrong.copyWith(color: stage.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _EquivalentsBentoGrid({
  required final EcoEquivalentsMetrics metrics,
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
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => context.push('/stats/equivalents/forest'),
          borderRadius: const .all(.circular(16)),
          child: Padding(
            padding: const .all(16),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                const Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Эко-эквивалент',
                        style: EcoTypography.sectionTitle,
                      ),
                    ),
                    Icon(
                      PhosphorIconsRegular.caretRight,
                      size: 18,
                      color: EcoColors.inkSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: .stretch,
                    children: [
                      Expanded(
                        child: _ForestEquivalentTile(
                          metrics: metrics,
                          stage: stage,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: .stretch,
                          children: [
                            Expanded(
                              child: _CompactEquivalentTile(
                                title: 'Бензин',
                                metricText:
                                    '${EcoFormatters.formatDecimal(metrics.gasolineLitersSaved, decimals: 2)}${EcoFormatters.nbsp}л',
                                subtitle:
                                    '${EcoFormatters.formatDecimal(metrics.carKmAvoided)}${EcoFormatters.nbsp}км на авто',
                                icon: PhosphorIconsRegular.gasPump,
                                stage: stage,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Expanded(
                              child: _CompactEquivalentTile(
                                title: 'Воздух',
                                metricText:
                                    '${EcoFormatters.formatDecimal(metrics.cleanAirCubicMeters)}${EcoFormatters.nbsp}м³',
                                subtitle:
                                    '${EcoFormatters.formatInt(metrics.smartphoneChargesEquivalent)} зарядок',
                                icon: PhosphorIconsRegular.wind,
                                stage: stage,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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

final class const _ForestEquivalentTile({
  required final EcoEquivalentsMetrics metrics,
  required final EcoStage stage,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: stage.softTint,
      borderRadius: const .all(.circular(12)),
    ),
    child: ClipRRect(
      borderRadius: const .all(.circular(12)),
      child: Stack(
        children: [
          Positioned(
            right: -10,
            bottom: -10,
            child: Icon(
              PhosphorIconsRegular.tree,
              size: 78,
              color: stage.primary.withValues(alpha: 0.14),
            ),
          ),
          Padding(
            padding: const .all(12),
            child: Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 26,
                      height: 26,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: EcoColors.surfacePrimary.withValues(
                            alpha: 0.85,
                          ),
                          borderRadius: const .all(.circular(7)),
                        ),
                        child: Icon(
                          PhosphorIconsRegular.tree,
                          size: 15,
                          color: stage.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    const Text('Лес', style: EcoTypography.bodyStrong),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '${EcoFormatters.formatDecimal(metrics.treesPlantedEquivalent, decimals: 2)} дерева',
                  style: EcoTypography.sectionTitle,
                ),
                const SizedBox(height: 4),
                const Text(
                  'Поглощают столько же CO₂ в год',
                  style: EcoTypography.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

final class const _CompactEquivalentTile({
  required final String title,
  required final String metricText,
  required final String subtitle,
  required final IconData icon,
  required final EcoStage stage,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: EcoColors.surfaceMuted,
      borderRadius: .all(.circular(12)),
    ),
    child: Padding(
      padding: const .all(12),
      child: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: stage.primary),
              const SizedBox(width: 6),
              Text(title, style: EcoTypography.bodyStrong),
            ],
          ),
          const SizedBox(height: 6),
          Text(metricText, style: EcoTypography.sectionTitle),
          const SizedBox(height: 2),
          Text(subtitle, style: EcoTypography.caption),
        ],
      ),
    ),
  );
}

final class const _LeaderboardCard({
  required final FriendsLeaderboardResponse leaderboard,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final maxGrams = leaderboard.entries.fold<int>(
      1,
      (acc, e) => math.max(acc, e.weeklyCo2SavedGrams),
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: .all(.circular(16)),
        border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
      ),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          const Padding(
            padding: .fromLTRB(16, 16, 16, 10),
            child: Text(
              'Рейтинг друзей за неделю (CO₂)',
              style: EcoTypography.sectionTitle,
            ),
          ),
          if (leaderboard.entries.isEmpty)
            const Padding(
              padding: .fromLTRB(16, 0, 16, 16),
              child: Text(
                'Добавьте друзей в профиле, чтобы соревноваться по эковкладу.',
                style: EcoTypography.body,
              ),
            )
          else
            for (var i = 0; i < leaderboard.entries.length; i++) ...[
              if (i > 0)
                const Divider(
                  height: 1,
                  thickness: 1,
                  indent: 16,
                  color: EcoColors.borderHairline,
                ),
              _LeaderboardRow(
                entry: leaderboard.entries[i],
                maxGrams: maxGrams,
              ),
            ],
        ],
      ),
    );
  }
}

final class const _LeaderboardRow({
  required final LeaderboardEntry entry,
  required final int maxGrams,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final ratio = entry.isStatsVisible
        ? (entry.weeklyCo2SavedGrams / math.max(1, maxGrams)).clamp(0.0, 1.0)
        : 0.0;
    return Padding(
      padding: const .symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Row(
            children: [
              Text(
                '#${entry.rank}',
                style: EcoTypography.bodyStrong.copyWith(
                  color: entry.rank == 1
                      ? stage.primary
                      : EcoColors.inkSecondary,
                ),
              ),
              const SizedBox(width: 8),
              _LeaderboardAvatar(
                displayName: entry.displayName,
                avatarUrl: entry.avatarUrl,
                stage: stage,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  entry.displayName,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: EcoTypography.bodyStrong,
                ),
              ),
              if (entry.rank == 1)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    color: EcoColors.warningTint,
                    borderRadius: .all(.circular(999)),
                  ),
                  child: Padding(
                    padding: .symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      mainAxisSize: .min,
                      children: [
                        Icon(
                          PhosphorIconsFill.trophy,
                          size: 13,
                          color: EcoColors.warning,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Лидер недели',
                          style: TextStyle(
                            fontFamily: EcoTypography.fontFamily,
                            fontSize: 11,
                            fontWeight: .w600,
                            color: EcoColors.warning,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (!entry.isStatsVisible)
            const Text('Статистика скрыта', style: EcoTypography.caption)
          else ...[
            ClipRRect(
              borderRadius: const .all(.circular(999)),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 7,
                backgroundColor: EcoColors.surfaceMuted,
                valueColor: AlwaysStoppedAnimation<Color>(stage.primary),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${EcoFormatters.formatCo2Grams(entry.weeklyCo2SavedGrams)} · ${EcoFormatters.formatInt(entry.currentStreakDays)}${EcoFormatters.nbsp}дн. подряд',
              style: EcoTypography.caption,
            ),
          ],
        ],
      ),
    );
  }
}

final class const _SharedForestCard({
  required final SharedForestChallengeResponse challenge,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final progress = challenge.progressRatio.clamp(0.0, 1.0);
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
              'Кооперативный челлендж: «Общий лес»',
              style: EcoTypography.sectionTitle,
            ),
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: stage.softTint,
                borderRadius: const .all(.circular(999)),
              ),
              child: Padding(
                padding: const .symmetric(horizontal: 10, vertical: 5),
                child: EcoPointsText(
                  amount: 50,
                  showPlus: true,
                  suffix: 'каждому за цель',
                  glyphSize: 13,
                  glyphColor: stage.primary,
                  style: EcoTypography.micro.copyWith(color: stage.primary),
                ),
              ),
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: const .all(.circular(999)),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 10,
                backgroundColor: EcoColors.surfaceMuted,
                valueColor: AlwaysStoppedAnimation<Color>(stage.primary),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${EcoFormatters.formatDecimal(challenge.currentCo2SavedGrams / 1000.0)} / ${EcoFormatters.formatCo2KgWithUnit(challenge.targetCo2SavedGrams, decimals: 0)}',
              style: EcoTypography.headline,
            ),
            const SizedBox(height: 4),
            Text(
              'Высажено виртуальных деревьев: ${EcoFormatters.formatInt(challenge.treesEquivalentPlanted)} · Ваш вклад: ${EcoFormatters.formatCo2GramsShort(challenge.myContributedCo2Grams)}',
              style: EcoTypography.caption,
            ),
          ],
        ),
      ),
    );
  }
}

final class const _StatsDrilldownErrorView({
  required final String message,
  required final VoidCallback onRetry,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const .all(24),
      child: Column(
        mainAxisSize: .min,
        children: [
          const Icon(
            PhosphorIconsRegular.warningCircle,
            size: 40,
            color: EcoColors.error,
          ),
          const SizedBox(height: 12),
          Text(message, textAlign: .center, style: EcoTypography.body),
          const SizedBox(height: 16),
          ElevatedButton(onPressed: onRetry, child: const Text('Повторить')),
        ],
      ),
    ),
  );
}

final class const EmissionsDrilldownScreen({super.key}) extends StatefulWidget {
  @override
  State<EmissionsDrilldownScreen> createState() =>
      _EmissionsDrilldownScreenState();
}

final class _EmissionsDrilldownScreenState()
    extends State<EmissionsDrilldownScreen> {
  @override
  void initState() {
    super.initState();
    final cubit = context.read<StatsCubit>();
    if (cubit.state is StatsLoading) {
      unawaited(cubit.loadStats());
    }
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<StatsCubit, StatsState>(
    builder: (context, state) {
      final cubit = context.read<StatsCubit>();
      return Scaffold(
        backgroundColor: EcoColors.canvas,
        appBar: AppBar(title: const Text('Снижение выбросов')),
        body: SafeArea(
          top: false,
          child: switch (state) {
            StatsLoading() => const _StatsSkeletonView(),
            StatsFailure(:final error) => _StatsDrilldownErrorView(
              message: error.uiMessageRu,
              onRetry: () => unawaited(cubit.loadStats()),
            ),
            StatsLoaded() => _EmissionsDrilldownBody(loaded: state),
          },
        ),
      );
    },
  );
}

final class const _EmissionsDrilldownBody({required final StatsLoaded loaded})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<StatsCubit>();
    final buckets = loaded.emissions.buckets;
    final totalCo2Grams = _emissionsTotalCo2Grams(loaded.emissions);
    final averageGrams = buckets.isEmpty
        ? 0
        : (totalCo2Grams / buckets.length).round();
    final dateRangeText = buckets.isEmpty
        ? null
        : EcoFormatters.formatRuDateRange(
            buckets.first.startDate,
            buckets.last.endDate,
          );

    return ListView(
      padding: const .fromLTRB(16, 8, 16, 16),
      children: [
        EcoSegmentedControl<String>(
          options: const [
            EcoSegmentOption(value: 'days', label: 'Дни'),
            EcoSegmentOption(value: 'weeks', label: 'Недели'),
            EcoSegmentOption(value: 'months', label: 'Месяцы'),
          ],
          selected: loaded.selectedPeriod,
          onChanged: (code) => unawaited(cubit.changePeriod(code)),
        ),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: const BoxDecoration(
            color: EcoColors.surfacePrimary,
            borderRadius: .all(.circular(16)),
            border: .fromBorderSide(
              BorderSide(color: EcoColors.borderHairline),
            ),
          ),
          child: Padding(
            padding: const .fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Row(
                  crossAxisAlignment: .start,
                  children: [
                    if (dateRangeText != null) ...[
                      Text(dateRangeText, style: EcoTypography.caption),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        'Итого: ${EcoFormatters.formatCo2Grams(totalCo2Grams)} · ${EcoFormatters.formatStepsLabel(loaded.emissions.periodTotalSteps)}',
                        textAlign: dateRangeText != null ? .end : .start,
                        style: EcoTypography.caption.copyWith(
                          color: EcoColors.inkPrimary,
                          fontWeight: .w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text('Среднее за период', style: EcoTypography.caption),
                const SizedBox(height: 2),
                Text(
                  EcoFormatters.formatCo2Grams(averageGrams),
                  style: EcoTypography.displayHero,
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 172,
                  child: _StackedEmissionsBarChart(
                    buckets: buckets,
                    interactive: true,
                    averageY: averageGrams.toDouble(),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (loaded.emissions.transportShares.isNotEmpty) ...[
          const SizedBox(height: 12),
          _TransportSharesDonutSection(
            shares: loaded.emissions.transportShares,
          ),
        ],
      ],
    );
  }
}

final class const _TransportSharesDonutSection({
  required final List<TransportBreakdownShare> shares,
}) extends StatelessWidget {
  static Color _colorForMode(String modeCode, EcoStage stage, int index) =>
      switch (modeCode) {
        'walking' || 'pedestrian' => stage.primary,
        'bus' => EcoColors.transportBus,
        'metro' || 'tram' || 'gps_allocated' => EcoColors.transportRail,
        'car_ev' || 'bike' || 'bicycle' => EcoColors.transportEvBike,
        'personal_car' => EcoColors.transportPersonalCar,
        'car_avg' ||
        'car_compact' ||
        'car_sedan' ||
        'car_suv' => EcoColors.transportAverageCar,
        'auto_steps' || 'auto_default' => EcoColors.transportAutoDefault,
        _ => _fallbackPalette(stage)[index % 5],
      };

  static List<Color> _fallbackPalette(EcoStage stage) => <Color>[
    stage.primary,
    EcoColors.transportBus,
    EcoColors.transportRail,
    EcoColors.transportEvBike,
    EcoColors.transportAverageCar,
  ];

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
        padding: const .all(14),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            const Text(
              'Доли замещённого транспорта',
              style: EcoTypography.sectionTitle,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox(
                  width: 128,
                  height: 128,
                  child: PieChart(
                    PieChartData(
                      centerSpaceRadius: 28,
                      sectionsSpace: 2,
                      sections: [
                        for (var i = 0; i < shares.length; i++)
                          PieChartSectionData(
                            value: math.max(1.0, shares[i].percentage),
                            title: shares[i].percentage >= 12
                                ? '${shares[i].percentage.round()}%'
                                : '',
                            radius: 32,
                            color: _colorForMode(shares[i].modeCode, stage, i),
                            titleStyle: EcoTypography.micro.copyWith(
                              color: EcoColors.surfacePrimary,
                              fontWeight: .w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .stretch,
                    mainAxisSize: .min,
                    children: [
                      for (var i = 0; i < shares.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: .start,
                          children: [
                            Padding(
                              padding: const .only(top: 4),
                              child: SizedBox(
                                width: 10,
                                height: 10,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: _colorForMode(
                                      shares[i].modeCode,
                                      stage,
                                      i,
                                    ),
                                    shape: .circle,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: .start,
                                children: [
                                  Row(
                                    crossAxisAlignment: .start,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          shares[i].labelRu,
                                          maxLines: 2,
                                          overflow: .ellipsis,
                                          style: EcoTypography.caption.copyWith(
                                            color: EcoColors.inkPrimary,
                                            fontWeight: .w500,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '${shares[i].percentage.round()}%',
                                        style: EcoTypography.caption.copyWith(
                                          color: EcoColors.inkPrimary,
                                          fontWeight: .w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    EcoFormatters.formatCo2GramsShort(
                                      shares[i].co2SavedGrams,
                                    ),
                                    style: EcoTypography.micro,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

final class const ActivityHistoryDrilldownScreen({super.key})
    extends StatefulWidget {
  @override
  State<ActivityHistoryDrilldownScreen> createState() =>
      _ActivityHistoryDrilldownScreenState();
}

final class _ActivityHistoryDrilldownScreenState()
    extends State<ActivityHistoryDrilldownScreen> {
  @override
  void initState() {
    super.initState();
    final cubit = context.read<StatsCubit>();
    if (cubit.state is StatsLoading) {
      unawaited(cubit.loadStats());
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return BlocBuilder<StatsCubit, StatsState>(
      builder: (context, state) {
        final cubit = context.read<StatsCubit>();
        return Scaffold(
          backgroundColor: EcoColors.canvas,
          appBar: AppBar(title: const Text('История активности')),
          body: SafeArea(
            top: false,
            child: switch (state) {
              StatsLoading() => const _StatsSkeletonView(),
              StatsFailure(:final error) => _StatsDrilldownErrorView(
                message: error.uiMessageRu,
                onRetry: () => unawaited(cubit.loadStats()),
              ),
              StatsLoaded() => Column(
                crossAxisAlignment: .stretch,
                children: [
                  Padding(
                    padding: const .fromLTRB(16, 12, 16, 8),
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        EcoSegmentedControl<String>(
                          options: const [
                            EcoSegmentOption(value: 'days', label: 'Дни'),
                            EcoSegmentOption(value: 'weeks', label: 'Недели'),
                            EcoSegmentOption(value: 'months', label: 'Месяцы'),
                          ],
                          selected: state.selectedPeriod,
                          onChanged: (code) =>
                              unawaited(cubit.changePeriod(code)),
                        ),
                        if (_historyDateRangeText(state)
                            case final rangeText?) ...[
                          const SizedBox(height: 10),
                          Text(rangeText, style: EcoTypography.caption),
                        ],
                      ],
                    ),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: disableAnimations
                          ? Duration.zero
                          : EcoTheme.motionDuration,
                      switchInCurve: EcoTheme.motionCurve,
                      child: state.selectedPeriod == 'days'
                          ? _DailyHistoryList(
                              key: const ValueKey('hist_days'),
                              state: state,
                              onLoadMore: () =>
                                  unawaited(cubit.loadMoreHistory()),
                            )
                          : _BucketHistoryList(
                              key: ValueKey('hist_${state.selectedPeriod}'),
                              period: state.selectedPeriod,
                              buckets: state.emissions.buckets,
                            ),
                    ),
                  ),
                ],
              ),
            },
          ),
        );
      },
    );
  }
}

final class const _DailyHistoryList({
  required final StatsLoaded state,
  required final VoidCallback onLoadMore,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final items = state.history.items;
    if (items.isEmpty) {
      return const Center(
        child: Text('Пока нет записей активности.', style: EcoTypography.body),
      );
    }
    return ListView(
      padding: const .fromLTRB(16, 8, 16, 24),
      children: [
        EcoGroupedSection(
          children: [for (final item in items) _ActivityRowTile(item: item)],
        ),
        if (items.length < state.history.totalCount) ...[
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: state.isLoadingMoreHistory ? null : onLoadMore,
            child: const Text('Загрузить ещё'),
          ),
        ],
      ],
    );
  }
}

final class const _BucketHistoryList({
  required final String period,
  required final List<EmissionsBucketItem> buckets,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    if (buckets.isEmpty) {
      return const Center(
        child: Text(
          'Нет агрегированных данных за выбранный период.',
          style: EcoTypography.body,
        ),
      );
    }
    final ordered = buckets.reversed.toList(growable: false);
    return ListView(
      padding: const .fromLTRB(16, 8, 16, 24),
      children: [
        EcoGroupedSection(
          children: [
            for (final b in ordered)
              Padding(
                padding: const .symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    SizedBox(
                      width: 34,
                      height: 34,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: stage.softTint,
                          borderRadius: const .all(.circular(10)),
                        ),
                        child: Icon(
                          PhosphorIconsRegular.calendarBlank,
                          size: 17,
                          color: stage.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        children: [
                          Text(
                            period == 'months'
                                ? EcoFormatters.formatRuMonth(b.startDate)
                                : EcoFormatters.formatRuDateRange(
                                    b.startDate,
                                    b.endDate,
                                  ),
                            style: EcoTypography.bodyStrong,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${EcoFormatters.formatStepsLabel(b.validatedSteps)} · ${EcoFormatters.formatDistanceMeters(b.totalStepDistanceM)}',
                            style: EcoTypography.caption,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: .end,
                      children: [
                        Text(
                          EcoFormatters.formatCo2Grams(b.totalCo2SavedGrams),
                          style: EcoTypography.bodyStrong.copyWith(
                            color: stage.primary,
                          ),
                        ),
                        if (b.allocatedCo2SavedGrams > 0)
                          Text(
                            'GPS: ${EcoFormatters.formatCo2GramsShort(b.allocatedCo2SavedGrams)}',
                            style: EcoTypography.micro,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

final class const EquivalentsDrilldownScreen({
  final String kind = 'forest',
  super.key,
}) extends StatefulWidget {
  @override
  State<EquivalentsDrilldownScreen> createState() =>
      _EquivalentsDrilldownScreenState();
}

final class _EquivalentsDrilldownScreenState()
    extends State<EquivalentsDrilldownScreen> {
  bool _showCurrentWeek = true;

  @override
  void initState() {
    super.initState();
    final cubit = context.read<StatsCubit>();
    if (cubit.state is StatsLoading) {
      unawaited(cubit.loadStats());
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return BlocBuilder<StatsCubit, StatsState>(
      builder: (context, state) {
        final cubit = context.read<StatsCubit>();
        return Scaffold(
          backgroundColor: EcoColors.canvas,
          appBar: AppBar(title: const Text('Эко-эквивалент')),
          body: SafeArea(
            top: false,
            child: switch (state) {
              StatsLoading() => const _StatsSkeletonView(),
              StatsFailure(:final error) => _StatsDrilldownErrorView(
                message: error.uiMessageRu,
                onRetry: () => unawaited(cubit.loadStats()),
              ),
              StatsLoaded() => Column(
                crossAxisAlignment: .stretch,
                children: [
                  Padding(
                    padding: const .fromLTRB(16, 12, 16, 8),
                    child: EcoSegmentedControl<bool>(
                      options: const [
                        EcoSegmentOption(value: true, label: 'Эта неделя'),
                        EcoSegmentOption(value: false, label: 'Всё время'),
                      ],
                      selected: _showCurrentWeek,
                      onChanged: (isWeek) =>
                          setState(() => _showCurrentWeek = isWeek),
                    ),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: disableAnimations
                          ? Duration.zero
                          : EcoTheme.motionDuration,
                      switchInCurve: EcoTheme.motionCurve,
                      child: _EquivalentsMetricsView(
                        key: ValueKey('eq_$_showCurrentWeek'),
                        metrics: _showCurrentWeek
                            ? state.equivalents.currentWeek
                            : state.equivalents.lifetime,
                        totalCo2SavedGrams: _showCurrentWeek
                            ? _currentWeekCo2Grams(state)
                            : state.equivalents.lifetime.totalCo2SavedGrams,
                        isCurrentWeek: _showCurrentWeek,
                        weekRangeLabel: _currentWeekRangeLabel(),
                      ),
                    ),
                  ),
                ],
              ),
            },
          ),
        );
      },
    );
  }

  static String _currentWeekRangeLabel() {
    final now = DateTime.now();
    final start = now.subtract(Duration(days: now.weekday - 1));
    final end = start.add(const Duration(days: 6));
    return EcoFormatters.formatRuDateRange(
      _formatIsoDate(start),
      _formatIsoDate(end),
      now: now,
    );
  }
}

final class const _EquivalentsMetricsView({
  required final EcoEquivalentsMetrics metrics,
  required final int totalCo2SavedGrams,
  required final bool isCurrentWeek,
  required final String weekRangeLabel,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return ListView(
      padding: const .fromLTRB(16, 8, 16, 24),
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: stage.softTint,
            borderRadius: const .all(.circular(16)),
          ),
          child: Padding(
            padding: const .all(18),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  isCurrentWeek
                      ? 'За эту неделю · $weekRangeLabel'
                      : 'За всё время',
                  style: EcoTypography.caption.copyWith(
                    color: stage.primary,
                    fontWeight: .w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  EcoFormatters.formatCo2Grams(totalCo2SavedGrams),
                  style: EcoTypography.displayHero.copyWith(
                    color: EcoColors.inkPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Сэкономленный углеродный след в пересчёте на реальные физические величины',
                  style: EcoTypography.caption,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        EcoGroupedSection(
          children: [
            _EquivalentDetailRow(
              icon: PhosphorIconsRegular.tree,
              label: 'Деревьев (эквивалент поглощения за год)',
              value: EcoFormatters.formatDecimal(
                metrics.treesPlantedEquivalent,
                decimals: 2,
              ),
            ),
            _EquivalentDetailRow(
              icon: PhosphorIconsRegular.plant,
              label: 'Площадь зелёных насаждений',
              value:
                  '${EcoFormatters.formatDecimal(metrics.forestAreaSqm)}${EcoFormatters.nbsp}м²',
            ),
            _EquivalentDetailRow(
              icon: PhosphorIconsRegular.gasPump,
              label: 'Не сожжено бензина',
              value:
                  '${EcoFormatters.formatDecimal(metrics.gasolineLitersSaved, decimals: 2)}${EcoFormatters.nbsp}л',
            ),
            _EquivalentDetailRow(
              icon: PhosphorIconsRegular.car,
              label: 'Пройдено вместо автомобиля',
              value:
                  '${EcoFormatters.formatDecimal(metrics.carKmAvoided)}${EcoFormatters.nbsp}км',
            ),
            _EquivalentDetailRow(
              icon: PhosphorIconsRegular.currencyRub,
              label: 'Экономия на топливе',
              value:
                  '${EcoFormatters.formatInt(metrics.fuelRubSaved)}${EcoFormatters.nbsp}₽',
            ),
            _EquivalentDetailRow(
              icon: PhosphorIconsRegular.batteryCharging,
              label: 'Зарядок смартфона',
              value: EcoFormatters.formatInt(
                metrics.smartphoneChargesEquivalent,
              ),
            ),
            _EquivalentDetailRow(
              icon: PhosphorIconsRegular.lightbulb,
              label: 'Часов работы LED-лампы',
              value:
                  '${EcoFormatters.formatInt(metrics.ledBulbHoursEquivalent)}${EcoFormatters.nbsp}ч',
            ),
            _EquivalentDetailRow(
              icon: PhosphorIconsRegular.wind,
              label: 'Объём очищенного воздуха',
              value:
                  '${EcoFormatters.formatDecimal(metrics.cleanAirCubicMeters)}${EcoFormatters.nbsp}м³',
            ),
            _EquivalentDetailRow(
              icon: PhosphorIconsRegular.recycle,
              label: 'Эквивалент переработки пластиковых бутылок',
              value: EcoFormatters.formatInt(
                metrics.plasticBottlesRecycledEquivalent,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

final class const _EquivalentDetailRow({
  required final IconData icon,
  required final String label,
  required final String value,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const .symmetric(horizontal: 16, vertical: 14),
    child: Row(
      children: [
        Icon(icon, size: 18, color: EcoColors.inkSecondary),
        const SizedBox(width: 12),
        Expanded(child: Text(label, style: EcoTypography.body)),
        const SizedBox(width: 12),
        Text(
          value,
          style: EcoTypography.sectionTitle.copyWith(
            color: EcoColors.inkPrimary,
          ),
        ),
      ],
    ),
  );
}

final class const _LeaderboardAvatar({
  required final String displayName,
  required final String? avatarUrl,
  required final EcoStage stage,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final trimmed = displayName.trim();
    final initial = trimmed.isNotEmpty ? trimmed[0].toUpperCase() : '?';
    final url = avatarUrl?.trim();
    return SizedBox(
      width: 32,
      height: 32,
      child: ClipOval(
        child: ColoredBox(
          color: stage.softTint,
          child: url != null && url.isNotEmpty
              ? Image.network(
                  url,
                  fit: .cover,
                  errorBuilder: (_, _, _) => Center(
                    child: Text(
                      initial,
                      style: EcoTypography.labelSmall.copyWith(
                        color: stage.primary,
                        fontWeight: .w700,
                      ),
                    ),
                  ),
                )
              : Center(
                  child: Text(
                    initial,
                    style: EcoTypography.labelSmall.copyWith(
                      color: stage.primary,
                      fontWeight: .w700,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

String _formatIsoDate(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

int _emissionsTotalCo2Grams(EmissionsStatisticsResponse emissions) {
  if (emissions.buckets.isEmpty) {
    return emissions.periodTotalCo2SavedGrams;
  }
  return emissions.buckets.fold<int>(0, (sum, b) => sum + b.totalCo2SavedGrams);
}

int _currentWeekCo2Grams(StatsLoaded state) {
  final buckets = state.overview7DayEmissions.buckets;
  if (buckets.isEmpty) {
    return state.equivalents.currentWeek.totalCo2SavedGrams;
  }
  final now = DateTime.now();
  final start = now.subtract(Duration(days: now.weekday - 1));
  final end = start.add(const Duration(days: 6));
  final startIso = _formatIsoDate(start);
  final endIso = _formatIsoDate(end);
  final weekBuckets = [
    for (final b in buckets)
      if (b.startDate.compareTo(startIso) >= 0 &&
          b.startDate.compareTo(endIso) <= 0)
        b,
  ];
  if (weekBuckets.isEmpty) {
    return state.equivalents.currentWeek.totalCo2SavedGrams;
  }
  return weekBuckets.fold<int>(0, (sum, b) => sum + b.totalCo2SavedGrams);
}

String? _historyDateRangeText(StatsLoaded state) {
  if (state.selectedPeriod == 'days') {
    final items = state.history.items;
    if (items.isEmpty) {
      return null;
    }
    var minDate = items.first.activityDate;
    var maxDate = items.first.activityDate;
    for (final item in items) {
      if (item.activityDate.compareTo(minDate) < 0) {
        minDate = item.activityDate;
      }
      if (item.activityDate.compareTo(maxDate) > 0) {
        maxDate = item.activityDate;
      }
    }
    return EcoFormatters.formatRuDateRange(minDate, maxDate);
  }
  final buckets = state.emissions.buckets;
  if (buckets.isEmpty) {
    return null;
  }
  return EcoFormatters.formatRuDateRange(
    buckets.first.startDate,
    buckets.last.endDate,
  );
}

final class const _StatsSkeletonView({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ListView(
    padding: const .all(16),
    children: const [
      Center(
        child: EcoShimmerBox(
          width: 140,
          height: 28,
          borderRadius: .all(.circular(8)),
        ),
      ),
      SizedBox(height: 16),
      EcoShimmerBox(height: 200, borderRadius: .all(.circular(16))),
      SizedBox(height: 12),
      EcoShimmerBox(height: 150, borderRadius: .all(.circular(16))),
      SizedBox(height: 12),
      EcoShimmerBox(height: 180, borderRadius: .all(.circular(16))),
    ],
  );
}
