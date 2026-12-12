import 'dart:async';
import 'dart:math' as math;

import 'package:ecotrack_mobile/core/analytics/analytics_service.dart';
import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/error/result.dart';
import 'package:ecotrack_mobile/core/utils/uuid_v7.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:ecotrack_mobile/features/shop/domain/shop_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

sealed class const ShopEvent();

final class const ShopCatalogRequested() extends ShopEvent;

final class const ShopCategoryChanged(final String? category) extends ShopEvent;

final class const ShopSearchChanged(final String query) extends ShopEvent;

final class const ShopItemAddedToCart(final ShopCatalogItem item)
    extends ShopEvent;

final class const ShopCartQuantityChanged(
  final String itemId,
  final int quantity,
) extends ShopEvent;

final class const ShopCartCleared() extends ShopEvent;

final class const ShopCheckoutSubmitted() extends ShopEvent;

final class const ShopOrdersRequested() extends ShopEvent;

final class const ShopLedgerRequested() extends ShopEvent;

final class const ShopStreakFreezeActivated() extends ShopEvent;

final class const ShopFeedbackCleared() extends ShopEvent;

final class const _ShopProfileUpdated(final UserProfile profile)
    extends ShopEvent;

sealed class const ShopState();

final class const ShopLoading() extends ShopState;

final class const ShopLoaded({
  required final ShopCatalogResponse catalog,
  required final List<ShopOrderDetail> orders,
  final PointLedgerListResponse? ledger,
  final AppError? ledgerError,
  final List<CartLine> cart = const [],
  final int pointsBalance = 0,
  final String selectedCategory = 'Все',
  final String searchQuery = '',
  final bool isCheckingOut = false,
  final bool isOrdersOfflineCached = false,
  final AppError? bannerError,
  final String? feedbackMessage,
}) extends ShopState {
  int get cartItemCount => cart.fold<int>(0, (sum, l) => sum + l.quantity);

  int get cartTotalPoints =>
      cart.fold<int>(0, (sum, l) => sum + (l.item.pricePoints * l.quantity));

  List<ShopCatalogItem> get filteredItems {
    final normalizedQuery = searchQuery.trim().toLowerCase();
    return catalog.items.where((item) {
      final matchesCat =
          selectedCategory == 'Все' ||
          item.partner?.categoryName == selectedCategory ||
          (selectedCategory == 'Виртуальные бонусы' &&
              (item.itemType == .virtualStreakFreeze ||
                  item.itemType == .virtualEcoDonation)) ||
          (selectedCategory == 'Гардероб зверька' &&
              item.itemType == .mascotAccessory);
      final matchesSearch =
          normalizedQuery.isEmpty ||
          item.title.toLowerCase().contains(normalizedQuery) ||
          item.subtitle.toLowerCase().contains(normalizedQuery) ||
          (item.partner?.name.toLowerCase().contains(normalizedQuery) ?? false);
      return matchesCat && matchesSearch;
    }).toList();
  }

  ShopLoaded copyWith({
    ShopCatalogResponse? catalog,
    List<ShopOrderDetail>? orders,
    PointLedgerListResponse? ledger,
    AppError? ledgerError,
    bool clearLedgerError = false,
    List<CartLine>? cart,
    int? pointsBalance,
    String? selectedCategory,
    String? searchQuery,
    bool? isCheckingOut,
    bool? isOrdersOfflineCached,
    AppError? bannerError,
    String? feedbackMessage,
    bool clearFeedback = false,
  }) => ShopLoaded(
    catalog: catalog ?? this.catalog,
    orders: orders ?? this.orders,
    ledger: ledger ?? this.ledger,
    ledgerError: clearLedgerError ? null : (ledgerError ?? this.ledgerError),
    cart: cart ?? this.cart,
    pointsBalance: pointsBalance ?? this.pointsBalance,
    selectedCategory: selectedCategory ?? this.selectedCategory,
    searchQuery: searchQuery ?? this.searchQuery,
    isCheckingOut: isCheckingOut ?? this.isCheckingOut,
    isOrdersOfflineCached: isOrdersOfflineCached ?? this.isOrdersOfflineCached,
    bannerError: clearFeedback ? null : (bannerError ?? this.bannerError),
    feedbackMessage: clearFeedback
        ? null
        : (feedbackMessage ?? this.feedbackMessage),
  );
}

final class const ShopFailure(final AppError error) extends ShopState;

final class ShopBloc(
  final ShopRepository _shopRepo,
  final ProfileRepository _profileRepo, [
  AnalyticsService? analytics,
  bool Function()? readOrdersFromCache,
]) extends Bloc<ShopEvent, ShopState> {
  this : super(const ShopLoading()) {
    on<ShopCatalogRequested>(_onCatalogRequested);
    on<ShopCategoryChanged>(_onCategoryChanged);
    on<ShopSearchChanged>(_onSearchChanged);
    on<ShopItemAddedToCart>(_onItemAdded);
    on<ShopCartQuantityChanged>(_onCartQuantityChanged);
    on<ShopCartCleared>(_onCartCleared);
    on<ShopCheckoutSubmitted>(_onCheckoutSubmitted);
    on<ShopOrdersRequested>(_onOrdersRequested);
    on<ShopLedgerRequested>(_onLedgerRequested);
    on<ShopStreakFreezeActivated>(_onStreakFreezeActivated);
    on<ShopFeedbackCleared>(_onFeedbackCleared);
    on<_ShopProfileUpdated>(_onProfileUpdated);

    _profileSub = _profileRepo.watchUserProfile().listen(
      (profile) => add(_ShopProfileUpdated(profile)),
    );
  }

  final AnalyticsService _analytics = analytics ?? NoopAnalyticsService();
  final bool Function()? _readOrdersFromCache = readOrdersFromCache;

  StreamSubscription<UserProfile>? _profileSub;
  String? _pendingCheckoutIdempotencyKey;
  String? _pendingCheckoutCartSignature;

  static String _cartSignature(List<CartLine> cart) =>
      cart.map((line) => '${line.item.id}:${line.quantity}').join('|');

  static bool _shouldReuseIdempotencyKey(AppError error) =>
      error.code == 'IDEMPOTENCY_IN_FLIGHT' ||
      error.httpStatus == 0 ||
      error.httpStatus >= 500 ||
      error.clientAction == .queueRetry;

  void _clearPendingCheckoutKey() {
    _pendingCheckoutIdempotencyKey = null;
    _pendingCheckoutCartSignature = null;
  }

  Future<void> _onCatalogRequested(
    ShopCatalogRequested event,
    Emitter<ShopState> emit,
  ) async {
    final catalogFuture = _shopRepo.getCatalog();
    final ordersFuture = _shopRepo.getMyOrders();
    final profileFuture = _profileRepo.getProfile();
    final ledgerFuture = _shopRepo.getPointLedger();
    final catalogRes = await catalogFuture;
    final ordersRes = await ordersFuture;
    final profileRes = await profileFuture;
    final ledgerRes = await ledgerFuture;
    if (isClosed) return;

    switch (catalogRes) {
      case Err(:final error):
        if (state case final ShopLoaded loaded) {
          emit(loaded.copyWith(bannerError: error));
        } else {
          emit(ShopFailure(error));
        }
      case Ok(:final value):
        final ownedCodes =
            profileRes.valueOrNull?.mascot.unlockedAccessoryCodes.toSet() ??
            const <String>{};
        final balance =
            profileRes.valueOrNull?.pointsBalance ??
            ledgerRes.valueOrNull?.pointsBalance;
        final ordersCached = _readOrdersFromCache?.call() ?? false;
        if (state case final ShopLoaded loaded) {
          final reconciled = _reconcileCartWithCatalog(
            loaded.cart,
            value.items,
            ownedAccessoryCodes: ownedCodes,
          );
          if (_pendingCheckoutCartSignature != _cartSignature(reconciled)) {
            _clearPendingCheckoutKey();
          }
          emit(
            loaded.copyWith(
              catalog: value,
              orders: ordersRes.valueOrNull?.orders,
              ledger: ledgerRes.valueOrNull,
              ledgerError: ledgerRes.errorOrNull,
              clearLedgerError: ledgerRes.isOk,
              cart: reconciled,
              pointsBalance: balance ?? loaded.pointsBalance,
              isOrdersOfflineCached: ordersCached,
              bannerError: ordersRes.errorOrNull,
              clearFeedback: ordersRes.errorOrNull == null,
            ),
          );
          _analytics.trackShopCatalogViewed(
            category: normalizeShopCategorySlug(loaded.selectedCategory),
          );
        } else {
          emit(
            ShopLoaded(
              catalog: value,
              orders: ordersRes.valueOrNull?.orders ?? const [],
              ledger: ledgerRes.valueOrNull,
              ledgerError: ledgerRes.errorOrNull,
              pointsBalance: balance ?? 0,
              isOrdersOfflineCached: ordersCached,
              bannerError: ordersRes.errorOrNull,
            ),
          );
          _analytics.trackShopCatalogViewed();
        }
    }
  }

  List<CartLine> _reconcileCartWithCatalog(
    List<CartLine> cart,
    List<ShopCatalogItem> catalogItems, {
    Set<String> ownedAccessoryCodes = const <String>{},
  }) {
    final itemsById = <String, ShopCatalogItem>{
      for (final item in catalogItems) item.id: item,
    };
    final reconciled = <CartLine>[];
    for (final line in cart) {
      final freshItem = itemsById[line.item.id];
      if (freshItem == null) {
        continue;
      }
      if (freshItem.itemType == .mascotAccessory &&
          freshItem.accessoryCode != null &&
          ownedAccessoryCodes.contains(freshItem.accessoryCode)) {
        continue;
      }
      final maxAllowed = _maxAvailableForItem(freshItem);
      if (maxAllowed <= 0) {
        continue;
      }
      reconciled.add(
        CartLine(item: freshItem, quantity: line.quantity.clamp(1, maxAllowed)),
      );
    }
    return reconciled;
  }

  void _onCategoryChanged(ShopCategoryChanged event, Emitter<ShopState> emit) {
    if (state case final ShopLoaded loaded) {
      final category = event.category ?? 'Все';
      emit(loaded.copyWith(selectedCategory: category));
      _analytics.trackShopCatalogViewed(
        category: normalizeShopCategorySlug(category),
      );
    }
  }

  void _onSearchChanged(ShopSearchChanged event, Emitter<ShopState> emit) {
    if (state case final ShopLoaded loaded) {
      emit(loaded.copyWith(searchQuery: event.query));
    }
  }

  int _maxAvailableForItem(ShopCatalogItem item) {
    final stock = item.stockQuantity;
    if (stock == null) {
      return item.maxPerUserPerDay;
    }
    return math.min(item.maxPerUserPerDay, stock);
  }

  void _onItemAdded(ShopItemAddedToCart event, Emitter<ShopState> emit) {
    if (state case final ShopLoaded loaded) {
      final stock = event.item.stockQuantity;
      if (stock != null && stock <= 0) {
        emit(
          loaded.copyWith(
            bannerError: AppError.fromCode('SHOP_ITEM_OUT_OF_STOCK'),
          ),
        );
        return;
      }
      final maxAllowed = _maxAvailableForItem(event.item);
      if (maxAllowed <= 0) {
        emit(
          loaded.copyWith(
            bannerError: AppError.fromCode('SHOP_ITEM_OUT_OF_STOCK'),
          ),
        );
        return;
      }
      final updatedCart = [...loaded.cart];
      final existingIdx = updatedCart.indexWhere(
        (l) => l.item.id == event.item.id,
      );
      var reachedCap = false;
      if (existingIdx >= 0) {
        final currentLine = updatedCart[existingIdx];
        final nextQty = (currentLine.quantity + 1).clamp(1, maxAllowed);
        if (nextQty == currentLine.quantity) {
          reachedCap = true;
        } else {
          updatedCart[existingIdx] = CartLine(
            item: currentLine.item,
            quantity: nextQty,
          );
        }
      } else {
        updatedCart.add(CartLine(item: event.item, quantity: 1));
      }
      if (!reachedCap) {
        _clearPendingCheckoutKey();
        _analytics.trackShopCartAdded(
          itemTypeWire: event.item.itemType.wireName,
          pointsCost: event.item.pricePoints,
        );
      }
      emit(
        loaded.copyWith(
          cart: updatedCart,
          feedbackMessage: reachedCap
              ? 'Достигнут лимит для «${event.item.title}» ($maxAllowed шт.)'
              : '«${event.item.title}» добавлен в корзину',
        ),
      );
    }
  }

  void _onCartQuantityChanged(
    ShopCartQuantityChanged event,
    Emitter<ShopState> emit,
  ) {
    if (state case final ShopLoaded loaded) {
      final updatedCart = <CartLine>[];
      for (final line in loaded.cart) {
        if (line.item.id != event.itemId) {
          updatedCart.add(line);
        } else if (event.quantity > 0) {
          final maxAllowed = _maxAvailableForItem(line.item);
          if (maxAllowed > 0) {
            updatedCart.add(
              CartLine(
                item: line.item,
                quantity: event.quantity.clamp(1, maxAllowed),
              ),
            );
          }
        }
      }
      _clearPendingCheckoutKey();
      emit(loaded.copyWith(cart: updatedCart));
    }
  }

  void _onCartCleared(ShopCartCleared event, Emitter<ShopState> emit) {
    if (state case final ShopLoaded loaded) {
      _clearPendingCheckoutKey();
      emit(loaded.copyWith(cart: const []));
    }
  }

  Future<void> _onCheckoutSubmitted(
    ShopCheckoutSubmitted event,
    Emitter<ShopState> emit,
  ) async {
    final loaded = state;
    if (loaded is! ShopLoaded || loaded.isCheckingOut || loaded.cart.isEmpty) {
      return;
    }
    if (loaded.cartTotalPoints > loaded.pointsBalance) {
      emit(
        loaded.copyWith(
          bannerError: AppError.fromCode('INSUFFICIENT_POINTS_BALANCE'),
        ),
      );
      return;
    }

    final signature = _cartSignature(loaded.cart);
    final idempotencyKey = switch (_pendingCheckoutIdempotencyKey) {
      final String existingKey
          when _pendingCheckoutCartSignature == signature =>
        existingKey,
      _ => UuidV7.generate(),
    };
    _pendingCheckoutIdempotencyKey = idempotencyKey;
    _pendingCheckoutCartSignature = signature;

    emit(loaded.copyWith(isCheckingOut: true, clearFeedback: true));
    final orderLines = loaded.cart
        .map((l) => (shopItemId: l.item.id, quantity: l.quantity))
        .toList();
    final res = await _shopRepo.createOrder(
      orderLines,
      idempotencyKey: idempotencyKey,
    );
    if (isClosed) return;

    switch (res) {
      case Ok(:final value):
        _clearPendingCheckoutKey();
        final primaryItemType = value.lineItems.isNotEmpty
            ? value.lineItems.first.itemType.wireName
            : loaded.cart.first.item.itemType.wireName;
        final itemsCount = value.lineItems.isNotEmpty
            ? value.lineItems.fold<int>(
                0,
                (int sum, ShopOrderLineItem line) => sum + line.quantity,
              )
            : loaded.cartItemCount;
        _analytics.trackShopOrderCompleted(
          itemTypeWire: primaryItemType,
          pointsSpent: value.totalPoints,
          itemsCount: itemsCount,
        );
        final profileFuture = _profileRepo.getProfile(forceRefresh: true);
        final catalogFuture = _shopRepo.getCatalog();
        final ledgerFuture = _shopRepo.getPointLedger();
        await profileFuture;
        final catalogRes = await catalogFuture;
        final ledgerRes = await ledgerFuture;
        if (isClosed) return;
        if (state case final ShopLoaded current) {
          emit(
            current.copyWith(
              isCheckingOut: false,
              cart: const [],
              catalog: catalogRes.valueOrNull ?? current.catalog,
              orders: [value, ...current.orders],
              ledger: ledgerRes.valueOrNull ?? current.ledger,
              pointsBalance: value.remainingPointsBalance,
              feedbackMessage: 'Заказ оформлен',
            ),
          );
        }
      case Err(:final error):
        if (!_shouldReuseIdempotencyKey(error)) {
          _clearPendingCheckoutKey();
        }
        await _handleCheckoutError(error, emit);
    }
  }

  Future<void> _handleCheckoutError(
    AppError error,
    Emitter<ShopState> emit,
  ) async {
    final isAlreadyOwned = error.code == 'SHOP_ACCESSORY_ALREADY_OWNED';
    final isCatalogStale =
        error.code == 'SHOP_ITEM_NOT_FOUND' ||
        error.code == 'SHOP_ITEM_INACTIVE' ||
        error.code == 'SHOP_ITEM_OUT_OF_STOCK' ||
        error.httpStatus == 404 ||
        isAlreadyOwned;
    if (isCatalogStale) {
      final catalogRes = await _shopRepo.getCatalog();
      if (isClosed) return;
      var ownedCodes = const <String>{};
      if (isAlreadyOwned) {
        final profileRes = await _profileRepo.getProfile(forceRefresh: true);
        if (isClosed) return;
        ownedCodes =
            profileRes.valueOrNull?.mascot.unlockedAccessoryCodes.toSet() ??
            const <String>{};
      }
      if (catalogRes case Ok(value: final freshCatalog)) {
        if (state case final ShopLoaded current) {
          final reconciled = _reconcileCartWithCatalog(
            current.cart,
            freshCatalog.items,
            ownedAccessoryCodes: ownedCodes,
          );
          emit(
            current.copyWith(
              isCheckingOut: false,
              catalog: freshCatalog,
              cart: reconciled,
              bannerError: error,
            ),
          );
        }
        return;
      }
    }
    if (state case final ShopLoaded current) {
      emit(current.copyWith(isCheckingOut: false, bannerError: error));
    }
  }

  Future<void> _onOrdersRequested(
    ShopOrdersRequested event,
    Emitter<ShopState> emit,
  ) async {
    final ordersRes = await _shopRepo.getMyOrders();
    if (isClosed) return;
    if (state case final ShopLoaded loaded) {
      switch (ordersRes) {
        case Ok(:final value):
          emit(
            loaded.copyWith(
              orders: value.orders,
              isOrdersOfflineCached: _readOrdersFromCache?.call() ?? false,
            ),
          );
        case Err(:final error):
          emit(loaded.copyWith(bannerError: error));
      }
    }
  }

  Future<void> _onLedgerRequested(
    ShopLedgerRequested event,
    Emitter<ShopState> emit,
  ) async {
    final current = state;
    if (current is ShopLoaded && current.ledgerError != null) {
      emit(current.copyWith(clearLedgerError: true));
    }
    final ledgerRes = await _shopRepo.getPointLedger();
    if (isClosed) return;
    if (state case final ShopLoaded loaded) {
      switch (ledgerRes) {
        case Ok(:final value):
          emit(
            loaded.copyWith(
              ledger: value,
              clearLedgerError: true,
              pointsBalance: value.pointsBalance,
            ),
          );
        case Err(:final error):
          emit(loaded.copyWith(ledgerError: error, bannerError: error));
      }
    }
  }

  Future<void> _onStreakFreezeActivated(
    ShopStreakFreezeActivated event,
    Emitter<ShopState> emit,
  ) async {
    final res = await _shopRepo.activateStreakFreeze();
    if (isClosed) return;
    if (state case final ShopLoaded loaded) {
      switch (res) {
        case Ok(:final value):
          await _profileRepo.cacheProfile(value);
          if (isClosed) return;
          if (state case final ShopLoaded current) {
            emit(
              current.copyWith(
                pointsBalance: value.pointsBalance,
                feedbackMessage: 'Заморозка серии активирована',
              ),
            );
          }
        case Err(:final error):
          emit(loaded.copyWith(bannerError: error));
      }
    }
  }

  void _onFeedbackCleared(ShopFeedbackCleared event, Emitter<ShopState> emit) {
    if (state case final ShopLoaded loaded) {
      emit(loaded.copyWith(clearFeedback: true));
    }
  }

  void _onProfileUpdated(_ShopProfileUpdated event, Emitter<ShopState> emit) {
    if (state case final ShopLoaded loaded) {
      emit(loaded.copyWith(pointsBalance: event.profile.pointsBalance));
    }
  }

  @override
  Future<void> close() async {
    await _profileSub?.cancel();
    await super.close();
  }
}
