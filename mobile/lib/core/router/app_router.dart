import 'dart:async';

import 'package:ecotrack_mobile/core/router/floating_bottom_nav_bar.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/auth_bloc.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/fz152_consent_modal.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/onboarding_screen.dart';
import 'package:ecotrack_mobile/features/home_mascot/presentation/home_screen.dart';
import 'package:ecotrack_mobile/features/home_mascot/presentation/widgets/fox_mascot_widget.dart';
import 'package:ecotrack_mobile/features/map_activity/presentation/map_activity_bloc.dart';
import 'package:ecotrack_mobile/features/map_activity/presentation/screens/map_activity_screen.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/badges_and_accessories_screen.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/friends_screen.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/my_vehicle_screen.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/profile_settings_screen.dart';
import 'package:ecotrack_mobile/features/shop/presentation/shop_screen.dart';
import 'package:ecotrack_mobile/features/stats/presentation/stats_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final class AuthRouterListenable(AuthBloc authBloc) extends ChangeNotifier {
  this {
    _subscription = authBloc.stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<AuthState> _subscription;

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

final class AppRouter._() {
  static int _navNonceCounter = 0;

  static const Set<String> _allowedDeepLinkPaths = {
    '/home',
    '/map',
    '/stats',
    '/stats/emissions',
    '/stats/history',
    '/stats/challenge',
    '/shop',
    '/shop/cart',
    '/shop/orders/qr',
    '/shop/orders/promo',
    '/profile',
    '/profile/badges',
    '/profile/friends',
    '/profile/vehicle',
    '/ledger',
    '/onboarding',
  };

  static String mapRoute({required MapScreenMode mode, String? dateIso}) => Uri(
    path: '/map',
    queryParameters: <String, String>{
      'mode': mode == .recyclingMap ? 'rso' : 'routes',
      if (dateIso != null && dateIso.isNotEmpty) 'date': dateIso,
      'r': '${++_navNonceCounter}',
    },
  ).toString();

  static String? resolveDeepLinkLocation(String rawUri) {
    final trimmed = rawUri.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) {
      return null;
    }
    if (parsed.scheme.isNotEmpty && parsed.scheme != 'ecotrack') {
      return null;
    }
    if (parsed.host.isNotEmpty) {
      return _resolveHostBasedUri(parsed);
    }
    if (parsed.path.isEmpty) {
      return null;
    }
    if (parsed.pathSegments.contains('..')) {
      return '/home';
    }
    var normalizedPath = parsed.path.startsWith('/')
        ? parsed.path
        : '/${parsed.path}';
    if (normalizedPath.length > 1 && normalizedPath.endsWith('/')) {
      normalizedPath = normalizedPath.substring(0, normalizedPath.length - 1);
    }
    if (normalizedPath == '/friend') {
      return _buildFriendsLocation(
        parsed.queryParameters['code'],
        parsed.queryParameters,
      );
    }
    if (normalizedPath.startsWith('/friend/')) {
      final code = normalizedPath.substring('/friend/'.length);
      return _buildFriendsLocation(code, parsed.queryParameters);
    }
    if (normalizedPath == '/map') {
      return _appendMapNonce(normalizedPath, parsed.queryParameters);
    }
    if (_isAllowedDeepLinkPath(normalizedPath)) {
      return _appendQuery(normalizedPath, parsed.query);
    }
    return '/home';
  }

  static bool _isAllowedDeepLinkPath(String normalizedPath) {
    if (_allowedDeepLinkPaths.contains(normalizedPath)) {
      return true;
    }
    if (normalizedPath.startsWith('/stats/equivalents/')) {
      final suffix = normalizedPath.substring('/stats/equivalents/'.length);
      return suffix.isNotEmpty && !suffix.contains('/');
    }
    return false;
  }

  static String? _resolveHostBasedUri(Uri parsed) {
    final host = parsed.host;
    final segments = parsed.pathSegments;
    if (segments.contains('..')) {
      return '/home';
    }
    if (host == 'friend') {
      return _buildFriendsLocation(
        segments.isNotEmpty ? segments.first : parsed.queryParameters['code'],
        parsed.queryParameters,
      );
    }
    if (host == 'map') {
      final path = segments.isEmpty ? '/map' : '/map/${segments.join('/')}';
      if (!_isAllowedDeepLinkPath(path)) {
        return '/home';
      }
      return _appendMapNonce(path, parsed.queryParameters);
    }
    return switch (host) {
      'home' ||
      'stats' ||
      'shop' ||
      'profile' ||
      'ledger' ||
      'onboarding' => _resolveWhitelistedHostPath(
        segments.isEmpty ? '/$host' : '/$host/${segments.join('/')}',
        parsed.query,
      ),
      _ => null,
    };
  }

  static String _appendMapNonce(
    String path,
    Map<String, String> queryParameters,
  ) {
    final merged = Map<String, String>.of(queryParameters)
      ..putIfAbsent('r', () => '${++_navNonceCounter}');
    return Uri(path: path, queryParameters: merged).toString();
  }

  static String _resolveWhitelistedHostPath(String path, String query) =>
      _isAllowedDeepLinkPath(path) ? _appendQuery(path, query) : '/home';

  static String _buildFriendsLocation(
    String? code,
    Map<String, String> existingQuery,
  ) {
    final merged = Map<String, String>.of(existingQuery);
    if (code != null && code.isNotEmpty) {
      merged['code'] = code;
    }
    if (merged.isEmpty) {
      return '/profile/friends';
    }
    return Uri(path: '/profile/friends', queryParameters: merged).toString();
  }

  static String _appendQuery(String path, String query) =>
      query.isEmpty ? path : '$path?$query';

  static GoRouter createRouter({
    required AuthBloc authBloc,
    required AuthRouterListenable refreshListenable,
    String initialLocation = '/home',
    Future<bool> Function()? onRequestStepsPermission,
    Future<bool> Function()? onRequestGpsPermission,
    GlobalKey<NavigatorState>? navigatorKey,
  }) {
    final rootKey = navigatorKey ?? GlobalKey<NavigatorState>();
    return GoRouter(
      navigatorKey: rootKey,
      initialLocation: initialLocation,
      refreshListenable: refreshListenable,
      redirect: (context, state) => _handleRedirect(authBloc.state, state),
      errorBuilder: (context, state) {
        final fallbackTarget =
            resolveDeepLinkLocation(state.uri.toString()) ?? '/home';
        return _UnknownRouteFallbackScreen(target: fallbackTarget);
      },
      routes: [
        GoRoute(
          path: '/onboarding',
          builder: (context, state) {
            final step =
                int.tryParse(state.uri.queryParameters['step'] ?? '') ?? 1;
            return OnboardingScreen(
              initialStep: step,
              entrySource: state.uri.queryParameters['source'],
              mascotBuilder: _buildMascotWidget,
              onRequestStepsPermission: onRequestStepsPermission,
              onRequestGpsPermission: onRequestGpsPermission,
            );
          },
        ),
        GoRoute(path: '/auth/login', redirect: (_, _) => '/onboarding?step=3'),
        GoRoute(path: '/login', redirect: (_, _) => '/onboarding?step=3'),
        GoRoute(
          path: '/auth/google-phone',
          builder: (_, _) => const GoogleFormalPhoneModalScreen(),
        ),
        GoRoute(
          path: '/auth/consent-resolution',
          builder: (_, _) => const Fz152ConsentResolutionScreen(),
        ),
        GoRoute(
          path: '/auth/consent',
          builder: (_, _) => const Fz152ConsentResolutionScreen(),
        ),
        GoRoute(
          path: '/ledger',
          parentNavigatorKey: rootKey,
          builder: (_, _) => const PointLedgerScreen(),
        ),
        GoRoute(
          path: '/friend',
          redirect: (_, state) => _buildFriendsLocation(
            state.uri.queryParameters['code'],
            state.uri.queryParameters,
          ),
        ),
        GoRoute(
          path: '/friend/:code',
          redirect: (_, state) => _buildFriendsLocation(
            state.pathParameters['code'],
            state.uri.queryParameters,
          ),
        ),
        GoRoute(path: '/stats/challenge', redirect: (_, _) => '/stats'),
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) =>
              _EcoShellScaffold(navigationShell: navigationShell),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/stats',
                  builder: (_, _) => const StatsScreen(),
                  routes: [
                    GoRoute(
                      path: 'emissions',
                      parentNavigatorKey: rootKey,
                      builder: (_, _) => const EmissionsDrilldownScreen(),
                    ),
                    GoRoute(
                      path: 'history',
                      parentNavigatorKey: rootKey,
                      builder: (_, _) => const ActivityHistoryDrilldownScreen(),
                    ),
                    GoRoute(
                      path: 'equivalents',
                      parentNavigatorKey: rootKey,
                      builder: (_, _) => const EquivalentsDrilldownScreen(),
                    ),
                    GoRoute(
                      path: 'equivalents/:kind',
                      parentNavigatorKey: rootKey,
                      builder: (context, state) => EquivalentsDrilldownScreen(
                        kind: state.pathParameters['kind'] ?? 'forest',
                      ),
                    ),
                  ],
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/map',
                  builder: (context, state) {
                    final modeParam = state.uri.queryParameters['mode'];
                    final mode = modeParam == 'rso'
                        ? MapScreenMode.recyclingMap
                        : MapScreenMode.myRoutes;
                    final rawDate = state.uri.queryParameters['date'];
                    return MapActivityScreen(
                      initialMode: mode,
                      initialDateIso: rawDate != null
                          ? MapActivityBloc.normalizeActivityDate(rawDate)
                          : null,
                      navigationNonce: state.uri.queryParameters['r'],
                    );
                  },
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(path: '/home', builder: (_, _) => const HomeScreen()),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/shop',
                  builder: (_, _) => const ShopScreen(),
                  routes: [
                    GoRoute(
                      path: 'cart',
                      parentNavigatorKey: rootKey,
                      builder: (_, _) => const CartScreen(),
                    ),
                    GoRoute(
                      path: 'orders/qr',
                      parentNavigatorKey: rootKey,
                      builder: (_, _) => const OrdersQrScreen(),
                    ),
                    GoRoute(
                      path: 'orders/promo',
                      parentNavigatorKey: rootKey,
                      builder: (_, _) => const OrdersPromoScreen(),
                    ),
                  ],
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/profile',
                  builder: (_, _) => const ProfileSettingsScreen(
                    onReadPolicy: Fz152PolicySheet.show,
                  ),
                  routes: [
                    GoRoute(
                      path: 'badges',
                      parentNavigatorKey: rootKey,
                      builder: (_, _) => const BadgesAndAccessoriesScreen(
                        mascotBuilder: _buildMascotWidget,
                      ),
                    ),
                    GoRoute(
                      path: 'friends',
                      parentNavigatorKey: rootKey,
                      builder: (context, state) => FriendsScreen(
                        initialInviteCode: state.uri.queryParameters['code'],
                      ),
                    ),
                    GoRoute(
                      path: 'vehicle',
                      parentNavigatorKey: rootKey,
                      builder: (_, _) => const MyVehicleScreen(),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  static Widget _buildMascotWidget(String moodWire, {String? accessoryCode}) =>
      FoxMascotWidget(
        mood: MascotMoodState.fromWire(moodWire),
        equippedAccessoryCode: accessoryCode,
        size: const Size(156, 156),
      );

  static String? _handleRedirect(AuthState authState, GoRouterState state) {
    final uri = state.uri;
    if (uri.scheme == 'ecotrack') {
      final resolved = resolveDeepLinkLocation(uri.toString()) ?? '/home';
      final resolvedPath = Uri.tryParse(resolved)?.path ?? '/home';
      final gated = _redirectForLocation(authState, resolvedPath);
      return gated ?? resolved;
    }
    return _redirectForLocation(authState, state.matchedLocation);
  }

  static String? _redirectForLocation(AuthState authState, String loc) =>
      switch (authState) {
        AuthInitial() || AuthAuthenticating() => null,
        AuthOnboardingRequired() =>
          loc == '/onboarding' ? null : '/onboarding?step=1',
        AuthUnauthenticated() ||
        AuthError() => loc == '/onboarding' ? null : '/onboarding?step=3',
        AuthGooglePhoneRequired() =>
          loc == '/auth/google-phone' ? null : '/auth/google-phone',
        AuthConsentResolutionRequired() =>
          (loc == '/auth/consent-resolution' || loc == '/auth/consent')
              ? null
              : '/auth/consent-resolution',
        AuthAuthenticated() => _isPreAuthLocation(loc) ? '/home' : null,
      };

  static bool _isPreAuthLocation(String loc) =>
      loc == '/onboarding' ||
      loc == '/auth/login' ||
      loc == '/login' ||
      loc == '/auth/google-phone' ||
      loc == '/auth/consent-resolution' ||
      loc == '/auth/consent';
}

final class const _UnknownRouteFallbackScreen({required final String target})
    extends StatefulWidget {
  @override
  State<_UnknownRouteFallbackScreen> createState() =>
      _UnknownRouteFallbackScreenState();
}

final class _UnknownRouteFallbackScreenState()
    extends State<_UnknownRouteFallbackScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.go(widget.target);
      }
    });
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

final class const _EcoShellScaffold({
  required final StatefulNavigationShell navigationShell,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    extendBody: true,
    body: navigationShell,
    bottomNavigationBar: FloatingBottomNavBar(
      currentIndex: navigationShell.currentIndex,
      onTap: (idx) => navigationShell.goBranch(
        idx,
        initialLocation: idx == navigationShell.currentIndex,
      ),
    ),
  );
}
