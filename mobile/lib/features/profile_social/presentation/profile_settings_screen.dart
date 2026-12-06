import 'dart:async';

import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/utils/eco_formatters.dart';
import 'package:ecotrack_mobile/core/widgets/eco_grouped_section.dart';
import 'package:ecotrack_mobile/core/widgets/eco_shimmer.dart';
import 'package:ecotrack_mobile/features/auth_fz152/domain/auth_models.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/profile_settings_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final class const ProfileSettingsScreen({
  final Future<void> Function(BuildContext context)? onReadPolicy,
  super.key,
}) extends StatefulWidget {
  @override
  State<ProfileSettingsScreen> createState() => _ProfileSettingsScreenState();
}

final class _ProfileSettingsScreenState() extends State<ProfileSettingsScreen> {
  static const List<String> _avatarSeeds = [
    'fox_classic',
    'fox_leaf',
    'fox_glasses',
    'fox_crown',
  ];

  @override
  void initState() {
    super.initState();
    final cubit = context.read<ProfileSettingsCubit>();
    if (cubit.state is ProfileSettingsLoading) {
      unawaited(cubit.load());
    }
  }

  void _cycleAvatar(UserProfile profile) {
    final idx = _avatarSeeds.indexOf(profile.avatarUrl ?? 'fox_classic');
    final nextSeed = _avatarSeeds[(idx + 1) % _avatarSeeds.length];
    unawaited(context.read<ProfileSettingsCubit>().updateAvatarSeed(nextSeed));
  }

  Future<void> _editDisplayName(UserProfile profile) async {
    final controller = TextEditingController(text: profile.displayName);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: EcoColors.surfacePrimary,
        title: const Text('Имя в профиле', style: EcoTypography.sectionTitle),
        content: TextField(
          controller: controller,
          maxLength: 48,
          decoration: const InputDecoration(hintText: 'Введите имя'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated != null && updated.isNotEmpty && mounted) {
      await context.read<ProfileSettingsCubit>().updateDisplayName(updated);
    }
  }

  Future<void> _openConsentHistorySheet(ConsentHistoryListResponse consents) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: EcoColors.surfacePrimary,
        shape: const RoundedRectangleBorder(
          borderRadius: .vertical(top: .circular(24)),
        ),
        builder: (_) => _ConsentJournalSheet(
          consents: consents,
          onReadPolicy: widget.onReadPolicy,
        ),
      );

  Future<void> _openRulesSheet() async {
    final handler = widget.onReadPolicy;
    if (handler != null) {
      await handler(context);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: EcoColors.surfacePrimary,
      shape: const RoundedRectangleBorder(
        borderRadius: .vertical(top: .circular(24)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: SingleChildScrollView(
          padding: const .fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              const Text(
                'Политика конфиденциальности (152-ФЗ)',
                style: EcoTypography.sectionTitle,
              ),
              const SizedBox(height: 6),
              const Text(
                'Версия политики: 1.0.0-2026',
                style: EcoTypography.caption,
              ),
              const SizedBox(height: 12),
              const Text(
                'Первичная обработка и хранение ПДн осуществляются на территории РФ в соответствии со 152-ФЗ. Шаги считываются исключительно с системных датчиков без ручного ввода.',
                style: EcoTypography.body,
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => Navigator.of(sheetCtx).pop(),
                child: const Text('Закрыть'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openSupportSheet() => showModalBottomSheet<void>(
    context: context,
    backgroundColor: EcoColors.surfacePrimary,
    shape: const RoundedRectangleBorder(
      borderRadius: .vertical(top: .circular(24)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: Padding(
        padding: const .fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            const Text('Поддержка EcoTrack', style: EcoTypography.sectionTitle),
            const SizedBox(height: 10),
            const Text(
              'Если возникли вопросы по учёту шагов, GPS-маршрутам или удалению данных по 152-ФЗ, напишите команде поддержки.',
              style: EcoTypography.body,
            ),
            const SizedBox(height: 12),
            const SelectableText(
              'support@ecotrack.ru',
              style: EcoTypography.bodyStrong,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.of(sheetCtx).pop(),
              child: const Text('Закрыть'),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _confirmRevokeConsent() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: EcoColors.surfacePrimary,
        title: const Text(
          'Отозвать согласие 152-ФЗ?',
          style: EcoTypography.sectionTitle,
        ),
        content: const Text(
          'Подсчёт шагов, запись GPS-маршрутов и синхронизация профиля будут приостановлены до повторного подтверждения согласия.',
          style: EcoTypography.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Отозвать'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await context.read<ProfileSettingsCubit>().revokeConsent();
    }
  }

  Future<void> _openDeleteAccountFlow() async {
    final cubit = context.read<ProfileSettingsCubit>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: EcoColors.surfacePrimary,
      shape: const RoundedRectangleBorder(
        borderRadius: .vertical(top: .circular(24)),
      ),
      builder: (_) => BlocProvider<ProfileSettingsCubit>.value(
        value: cubit,
        child: const _DeleteAccountSheet(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<ProfileSettingsCubit, ProfileSettingsState>(
        listener: (context, state) {
          if (state case ProfileSettingsLoaded(:final activeError?)) {
            EcoErrorBannerPresenter.show(context, activeError);
            context.read<ProfileSettingsCubit>().clearError();
          } else if (state case ProfileSettingsFailure(:final error)) {
            EcoErrorBannerPresenter.show(context, error);
          }
        },
        builder: (context, state) => Scaffold(
          backgroundColor: EcoColors.canvas,
          body: SafeArea(
            child: switch (state) {
              ProfileSettingsLoading() => const _ProfileSkeletonView(),
              ProfileSettingsFailure(:final error) => _ProfileErrorView(
                message: error.uiMessageRu,
                onRetry: () =>
                    unawaited(context.read<ProfileSettingsCubit>().load()),
              ),
              ProfileSettingsLoaded() => _ProfileLoadedBody(
                state: state,
                onCycleAvatar: () => _cycleAvatar(state.profile),
                onEditName: () => unawaited(_editDisplayName(state.profile)),
                onOpenConsents: () =>
                    unawaited(_openConsentHistorySheet(state.consents)),
                onRevokeConsent: () => unawaited(_confirmRevokeConsent()),
                onOpenRules: () => unawaited(_openRulesSheet()),
                onOpenSupport: () => unawaited(_openSupportSheet()),
                onDeleteAccount: () => unawaited(_openDeleteAccountFlow()),
              ),
            },
          ),
        ),
      );
}

final class const _ProfileLoadedBody({
  required final ProfileSettingsLoaded state,
  required final VoidCallback onCycleAvatar,
  required final VoidCallback onEditName,
  required final VoidCallback onOpenConsents,
  required final VoidCallback onRevokeConsent,
  required final VoidCallback onOpenRules,
  required final VoidCallback onOpenSupport,
  required final VoidCallback onDeleteAccount,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final profile = state.profile;
    final cubit = context.read<ProfileSettingsCubit>();
    final stage = EcoStageTheme.stageOf(context);
    return RefreshIndicator(
      color: stage.primary,
      backgroundColor: EcoColors.surfacePrimary,
      onRefresh: cubit.load,
      child: ListView(
        padding: const .fromLTRB(16, 12, 16, 112),
        children: [
          const Center(child: Text('Профиль', style: EcoTypography.headline)),
          const SizedBox(height: 16),
          _ProfileAndRewardsCard(
            profile: profile,
            badges: state.badges,
            onCycleAvatar: onCycleAvatar,
            onEditName: onEditName,
          ),
          const SizedBox(height: 12),
          _SocialAndVehicleSection(profile: profile),
          const SizedBox(height: 12),
          _GoalsSectionCard(profile: profile),
          const SizedBox(height: 12),
          _GpsAndPrivacyCard(
            profile: profile,
            pushEnabled: state.pushNotificationsEnabled,
          ),
          const SizedBox(height: 12),
          _Legal152FzSectionCard(
            onOpenConsents: onOpenConsents,
            onRevokeConsent: onRevokeConsent,
            onOpenRules: onOpenRules,
            onOpenSupport: onOpenSupport,
            onDeleteAccount: onDeleteAccount,
            onLogout: () => unawaited(cubit.logout()),
          ),
        ],
      ),
    );
  }
}

final class const _ProfileAndRewardsCard({
  required final UserProfile profile,
  required final BadgesListResponse badges,
  required final VoidCallback onCycleAvatar,
  required final VoidCallback onEditName,
}) extends StatelessWidget {
  IconData _avatarIconForSeed(String? seed) => switch (seed) {
    'fox_leaf' => PhosphorIconsRegular.plant,
    'fox_glasses' => PhosphorIconsRegular.sunglasses,
    'fox_crown' => PhosphorIconsRegular.crown,
    _ => PhosphorIconsRegular.pawPrint,
  };

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final emailText = profile.email?.trim();
    const badgeIcons = [
      PhosphorIconsFill.medal,
      PhosphorIconsFill.plant,
      PhosphorIconsFill.trophy,
      PhosphorIconsFill.gift,
    ];
    final previewItems = badges.badges.take(4).toList();

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: .all(.circular(16)),
        border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
      ),
      child: ClipRRect(
        borderRadius: const .all(.circular(16)),
        child: Column(
          mainAxisSize: .min,
          children: [
            Padding(
              padding: const .fromLTRB(16, 16, 12, 16),
              child: Row(
                children: [
                  Semantics(
                    button: true,
                    label: 'Сменить аватар',
                    child: GestureDetector(
                      onTap: onCycleAvatar,
                      child: SizedBox(
                        width: 64,
                        height: 64,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: stage.softTint,
                            shape: .circle,
                          ),
                          child: Icon(
                            _avatarIconForSeed(profile.avatarUrl),
                            size: 30,
                            color: stage.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          profile.displayName,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: EcoTypography.sectionTitle,
                        ),
                        if (emailText != null && emailText.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            emailText,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: EcoTypography.caption,
                          ),
                        ],
                      ],
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    child: IconButton(
                      onPressed: onEditName,
                      tooltip: 'Изменить имя',
                      icon: const Icon(
                        PhosphorIconsRegular.pencilSimple,
                        size: 20,
                        color: EcoColors.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(
              height: 1,
              thickness: 1,
              indent: 16,
              endIndent: 16,
              color: EcoColors.borderHairline,
            ),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => context.push('/profile/badges'),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 54),
                  child: Padding(
                    padding: const .symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        for (var i = 0; i < 4; i++) ...[
                          Icon(
                            badgeIcons[i],
                            size: 24,
                            color:
                                (i < previewItems.length &&
                                    previewItems[i].isUnlocked)
                                ? stage.primary
                                : EcoColors.inkTertiary,
                          ),
                          if (i < 3) const SizedBox(width: 14),
                        ],
                        const Spacer(),
                        const Text('Награды', style: EcoTypography.bodyStrong),
                        const SizedBox(width: 6),
                        const Icon(
                          PhosphorIconsRegular.caretRight,
                          size: 18,
                          color: EcoColors.inkSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class const _SocialAndVehicleSection({required final UserProfile profile})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final vehicleLabel = profile.personalVehicle?.vehicleName ?? 'Не выбран';
    return EcoGroupedSection(
      showDividers: false,
      children: [
        _GroupedNavRow(
          icon: PhosphorIconsRegular.users,
          title: 'Друзья',
          subtitle: 'Коды, QR-приглашения и активность друзей',
          onTap: () => context.push('/profile/friends'),
        ),
        _GroupedNavRow(
          icon: PhosphorIconsRegular.car,
          title: 'Мой авто',
          subtitle: vehicleLabel,
          onTap: () => context.push('/profile/vehicle'),
        ),
        _GroupedNavRow(
          icon: PhosphorIconsRegular.recycle,
          title: 'Карта пунктов РСО',
          subtitle: 'Пункты приёма вторсырья рядом',
          onTap: () => context.go(
            '/map?mode=rso&r=${DateTime.now().microsecondsSinceEpoch}',
          ),
        ),
      ],
    );
  }
}

final class const _GroupedNavRow({
  required final IconData icon,
  required final String title,
  required final String subtitle,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const .symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, size: 24, color: stage.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(title, style: EcoTypography.bodyStrong),
                    const SizedBox(height: 2),
                    Text(subtitle, style: EcoTypography.caption),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                PhosphorIconsRegular.caretRight,
                size: 18,
                color: EcoColors.inkSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _GoalsSectionCard({required final UserProfile profile})
    extends StatefulWidget {
  @override
  State<_GoalsSectionCard> createState() => _GoalsSectionCardState();
}

final class _GoalsSectionCardState() extends State<_GoalsSectionCard> {
  late int _stepsGoal;
  late int _co2Goal;

  @override
  void initState() {
    super.initState();
    _stepsGoal = widget.profile.dailyStepGoal.clamp(3000, 20000);
    _co2Goal = widget.profile.dailyCo2GoalGrams.clamp(500, 5000);
  }

  @override
  void didUpdateWidget(covariant _GoalsSectionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.dailyStepGoal != widget.profile.dailyStepGoal) {
      _stepsGoal = widget.profile.dailyStepGoal.clamp(3000, 20000);
    }
    if (oldWidget.profile.dailyCo2GoalGrams !=
        widget.profile.dailyCo2GoalGrams) {
      _co2Goal = widget.profile.dailyCo2GoalGrams.clamp(500, 5000);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ProfileSettingsCubit>();
    final stage = EcoStageTheme.stageOf(context);
    final sliderTheme = SliderTheme.of(context).copyWith(
      trackHeight: 6,
      activeTrackColor: stage.primary,
      inactiveTrackColor: EcoColors.surfaceMuted,
      thumbColor: EcoColors.surfacePrimary,
      overlayColor: stage.softTint,
      trackShape: const RoundedRectSliderTrackShape(),
      tickMarkShape: SliderTickMarkShape.noTickMark,
      thumbShape: _EcoSliderThumbShape(borderColor: stage.primary),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: .all(.circular(16)),
        border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
      ),
      child: Padding(
        padding: const .all(16),
        child: SliderTheme(
          data: sliderTheme,
          child: Column(
            crossAxisAlignment: .start,
            children: [
              const Text('Мои дневные цели', style: EcoTypography.sectionTitle),
              const SizedBox(height: 14),
              Text(
                'Цель по шагам: ${EcoFormatters.formatStepsLabel(_stepsGoal)}',
                style: EcoTypography.bodyStrong,
              ),
              const SizedBox(height: 4),
              Slider(
                value: _stepsGoal.toDouble(),
                min: 3000,
                max: 20000,
                divisions: 34,
                semanticFormatterCallback: (val) =>
                    EcoFormatters.formatStepsLabel(val.round()),
                onChanged: (v) => setState(() => _stepsGoal = v.round()),
                onChangeEnd: (v) =>
                    unawaited(cubit.updateGoals(dailyStepGoal: v.round())),
              ),
              const SizedBox(height: 8),
              Text(
                'Цель экономии CO₂: ${EcoFormatters.formatCo2Grams(_co2Goal)}',
                style: EcoTypography.bodyStrong,
              ),
              const SizedBox(height: 4),
              Slider(
                value: _co2Goal.toDouble(),
                min: 500,
                max: 5000,
                divisions: 45,
                semanticFormatterCallback: (val) =>
                    EcoFormatters.formatCo2Grams(val.round()),
                onChanged: (v) => setState(() => _co2Goal = v.round()),
                onChangeEnd: (v) =>
                    unawaited(cubit.updateGoals(dailyCo2GoalGrams: v.round())),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _EcoSliderThumbShape({required final Color borderColor})
    extends SliderComponentShape {
  static const double _radius = 10;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.fromRadius(_radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final fillPaint = Paint()
      ..color = EcoColors.surfacePrimary
      ..style = .fill;
    final borderPaint = Paint()
      ..color = borderColor
      ..strokeWidth = 2.5
      ..style = .stroke;
    canvas
      ..drawCircle(center, _radius, fillPaint)
      ..drawCircle(center, _radius - 1.25, borderPaint);
  }
}

final class const _GpsAndPrivacyCard({
  required final UserProfile profile,
  required final bool pushEnabled,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ProfileSettingsCubit>();
    final stage = EcoStageTheme.stageOf(context);
    return EcoGroupedSection(
      showDividers: false,
      children: [
        Padding(
          padding: const .fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              const Text(
                'Настройки трекинга',
                style: EcoTypography.sectionTitle,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Записывать маршрут GPS',
                      style: EcoTypography.bodyStrong,
                    ),
                  ),
                  Switch(
                    value: profile.isGpsTrackingEnabled,
                    activeThumbColor: EcoColors.surfacePrimary,
                    activeTrackColor: stage.primary,
                    onChanged: (v) =>
                        unawaited(cubit.updateGpsPrefs(enabled: v)),
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const .symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Делиться статистикой с друзьями',
                  style: EcoTypography.bodyStrong,
                ),
              ),
              Switch(
                value: profile.isStatsVisibleToFriends,
                activeThumbColor: EcoColors.surfacePrimary,
                activeTrackColor: stage.primary,
                onChanged: (v) =>
                    unawaited(cubit.updatePrivacy(isStatsVisibleToFriends: v)),
              ),
            ],
          ),
        ),
        Padding(
          padding: const .fromLTRB(16, 8, 16, 14),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text('Уведомления', style: EcoTypography.bodyStrong),
                    SizedBox(height: 2),
                    Text(
                      'Напоминания и пинги друзей',
                      style: EcoTypography.caption,
                    ),
                  ],
                ),
              ),
              Switch(
                value: pushEnabled,
                activeThumbColor: EcoColors.surfacePrimary,
                activeTrackColor: stage.primary,
                onChanged: (v) => unawaited(cubit.togglePushNotifications(v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

final class const _Legal152FzSectionCard({
  required final VoidCallback onOpenConsents,
  required final VoidCallback onRevokeConsent,
  required final VoidCallback onOpenRules,
  required final VoidCallback onOpenSupport,
  required final VoidCallback onDeleteAccount,
  required final VoidCallback onLogout,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    children: [
      EcoGroupedSection(
        showDividers: false,
        children: [
          _SettingsMenuRow(
            icon: PhosphorIconsRegular.fileText,
            label: 'Политика конфиденциальности и согласия',
            onTap: onOpenConsents,
          ),
          _SettingsMenuRow(
            icon: PhosphorIconsRegular.arrowCounterClockwise,
            label: 'Отозвать согласие на обработку данных',
            onTap: onRevokeConsent,
          ),
          _SettingsMenuRow(
            icon: PhosphorIconsRegular.shieldCheck,
            label: 'Правила сервиса',
            onTap: onOpenRules,
          ),
          _SettingsMenuRow(
            icon: PhosphorIconsRegular.question,
            label: 'Поддержка',
            onTap: onOpenSupport,
          ),
        ],
      ),
      const SizedBox(height: 12),
      EcoGroupedSection(
        showDividers: false,
        children: [
          _SettingsMenuRow(
            icon: PhosphorIconsRegular.signOut,
            label: 'Выйти из аккаунта',
            onTap: onLogout,
          ),
          _SettingsMenuRow(
            icon: PhosphorIconsRegular.trash,
            label: 'Удалить аккаунт',
            isDestructive: true,
            onTap: onDeleteAccount,
          ),
        ],
      ),
    ],
  );
}

final class const _SettingsMenuRow({
  required final IconData icon,
  required final String label,
  required final VoidCallback onTap,
  final bool isDestructive = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final fgColor = isDestructive ? EcoColors.error : EcoColors.inkPrimary;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const .symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 24, color: fgColor),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: EcoTypography.bodyStrong.copyWith(color: fgColor),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                PhosphorIconsRegular.caretRight,
                size: 18,
                color: isDestructive ? EcoColors.error : EcoColors.inkSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _ConsentJournalSheet({
  required final ConsentHistoryListResponse consents,
  final Future<void> Function(BuildContext context)? onReadPolicy,
}) extends StatelessWidget {
  Future<void> _showFallbackPolicySheet(BuildContext context) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: EcoColors.surfacePrimary,
        shape: const RoundedRectangleBorder(
          borderRadius: .vertical(top: .circular(24)),
        ),
        builder: (sheetCtx) => SafeArea(
          child: SingleChildScrollView(
            padding: const .fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                const Text(
                  'Политика конфиденциальности (152-ФЗ)',
                  style: EcoTypography.sectionTitle,
                ),
                const SizedBox(height: 6),
                const Text(
                  'Версия политики: 1.0.0-2026',
                  style: EcoTypography.caption,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Первичная обработка и хранение ПДн осуществляются на территории РФ в соответствии со 152-ФЗ.',
                  style: EcoTypography.body,
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  child: const Text('Закрыть'),
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const .fromLTRB(20, 16, 20, 24),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          const Text(
            'Журнал согласий 152-ФЗ (Политика 1.0.0-2026)',
            style: EcoTypography.sectionTitle,
          ),
          const SizedBox(height: 8),
          Text(
            consents.is152fzConsentActive
                ? 'Текущий статус: Согласие активно'
                : 'Текущий статус: Согласие отозвано',
            style: EcoTypography.body,
          ),
          const SizedBox(height: 6),
          Align(
            alignment: .centerLeft,
            child: TextButton(
              onPressed: () => unawaited(
                onReadPolicy?.call(context) ??
                    _showFallbackPolicySheet(context),
              ),
              child: const Text('Читать полный текст согласия 152-ФЗ'),
            ),
          ),
          const SizedBox(height: 8),
          if (consents.entries.isEmpty)
            const Text(
              'Записей в журнале пока нет.',
              style: EcoTypography.caption,
            )
          else
            SizedBox(
              height: 220,
              child: ListView.separated(
                itemCount: consents.entries.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, idx) {
                  final entry = consents.entries[idx];
                  final dateRu = EcoFormatters.formatRuDate(entry.recordedAt);
                  final timeRu = EcoFormatters.formatRuTime(entry.recordedAt);
                  return DecoratedBox(
                    decoration: const BoxDecoration(
                      color: EcoColors.surfaceMuted,
                      borderRadius: .all(.circular(12)),
                    ),
                    child: Padding(
                      padding: const .all(12),
                      child: Column(
                        crossAxisAlignment: .start,
                        children: [
                          Text(
                            '${entry.action.displayNameRu} · v${entry.policyVersion}',
                            style: EcoTypography.bodyStrong,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            timeRu.isEmpty ? dateRu : '$dateRu, $timeRu',
                            style: EcoTypography.caption,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    ),
  );
}

final class const _DeleteAccountSheet() extends StatefulWidget {
  @override
  State<_DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

final class _DeleteAccountSheetState() extends State<_DeleteAccountSheet> {
  static const String _requiredPhrase = 'DELETE_MY_DATA_152FZ';
  static const String _defaultReason =
      'Отзыв согласия и удаление по ст. 21 152-ФЗ';

  final TextEditingController _reasonController = TextEditingController(
    text: _defaultReason,
  );
  final TextEditingController _phraseController = TextEditingController();
  String _reasonText = _defaultReason;
  String _phraseText = '';
  bool _confirmedStepOne = false;

  @override
  void dispose() {
    _reasonController.dispose();
    _phraseController.dispose();
    super.dispose();
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<ProfileSettingsCubit, ProfileSettingsState>(
    builder: (context, state) {
      final loaded = state is ProfileSettingsLoaded ? state : null;
      final receipt = loaded?.deletionReceipt;
      final isSaving = loaded?.isSaving ?? false;
      final trimmedReason = _reasonText.trim();
      final isReasonValid =
          trimmedReason.length >= 3 && trimmedReason.length <= 128;

      if (receipt != null) {
        return SafeArea(
          child: Padding(
            padding: const .fromLTRB(20, 18, 20, 24),
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                const Text(
                  'Квитанция удаления данных (152-ФЗ)',
                  style: EcoTypography.sectionTitle,
                ),
                const SizedBox(height: 12),
                _ReceiptField(label: 'ID квитанции', value: receipt.receiptId),
                _ReceiptField(
                  label: 'Обезличенный хэш',
                  value: receipt.anonymizedUserHash,
                ),
                _ReceiptField(
                  label: 'Подпись проверки',
                  value: receipt.verificationSignature,
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    unawaited(
                      context
                          .read<ProfileSettingsCubit>()
                          .finishAccountDeletionLogout(),
                    );
                  },
                  child: const Text('Завершить и выйти'),
                ),
              ],
            ),
          ),
        );
      }

      return SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            18,
            20,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              const Text(
                'Удаление аккаунта (ст. 21 152-ФЗ)',
                style: EcoTypography.sectionTitle,
              ),
              const SizedBox(height: 8),
              if (!_confirmedStepOne) ...[
                const Text(
                  'Все персональные данные, история шагов, маршруты и баланс баллов будут необратимо удалены и затёрты в локальной БД SQLite.',
                  style: EcoTypography.body,
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: EcoColors.error,
                    foregroundColor: EcoColors.surfacePrimary,
                  ),
                  onPressed: () => setState(() => _confirmedStepOne = true),
                  child: const Text('Перейти к подтверждению'),
                ),
              ] else ...[
                TextField(
                  controller: _reasonController,
                  maxLength: 128,
                  onChanged: (value) => setState(() => _reasonText = value),
                  decoration: InputDecoration(
                    labelText: 'Причина удаления',
                    helperText: 'Минимум 3 символа',
                    errorText: trimmedReason.length < 3
                        ? 'Минимум 3 символа'
                        : null,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _phraseController,
                  onChanged: (value) => setState(() => _phraseText = value),
                  decoration: const InputDecoration(
                    labelText: 'Введите $_requiredPhrase',
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: EcoColors.error,
                    foregroundColor: EcoColors.surfacePrimary,
                  ),
                  onPressed:
                      isReasonValid &&
                          _phraseText.trim() == _requiredPhrase &&
                          !isSaving
                      ? () => unawaited(
                          context.read<ProfileSettingsCubit>().deleteAccount(
                            trimmedReason,
                            _requiredPhrase,
                          ),
                        )
                      : null,
                  child: const Text('Удалить навсегда'),
                ),
              ],
              const SizedBox(height: 8),
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(context).pop(),
                child: const Text('Отмена'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

final class const _ReceiptField({
  required final String label,
  required final String value,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const .only(bottom: 8),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfaceMuted,
        borderRadius: .all(.circular(12)),
      ),
      child: Padding(
        padding: const .all(10),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Text(label, style: EcoTypography.caption),
            const SizedBox(height: 2),
            SelectableText(value, style: EcoTypography.body),
          ],
        ),
      ),
    ),
  );
}

final class const _ProfileErrorView({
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

final class const _ProfileSkeletonView() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ListView(
    padding: const .all(16),
    children: const [
      Center(
        child: EcoShimmerBox(
          width: 110,
          height: 28,
          borderRadius: .all(.circular(8)),
        ),
      ),
      SizedBox(height: 16),
      EcoShimmerBox(height: 148, borderRadius: .all(.circular(16))),
      SizedBox(height: 12),
      EcoShimmerBox(height: 180, borderRadius: .all(.circular(16))),
    ],
  );
}
