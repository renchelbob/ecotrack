import 'dart:async';

import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/utils/eco_formatters.dart';
import 'package:ecotrack_mobile/core/widgets/eco_grouped_section.dart';
import 'package:ecotrack_mobile/core/widgets/eco_qr_dialog.dart';
import 'package:ecotrack_mobile/core/widgets/eco_shimmer.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/friends_cubit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final class const FriendsScreen({final String? initialInviteCode, super.key})
    extends StatefulWidget {
  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

final class _FriendsScreenState() extends State<FriendsScreen> {
  late final TextEditingController _codeController;

  @override
  void initState() {
    super.initState();
    _codeController = TextEditingController(
      text: widget.initialInviteCode ?? '',
    );
    final cubit = context.read<FriendsCubit>();
    if (cubit.state is FriendsLoading) {
      unawaited(cubit.load());
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _showMyQrSheet(String friendCode) => EcoQrDialog.show(
    context,
    title: 'Мой QR-код друга',
    subtitle: 'Покажите QR-код другу, чтобы добавить его в EcoTrack',
    qrData: friendCode,
    copyCode: friendCode,
  );

  Future<void> _openQrScanner() async {
    final scanned = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: EcoColors.surfacePrimary,
      builder: (_) => const _QrScannerSheet(),
    );
    if (scanned != null && scanned.isNotEmpty && mounted) {
      _codeController.text = scanned;
      await context.read<FriendsCubit>().sendRequest(scanned);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return EcoInlineErrorScope(
      onInlineError: (_) {
        return;
      },
      child: BlocConsumer<FriendsCubit, FriendsState>(
        listener: (context, state) {
          if (state case FriendsLoaded(
            :final activeError,
            :final feedbackMessage,
          )) {
            if (activeError != null) {
              EcoErrorBannerPresenter.show(context, activeError);
              context.read<FriendsCubit>().clearBanner();
            } else if (feedbackMessage != null) {
              EcoTopBannerOverlay.instance.showMessage(feedbackMessage);
              context.read<FriendsCubit>().clearBanner();
            }
          }
        },
        builder: (context, state) => Scaffold(
          backgroundColor: EcoColors.canvas,
          appBar: AppBar(title: const Text('Друзья')),
          body: switch (state) {
            FriendsLoading() => const _FriendsSkeletonView(),
            FriendsFailure(:final error) => Center(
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
                    Text(error.uiMessageRu, textAlign: .center),
                    const SizedBox(height: 14),
                    ElevatedButton(
                      onPressed: () =>
                          unawaited(context.read<FriendsCubit>().load()),
                      child: const Text('Повторить'),
                    ),
                  ],
                ),
              ),
            ),
            FriendsLoaded() => RefreshIndicator(
              color: stage.primary,
              backgroundColor: EcoColors.surfacePrimary,
              onRefresh: context.read<FriendsCubit>().load,
              child: ListView(
                padding: const .fromLTRB(16, 12, 16, 24),
                children: [
                  _AddFriendCard(
                    overview: state.overview,
                    controller: _codeController,
                    isSending: state.isSendingRequest,
                    inlineError: state.inlineErrorText,
                    onShowQr: () =>
                        unawaited(_showMyQrSheet(state.overview.myFriendCode)),
                    onScanQr: () => unawaited(_openQrScanner()),
                    onSubmitCode: () => unawaited(
                      context.read<FriendsCubit>().sendRequest(
                        _codeController.text,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (state.overview.incomingRequests.isNotEmpty) ...[
                    const Padding(
                      padding: .only(left: 4, bottom: 8),
                      child: Text(
                        'Входящие заявки',
                        style: EcoTypography.sectionTitle,
                      ),
                    ),
                    EcoGroupedSection(
                      children: [
                        for (final req in state.overview.incomingRequests)
                          _IncomingRequestRow(friend: req),
                      ],
                    ),
                    const SizedBox(height: 18),
                  ],
                  const Padding(
                    padding: .only(left: 4, bottom: 8),
                    child: Text(
                      'Мои друзья',
                      style: EcoTypography.sectionTitle,
                    ),
                  ),
                  if (state.overview.friends.isEmpty)
                    DecoratedBox(
                      decoration: const BoxDecoration(
                        color: EcoColors.surfacePrimary,
                        borderRadius: .all(.circular(16)),
                        border: .fromBorderSide(
                          BorderSide(color: EcoColors.borderHairline),
                        ),
                      ),
                      child: Padding(
                        padding: const .all(16),
                        child: Text(
                          'У вас пока нет друзей. Поделитесь кодом ${state.overview.myFriendCode} или отсканируйте QR!',
                          style: EcoTypography.body,
                        ),
                      ),
                    )
                  else
                    EcoGroupedSection(
                      children: [
                        for (final friend in state.overview.friends)
                          _AcceptedFriendRow(
                            friend: friend,
                            isNudging: state.nudgingUserIds.contains(
                              friend.userId,
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          },
        ),
      ),
    );
  }
}

final class const _AddFriendCard({
  required final FriendsOverviewResponse overview,
  required final TextEditingController controller,
  required final bool isSending,
  required final String? inlineError,
  required final VoidCallback onShowQr,
  required final VoidCallback onScanQr,
  required final VoidCallback onSubmitCode,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: EcoColors.surfacePrimary,
      borderRadius: .all(.circular(16)),
      border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
    ),
    child: Padding(
      padding: const .all(16),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Row(
            children: [
              const Text('Мой код друга:', style: EcoTypography.caption),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  onTap: () async {
                    await Clipboard.setData(
                      ClipboardData(text: overview.myFriendCode),
                    );
                    EcoTopBannerOverlay.instance.showMessage('Скопировано');
                  },
                  borderRadius: const .all(.circular(8)),
                  child: Padding(
                    padding: const .symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            overview.myFriendCode,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: EcoTypography.sectionTitle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          PhosphorIconsRegular.copy,
                          size: 16,
                          color: EcoColors.inkSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onShowQr,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: EcoColors.surfaceMuted,
                    side: .none,
                    padding: const .symmetric(horizontal: 10),
                    shape: const RoundedRectangleBorder(
                      borderRadius: .all(.circular(12)),
                    ),
                  ),
                  icon: const Icon(PhosphorIconsRegular.qrCode, size: 18),
                  label: const Text('Мой QR', maxLines: 1, overflow: .ellipsis),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onScanQr,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: EcoColors.surfaceMuted,
                    side: .none,
                    padding: const .symmetric(horizontal: 10),
                    shape: const RoundedRectangleBorder(
                      borderRadius: .all(.circular(12)),
                    ),
                  ),
                  icon: const Icon(PhosphorIconsRegular.scan, size: 18),
                  label: const Text(
                    'Сканировать',
                    maxLines: 1,
                    overflow: .ellipsis,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: controller,
            textCapitalization: .characters,
            decoration: InputDecoration(
              labelText: 'Код друга ECO-XXXX-XXXX',
              hintText: 'ECO-AB12-CD34',
              errorText: inlineError,
              errorMaxLines: 2,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: isSending ? null : onSubmitCode,
            child: const Text('Отправить заявку'),
          ),
        ],
      ),
    ),
  );
}

final class const _IncomingRequestRow({
  required final FriendProfileSummary friend,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<FriendsCubit>();
    return Padding(
      padding: const .fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  friend.displayName,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: EcoTypography.bodyStrong,
                ),
                const SizedBox(height: 2),
                Text(friend.friendCode, style: EcoTypography.caption),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: ElevatedButton(
              onPressed: () =>
                  unawaited(cubit.respond(friend.friendshipId, 'accept')),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(76, 48),
                padding: const .symmetric(horizontal: 14),
                shape: const RoundedRectangleBorder(
                  borderRadius: .all(.circular(10)),
                ),
              ),
              child: const Text('Принять'),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: IconButton(
              tooltip: 'Отклонить заявку',
              onPressed: () =>
                  unawaited(cubit.respond(friend.friendshipId, 'decline')),
              icon: const Icon(
                PhosphorIconsRegular.x,
                size: 18,
                color: EcoColors.inkSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

final class const _AcceptedFriendRow({
  required final FriendProfileSummary friend,
  required final bool isNudging,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<FriendsCubit>();
    final stage = EcoStageTheme.stageOf(context);
    final weeklyGrams = friend.weeklyCo2SavedGrams;
    final statsPart = friend.isStatsVisibleToFriends && weeklyGrams != null
        ? '${EcoFormatters.formatCo2Grams(weeklyGrams)} за нед.'
        : 'Статистика скрыта';
    final metaLine =
        '${EcoFormatters.formatInt(friend.currentStreakDays)}${EcoFormatters.nbsp}дн. подряд · $statsPart';

    return Padding(
      padding: const .fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            height: 40,
            child: DecoratedBox(
              decoration: BoxDecoration(color: stage.softTint, shape: .circle),
              child: Icon(
                PhosphorIconsRegular.user,
                size: 20,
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
                  friend.displayName,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: EcoTypography.bodyStrong,
                ),
                const SizedBox(height: 2),
                Text(
                  metaLine,
                  maxLines: 2,
                  overflow: .ellipsis,
                  style: EcoTypography.caption,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: IconButton(
              tooltip: friend.canSendWakeupNudgeToday
                  ? 'Разбудить зверька'
                  : 'Зверёк уже разбужен сегодня',
              onPressed: friend.canSendWakeupNudgeToday && !isNudging
                  ? () => unawaited(cubit.sendNudge(friend.userId))
                  : null,
              icon: Icon(
                friend.canSendWakeupNudgeToday
                    ? PhosphorIconsRegular.bellRinging
                    : PhosphorIconsFill.bell,
                size: 20,
                color: friend.canSendWakeupNudgeToday
                    ? stage.primary
                    : EcoColors.inkTertiary,
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: IconButton(
              onPressed: () => unawaited(cubit.removeFriend(friend.userId)),
              tooltip: 'Удалить из друзей',
              icon: const Icon(
                PhosphorIconsRegular.userMinus,
                size: 19,
                color: EcoColors.inkSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

final class const _QrScannerSheet() extends StatefulWidget {
  @override
  State<_QrScannerSheet> createState() => _QrScannerSheetState();
}

final class _QrScannerSheetState() extends State<_QrScannerSheet> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: .noDuplicates,
    formats: const [.qrCode],
  );
  bool _handled = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  static String _scannerErrorMessageRu(MobileScannerException error) =>
      switch (error.errorCode) {
        .permissionDenied => 'Нет доступа к камере. Разрешите доступ к камере в настройках или введите код друга вручную.',
        .unsupported => 'Сканер QR-кодов не поддерживается на этом устройстве. Введите код друга вручную.',
        .controllerAlreadyInitialized ||
        .controllerDisposed ||
        .controllerUninitialized ||
        .genericError => 'Не удалось запустить камеру. Попробуйте ещё раз или введите код друга вручную.',
      };

  Future<void> _retryScanner() async {
    try {
      await _controller.stop();
    } on Exception {
      // Ignore stop error if controller never started cleanly.
    }
    if (!mounted) return;
    try {
      await _controller.start();
    } on Exception {
      // Handled via controller value errorBuilder state.
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: 420,
      child: Column(
        children: [
          Padding(
            padding: const .symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Наведите камеру на QR-код друга',
                    style: EcoTypography.sectionTitle,
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  child: IconButton(
                    tooltip: 'Закрыть сканер',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(PhosphorIconsRegular.x),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: MobileScanner(
              controller: _controller,
              placeholderBuilder: (_, _) => const ColoredBox(
                color: EcoColors.inkPrimary,
                child: Center(
                  child: Column(
                    mainAxisSize: .min,
                    children: [
                      CircularProgressIndicator(
                        color: EcoColors.surfacePrimary,
                      ),
                      SizedBox(height: 12),
                      Text(
                        'Запуск камеры…',
                        style: TextStyle(color: EcoColors.surfacePrimary),
                      ),
                    ],
                  ),
                ),
              ),
              errorBuilder: (context, error, _) => ColoredBox(
                color: EcoColors.inkPrimary,
                child: Center(
                  child: Padding(
                    padding: const .symmetric(horizontal: 24),
                    child: Column(
                      mainAxisSize: .min,
                      children: [
                        const Icon(
                          PhosphorIconsRegular.cameraSlash,
                          size: 36,
                          color: EcoColors.surfacePrimary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _scannerErrorMessageRu(error),
                          textAlign: .center,
                          style: EcoTypography.body.copyWith(
                            color: EcoColors.surfacePrimary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: .center,
                          children: [
                            ElevatedButton(
                              onPressed: () => unawaited(_retryScanner()),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: EcoColors.surfacePrimary,
                                foregroundColor: EcoColors.inkPrimary,
                              ),
                              child: const Text('Повторить'),
                            ),
                            OutlinedButton(
                              onPressed: () => Navigator.of(context).pop(),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                foregroundColor: EcoColors.surfacePrimary,
                                side: const BorderSide(
                                  color: EcoColors.surfacePrimary,
                                ),
                              ),
                              child: const Text('Ввести код вручную'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              onDetect: (capture) {
                if (_handled) return;
                final value = capture.barcodes.firstOrNull?.rawValue;
                if (value != null && value.isNotEmpty) {
                  _handled = true;
                  Navigator.of(context).pop(value);
                }
              },
            ),
          ),
        ],
      ),
    ),
  );
}

final class const _FriendsSkeletonView() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ListView(
    padding: const .all(16),
    children: const [
      EcoShimmerBox(height: 220, borderRadius: .all(.circular(16))),
      SizedBox(height: 16),
      EcoShimmerBox(height: 160, borderRadius: .all(.circular(16))),
    ],
  );
}
