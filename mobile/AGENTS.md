# mobile/AGENTS.md — Flutter Client & Offline Engine Playbook (Developer 2)

> **Workspace Scope**: `/mobile/**` (All Flutter client features, routing, BLoCs, offline outbox, sensors, mascot painter, map screen, and UI — owned end-to-end by Developer 2)
> **Core Module Canonical Paths (Owned by Developer 2)**:
> 1. `mobile/lib/features/home_mascot/presentation/widgets/mascot_vector_painter.dart` (transparent wireframe fox mascot Canvas geometry matching `screens/*.png` & accessories)
> 2. `mobile/lib/core/database/outbox_dispatcher.dart` (offline mutation outbox FSM with CAS claim, persisted causal barrier, and backoff)
> 3. `mobile/lib/features/map_activity/presentation/screens/map_activity_screen.dart` (dual-mode `flutter_map` with `LayerHitNotifier`, canonical RSO thresholds, and SQLite tile cache)
> **Locked Visual Reference Canon (Read-Only)**: `/screens/` (`wireframes.png`, `07..09`, `14..23`)
> **Read-Only Contracts**: `/contracts/client_sqlite_schema.sql`, `/contracts/openapi.yaml`, `/contracts/error_catalog.json`
> **Relevant Specs & Skills**: `specs/01-product-and-ux-spec.md`, `specs/02-domain-math-and-algorithms.md`, `specs/05-mobile-flutter-architecture.md`, `specs/06-offline-sync-and-sensors.md`, `specs/08-verification-and-quality-gates.md`, `.agents/skills/`

---

## 0. Structural Reference Canon (`/screens/`) & Visual System (`Humanist Functional Flat`)

`/screens/` is the **Locked Structural & Navigation Reference Canon** (read-only, verified by Gate 1) for screen flows, 5-tab architecture, and screen scope. Visual styling, colors, typography, iconography, and motion are governed by **Humanist Functional Flat** in `specs/01-product-and-ux-spec.md` (superseding the old monochrome grayscale wireframe tokens in the static PNGs):

- **Visual System (`Humanist Functional Flat`)**: Light-only warm mineral neutral canvas (`#F7F6F2`), grouped `#FFFFFF` surfaces (`radius 16 dp`, zero static drop shadows) with `1 dp #E3E0D7` hairlines, bundled **`Onest`** typography (`tabularFigures`), **`phosphor_flutter`** iconography (`Regular`/`Fill`) + single custom eco-point glyph, smooth fade/slide animations (`EcoTopBannerHost`, screen/state transitions respecting `MediaQuery.disableAnimations`), and two-layer progressive greening (`EcoStage 0..4` + `dailyProgress`). Dark themes, decorative neon gradients/glows, nested carditis, `Inter`, `lucide_icons_flutter`, and generic Material templates are strictly forbidden.
- **In-Place OAuth Product Delta**: On `screens/09_Onboarding_Compact_08_Подарки_и_152ФЗ.png`, the bottom `"Начать >"` button is replaced **directly in-place** by the 3 unified OAuth 2.1 + PKCE buttons (`"Войти через Яндекс ID"`, `"Войти через VK ID"`, `"Войти через Google"` — without `(Лаб. режим)` in UI). There is NO separate `/auth/login` or email/password registration screen.

| Reference PNG (`/screens/`) | Target Route / Scope | Notes & Allowed Product Deltas |
| :--- | :--- | :--- |
| `screens/wireframes.png` | Overall 5-tab navigation & flow map | Master 24-frame structural panorama (`#01..#23`) |
| `screens/07_Onboarding_Compact_01_Приветствие.png` | `/onboarding` Step 1 | Welcome screen, fox mascot on `#F7F6F2`, left-aligned `#FFFFFF` benefits list, high-contrast `"Далее"` (no `>`) |
| `screens/08_Onboarding_Compact_07_Препермишен_шагомера.png` | `/onboarding` Step 2 | Left-aligned copy, grouped `#FFFFFF` step sensor & optional GPS section (no `(80% × 0.7)` formula text) |
| `screens/09_Onboarding_Compact_08_Подарки_и_152ФЗ.png` | `/onboarding` Step 3 + **In-Place OAuth 2.1 + PKCE Sign-In/Sign-Up** | 3 unified OAuth buttons replace `"Начать >"`; 152-FZ checkbox MUST default unchecked (`false`); render clean Russian (`"зверёк"`, `"партнёров"`) |
| `screens/14_Main_Compact_16_Главная_Маскот_ФИНАЛ.png` | `/home` (Tab 3) | Balance + eco-point glyph, streak, two-layer greening hero mascot stage, 2 collapsible `#FFFFFF` Today cards, map CTA |
| `screens/15_Calc_Compact_17_Калькулятор_поездок_ФИНАЛ.png` | `/map?mode=routes` (Tab 2 Route/CO₂ Calculator & Transport Annotation) | Unified segmented toggle (`Мои маршруты \| Пункты РСО`), contrast chips without `✓`, transport-colored segments |
| `screens/16_Stats_Compact_05_Статистика_обзор_ФИНАЛ.png` | `/stats` (Tab 1 Overview) | 7-day `EcoStage` chart, Activity History preview, 3 neutral `#FFFFFF` Eco-Equivalents tiles |
| `screens/17_Stats_Compact_26_График_выбросов_и_доли_ФИНАЛ.png` | `/stats/emissions` | Unified segmented control (`Дни \| Недели \| Месяцы`), `EcoStage` bar chart, transport-colored donut |
| `screens/18_Stats_Compact_24_История_активности_список_ФИНАЛ.png` | `/stats/history` | Segmented period switcher (`Дни` via history; `Недели`/`Месяцы` via `emissions.buckets`), grouped `#FFFFFF` list |
| `screens/19_Profile_Compact_18_Профиль_и_настройки_152ФЗ_ФИНАЛ.png` | `/profile` (Tab 5 + 152-FZ Settings) | Profile card, 4-icon `"Награды"` strip, single grouped `#FFFFFF` Friends/Vehicle/RSO section, 152-FZ controls |
| `screens/20_Shop_Compact_19_Витрина_промокодов_ФИНАЛ.png` | `/shop` (Tab 4 Catalog) | Balance, search, QR/Promo actions, horizontal category chips, 2-column `#FFFFFF` ticket grid (no demo disclaimer in UI) |
| `screens/21_Shop_Compact_20_Корзина_заказов_ФИНАЛ.png` | `/shop/cart` | Grouped `#FFFFFF` line items with stepper, sticky bottom summary, checkout CTA |
| `screens/22_Shop_Compact_21_Заказы_QR_коды_ФИНАЛ.png` | `/shop/orders/qr` | Ticket QR coupon cards with partner & expiry, centered blurred QR dialog with auto-brightness |
| `screens/23_Shop_Compact_22_Заказы_буквенный_промокод_ФИНАЛ.png` | `/shop/orders/promo` | Ticket promo cards with single-line non-wrapping monospace code + copy via `EcoTopBannerOverlay` |

---

## 1. Exact Feature-First Layered Layout (`mobile/lib/`)

Every file in `/mobile/lib/` MUST follow this exact directory hierarchy and static import boundary contract:

```text
mobile/
├── pubspec.yaml                              # Dart ^3.13.4, ZERO build_runner dependencies
├── analysis_options.yaml                     # fatal-infos, fatal-warnings, dart_code_linter ^4.4.1, import_lint ^2.0.0
├── assets/
│   ├── db/client_sqlite_schema.sql           # Symlink/copy of ../../contracts/client_sqlite_schema.sql
│   ├── errors/error_catalog.json             # Symlink/copy of ../../contracts/error_catalog.json
│   └── vectors/                              # Mascot accessory metadata & partner SVG/vector definitions
├── lib/
│   ├── main.dart                             # App bootstrap, SQLite WAL init, foreground task init
│   ├── app.dart                              # MaterialApp.router, Russian locale, BlocProviders
│   ├── core/
│   │   ├── error/
│   │   │   ├── app_error.dart                # Sealed AppError mapped 1:1 to contracts/error_catalog.json
│   │   │   └── result.dart                   # Sealed Result<T, AppError> (Ok / Err)
│   │   ├── database/
│   │   │   ├── sqlite_database.dart          # sqflite/sqlite3 WAL initializer & transaction runner
│   │   │   └── outbox_dispatcher.dart        # Exponential backoff worker for offline_mutation_outbox (CAS claim & causal barrier)
│   │   ├── network/
│   │   │   ├── api_client.dart               # Dio ^5.x wrapper returning Future<Result<T, AppError>>
│   │   │   ├── auth_header_interceptor.dart  # Injects Bearer access token
│   │   │   ├── auth_refresh_interceptor.dart # QueuedInterceptorsWrapper single-flight JWT refresh lock
│   │   │   └── idempotency_interceptor.dart  # Injects UUIDv7 Idempotency-Key header on mutations
│   │   ├── router/
│   │   │   └── app_router.dart               # Manual go_router ^15.x+ (5-tab StatefulShellRoute + guards)
│   │   ├── sensors/
│   │   │   ├── step_sensor_bridge.dart       # Reconciles health ^12.x+ & pedometer cumulative_steps
│   │   │   └── gps_foreground_service.dart   # geolocator ^14.x + flutter_foreground_task interval tracker
│   │   ├── push/
│   │   │   ├── push_provider.dart            # Abstract PushProvider interface
│   │   │   └── fcm_push_provider.dart        # firebase_messaging + flutter_local_notifications adapter
│   │   ├── theme/
│   │   │   └── eco_theme.dart                # EcoTrack color tokens, typography, banner presenter
│   │   └── utils/
│   │       └── uuid_v7.dart                  # Pure Dart RFC 9562 UUIDv7 generator
│   └── features/
│       ├── auth_fz152/                       # In-place Step 3 OAuth 2.1 PKCE, Google lab warning + phone modal, 152-FZ
│       │   ├── domain/
│       │   ├── data/
│       │   └── presentation/
│       ├── stats/                            # Tab 1: Emissions charts, history, equivalents, leaderboard, Shared Forest
│       │   ├── domain/
│       │   ├── data/
│       │   └── presentation/
│       ├── map_activity/                     # Tab 2: Unified flutter_map [ My Routes ] | [ Recycling Map ]
│       │   ├── domain/
│       │   ├── data/
│       │   └── presentation/
│       │       └── screens/
│       │           └── map_activity_screen.dart  # Dual-mode flutter_map + LayerHitNotifier (owned by Developer 2)
│       ├── home_mascot/                      # Tab 3: Balance, streak, interactive CustomPainter mascot, Today cards
│       │   ├── domain/
│       │   ├── data/
│       │   └── presentation/
│       │       └── widgets/
│       │           └── mascot_vector_painter.dart # Transparent wireframe fox mascot Canvas geometry & accessories (owned by Developer 2)
│       ├── shop/                             # Tab 4: Fictional partner catalog, cart, QR/promo orders, virtual items
│       │   ├── domain/
│       │   ├── data/
│       │   └── presentation/
│       └── profile_social/                   # Tab 5: Profile, badges, Friends QR/nudge, My Vehicle, RSO shortcut, 152-FZ
│           ├── domain/
│           ├── data/
│           └── presentation/
└── test/
    ├── pbt/                                  # glados property-based tests (CO2 math, JSON codecs, outbox FSM)
    ├── database/                             # Real sqlite3 FFI tests against contracts/client_sqlite_schema.sql
    └── widgets/                              # Mascot CustomPainter & 5-tab navigation widget tests
```

### Static Layer Import Rules (Enforced by `import_lint ^2.0.0`)
1. `features/*/presentation/**` **MUST NOT** import `package:dio/**`, `package:sqflite/**`, `package:sqlite3/**`, `package:geolocator/**`, `package:health/**`, `package:pedometer/**`, `package:firebase_messaging/**`, `package:flutter_secure_storage/**`, `core/network/**`, `core/database/**`, `core/sensors/**`, or any file in `features/*/data/**`. (Note: Flutter 3.47's decoupled `package:material_ui/material_ui.dart` and `package:cupertino_ui/cupertino_ui.dart` are allowed in `presentation/`, `core/theme/`, and `app.dart`/`main.dart` alongside `package:flutter/material.dart`.)
2. `features/*/domain/**` **MUST NOT** import `package:flutter/**`, `package:material_ui/**`, `package:cupertino_ui/**`, `package:dio/**`, `package:sqflite/**`, `package:sqlite3/**`, `core/network/**`, `core/database/**`, `features/*/data/**`, or `features/*/presentation/**`.
3. Cross-feature imports are allowed ONLY between `domain/` layers or via `core/router/app_router.dart`.

---

## 2. Mandatory Tech Stack & Zero-`build_runner` Rules (Flutter `3.50.1` / Dart `>=3.14.0`)

1. **Zero Code Generation (`build_runner` is BANNED)**:
   - Write native Dart `>=3.14.0` classes using **Primary Constructors**, `sealed class` hierarchies, `final class` domain entities, and exhaustive `switch` expressions with pattern matching for JSON deserialization.
2. **State Management (`flutter_bloc ^9.x`)**:
   - Every screen or sub-feature uses a `Cubit<State>` or `Bloc<Event, State>` where `State` is a `sealed class`.
   - Side effects (navigation, opening the Google formal phone dialog, opening the 152-FZ consent sheet, or showing a unified error banner) are driven by `BlocListener` inspecting `AppError.clientAction` from `contracts/error_catalog.json`.
3. **Unified Map Engine (`flutter_map ^8.2+`)**:
   - Both Tab 2 modes (`[ My Routes ]` and `[ Recycling Map ]`) and the Profile RSO shortcut render using a single `FlutterMap` widget infrastructure backed by `latlong2`, `flutter_map_marker_cluster`, and `flutter_map_cache` (OpenFreeMap tiles + SQLite tile cache).
4. **Interactive Schematic Vector Mascot**:
   - Rendered on Tab 3 (`Home`) via a dedicated `CustomPainter` (`MascotVectorPainter`) with `RepaintBoundary` and `TickerProvider` driving breathing scale, press-squint eye morphing, mood transitions (`sleepy`, `neutral`, `happy`, `thriving`, `squinting`), and layered vector accessories (`head`, `neck`, `glasses`, `aura`, `companion`).

---

## 3. Canonical Dart 3.13.4 Syntax (Primary Constructors, Pattern Matching & Cubit)

All Dart code MUST follow this exact zero-`build_runner` pattern:

```dart
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/error/app_error.dart';
import '../../core/error/result.dart';

enum TransportModeCode {
  bus('bus', 0.08200),
  metro('metro', 0.02800),
  tram('tram', 0.03500),
  personalCar('personal_car', 0.19200),
  carCompact('car_compact', 0.14500),
  carSedan('car_sedan', 0.19200),
  carSuv('car_suv', 0.25500),
  carEv('car_ev', 0.05800);

  const TransportModeCode(this.wireName, this.defaultCo2GramsPerMeter);
  final String wireName;
  final double defaultCo2GramsPerMeter;

  static TransportModeCode fromWire(String raw) =>
      TransportModeCode.values.firstWhere(
        ( m) => m.wireName == raw,
        orElse: () => TransportModeCode.bus,
      );
}

final class DailyActivitySummary(
  this.id,
  this.activityDate,
  this.validatedSteps,
  this.totalStepDistanceM,
  this.allocatedGpsDistanceM,
  this.unallocatedStepDistanceM,
  this.allocatedCo2SavedGrams,
  this.autoDefaultCo2SavedGrams,
  this.totalCo2SavedGrams,
  this.pointsBalance,
  this.isAutoCalculated,
) {
  final String id;
  final String activityDate;
  final int validatedSteps;
  final double totalStepDistanceM;
  final double allocatedGpsDistanceM;
  final double unallocatedStepDistanceM;
  final int allocatedCo2SavedGrams;
  final int autoDefaultCo2SavedGrams;
  final int totalCo2SavedGrams;
  final int pointsBalance;
  final bool isAutoCalculated;

  static Result<DailyActivitySummary, AppError> fromJson(Map<String, Object?> json) {
    if (json case {
      'id': final String id,
      'activity_date': final String activityDate,
      'validated_steps': final int validatedSteps,
      'total_step_distance_m': final num totalDist,
      'allocated_gps_distance_m': final num allocDist,
      'unallocated_step_distance_m': final num unallocDist,
      'allocated_co2_saved_grams': final int allocCo2,
      'auto_default_co2_saved_grams': final int autoCo2,
      'total_co2_saved_grams': final int totalCo2,
      'points_balance': final int balance,
      'is_auto_calculated': final bool isAuto,
    }) {
      return Ok(
        DailyActivitySummary(
          id,
          activityDate,
          validatedSteps,
          totalDist.toDouble(),
          allocDist.toDouble(),
          unallocDist.toDouble(),
          allocCo2,
          autoCo2,
          totalCo2,
          balance,
          isAuto,
        ),
      );
    }
    return Err(AppError.fromCode('VALIDATION_ERROR'));
  }
}

sealed class DailyActivityState {
  const DailyActivityState();
}

final class DailyActivityLoading extends DailyActivityState {
  const DailyActivityLoading();
}

final class DailyActivityLoaded(this.summary) extends DailyActivityState {
  final DailyActivitySummary summary;
}

final class DailyActivityFailure(this.error) extends DailyActivityState {
  final AppError error;
}

abstract interface class ActivityRepository {
  Future<Result<DailyActivitySummary, AppError>> syncDailySteps({
    required String activityDate,
    required int rawSensorSteps,
  });
}

final class DailyActivityCubit extends Cubit<DailyActivityState> {
  DailyActivityCubit(this._repository) : super(const DailyActivityLoading());
  final ActivityRepository _repository;

  Future<void> syncSteps(String activityDate, int rawSensorSteps) async {
    emit(const DailyActivityLoading());
    final result = await _repository.syncDailySteps(
      activityDate: activityDate,
      rawSensorSteps: rawSensorSteps,
    );
    switch (result) {
      case Ok(value: final summary):
        emit(DailyActivityLoaded(summary));
      case Err(error: final appError):
        emit(DailyActivityFailure(appError));
    }
  }
}
```

---

## 4. Strict Negative Constraints (Mobile Bans)

1. **FORBIDDEN**: Adding `build_runner`, `freezed`, `json_serializable`, `auto_route`, `retrofit`, `injectable`, `riverpod`, `flutter_riverpod`, `get`, `hive`, `isar`, `maplibre_gl`, or `google_maps_flutter` to `pubspec.yaml`.
2. **FORBIDDEN**: Using `dynamic` anywhere in `lib/` or `test/`. Use `Object?` and Dart 3 type promotion / pattern matching (`if (value case final String s)`).
3. **FORBIDDEN**: Using the null-assertion bang operator (`!`) in `lib/` (enforced by `analysis_options.yaml` rule `avoid_non_null_assertion`).
4. **FORBIDDEN**: Calling `ScaffoldMessenger.of(context).showSnackBar(...)` directly inside widgets with raw exception text. All errors must route through `EcoErrorBannerPresenter` using `AppError.clientAction` and `AppError.uiMessageRu`.
5. **FORBIDDEN**: Leaving any `StreamSubscription`, `AnimationController`, `TextEditingController`, or `MapController` undisposed in `close()` / `dispose()`.
6. **FORBIDDEN**: Computing authoritative point balances or unlocking shop coupons on the client without recording an outbox mutation and receiving server `point_ledger` confirmation.
7. **FORBIDDEN**: Mocking `Database` (`sqflite`/`sqlite3`) or domain calculators with `mockito`/`mocktail`. Run `sqlite3` FFI tests against the real `contracts/client_sqlite_schema.sql`.
8. **FORBIDDEN**: Deviating from the `/screens/*.png` navigation/flow structure or violating the `Humanist Functional Flat` visual spec in `specs/01-product-and-ux-spec.md` (dark themes, decorative neon gradients/glows, generic Material templates, `Inter`/`lucide_icons_flutter`, email/password registration, or a separate `/auth/login` UI screen bypassing Step 3).

---

## 5. Local Verification Commands (Developer 2)

Run all checks from `/mobile/` (or run `verify_mobile_gates.py` from repo root without `../`):

```bash
# 1. Mobile Contract, Canon & Static Ban Gates (runs from /mobile/ or repo root)
uv run --with pyyaml python ../scripts/verify_mobile_gates.py

# 2. Formatting & Zero-Warning Static Analysis (dart analyze runs dart_code_linter & import_lint ^2.0.0 plugins)
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos --fatal-warnings
dart analyze --fatal-infos --fatal-warnings

# 3. Standalone Import Boundary CLI Verification
dart run import_lint

# 4. Property-Based Testing (glados) & Real SQLite 3 Schema Tests
flutter test test/pbt/ test/database/ test/widgets/ --coverage

# 5. Impeller 60fps Frame Budget Benchmark (Vector Mascot + FlutterMap Pan/Zoom)
flutter test integration_test/impeller_map_mascot_benchmark_test.dart
```
