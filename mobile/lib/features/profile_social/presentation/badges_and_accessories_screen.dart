import 'dart:async';

import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/utils/eco_formatters.dart';
import 'package:ecotrack_mobile/core/widgets/eco_grouped_section.dart';
import 'package:ecotrack_mobile/core/widgets/eco_points_text.dart';
import 'package:ecotrack_mobile/core/widgets/eco_segmented_control.dart';
import 'package:ecotrack_mobile/core/widgets/eco_shimmer.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/profile_settings_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

typedef MascotPreviewBuilder = Widget Function(
  String moodWire, {
  String? accessoryCode,
});

enum _RewardsTab() {
  badges,
  wardrobe,
}

final class const BadgesAndAccessoriesScreen({
  final MascotPreviewBuilder? mascotBuilder,
  super.key,
}) extends StatefulWidget {
  @override
  State<BadgesAndAccessoriesScreen> createState() =>
      _BadgesAndAccessoriesScreenState();
}

final class _BadgesAndAccessoriesScreenState()
    extends State<BadgesAndAccessoriesScreen> {
  _RewardsTab _selectedTab = _RewardsTab.badges;

  @override
  void initState() {
    super.initState();
    final cubit = context.read<ProfileSettingsCubit>();
    if (cubit.state is ProfileSettingsLoading) {
      unawaited(cubit.load());
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return BlocConsumer<ProfileSettingsCubit, ProfileSettingsState>(
      listener: (context, state) {
        if (state case ProfileSettingsLoaded(:final activeError?)) {
          EcoErrorBannerPresenter.show(context, activeError);
          context.read<ProfileSettingsCubit>().clearError();
        }
      },
      builder: (context, state) => Scaffold(
        backgroundColor: EcoColors.canvas,
        appBar: AppBar(title: const Text('Награды')),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const .fromLTRB(16, 8, 16, 8),
                child: EcoSegmentedControl<_RewardsTab>(
                  options: const [
                    EcoSegmentOption(
                      value: _RewardsTab.badges,
                      label: 'Достижения',
                    ),
                    EcoSegmentOption(
                      value: _RewardsTab.wardrobe,
                      label: 'Гардероб',
                    ),
                  ],
                  selected: _selectedTab,
                  onChanged: (tab) => setState(() => _selectedTab = tab),
                ),
              ),
              Expanded(
                child: switch (state) {
                  ProfileSettingsLoading() => const _RewardsSkeletonView(),
                  ProfileSettingsFailure(:final error) => Center(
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
                          const SizedBox(height: 14),
                          ElevatedButton(
                            onPressed: () => unawaited(
                              context.read<ProfileSettingsCubit>().load(),
                            ),
                            child: const Text('Повторить'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ProfileSettingsLoaded() => AnimatedSwitcher(
                    duration: disableAnimations
                        ? Duration.zero
                        : EcoTheme.motionDuration,
                    switchInCurve: EcoTheme.motionCurve,
                    child: _selectedTab == _RewardsTab.badges
                        ? _BadgesTab(
                            key: const ValueKey('badges_tab'),
                            badges: state.badges,
                          )
                        : _WardrobeTab(
                            key: const ValueKey('wardrobe_tab'),
                            profile: state.profile,
                            inventory: state.accessories,
                            isSaving: state.isSaving,
                            mascotBuilder: widget.mascotBuilder,
                          ),
                  ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _BadgesTab({
  required final BadgesListResponse badges,
  super.key,
}) extends StatelessWidget {
  static String _formatBadgeProgress(BadgeCatalogProgressItem item) {
    final current = item.currentValue.clamp(0, item.thresholdValue);
    final threshold = item.thresholdValue;
    final type = item.thresholdType.toLowerCase();
    if (type.contains('co2') && threshold >= 1000) {
      return '${EcoFormatters.formatDecimal(current / 1000.0, decimals: 2, trimTrailingZeros: true)} / ${EcoFormatters.formatCo2KgWithUnit(threshold, decimals: 0)}';
    }
    if (type.contains('step')) {
      return '${EcoFormatters.formatInt(current)} / ${EcoFormatters.formatStepsLabel(threshold)}';
    }
    if (type.contains('streak') || type.contains('day')) {
      return '${EcoFormatters.formatInt(current)} / ${EcoFormatters.formatInt(threshold)}${EcoFormatters.nbsp}дн.';
    }
    return '${EcoFormatters.formatInt(current)} / ${EcoFormatters.formatInt(threshold)}';
  }

  @override
  Widget build(BuildContext context) {
    if (badges.badges.isEmpty) {
      return Center(
        child: Padding(
          padding: const .all(24),
          child: Text(
            'Достижения появятся после первых прогулок',
            textAlign: .center,
            style: EcoTypography.body.copyWith(color: EcoColors.inkSecondary),
          ),
        ),
      );
    }
    final unlockedCount = badges.badges.where((b) => b.isUnlocked).length;
    return ListView(
      padding: const .fromLTRB(16, 12, 16, 24),
      children: [
        Padding(
          padding: const .only(left: 4, bottom: 10),
          child: Text(
            'Получено $unlockedCount из ${badges.badges.length}',
            style: EcoTypography.caption,
          ),
        ),
        for (var idx = 0; idx < badges.badges.length; idx++) ...[
          _BadgeProgressCard(
            item: badges.badges[idx],
            progressLabel: _formatBadgeProgress(badges.badges[idx]),
          ),
          if (idx < badges.badges.length - 1) const SizedBox(height: 12),
        ],
      ],
    );
  }
}

final class const _BadgeProgressCard({
  required final BadgeCatalogProgressItem item,
  required final String progressLabel,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final ratio = item.thresholdValue <= 0
        ? 0.0
        : (item.currentValue / item.thresholdValue).clamp(0.0, 1.0);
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
            Row(
              children: [
                Icon(
                  item.isUnlocked
                      ? PhosphorIconsFill.medal
                      : PhosphorIconsRegular.lock,
                  size: 24,
                  color: item.isUnlocked
                      ? stage.primary
                      : EcoColors.inkTertiary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(item.titleRu, style: EcoTypography.bodyStrong),
                ),
                const SizedBox(width: 8),
                if (item.isUnlocked)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: stage.softTint,
                      borderRadius: const .all(.circular(999)),
                    ),
                    child: Padding(
                      padding: const .symmetric(horizontal: 10, vertical: 4),
                      child: Text(
                        'Получено',
                        style: EcoTypography.micro.copyWith(
                          color: stage.primary,
                        ),
                      ),
                    ),
                  )
                else
                  EcoPointsText(
                    amount: item.rewardPoints,
                    showPlus: true,
                    glyphSize: 13,
                    glyphColor: stage.primary,
                    style: EcoTypography.caption.copyWith(
                      color: EcoColors.inkPrimary,
                      fontWeight: .w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(item.descriptionRu, style: EcoTypography.caption),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: const .all(.circular(999)),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 6,
                backgroundColor: EcoColors.surfaceMuted,
                valueColor: AlwaysStoppedAnimation<Color>(stage.primary),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: .spaceBetween,
              children: [
                Text(
                  progressLabel,
                  style: EcoTypography.micro.copyWith(
                    color: EcoColors.inkSecondary,
                  ),
                ),
                if (item.isUnlocked)
                  EcoPointsText(
                    amount: item.rewardPoints,
                    showPlus: true,
                    glyphSize: 12,
                    glyphColor: stage.primary,
                    style: EcoTypography.micro.copyWith(color: stage.primary),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

final class const _WardrobeTab({
  required final UserProfile profile,
  required final MascotInventoryResponse inventory,
  required final bool isSaving,
  required final MascotPreviewBuilder? mascotBuilder,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final equipped = profile.mascot.equippedAccessoryCode;
    return ListView(
      padding: const .fromLTRB(16, 12, 16, 24),
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: stage.softTint,
            borderRadius: const .all(.circular(20)),
          ),
          child: SizedBox(
            height: 200,
            child: Center(
              child:
                  mascotBuilder?.call(
                    profile.mascot.mood.wireName,
                    accessoryCode: equipped,
                  ) ??
                  Icon(
                    PhosphorIconsRegular.pawPrint,
                    size: 64,
                    color: stage.primary,
                  ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        if (inventory.accessories.isEmpty)
          Padding(
            padding: const .symmetric(vertical: 24),
            child: Center(
              child: Text(
                'Аксессуары появятся за достижения и покупки в магазине.',
                textAlign: .center,
                style: EcoTypography.body.copyWith(
                  color: EcoColors.inkSecondary,
                ),
              ),
            ),
          )
        else ...[
          const Padding(
            padding: .only(left: 4, bottom: 10),
            child: Text('Аксессуары', style: EcoTypography.sectionTitle),
          ),
          EcoGroupedSection(
            showDividers: false,
            children: [
              for (final item in inventory.accessories)
                _AccessoryRow(
                  item: item,
                  isEquipped: equipped == item.code,
                  isSaving: isSaving,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

final class const _AccessoryRow({
  required final MascotAccessoryItem item,
  required final bool isEquipped,
  required final bool isSaving,
}) extends StatelessWidget {
  static String _unlockHint(String unlockType) => switch (unlockType) {
    'shop' => 'Из магазина',
    'badge' => 'За достижение',
    'streak' => 'За серию дней',
    _ => 'Откроется позже',
  };

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ProfileSettingsCubit>();
    final stage = EcoStageTheme.stageOf(context);
    final slotRu = EcoFormatters.formatSlotLabelRu(item.slot);
    return Padding(
      padding: const .symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(
            item.isUnlocked
                ? PhosphorIconsRegular.coatHanger
                : PhosphorIconsRegular.lock,
            size: 24,
            color: item.isUnlocked ? stage.primary : EcoColors.inkTertiary,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(item.nameRu, style: EcoTypography.bodyStrong),
                const SizedBox(height: 2),
                Text(slotRu, style: EcoTypography.caption),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (item.isUnlocked)
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 88, minHeight: 48),
              child: isEquipped
                  ? OutlinedButton(
                      onPressed: isSaving
                          ? null
                          : () => unawaited(cubit.equipAccessory(null)),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: EcoColors.surfaceMuted,
                        foregroundColor: EcoColors.inkPrimary,
                        side: .none,
                        minimumSize: const Size(84, 48),
                        padding: const .symmetric(horizontal: 14),
                        shape: const RoundedRectangleBorder(
                          borderRadius: .all(.circular(10)),
                        ),
                      ),
                      child: const Text('Снять'),
                    )
                  : ElevatedButton(
                      onPressed: isSaving
                          ? null
                          : () => unawaited(cubit.equipAccessory(item.code)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: EcoColors.inkPrimary,
                        foregroundColor: EcoColors.surfacePrimary,
                        minimumSize: const Size(84, 48),
                        padding: const .symmetric(horizontal: 14),
                        shape: const RoundedRectangleBorder(
                          borderRadius: .all(.circular(10)),
                        ),
                      ),
                      child: const Text('Надеть'),
                    ),
            )
          else
            Text(
              _unlockHint(item.unlockType),
              style: EcoTypography.caption.copyWith(
                color: EcoColors.inkTertiary,
              ),
            ),
        ],
      ),
    );
  }
}

final class const _RewardsSkeletonView() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ListView(
    padding: const .all(16),
    children: const [
      EcoShimmerBox(height: 110, borderRadius: .all(.circular(16))),
      SizedBox(height: 12),
      EcoShimmerBox(height: 110, borderRadius: .all(.circular(16))),
      SizedBox(height: 12),
      EcoShimmerBox(height: 110, borderRadius: .all(.circular(16))),
    ],
  );
}
