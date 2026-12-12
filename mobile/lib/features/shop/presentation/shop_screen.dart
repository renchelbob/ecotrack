import 'dart:async';
import 'dart:math' as math;

import 'package:ecotrack_mobile/core/analytics/analytics_service.dart';
import 'package:ecotrack_mobile/core/cache/shop_media_cache.dart';
import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/utils/eco_formatters.dart';
import 'package:ecotrack_mobile/core/widgets/eco_filter_chip.dart';
import 'package:ecotrack_mobile/core/widgets/eco_grouped_section.dart';
import 'package:ecotrack_mobile/core/widgets/eco_point_glyph.dart';
import 'package:ecotrack_mobile/core/widgets/eco_points_text.dart';
import 'package:ecotrack_mobile/core/widgets/eco_qr_dialog.dart';
import 'package:ecotrack_mobile/core/widgets/eco_segmented_control.dart';
import 'package:ecotrack_mobile/core/widgets/eco_shimmer.dart';
import 'package:ecotrack_mobile/features/shop/domain/shop_models.dart';
import 'package:ecotrack_mobile/features/shop/presentation/shop_bloc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

const String _shopApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://127.0.0.1:8000',
);

String? resolveShopArtworkUrl({
  required String imageAssetKey,
  String? partnerLogoAssetKey,
  String baseUrl = _shopApiBaseUrl,
}) {
  for (final raw in <String?>[imageAssetKey, partnerLogoAssetKey]) {
    final candidate = raw?.trim();
    if (candidate == null || candidate.isEmpty) {
      continue;
    }
    if (candidate.startsWith('http://') || candidate.startsWith('https://')) {
      return candidate;
    }
    if (candidate.startsWith('/media/')) {
      final base = Uri.tryParse(baseUrl.trim());
      if (base != null && base.hasScheme && base.host.isNotEmpty) {
        return base.resolve(candidate).toString();
      }
    }
  }
  return null;
}

final class const _ShopArtwork({
  required final ShopItemType itemType,
  required final String imageAssetKey,
  final String? partnerLogoAssetKey,
  required final double size,
  required final double iconSize,
  required final Color iconColor,
  final double borderRadius = 12,
  final bool isCircular = false,
  final Color fallbackBackgroundColor = EcoColors.surfacePlaceholder,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.all(
      .circular(isCircular ? size / 2 : borderRadius),
    );
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        color: fallbackBackgroundColor,
        shape: isCircular ? .circle : .rectangle,
        borderRadius: isCircular ? null : radius,
      ),
      child: Center(
        child: Icon(
          _iconForShopItem(itemType, imageAssetKey),
          size: iconSize,
          color: iconColor,
        ),
      ),
    );
    final url = resolveShopArtworkUrl(
      imageAssetKey: imageAssetKey,
      partnerLogoAssetKey: partnerLogoAssetKey,
    );
    if (url == null) {
      return SizedBox(width: size, height: size, child: fallback);
    }
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: radius,
        child: Image(
          image: CachedShopImageProvider(url),
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          frameBuilder: (_, child, frame, wasSynchronouslyLoaded) =>
              (wasSynchronouslyLoaded || frame != null) ? child : fallback,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}

IconData _iconForShopItem(ShopItemType type, String imageAssetKey) {
  if (imageAssetKey.contains('coffee') || imageAssetKey.contains('cafe')) {
    return PhosphorIconsRegular.coffee;
  }
  if (imageAssetKey.contains('bike') || imageAssetKey.contains('velo')) {
    return PhosphorIconsRegular.bicycle;
  }
  if (imageAssetKey.contains('scarf') || imageAssetKey.contains('hat')) {
    return PhosphorIconsRegular.coatHanger;
  }
  if (imageAssetKey.contains('glass') || imageAssetKey.contains('shades')) {
    return PhosphorIconsRegular.sunglasses;
  }
  return switch (type) {
    .partnerQr => PhosphorIconsRegular.qrCode,
    .partnerCoupon => PhosphorIconsRegular.ticket,
    .virtualStreakFreeze => PhosphorIconsRegular.snowflake,
    .virtualEcoDonation => PhosphorIconsRegular.plant,
    .mascotAccessory => PhosphorIconsRegular.coatHanger,
  };
}

String _formatLedgerDescription(String raw) => raw.replaceAllMapped(
  RegExp(r'(\d+)\s+(шаг(?:ов|а)?)'),
  (m) =>
      '${EcoFormatters.formatInt(int.tryParse(m.group(1) ?? '') ?? 0)}${EcoFormatters.nbsp}${m.group(2) ?? 'шагов'}',
);

final class const ShopScreen({super.key}) extends StatefulWidget {
  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

final class _ShopScreenState() extends State<ShopScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final bloc = context.read<ShopBloc>();
    if (bloc.state is ShopLoading) {
      bloc.add(const ShopCatalogRequested());
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openItemDetail(ShopCatalogItem item) async {
    final bloc = context.read<ShopBloc>();
    final stock = item.stockQuantity;
    final isOutOfStock = stock != null && stock <= 0;
    final stage = EcoStageTheme.stageOf(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: EcoColors.surfacePrimary,
      shape: const RoundedRectangleBorder(
        borderRadius: .vertical(top: .circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const .fromLTRB(20, 18, 20, 24),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              Row(
                children: [
                  _ShopArtwork(
                    itemType: item.itemType,
                    imageAssetKey: item.imageAssetKey,
                    partnerLogoAssetKey: item.partner?.logoAssetKey,
                    size: 48,
                    iconSize: 24,
                    iconColor: stage.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          (item.partner?.name ?? item.itemType.labelRu)
                              .toUpperCase(),
                          style: EcoTypography.micro.copyWith(
                            color: stage.primary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(item.title, style: EcoTypography.sectionTitle),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(item.description, style: EcoTypography.body),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Лимит: до ${EcoFormatters.formatInt(item.maxPerUserPerDay)} шт. в день',
                      style: EcoTypography.caption,
                    ),
                  ),
                  const SizedBox(width: 12),
                  InkWell(
                    onTap: () => unawaited(
                      launchUrl(
                        Uri.parse('https://google.com'),
                        mode: .externalApplication,
                      ),
                    ),
                    borderRadius: const .all(.circular(6)),
                    child: Padding(
                      padding: const .symmetric(horizontal: 4, vertical: 6),
                      child: Text(
                        'Условия акции',
                        style: EcoTypography.caption.copyWith(
                          color: stage.primary,
                          fontWeight: .w600,
                          decoration: .underline,
                          decorationColor: stage.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              ElevatedButton(
                onPressed: isOutOfStock
                    ? null
                    : () {
                        bloc.add(ShopItemAddedToCart(item));
                        Navigator.of(ctx).pop();
                      },
                child: isOutOfStock
                    ? const Text('Нет в наличии')
                    : Row(
                        mainAxisAlignment: .center,
                        children: [
                          Text(
                            'Добавить в корзину · ${EcoFormatters.formatInt(item.pricePoints)}',
                            style: EcoTypography.bodyStrong.copyWith(
                              color: EcoColors.surfacePrimary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const EcoPointGlyph(
                            size: 15,
                            color: EcoColors.surfacePrimary,
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return _ShopFeedbackListener(
      child: BlocBuilder<ShopBloc, ShopState>(
        builder: (context, state) => Scaffold(
          backgroundColor: EcoColors.canvas,
          body: SafeArea(
            child: AnimatedSwitcher(
              duration: disableAnimations
                  ? Duration.zero
                  : EcoTheme.motionDuration,
              switchInCurve: EcoTheme.motionCurve,
              child: switch (state) {
                ShopLoading() => const _ShopSkeletonView(
                  key: ValueKey('shop_load'),
                ),
                ShopFailure(:final error) => _ShopErrorView(
                  key: const ValueKey('shop_err'),
                  message: error.uiMessageRu,
                  onRetry: () => context.read<ShopBloc>().add(
                    const ShopCatalogRequested(),
                  ),
                ),
                ShopLoaded() => _ShopLoadedBody(
                  key: const ValueKey('shop_ready'),
                  loaded: state,
                  searchController: _searchController,
                  onItemTap: (item) => unawaited(_openItemDetail(item)),
                ),
              },
            ),
          ),
        ),
      ),
    );
  }
}

class const _ShopLoadedBody({
  required final ShopLoaded loaded,
  required final TextEditingController searchController,
  required final ValueChanged<ShopCatalogItem> onItemTap,
  super.key,
}) extends StatelessWidget {
  List<String> _buildCategories(ShopCatalogResponse catalog) {
    final result = <String>['Все'];
    void addUnique(String name) {
      if (!result.contains(name)) {
        result.add(name);
      }
    }

    addUnique('Виртуальные бонусы');
    addUnique('Гардероб зверька');
    for (final cat in catalog.categories) {
      addUnique(cat);
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<ShopBloc>();
    final stage = EcoStageTheme.stageOf(context);
    final categories = _buildCategories(loaded.catalog);
    final items = loaded.filteredItems;
    final cartQtyById = <String, int>{
      for (final line in loaded.cart) line.item.id: line.quantity,
    };

    return RefreshIndicator(
      color: stage.primary,
      backgroundColor: EcoColors.surfacePrimary,
      onRefresh: () async => bloc.add(const ShopCatalogRequested()),
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const .fromLTRB(16, 12, 16, 12),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  const Center(
                    child: Text('Магазин', style: EcoTypography.headline),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: .spaceBetween,
                    children: [
                      _ShopTopActionPill(
                        onTap: () => context.push('/ledger'),
                        child: EcoPointsText(
                          amount: loaded.pointsBalance,
                          glyphSize: 16,
                          glyphColor: stage.primary,
                          style: EcoTypography.sectionTitle,
                        ),
                      ),
                      _ShopTopActionPill(
                        onTap: () => context.push('/shop/cart'),
                        child: Row(
                          mainAxisSize: .min,
                          children: [
                            Icon(
                              PhosphorIconsRegular.shoppingBag,
                              size: 18,
                              color: loaded.cartItemCount > 0
                                  ? stage.primary
                                  : EcoColors.inkPrimary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Корзина (${EcoFormatters.formatInt(loaded.cartItemCount)})',
                              style: EcoTypography.bodyStrong,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: searchController,
                    onChanged: (q) => bloc.add(ShopSearchChanged(q)),
                    decoration: const InputDecoration(
                      hintText: 'Поиск купонов и эко-товаров',
                      prefixIcon: Icon(PhosphorIconsRegular.magnifyingGlass),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _QuickOrdersTile(
                          icon: PhosphorIconsRegular.qrCode,
                          label: 'QR-купоны',
                          onTap: () => context.push('/shop/orders/qr'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _QuickOrdersTile(
                          icon: PhosphorIconsRegular.tag,
                          label: 'Промокоды',
                          onTap: () => context.push('/shop/orders/promo'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 48,
                    child: ListView.separated(
                      scrollDirection: .horizontal,
                      itemCount: categories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final cat = categories[idx];
                        return EcoFilterChip(
                          label: cat,
                          selected: loaded.selectedCategory == cat,
                          onTap: () => bloc.add(ShopCategoryChanged(cat)),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (items.isEmpty)
            SliverPadding(
              padding: const .fromLTRB(16, 16, 16, 112),
              sliver: SliverToBoxAdapter(
                child: Column(
                  children: [
                    const Text(
                      'По вашему запросу товары не найдены',
                      style: EcoTypography.body,
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () {
                        searchController.clear();
                        bloc
                          ..add(const ShopSearchChanged(''))
                          ..add(const ShopCategoryChanged('Все'));
                      },
                      child: const Text('Показать все категории'),
                    ),
                  ],
                ),
              ),
            )
          else
            SliverPadding(
              padding: const .fromLTRB(16, 4, 16, 112),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.68,
                ),
                delegate: SliverChildBuilderDelegate((context, idx) {
                  final item = items[idx];
                  final cartQty = cartQtyById[item.id] ?? 0;
                  final stock = item.stockQuantity;
                  final maxAvailable = stock == null
                      ? item.maxPerUserPerDay
                      : math.min(item.maxPerUserPerDay, stock);
                  return _TicketCatalogCard(
                    item: item,
                    cartQty: cartQty,
                    canAddMore: maxAvailable > 0 && cartQty < maxAvailable,
                    onTap: () => onItemTap(item),
                    onAdd: () => bloc.add(ShopItemAddedToCart(item)),
                    onQtyChanged: (nextQty) =>
                        bloc.add(ShopCartQuantityChanged(item.id, nextQty)),
                  );
                }, childCount: items.length),
              ),
            ),
        ],
      ),
    );
  }
}

final class const _ShopTopActionPill({
  required final Widget child,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ConstrainedBox(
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
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
}

final class const _QuickOrdersTile({
  required final IconData icon,
  required final String label,
  required final VoidCallback onTap,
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
          onTap: onTap,
          borderRadius: const .all(.circular(16)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const .symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(icon, size: 22, color: stage.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: EcoTypography.bodyStrong,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class const _TicketCatalogCard({
  required final ShopCatalogItem item,
  required final int cartQty,
  required final bool canAddMore,
  required final VoidCallback onTap,
  required final VoidCallback onAdd,
  required final ValueChanged<int> onQtyChanged,
}) extends StatelessWidget {
  bool get _isPartnerCoupon =>
      item.itemType == .partnerCoupon || item.itemType == .partnerQr;

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final stock = item.stockQuantity;
    final isOutOfStock = stock != null && stock <= 0;
    final overline = (item.partner?.name ?? item.itemType.labelRu)
        .toUpperCase();

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: .all(.circular(16)),
        border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
      ),
      child: ClipRRect(
        borderRadius: const .all(.circular(16)),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                Expanded(
                  flex: 36,
                  child: Padding(
                    padding: const .fromLTRB(12, 8, 12, 0),
                    child: Center(
                      child: _ShopArtwork(
                        itemType: item.itemType,
                        imageAssetKey: item.imageAssetKey,
                        partnerLogoAssetKey: item.partner?.logoAssetKey,
                        size: 58,
                        iconSize: 28,
                        iconColor: stage.primary,
                        isCircular: true,
                        fallbackBackgroundColor: stage.softTint,
                      ),
                    ),
                  ),
                ),
                const Padding(
                  padding: .symmetric(vertical: 4),
                  child: _TicketPerforationRow(),
                ),
                Expanded(
                  flex: 64,
                  child: Padding(
                    padding: const .fromLTRB(12, 0, 8, 6),
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        Padding(
                          padding: const .only(right: 4),
                          child: Text(
                            overline,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: EcoTypography.micro.copyWith(
                              color: EcoColors.inkSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Padding(
                          padding: const .only(right: 4),
                          child: Text(
                            item.title,
                            maxLines: 2,
                            overflow: .ellipsis,
                            style: EcoTypography.bodyStrong.copyWith(
                              fontSize: 14,
                              height: 18 / 14,
                            ),
                          ),
                        ),
                        if (_isPartnerCoupon &&
                            stock != null &&
                            (isOutOfStock || stock <= 20)) ...[
                          const SizedBox(height: 3),
                          Padding(
                            padding: const .only(right: 4),
                            child: Text(
                              isOutOfStock
                                  ? 'Нет в наличии'
                                  : 'Осталось ${EcoFormatters.formatInt(stock)}${EcoFormatters.nbsp}шт.',
                              maxLines: 1,
                              overflow: .ellipsis,
                              style: EcoTypography.micro.copyWith(
                                color: isOutOfStock
                                    ? EcoColors.error
                                    : EcoColors.inkSecondary,
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: FittedBox(
                                  fit: .scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: EcoPointsText(
                                    amount: item.pricePoints,
                                    glyphSize: 14,
                                    glyphColor: stage.primary,
                                    style: EcoTypography.bodyStrong.copyWith(
                                      fontFeatures: const [.tabularFigures()],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (cartQty > 0)
                              Padding(
                                padding: const .only(right: 4),
                                child: _CompactTicketStepper(
                                  quantity: cartQty,
                                  canIncrement: canAddMore,
                                  stage: stage,
                                  onDecrement: () => onQtyChanged(cartQty - 1),
                                  onIncrement: () => onQtyChanged(cartQty + 1),
                                ),
                              )
                            else
                              _CompactAddButton(
                                enabled: !isOutOfStock,
                                onTap: onAdd,
                              ),
                          ],
                        ),
                      ],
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

final class const _CompactAddButton({
  required final bool enabled,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: enabled,
    label: 'Добавить в корзину',
    child: SizedBox(
      width: 44,
      height: 44,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: const .all(.circular(10)),
        child: Center(
          child: SizedBox(
            width: 36,
            height: 36,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: EcoColors.surfaceMuted,
                borderRadius: .all(.circular(10)),
              ),
              child: Center(
                child: Icon(
                  PhosphorIconsRegular.plus,
                  size: 18,
                  color: enabled ? EcoColors.inkPrimary : EcoColors.inkTertiary,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

final class const _CompactTicketStepper({
  required final int quantity,
  required final bool canIncrement,
  required final EcoStage stage,
  required final VoidCallback onDecrement,
  required final VoidCallback onIncrement,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 44,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          top: 4,
          bottom: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: stage.softTint,
              borderRadius: const .all(.circular(10)),
            ),
          ),
        ),
        Row(
          mainAxisSize: .min,
          children: [
            Semantics(
              button: true,
              label: 'Уменьшить количество',
              child: InkWell(
                onTap: onDecrement,
                borderRadius: const .horizontal(left: .circular(10)),
                child: SizedBox(
                  width: 28,
                  height: 44,
                  child: Center(
                    child: Icon(
                      PhosphorIconsRegular.minus,
                      size: 14,
                      color: stage.primary,
                    ),
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 18),
              child: Text(
                EcoFormatters.formatInt(quantity),
                textAlign: .center,
                style: EcoTypography.bodyStrong.copyWith(
                  fontSize: 13,
                  color: stage.primary,
                  fontFeatures: const [.tabularFigures()],
                ),
              ),
            ),
            Semantics(
              button: true,
              enabled: canIncrement,
              label: 'Увеличить количество',
              child: InkWell(
                onTap: canIncrement ? onIncrement : null,
                borderRadius: const .horizontal(right: .circular(10)),
                child: SizedBox(
                  width: 28,
                  height: 44,
                  child: Center(
                    child: Icon(
                      PhosphorIconsRegular.plus,
                      size: 14,
                      color: canIncrement
                          ? stage.primary
                          : EcoColors.inkTertiary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

final class const _TicketPerforationRow() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 14,
    width: double.infinity,
    child: CustomPaint(painter: _TicketPerforationPainter()),
  );
}

final class const _TicketPerforationPainter() extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final notchRadius = size.height / 2;
    final notchPaint = Paint()..color = EcoColors.canvas;
    canvas
      ..drawCircle(Offset(0, cy), notchRadius, notchPaint)
      ..drawCircle(Offset(size.width, cy), notchRadius, notchPaint);

    final dashPaint = Paint()
      ..color = EcoColors.borderHairline
      ..strokeWidth = 1;
    var x = notchRadius + 6;
    final endX = size.width - notchRadius - 6;
    while (x < endX) {
      final nextX = math.min(x + 4, endX);
      canvas.drawLine(Offset(x, cy), Offset(nextX, cy), dashPaint);
      x += 8;
    }
  }

  @override
  bool shouldRepaint(covariant _TicketPerforationPainter oldDelegate) => false;
}

final class const CartScreen({super.key}) extends StatefulWidget {
  @override
  State<CartScreen> createState() => _CartScreenState();
}

final class _CartScreenState() extends State<CartScreen> {
  @override
  void initState() {
    super.initState();
    final bloc = context.read<ShopBloc>();
    if (bloc.state is ShopLoading) {
      bloc.add(const ShopCatalogRequested());
    }
  }

  Future<void> _confirmClearCart(ShopBloc bloc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Очистить корзину?', style: EcoTypography.headline),
        content: const Text(
          'Все выбранные товары будут удалены из корзины.',
          style: EcoTypography.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: EcoColors.error,
              foregroundColor: EcoColors.surfacePrimary,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Очистить'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      bloc.add(const ShopCartCleared());
    }
  }

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return _ShopFeedbackListener(
      child: BlocBuilder<ShopBloc, ShopState>(
        builder: (context, state) {
          final bloc = context.read<ShopBloc>();
          final loaded = state is ShopLoaded ? state : null;
          final cart = loaded?.cart ?? const <CartLine>[];
          final balance = loaded?.pointsBalance ?? 0;
          final total = loaded?.cartTotalPoints ?? 0;
          final deficit = total - balance;
          final isCheckingOut = loaded?.isCheckingOut ?? false;
          final hasOutOfStock = cart.any((line) {
            final stock = line.item.stockQuantity;
            return stock != null && (stock <= 0 || line.quantity > stock);
          });
          final canSubmit =
              deficit <= 0 &&
              !hasOutOfStock &&
              !isCheckingOut &&
              cart.isNotEmpty;

          return Scaffold(
            backgroundColor: EcoColors.canvas,
            appBar: AppBar(
              title: const Text('Корзина'),
              actions: [
                if (cart.isNotEmpty)
                  Padding(
                    padding: const .only(right: 8),
                    child: TextButton(
                      onPressed: () => unawaited(_confirmClearCart(bloc)),
                      style: TextButton.styleFrom(
                        foregroundColor: EcoColors.inkSecondary,
                        minimumSize: const Size(48, 48),
                        padding: const .symmetric(horizontal: 12),
                      ),
                      child: Text(
                        'Удалить всё',
                        style: EcoTypography.caption.copyWith(
                          color: EcoColors.inkSecondary,
                          fontWeight: .w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            bottomNavigationBar: cart.isEmpty
                ? null
                : DecoratedBox(
                    decoration: const BoxDecoration(
                      color: EcoColors.surfacePrimary,
                      border: Border(
                        top: BorderSide(color: EcoColors.borderHairline),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const .fromLTRB(16, 12, 16, 16),
                        child: Column(
                          mainAxisSize: .min,
                          crossAxisAlignment: .stretch,
                          children: [
                            Row(
                              mainAxisAlignment: .spaceBetween,
                              children: [
                                const Text(
                                  'Ваш баланс',
                                  style: EcoTypography.body,
                                ),
                                EcoPointsText(
                                  amount: balance,
                                  glyphSize: 15,
                                  glyphColor: stage.primary,
                                  style: EcoTypography.bodyStrong,
                                ),
                              ],
                            ),
                            if (deficit > 0) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const Icon(
                                    PhosphorIconsRegular.warningCircle,
                                    size: 16,
                                    color: EcoColors.error,
                                  ),
                                  const SizedBox(width: 6),
                                  EcoPointsText(
                                    prefix: 'Не хватает ',
                                    amount: deficit,
                                    glyphSize: 14,
                                    glyphColor: EcoColors.error,
                                    style: EcoTypography.caption.copyWith(
                                      color: EcoColors.error,
                                      fontWeight: .w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            if (hasOutOfStock) ...[
                              const SizedBox(height: 6),
                              Text(
                                'В корзине есть товары, которых нет в наличии',
                                style: EcoTypography.caption.copyWith(
                                  color: EcoColors.error,
                                  fontWeight: .w600,
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 52,
                              child: ElevatedButton(
                                onPressed: canSubmit
                                    ? () => bloc.add(
                                        const ShopCheckoutSubmitted(),
                                      )
                                    : null,
                                child: isCheckingOut
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: EcoColors.surfacePrimary,
                                        ),
                                      )
                                    : Row(
                                        mainAxisAlignment: .center,
                                        children: [
                                          Text(
                                            'Оформить заказ · ${EcoFormatters.formatInt(total)}',
                                            style: EcoTypography.bodyStrong
                                                .copyWith(
                                                  color: canSubmit
                                                      ? EcoColors.surfacePrimary
                                                      : EcoColors.inkTertiary,
                                                ),
                                          ),
                                          const SizedBox(width: 6),
                                          EcoPointGlyph(
                                            size: 15,
                                            color: canSubmit
                                                ? EcoColors.surfacePrimary
                                                : EcoColors.inkTertiary,
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            body: switch (state) {
              ShopLoading() => const _ShopSkeletonView(),
              ShopFailure(:final error) => Center(
                child: Padding(
                  padding: const .all(24),
                  child: Column(
                    mainAxisSize: .min,
                    children: [
                      Text(error.uiMessageRu, textAlign: .center),
                      const SizedBox(height: 14),
                      ElevatedButton(
                        onPressed: () => bloc.add(const ShopCatalogRequested()),
                        child: const Text('Повторить'),
                      ),
                    ],
                  ),
                ),
              ),
              ShopLoaded() =>
                cart.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const .all(24),
                          child: Column(
                            mainAxisSize: .min,
                            children: [
                              const Icon(
                                PhosphorIconsRegular.shoppingBag,
                                size: 40,
                                color: EcoColors.inkTertiary,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Корзина пуста',
                                style: EcoTypography.sectionTitle,
                              ),
                              const SizedBox(height: 14),
                              OutlinedButton(
                                onPressed: () => context.go('/shop'),
                                child: const Text('Вернуться в магазин'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView(
                        padding: const .fromLTRB(16, 12, 16, 24),
                        children: [
                          EcoGroupedSection(
                            children: [
                              for (final line in cart)
                                _CartLineRow(
                                  line: line,
                                  stage: stage,
                                  onQtyChanged: (nextQty) => bloc.add(
                                    ShopCartQuantityChanged(
                                      line.item.id,
                                      nextQty,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
            },
          );
        },
      ),
    );
  }
}

final class const _CartLineRow({
  required final CartLine line,
  required final EcoStage stage,
  required final ValueChanged<int> onQtyChanged,
}) extends StatelessWidget {
  bool _titleContainsSubtitle(String title, String subtitle) {
    final normTitle = title.toLowerCase().replaceAll(RegExp('[«»"\']'), '');
    final normSub = subtitle.trim().toLowerCase().replaceAll(
      RegExp('[«»"\']'),
      '',
    );
    if (normSub.isEmpty) return true;
    if (normTitle.contains(normSub)) return true;
    if (normSub.length >= 5) {
      final stem = normSub.substring(0, normSub.length - 1);
      if (normTitle.contains(stem)) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final stock = line.item.stockQuantity;
    final maxAvailable = stock == null
        ? line.item.maxPerUserPerDay
        : math.min(line.item.maxPerUserPerDay, stock);
    final isOutOfStock = stock != null && stock <= 0;
    final lineTotal = line.item.pricePoints * line.quantity;
    final subtitle = (line.item.partner?.name ?? line.item.itemType.labelRu)
        .trim();
    final showSubtitle = !_titleContainsSubtitle(line.item.title, subtitle);

    return Padding(
      padding: const .all(14),
      child: Row(
        children: [
          _ShopArtwork(
            itemType: line.item.itemType,
            imageAssetKey: line.item.imageAssetKey,
            partnerLogoAssetKey: line.item.partner?.logoAssetKey,
            size: 44,
            iconSize: 20,
            iconColor: stage.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  line.item.title,
                  maxLines: 2,
                  overflow: .ellipsis,
                  style: EcoTypography.bodyStrong,
                ),
                if (showSubtitle) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: EcoTypography.caption,
                  ),
                ],
                const SizedBox(height: 4),
                EcoPointsText(
                  amount: line.quantity > 1 ? lineTotal : line.item.pricePoints,
                  glyphSize: 13,
                  glyphColor: stage.primary,
                  style: EcoTypography.caption.copyWith(
                    color: EcoColors.inkPrimary,
                    fontWeight: .w600,
                  ),
                ),
                if (isOutOfStock)
                  Text(
                    'Нет в наличии',
                    style: EcoTypography.micro.copyWith(color: EcoColors.error),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          DecoratedBox(
            decoration: const BoxDecoration(
              color: EcoColors.surfaceMuted,
              borderRadius: .all(.circular(12)),
            ),
            child: Row(
              mainAxisSize: .min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  child: IconButton(
                    onPressed: () => onQtyChanged(line.quantity - 1),
                    icon: Icon(
                      line.quantity <= 1
                          ? PhosphorIconsRegular.trash
                          : PhosphorIconsRegular.minus,
                      size: 16,
                    ),
                  ),
                ),
                Text(
                  EcoFormatters.formatInt(line.quantity),
                  style: EcoTypography.bodyStrong,
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  child: IconButton(
                    onPressed: line.quantity < maxAvailable
                        ? () => onQtyChanged(line.quantity + 1)
                        : null,
                    icon: const Icon(PhosphorIconsRegular.plus, size: 16),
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

final class const OrdersQrScreen({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      const _OrdersScreenScaffold(isQrTab: true);
}

final class const OrdersPromoScreen({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      const _OrdersScreenScaffold(isQrTab: false);
}

final class const _OrdersScreenScaffold({required final bool isQrTab})
    extends StatefulWidget {
  @override
  State<_OrdersScreenScaffold> createState() => _OrdersScreenScaffoldState();
}

final class _OrdersScreenScaffoldState() extends State<_OrdersScreenScaffold> {
  @override
  void initState() {
    super.initState();
    final bloc = context.read<ShopBloc>();
    if (bloc.state is ShopLoading) {
      bloc.add(const ShopCatalogRequested());
    } else {
      bloc.add(const ShopOrdersRequested());
    }
  }

  @override
  Widget build(BuildContext context) => _ShopFeedbackListener(
    child: BlocBuilder<ShopBloc, ShopState>(
      builder: (context, state) {
        final bloc = context.read<ShopBloc>();
        final orders = state is ShopLoaded
            ? state.orders
            : const <ShopOrderDetail>[];
        final catalogItems = state is ShopLoaded
            ? state.catalog.items
            : const <ShopCatalogItem>[];
        final itemsById = <String, ShopCatalogItem>{
          for (final item in catalogItems) item.id: item,
        };
        final lines =
            [
                  for (final order in orders)
                    for (final line in order.lineItems)
                      (order: order, line: line),
                ]
                .where(
                  (pair) => widget.isQrTab
                      ? pair.line.itemType == .partnerQr
                      : pair.line.itemType == .partnerCoupon,
                )
                .toList();

        return Scaffold(
          backgroundColor: EcoColors.canvas,
          appBar: AppBar(title: const Text('Мои заказы')),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                Padding(
                  padding: const .fromLTRB(16, 8, 16, 8),
                  child: EcoSegmentedControl<bool>(
                    options: const [
                      EcoSegmentOption(value: true, label: 'QR-купоны'),
                      EcoSegmentOption(value: false, label: 'Промокоды'),
                    ],
                    selected: widget.isQrTab,
                    onChanged: (isQr) {
                      if (isQr && !widget.isQrTab) {
                        context.pushReplacement('/shop/orders/qr');
                      } else if (!isQr && widget.isQrTab) {
                        context.pushReplacement('/shop/orders/promo');
                      }
                    },
                  ),
                ),
                Expanded(
                  child: switch (state) {
                    ShopLoading() => const _ShopSkeletonView(),
                    ShopFailure(:final error) => Center(
                      child: Padding(
                        padding: const .all(24),
                        child: Column(
                          mainAxisSize: .min,
                          children: [
                            Text(error.uiMessageRu, textAlign: .center),
                            const SizedBox(height: 14),
                            ElevatedButton(
                              onPressed: () =>
                                  bloc.add(const ShopCatalogRequested()),
                              child: const Text('Повторить'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ShopLoaded() =>
                      lines.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const .all(24),
                                child: Column(
                                  mainAxisSize: .min,
                                  children: [
                                    Icon(
                                      widget.isQrTab
                                          ? PhosphorIconsRegular.qrCode
                                          : PhosphorIconsRegular.tag,
                                      size: 40,
                                      color: EcoColors.inkTertiary,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      widget.isQrTab
                                          ? 'У вас пока нет QR-купонов'
                                          : 'У вас пока нет промокодов',
                                      style: EcoTypography.sectionTitle,
                                      textAlign: .center,
                                    ),
                                    const SizedBox(height: 6),
                                    const Text(
                                      'Обменяйте эко-баллы на скидки и бонусы от партнёров в магазине.',
                                      style: EcoTypography.caption,
                                      textAlign: .center,
                                    ),
                                    const SizedBox(height: 14),
                                    ElevatedButton(
                                      onPressed: () => context.go('/shop'),
                                      child: const Text('Перейти в магазин'),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: const .fromLTRB(16, 8, 16, 24),
                              itemCount: lines.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 12),
                              itemBuilder: (_, idx) {
                                final entry = lines[idx];
                                final catalogMatch =
                                    itemsById[entry.line.shopItemId];
                                final partnerName =
                                    catalogMatch?.partner?.name ??
                                    entry.line.itemType.labelRu;
                                return _OrderTicketCard(
                                  isQrTab: widget.isQrTab,
                                  order: entry.order,
                                  line: entry.line,
                                  partnerName: partnerName,
                                  catalogItem: catalogMatch,
                                  offlineCached: state.isOrdersOfflineCached,
                                );
                              },
                            ),
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

final class const _OrderTicketCard({
  required final bool isQrTab,
  required final ShopOrderDetail order,
  required final ShopOrderLineItem line,
  required final String partnerName,
  final ShopCatalogItem? catalogItem,
  final bool offlineCached = false,
}) extends StatelessWidget {
  AnalyticsService? _readAnalytics(BuildContext context) {
    try {
      return context.read<AnalyticsService>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final isActive = order.status == .completed;
    final expiresAt = line.expiresAt;
    final expiresLabel = expiresAt != null && expiresAt.isNotEmpty
        ? 'Действует до ${EcoFormatters.formatRuDateShort(expiresAt)}'
        : null;

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: .all(.circular(16)),
        border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
      ),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const .fromLTRB(16, 14, 16, 4),
            child: Row(
              crossAxisAlignment: .start,
              children: [
                _ShopArtwork(
                  itemType: catalogItem?.itemType ?? line.itemType,
                  imageAssetKey: catalogItem?.imageAssetKey ?? '',
                  partnerLogoAssetKey: catalogItem?.partner?.logoAssetKey,
                  size: 40,
                  iconSize: 20,
                  iconColor: stage.primary,
                  borderRadius: 10,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              partnerName.toUpperCase(),
                              maxLines: 1,
                              overflow: .ellipsis,
                              style: EcoTypography.micro.copyWith(
                                color: stage.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: isActive
                                  ? stage.softTint
                                  : EcoColors.surfaceMuted,
                              borderRadius: const .all(.circular(999)),
                            ),
                            child: Padding(
                              padding: const .symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              child: Text(
                                order.status.labelRu,
                                style: EcoTypography.micro.copyWith(
                                  color: isActive
                                      ? stage.primary
                                      : EcoColors.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(line.title, style: EcoTypography.sectionTitle),
                      if (expiresLabel != null) ...[
                        const SizedBox(height: 4),
                        Text(expiresLabel, style: EcoTypography.caption),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: .symmetric(vertical: 10),
            child: _TicketPerforationRow(),
          ),
          Padding(
            padding: const .fromLTRB(16, 0, 16, 14),
            child: isQrTab
                ? ElevatedButton.icon(
                    onPressed: () {
                      _readAnalytics(context)?.trackCouponQrOpened(
                        deliveryType: 'qr',
                        offlineCached: offlineCached,
                      );
                      unawaited(
                        EcoQrDialog.show(
                          context,
                          title: line.title,
                          partnerLabel: partnerName,
                          statusLabel: order.status.labelRu,
                          expiresLabel: expiresLabel,
                          qrData: line.qrPayload.isNotEmpty
                              ? line.qrPayload
                              : line.couponCode,
                          copyCode: line.couponCode.isNotEmpty
                              ? line.couponCode
                              : line.qrPayload,
                        ),
                      );
                    },
                    icon: const Icon(PhosphorIconsRegular.qrCode, size: 18),
                    label: const Text('Показать QR-код'),
                  )
                : Semantics(
                    button: true,
                    label: 'Скопировать промокод ${line.couponCode}',
                    child: Material(
                      color: EcoColors.surfaceMuted,
                      borderRadius: const .all(.circular(12)),
                      child: InkWell(
                        onTap: () async {
                          _readAnalytics(context)?.trackCouponQrOpened(
                            deliveryType: 'promo',
                            offlineCached: offlineCached,
                          );
                          await Clipboard.setData(
                            ClipboardData(text: line.couponCode),
                          );
                          EcoTopBannerOverlay.instance.showMessage(
                            'Скопировано',
                          );
                        },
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
                                    line.couponCode,
                                    maxLines: 1,
                                    overflow: .ellipsis,
                                    style: EcoTypography.bodyStrong.copyWith(
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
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
          ),
        ],
      ),
    );
  }
}

enum _LedgerFilter() {
  all,
  credits,
  debits,
}

final class const PointLedgerScreen({super.key}) extends StatefulWidget {
  @override
  State<PointLedgerScreen> createState() => _PointLedgerScreenState();
}

final class _PointLedgerScreenState() extends State<PointLedgerScreen> {
  _LedgerFilter _filter = _LedgerFilter.all;

  @override
  void initState() {
    super.initState();
    final bloc = context.read<ShopBloc>();
    if (bloc.state is ShopLoading) {
      bloc.add(const ShopCatalogRequested());
    } else {
      bloc.add(const ShopLedgerRequested());
    }
  }

  List<({String dateLabel, List<PointLedgerItem> items})> _groupByDate(
    List<PointLedgerItem> rawItems,
  ) {
    final filtered = rawItems.where((item) {
      if (item.pointsDelta == 0) return false;
      return switch (_filter) {
        _LedgerFilter.all => true,
        _LedgerFilter.credits => item.pointsDelta > 0,
        _LedgerFilter.debits => item.pointsDelta < 0,
      };
    });

    final grouped = <String, List<PointLedgerItem>>{};
    for (final item in filtered) {
      final key = EcoFormatters.formatRuDate(item.createdAt);
      grouped.putIfAbsent(key, () => <PointLedgerItem>[]).add(item);
    }
    return [
      for (final entry in grouped.entries)
        (dateLabel: entry.key, items: entry.value),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return _ShopFeedbackListener(
      child: BlocBuilder<ShopBloc, ShopState>(
        builder: (context, state) {
          final loaded = state is ShopLoaded ? state : null;
          final ledger = loaded?.ledger;
          final failureError = switch (state) {
            ShopFailure(:final error) => error,
            ShopLoaded(:final ledgerError) when ledger == null => ledgerError,
            ShopLoading() || ShopLoaded() => null,
          };
          final balance = ledger?.pointsBalance ?? loaded?.pointsBalance ?? 0;
          final groups = ledger == null
              ? const <({String dateLabel, List<PointLedgerItem> items})>[]
              : _groupByDate(ledger.items);

          return Scaffold(
            backgroundColor: EcoColors.canvas,
            appBar: AppBar(title: const Text('История эко-баллов')),
            body: SafeArea(
              top: false,
              child: switch ((ledger, failureError)) {
                (null, final err?) => _ShopErrorView(
                  message: err.uiMessageRu,
                  onRetry: () {
                    final bloc = context.read<ShopBloc>();
                    if (bloc.state is ShopLoaded) {
                      bloc.add(const ShopLedgerRequested());
                    } else {
                      bloc.add(const ShopCatalogRequested());
                    }
                  },
                ),
                (null, null) => const _ShopSkeletonView(),
                (final _?, _) => ListView(
                  padding: const .fromLTRB(16, 12, 16, 24),
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: stage.softTint,
                        borderRadius: const .all(.circular(16)),
                      ),
                      child: Padding(
                        padding: const .all(16),
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Text(
                              'Текущий баланс',
                              style: EcoTypography.caption.copyWith(
                                color: stage.primary,
                                fontWeight: .w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            EcoPointsText(
                              amount: balance,
                              glyphSize: 22,
                              glyphColor: stage.primary,
                              style: EcoTypography.displayHero,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    EcoSegmentedControl<_LedgerFilter>(
                      options: const [
                        EcoSegmentOption(
                          value: _LedgerFilter.all,
                          label: 'Все',
                        ),
                        EcoSegmentOption(
                          value: _LedgerFilter.credits,
                          label: 'Начисления',
                        ),
                        EcoSegmentOption(
                          value: _LedgerFilter.debits,
                          label: 'Списания',
                        ),
                      ],
                      selected: _filter,
                      onChanged: (next) => setState(() => _filter = next),
                    ),
                    const SizedBox(height: 16),
                    if (groups.isEmpty)
                      const Padding(
                        padding: .symmetric(vertical: 32),
                        child: Center(
                          child: Text(
                            'Операций в этой категории пока нет',
                            style: EcoTypography.body,
                          ),
                        ),
                      )
                    else
                      for (final group in groups) ...[
                        Padding(
                          padding: const .only(left: 4, bottom: 8),
                          child: Text(
                            group.dateLabel,
                            style: EcoTypography.caption.copyWith(
                              fontWeight: .w600,
                            ),
                          ),
                        ),
                        EcoGroupedSection(
                          children: [
                            for (final item in group.items)
                              Padding(
                                padding: const .symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: .start,
                                        children: [
                                          Text(
                                            _formatLedgerDescription(
                                              item.description,
                                            ),
                                            style: EcoTypography.bodyStrong,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            EcoFormatters.formatRuTime(
                                              item.createdAt,
                                            ),
                                            style: EcoTypography.caption,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    EcoPointsText(
                                      amount: item.pointsDelta,
                                      signed: true,
                                      glyphSize: 14,
                                      glyphColor: item.pointsDelta > 0
                                          ? stage.primary
                                          : EcoColors.inkPrimary,
                                      style: EcoTypography.sectionTitle
                                          .copyWith(
                                            color: item.pointsDelta > 0
                                                ? stage.primary
                                                : EcoColors.inkPrimary,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],
                  ],
                ),
              },
            ),
          );
        },
      ),
    );
  }
}

final class const _ShopFeedbackListener({required final Widget child})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => BlocListener<ShopBloc, ShopState>(
    listenWhen: (prev, curr) {
      if (curr is! ShopLoaded) return false;
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
      if (prev is! ShopLoaded) {
        return curr.bannerError != null || curr.feedbackMessage != null;
      }
      return prev.bannerError != curr.bannerError ||
          prev.feedbackMessage != curr.feedbackMessage;
    },
    listener: (context, state) {
      if (state case final ShopLoaded loaded) {
        if (loaded.bannerError case final err?) {
          EcoErrorBannerPresenter.show(context, err);
          context.read<ShopBloc>().add(const ShopFeedbackCleared());
        } else if (loaded.feedbackMessage case final msg?) {
          EcoTopBannerOverlay.instance.showMessage(msg);
          context.read<ShopBloc>().add(const ShopFeedbackCleared());
        }
      }
    },
    child: child,
  );
}

final class const _ShopErrorView({
  required final String message,
  required final VoidCallback onRetry,
  super.key,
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
          Text(message, textAlign: .center),
          const SizedBox(height: 14),
          ElevatedButton(onPressed: onRetry, child: const Text('Повторить')),
        ],
      ),
    ),
  );
}

final class const _ShopSkeletonView({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ListView(
    padding: const .all(16),
    children: const [
      Center(
        child: EcoShimmerBox(
          width: 120,
          height: 28,
          borderRadius: .all(.circular(8)),
        ),
      ),
      SizedBox(height: 16),
      EcoShimmerBox(height: 48),
      SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: EcoShimmerBox(height: 52, borderRadius: .all(.circular(16))),
          ),
          SizedBox(width: 10),
          Expanded(
            child: EcoShimmerBox(height: 52, borderRadius: .all(.circular(16))),
          ),
        ],
      ),
      SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: EcoShimmerBox(
              height: 240,
              borderRadius: .all(.circular(16)),
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: EcoShimmerBox(
              height: 240,
              borderRadius: .all(.circular(16)),
            ),
          ),
        ],
      ),
    ],
  );
}
