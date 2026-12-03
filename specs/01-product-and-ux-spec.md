# 01 — Product & UX Specification (`EcoTrack`)

> **Target Audience**: Developer 2 (Flutter Client) & Mobile AI Coding Agents
> **Governing Contracts**: `contracts/openapi.yaml`, `contracts/client_sqlite_schema.sql`, `contracts/error_catalog.json`
> **UI Language**: Russian (`ru_RU`) for all user-facing strings; English for all code identifiers, routes, and state classes.

---

## 1. Design System & Visual Tokens

### 1.0 Structural Reference Canon (`/screens/`) & Visual System Override
The `/screens/` directory is the **Locked Structural & Navigation Reference Canon** for screen flows, information architecture, 5-tab navigation shell, and Gate 1 verification. Every mobile developer and AI agent MUST inspect the matching PNG(s) below for layout hierarchy and screen scope before editing UI code.

> **Visual System Upgrade (`Humanist Functional Flat`)**: The static PNG wireframes in `/screens/` were originally drafted in monochrome grayscale. Production Flutter UI **MUST implement Sections 1.1–1.4 below** (**Humanist Functional Flat**: 85–90% warm neutral surfaces, crisp `Onest` typography, `1 dp` hairline dividers, `phosphor_flutter` iconography, smooth motion, and two-layer progressive greening `EcoStage 0..4` + `dailyProgress`), **superseding** the monochrome `#D9D9D9` / `1.5 dp #B0B0B0` wireframe styling, `Inter` font, `lucide_icons_flutter` icons, and 3-color pastel equivalents shown in the static mockups.

| Reference PNG (`/screens/`) | Target Route / Scope | Notes & Allowed Product Deltas |
| :--- | :--- | :--- |
| `screens/wireframes.png` | Overall navigation & 5-tab flow map | Master 24-frame structural panorama (`#01..#23`) |
| `screens/07_Onboarding_Compact_01_Приветствие.png` | `/onboarding` Step 1 | Welcome screen, line-art fox mascot, left-aligned benefits card on `#FFFFFF`, high-contrast `"Далее"` CTA (no `>`) |
| `screens/08_Onboarding_Compact_07_Препермишен_шагомера.png` | `/onboarding` Step 2 | Left-aligned copy, grouped `#FFFFFF` step sensor & optional GPS section (no `(80% × 0.7)` formula text) |
| `screens/09_Onboarding_Compact_08_Подарки_и_152ФЗ.png` | `/onboarding` Step 3 + **In-Place OAuth 2.1 + PKCE Sign-In/Sign-Up** | 3 OAuth buttons (`Яндекс ID`, `VK ID`, `Google` — no `(Лаб. режим)` label in UI) replace `"Начать >"` directly in-place; 152-FZ checkbox MUST default unchecked (`false`); render clean Russian (`"зверёк"`, `"партнёров"`, fixing Figma typos `"зверек"`, `"партеров"`) |
| `screens/14_Main_Compact_16_Главная_Маскот_ФИНАЛ.png` | `/home` (Tab 3) | Top balance/streak/avatar, two-layer greening hero stage with fox mascot, 2 collapsible `#FFFFFF` Today cards, primary map CTA |
| `screens/15_Calc_Compact_17_Калькулятор_поездок_ФИНАЛ.png` | `/map?mode=routes` (Tab 2 Route/CO₂ Calculator & Transport Annotation) | Unified segmented toggle (`Мои маршруты \| Пункты РСО`), contrast chips without `✓`, transport-colored segments |
| `screens/16_Stats_Compact_05_Статистика_обзор_ФИНАЛ.png` | `/stats` (Tab 1 Overview) | 7-day `EcoStage` chart, Activity History preview, 3 neutral `#FFFFFF` Eco-Equivalents tiles with `phosphor_flutter` icons |
| `screens/17_Stats_Compact_26_График_выбросов_и_доли_ФИНАЛ.png` | `/stats/emissions` | Unified segmented control (`Дни \| Недели \| Месяцы`), `EcoStage` bar chart, transport-colored donut chart |
| `screens/18_Stats_Compact_24_История_активности_список_ФИНАЛ.png` | `/stats/history` | Segmented period switcher (`Дни` via history items; `Недели`/`Месяцы` via server `emissions.buckets`), `#FFFFFF` grouped list |
| `screens/19_Profile_Compact_18_Профиль_и_настройки_152ФЗ_ФИНАЛ.png` | `/profile` (Tab 5 + 152-FZ Settings) | Profile card, 4-icon rewards strip, single grouped `#FFFFFF` Friends/Vehicle/RSO section, 152-FZ controls |
| `screens/20_Shop_Compact_19_Витрина_промокодов_ФИНАЛ.png` | `/shop` (Tab 4 Catalog) | Balance, search, QR/Promo buttons, horizontal category chips, 2-column `#FFFFFF` ticket grid (no fictional disclaimer banner in UI; field preserved in DTO) |
| `screens/21_Shop_Compact_20_Корзина_заказов_ФИНАЛ.png` | `/shop/cart` | Grouped `#FFFFFF` line items with stepper, sticky bottom summary bar, checkout CTA |
| `screens/22_Shop_Compact_21_Заказы_QR_коды_ФИНАЛ.png` | `/shop/orders/qr` | Ticket-style QR coupon cards with partner & expiry date, centered blurred QR dialog with auto-brightness |
| `screens/23_Shop_Compact_22_Заказы_буквенный_промокод_ФИНАЛ.png` | `/shop/orders/promo` | Ticket-style promo cards with single-line non-wrapping monospace code + copy via `EcoTopBannerOverlay` |

> **Typo & Legal Hygiene Override**: Figma wireframe copy on `screens/09_Onboarding_Compact_08_Подарки_и_152ФЗ.png` contains minor typos (`"партеров"`, `"зверек"`). Production Flutter UI MUST render clean Russian (`"партнёров"`, `"зверёк"`), and the 152-FZ consent checkbox MUST default to unchecked (`false`) despite being checked in the static Figma mockup.

### 1.1 Humanist Functional Flat Palette & Two-Layer Progressive Greening (`EcoStage 0..4`)
EcoTrack uses a light-only **Humanist Functional Flat** visual system: 85–90% warm mineral neutral surfaces, `1 dp` hairline structural dividers, zero decorative drop shadows on static cards, and progressive green accents tied to the user's real environmental impact. Dark mode (`Brightness.dark`) and decorative gradients/glows remain strictly forbidden.

#### Base Neutral & Semantic Status Tokens (`EcoColors`)
| Token Role | Hex Value | Usage |
| :--- | :--- | :--- |
| `canvas` | `#F7F6F2` | `Scaffold.backgroundColor` across all screens (replaces sterile `#FFFFFF` canvas) |
| `surfacePrimary` | `#FFFFFF` | Cards, grouped list sections, modals, dialogs, bottom nav bar |
| `surfaceMuted` | `#EFEDE6` | Text fields, segmented control tracks, progress tracks, steppers, shimmer base |
| `surfacePlaceholder` | `#F3F1EA` | Media/logo containers inside shop & order ticket cards |
| `borderHairline` | `#E3E0D7` | `1 dp` internal list dividers, inactive chip borders, nav bar top rule, dashed ticket perforations |
| `inkPrimary` | `#161A17` | Primary typography, inverted active pills/buttons, active segmented capsule (AA/AAA contrast) |
| `inkSecondary` | `#5F6660` | Subtitles, captions, metadata, inactive tab labels (`>= 4.5:1` WCAG AA) |
| `inkTertiary` | `#8A918B` | Hints, timestamps, inactive/archived badges |
| `error` / `errorTint` | `#C83E37` / `#FCECEB` | Validation errors, error banners, destructive actions (account/vehicle deletion) |
| `warning` / `warningTint` | `#B87314` / `#FDF3E3` | Warnings, unverified RSO markers, EV/bike transport accent |
| `info` / `infoTint` | `#2B6CB0` / `#EAF2FA` | Informational states, bus transport category accent |

#### Layer 1 — Global Lifetime Greening (`EcoStage 0..4` by Cumulative CO₂ Saved)
Drives charts, progress bars, active bottom nav center button, active switches, and status badges:

| Stage | Lifetime CO₂ Saved | Russian Title | `primary` (AA with `#FFFFFF`) | `softTint` | `chartFill` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Stage 0` | `0 – 1,9 кг` | Старт | `#4F6D5A` | `#EDF2EE` | `#648270` |
| `Stage 1` | `2 – 9,9 кг` | Росток | `#357A52` | `#E6F2EA` | `#499468` |
| `Stage 2` | `10 – 24,9 кг` | Луг | `#227D49` | `#E0F2E6` | `#349B5F` |
| `Stage 3` | `25 – 49,9 кг` | Лес | `#157A3E` | `#D8F0E1` | `#259B54` |
| `Stage 4` | `50+ кг` | Хранитель | `#0E6B38` | `#D2EEDF` | `#28A75A` |

#### Layer 2 — Daily Greening (`dailyProgress: 0.0..1.0+`) & Transport Palette
- **Daily Layer**: Smoothly saturates the Home hero stage backdrop and today's bar in Stats from muted neutral toward `stage.softTint` / `stage.primary` as `total_co2_saved_grams / daily_co2_goal_grams` progresses from `0.0` to `1.0+`.
- **Transport Replacement Donut & Route Segment Palette**: Walking / active eco-impact uses `stage.primary`, Bus uses `#2B6CB0`, Tram / Metro uses `#5F6660`, EV / Bike uses `#B87314`, and personal/average car replacement uses a distinct contrast tone (`#C83E37` or `#161A17`) so adjacent sectors never merge into flat gray.

### 1.2 Typography Scale (`EcoTypography`) & Russian Data Formatting
Font family: locally bundled **`Onest`** (`mobile/assets/fonts/`, weights `400`, `500`, `600`, `700`; acceptable local alternatives: `Golos Text` or `Manrope`). `Inter` and fallback `Roboto` are removed. Tabular numerals (`FontFeature.tabularFigures()`) MUST be enabled on all numeric readouts (steps, CO₂, points, prices, percentages, codes, timers).

| Style Token | Size (`sp`) | Weight | Line Height | Tracking | Usage |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `displayHero` | `30` | `w700` | `36` | `-0.02em` | Home screen primary metric, Drilldown hero total |
| `headline` | `22` | `w700` | `28` | `-0.015em` | Screen titles, onboarding headlines, modal titles |
| `sectionTitle` | `17` | `w600` | `22` | `-0.01em` | Section headers, card titles, sheet headers |
| `body` | `15` | `w400` | `21` | `0` | Primary body copy, list descriptions |
| `bodyStrong` | `15` | `w500` | `21` | `0` | List item titles, button labels, active controls |
| `caption` | `13` | `w400` | `18` | `0` | Subtitles, metadata, timestamps, hints |
| `micro` | `11` | `w600` | `14` | `+0.01em` | Partner overlines, compact badges, chart axis labels |

#### Unified Russian Formatters (`core/utils/`)
- **Thousands separator**: Non-breaking space `\u00A0` (`53\u00A0610 шагов`, `18\u00A0450 г CO₂`, `2\u00A0244 заряда`) so numbers and units (`293\u00A0г`) never break across lines.
- **Decimal separator**: Comma (`5,8 км`, `0,92`, `8,2`, `78,4 / 100 кг CO₂`).
- **Dates**: Human Russian dates (`Сегодня`, `Вчера`, `3 дек`, `27 ноя – 3 дек`) — never raw ISO strings (`2026-12-03`) in UI copy.
- **No wrapping defects**: Prevent `AppBar` title ellipsis clipping and mid-word button breaks (`Сканирова / ть QR`).

### 1.3 Layout Grid, Components, Iconography, Motion & Accessibility
- **Base Spacing Grid**: Multiples of `4 dp` (`4`, `8`, `12`, `16`, `20`, `24`, `32`). Horizontal screen padding is `16 dp`.
- **Anti-Carditis & Grouped Sections**:
  - Zero nested cards ("card inside card") and zero drop shadows on static surfaces.
  - Lists in Settings, Activity History, Point Ledger, Friends, Wardrobe, and Cart are grouped inside single `#FFFFFF` containers (`BorderRadius.circular(16)`, no outer border or shadow) separated by `1 dp #E3E0D7` internal dividers (`indent: 16`).
  - Bottom sheets use `24–28 dp` top corner radii on `#FFFFFF`.
- **Unified Iconography (`phosphor_flutter`) & Eco-Point Glyph**:
  - Use `phosphor_flutter` exclusively (`Regular` for lists and inactive elements, `Fill` for active navigation tabs and focal accents). Remove `lucide_icons_flutter` and residual Material `Icons.*` calls.
  - Never render system emojis (`👑`), decorative sparkle icons (`sparkles`), text arrows (`>`, `→`), or Unicode stars (`★` / `☆`).
  - Use a single custom vector eco-point glyph positioned strictly to the right of the formatted amount (`1\u00A0850` + glyph).
- **Unified Segmented Control & Filter Chips**:
  - All mutually exclusive toggles (`Мои маршруты | Пункты РСО`, `Дни | Недели | Месяцы`, `Достижения | Гардероб`, `QR-купоны | Промокоды`, `Эта неделя | Всё время`) use one shared segmented control component: `#EFEDE6` track (`radius 12 dp`, `padding 4 dp`, `height 42 dp`), inverted `#161A17` active capsule with `#FFFFFF` (`w600`) text, `#5F6660` (`w500`) inactive text, smooth sliding transition, and `Semantics(selected: ..., button: true)`.
  - All `ChoiceChip` / `FilterChip` widgets MUST set `showCheckmark: false`. Active chips use high-contrast `#161A17` (or `stage.primary`) fill with `#FFFFFF` text; inactive chips use `#FFFFFF` fill with `1 dp #E3E0D7` border.
  - Chip rows with more than 3 options (GPS intervals, shop categories, RSO fractions) scroll horizontally on a single line without wrapping orphan items.
- **Centered QR Modal (Friends & QR Coupons)**:
  - Render as a centered dialog (`maxWidth: 340 dp`, `#FFFFFF`, `radius 24 dp`, `padding 24 dp`) over a dimmed blurred backdrop (`#161A17` ~53% opacity + `sigma 16` blur), dismissible via backdrop tap or top-right `X` (`48x48 dp`), with no bulky bottom `"Закрыть"` button.
  - Maintain a white quiet zone `>= 16 dp` around the `200–220 dp` QR matrix, support tap-to-copy on the text code (confirmed via `EcoTopBannerOverlay`), and automatically boost screen brightness via `screen_brightness` with guaranteed restoration in `dispose()` (wrapped in `unawaited(...)`).
- **Smooth Motion & Shimmer Skeletons**:
  - `EcoTopBannerHost` MUST animate entry (fade-in + soft downward slide ~200–250 ms) and exit (fade-out + slide-up) cleanly on timer expiry or manual dismiss.
  - Screen/tab transitions, loading-to-content swaps, segmented switches, and modal appearances use crisp, restrained animations (`180–260 ms`, `easeOutCubic`, leveraging `animations` package or implicit transitions) while respecting `MediaQuery.disableAnimations`.
  - Loading states display neutral shimmer skeletons (`#EFEDE6` -> `#F7F6F2`) across Stats charts/history, Friends, Profile/Rewards, Shop catalog, and Map route loading.
- **Touch Targets & Accessibility (`a11y`)**:
  - Every interactive button, icon, chip, map pin, and checkbox MUST have a minimum hit-test box of `48x48 dp`.
  - Text contrast `>= 4.5:1` (WCAG AA) and non-text UI graphics (icons, slider tracks, badges) `>= 3:1`.
  - Apply `Semantics(liveRegion: true)` to `EcoTopBanner` and map loading overlays, descriptive `Semantics` labels to the balance pill, map segment handles `A`/`B`, location marker, and `RangeSlider`/`Slider` (`semanticFormatterCallback`), and `Semantics(scopesRoute: true, explicitChildNodes: true)` to in-stack map overlays like `WastePointDetailSheet`.

### 1.4 Deterministic Error Presentation (`contracts/error_catalog.json`)
Raw `SnackBar` calls with ad-hoc text are **STRICTLY FORBIDDEN**. Every error returned by `ApiClient` or local storage is an `AppError` resolved from `contracts/error_catalog.json` and handled deterministically by `EcoErrorBannerPresenter` according to `client_action`:

| `client_action` | UI Behavior in Flutter Client |
| :--- | :--- |
| `none` | Silent log only; no UI interruption. |
| `refresh_token` | Handled transparently by `AuthRefreshInterceptor` (single-flight lock on `/api/v1/auth/refresh`). |
| `force_logout` | Clears secure storage tokens, resets SQLite user session, navigates to `/onboarding?step=3` (`/auth/login` redirects to `/onboarding?step=3`) and shows animated top banner with `ui_message_ru`. |
| `show_inline` | Renders `ui_message_ru` directly beneath the offending form input or segment selector in `13 sp` medium `#C83E37` with a `phosphor_flutter` warning icon. |
| `show_banner` | Displays a single top non-stacking animated floating banner (`EcoTopBanner`, `Semantics(liveRegion: true)`) with `ui_message_ru` for `4000 ms` (replaces any existing banner; also used for non-error confirmations like `"Скопировано"`). |
| `queue_retry` | Enqueues payload into SQLite `offline_mutation_outbox` and shows subtle top pill: `"Сохранено офлайн · Синхронизируем при появлении сети"`. |
| `open_phone_modal` | Opens non-dismissible `GoogleFormalPhoneModal` over current route. |
| `open_consent_screen` | Opens `Fz152ConsentResolutionModal` allowing user to re-grant 152-FZ consent or proceed to account deletion. |

---

## 2. Onboarding & Authentication Flow

### 2.1 3-Step Onboarding Carousel (`/onboarding`)
Shown on first launch when no active session exists. Contains a top-right `"Пропустить"` button (`>= 48x48 dp` tap area) on Steps 1–2 (jumps directly to Step 3, because Step 3 contains the mandatory 152-FZ checkbox).

1. **Step 1 — Value Proposition & Mascot**:
   - **Illustration**: `FoxMascotWidget` in `happy` state on the `#F7F6F2` canvas with `Stage 0` accent (`#4F6D5A` / `#EDF2EE`), with no radial grey blur blob behind the mascot.
   - **Title**: `"Шагайте по городу — копите эко-вклад"`
   - **Benefits List**: Left-aligned `#FFFFFF` section with `phosphor_flutter` icons and concise Russian items (e.g. `"Сокращайте углеродный след"`, `"Закрепляйте экопривычки"`, `"Получайте бонусы от партнёров"`).
   - **Primary Button**: High-contrast `"Далее"` (`#161A17` or `#4F6D5A` fill, `#FFFFFF` text, no `>` arrow).
2. **Step 2 — Hardware Step Sensors & Optional Interval GPS**:
   - **Illustration**: Clean vector schematic of pedometer + map polyline without grey bottom-panel overlap over the mascot/illustration zone.
   - **Title & Intro (left-aligned, concise 2 sentences)**: `"Точный учёт без ручного ввода"` — `"Шаги считываются автоматически с датчиков смартфона. Включите GPS, чтобы отмечать заменённый транспорт на карте с максимальной точностью."`
   - **Action Toggles (single grouped `#FFFFFF` section with `1 dp #E3E0D7` divider)**:
     - Row 1: `"Доступ к датчику шагов"` (subtitle `"Нужен для автоматического начисления эко-баллов"`, no `★`) — action button `"Запросить доступ"`.
     - Row 2: `"Фоновая запись маршрута GPS (опционально)"` — switch default `OFF` (active color `stage.primary`), caption `"Без GPS эковклад рассчитывается по базовому профилю пеших прогулок"` (no internal `80% × 0.7` formula leak).
   - **Primary Button**: `"Далее"` (no `>`).
3. **Step 3 — Mascot `%` Gift, Mandatory 152-FZ Consent & In-Place OAuth (`screens/09_Onboarding_Compact_08_Подарки_и_152ФЗ.png`)**:
   - **Illustration**: `FoxMascotWidget` holding a gift box labeled `"%"` on `#F7F6F2` with a clean `Stage 0` pill (`"+100 за старт"` + eco-point glyph, no heavy background wave or thick wireframe borders).
   - **Title**: `"Забота о природе приносит пользу и подарки"`
   - **Body (clean Russian, correcting Figma wireframe typos `"зверек"` / `"партеров"`)**:
     - Grouped `#FFFFFF` block: `"Виртуальный зверёк растёт и развивается вместе с вашими успехами"` and `"Обменивайте накопленные баллы на скидки и промокоды от наших партнёров"`.
   - **Mandatory 152-FZ Checkbox (`48x48 dp` tap area, MUST default to unchecked `false`)**:
     - Clean label with clickable policy link inline (no redundant `(i)` icon or thick border frame): `"Я принимаю Политику конфиденциальности и даю согласие на обработку персональных данных (включая показатели активности и геопозицию) согласно 152-ФЗ РФ."` (tapping the link opens the modal sheet with full policy version `"1.0.0-2026"`).
   - **In-Place OAuth CTA Replacement**: Directly on Step 3, the bottom wireframe CTA `"Начать >"` is **replaced in-place** by the vertical stack of 3 OAuth 2.1 + PKCE sign-in / registration buttons (`"Войти через Яндекс ID"`, `"Войти через VK ID"`, `"Войти через Google"`). All 3 OAuth buttons stay disabled until the mandatory 152-FZ consent checkbox is checked (`true`).

### 2.2 In-Place OAuth 2.1 + PKCE Sign-In & Registration (`/onboarding?step=3`)
There is **NO separate email/password login or registration screen** and **NO separate `/auth/login` UI screen** — OAuth 2.1 + PKCE handles both new-user sign-up and returning-user sign-in via `POST /api/v1/auth/oauth/exchange`. Returning signed-out users navigate straight to `/onboarding?step=3` (`/auth/login` aliases and redirects to `/onboarding?step=3`).

- **Placement**: Rendered directly in the bottom CTA slot of Step 3, replacing `"Начать >"`.
- **Gate**: All 3 provider buttons remain disabled (muted fill & text) until the mandatory 152-FZ consent checkbox (`default: false`) is checked.
- **Provider Buttons (vertical stack, `52–56 dp` height each, full width, unified visual hierarchy with provider logos)**:
  1. **Яндекс ID**: `"Войти через Яндекс ID"`
  2. **VK ID**: `"Войти через VK ID"`
  3. **Google**: `"Войти через Google"` (no `(Лаб. режим)` label in UI; must look visually active and equal in hierarchy when enabled, not grayed out)
- **Android Google OAuth & Firebase/FCM Readiness**:
  - Google Android OAuth requires a reversed client ID redirect scheme (`com.googleusercontent.apps.<CLIENT_ID_PREFIX>:/oauth2redirect`) or verified App Link configured via `manifestPlaceholders` / `--dart-define` (never hardcoded), while keeping `android:scheme="ecotrack"` in `AndroidManifest.xml` for Gate 7 / Yandex / VK.
  - Firebase Google Services Gradle plugin must be applied conditionally when `mobile/android/app/google-services.json` is present (`google-services.json` is gitignored and never committed), and FCM `onBackgroundMessage` must be registered alongside foreground handling.

### 2.3 Google OAuth DTO Parity & Formal Phone Modal
When the user selects **Google** (`provider = "google"`):
1. **OpenAPI DTO Parity**: Fields `is_foreign_provider_lab_mode` and `lab_mode_warning_banner` remain preserved in Dart DTOs and SQLite schema for OpenAPI parity, but persistent warning banners are **not** shown in production UI copy.
2. **Post-Google Formal Phone Number Modal (`GoogleFormalPhoneModal`)**:
   - Automatically presented as a non-dismissible modal whenever `user.requires_formal_phone == true` (or on `GOOGLE_FORMAL_PHONE_REQUIRED` error).
   - **Title**: `"Укажите контактный телефон"`
   - **Body**: `"Для завершения авторизации через Google укажите контактный номер телефона."`
   - **Input Field**: Masked input `+7 (___) ___-__-__` (normalizes to E.164 `+7XXXXXXXXXX`, validated against `^\+[1-9][0-9]{7,14}$`).
   - **Primary CTA**: `"Сохранить и продолжить"` -> calls `POST /api/v1/auth/google-phone` with `Idempotency-Key`.

---

## 3. 5-Tab Navigation Shell (`FloatingBottomNavBar`)

The application shell uses `StatefulShellRoute.indexedStack` in `go_router ^15.x+` with **strictly 5 tabs**. Adding a 6th tab is prohibited.

- **Container**: Clean `#FFFFFF` bottom bar with a `1 dp #E3E0D7` top hairline border (no `#D9D9D9` pill capsule, no drop shadow, no double wireframe ring).
- **Tab Styling**: All 5 tabs render `phosphor_flutter` icons (`Regular` inactive in `#5F6660`, `Fill` active in `#161A17` / `stage.primary`) with visible Russian labels and `Tooltip`/`Semantics` labels.

| Tab Index | Route Path | Russian Label | Icon Style | Special Styling / Behavior |
| :--- | :--- | :--- | :--- | :--- |
| **0** | `/stats` | `"Статистика"` | `phosphor_flutter` bar chart | Standard labeled tab item |
| **1** | `/map` | `"Карта"` | `phosphor_flutter` map/route | Unified Dual-Mode Map (`?mode=routes` or `?mode=rso`) |
| **2** | `/home` | `"Главная"` | `phosphor_flutter` home/mascot | **Solid `52 dp` accent circle in `stage.primary`** with `#FFFFFF` active icon |
| **3** | `/shop` | `"Магазин"` | `phosphor_flutter` bag/ticket | Standard labeled tab item |
| **4** | `/profile` | `"Профиль"` | `phosphor_flutter` user | Contains Friends, My Vehicle & RSO Map shortcut |

---

## 4. Tab 3 — Home Screen (`/home`)

### 4.1 Top Header Bar
- **Left**: High-contrast Points Balance Pill (`"{formatted_points}"` + vector eco-point glyph on the right, descriptive `Semantics` label `"Баланс: {points_balance} эко-баллов"`) — tapping opens `/ledger`.
- **Center**: Streak Counter Pill (`"{current_streak_days} дн."` with `phosphor_flutter` flame icon; if `streak_freeze_count > 0`, displays snowflake badge `"{streak_freeze_count}"`).
- **Right**: Circular User Avatar (`48x48 dp`) — tapping switches to Tab 4 (`Index 4`, `/profile`).

### 4.2 Interactive Vector Mascot (`FoxMascotWidget`) & Two-Layer Hero Stage
Occupies the upper-middle hero stage (`240 dp` height) over a backdrop tinted smoothly by `dailyProgress` toward `stage.softTint`, rendered via custom vector `CustomPainter` (`MascotVectorPainter`) wrapped in a `RepaintBoundary`:
- **Idle Breathing Animation**: Continuous `3200 ms` sine-wave chest/body vertical scale (`0.985` to `1.015`) and subtle tail sway (respects `MediaQuery.disableAnimations`).
- **Press / Hold Squinting Reaction**: On `GestureDetector.onTapDown` / `onLongPressStart`, the mascot's eyes smoothly morph into closed `> <` squinting arcs, ears flatten slightly, and a speech bubble appears (`"Щекотно! Пойдём гулять?"`). Releasing returns to the current mood state over `250 ms`.
- **3 Mood States Tied to Daily CO₂ Goal Progress ($P = \text{total\_co2\_saved\_grams} / \text{daily\_co2\_goal\_grams}$)**:
  1. **0% Progress ($P == 0$) — `sleepy`**: Curled tail, half-closed eyes, floating `"Zzz"` vector glyphs. Status caption: `"Зверёк дремлет · Начните шагать, чтобы разбудить его!"`
  2. **1% to 99% Progress ($0 < P < 1.0$) — `happy`**: Upright ears, alert eyes, steady tail wag. Status caption: `"Зверёк бодрствует · До цели дня осталось {remaining_grams} г CO₂"`
  3. **100%+ Progress ($P \ge 1.0$) — `thriving`**: Joyful arc eyes, subtle aura around body. Status caption: `"Дневная цель выполнена ({percent}%)! Зверёк гордится вами!"`
- **Equippable Vector Accessories**: Dynamically paints unlocked & equipped vector layer from `user.mascot.equipped_accessory_code` (`leaf_sprout_hat`, `knit_green_scarf`, `solar_shades`, `moss_crown`, `firefly_aura`).

### 4.3 "First Entry / Empty Day" State
When `validated_steps == 0` for today:
- Displays a clean `#FFFFFF` prompt card (`1 dp #E3E0D7` border) beneath the mascot:
  - **Title**: `"Сегодня шагов пока нет"`
  - **Body**: `"Прогуляйтесь со смартфоном в кармане. Шаги синхронизируются автоматически с датчиков устройства."`
  - **Secondary Action**: `"Обновить датчики сейчас"` (triggers immediate `StepSensorBridge.syncNow()`).

### 4.4 Stacked Expandable "Сегодня" Cards & Map CTA
Two collapsible `#FFFFFF` cards (`radius 16 dp`, zero shadow, `AnimatedSize`):
1. **Card 1 — `Активность сегодня`**:
   - **Collapsed Header**: `"Активность сегодня"` · `"{formatted_steps} / {formatted_goal} шагов"` · `"+{points_awarded_for_day}"` + eco-point glyph.
   - **Expanded Content**:
     - Linear progress bar (`#EFEDE6` track, `stage.primary` fill).
     - 3 metric columns: `"Дистанция: {km_ru} км"`, `"Калории: {estimated_kcal} ккал"`, `"Длина шага: {stride_length_cm} см"`.
2. **Card 2 — `Экономия CO₂ сегодня`**:
   - **Collapsed Header**: `"Экономия CO₂ сегодня"` · `"{formatted_co2} / {formatted_goal} г CO₂"`
   - **Status Badge**:
     - If `is_auto_calculated == true`: Pill `"Авторасчёт по шагам"` (`#EFEDE6` fill, `#5F6660` text — no `(80% × 0.7)` leak).
     - If `is_auto_calculated == false`: Pill `"Подтверждено по GPS"` (`stage.softTint` fill, `stage.primary` text).
   - **Expanded Content**:
     - Breakdown row 1: `"По маршруту GPS: {allocated_co2_saved_grams} г ({allocated_gps_distance_m} м)"`
     - Breakdown row 2: `"Авторасчёт по остатку шагов: {auto_default_co2_saved_grams} г ({unallocated_step_distance_m} м)"`
     - **Action Button**: `"Уточнить транспорт на карте"` (with `phosphor_flutter` chevron, no text `→`, deep-links to Tab 2 `/map?mode=routes&date=today`).
3. **Primary Map CTA Button**:
   - High-contrast button `"Отметить маршрут на карте"` with `phosphor_flutter` plus/route icon (`>= 4.5:1` contrast, no low-contrast grey circles) -> navigates directly to Tab 2 (`/map?mode=routes`).

---

## 5. Tab 2 — Map & Activity (`/map`)

### 5.1 Top Segmented Mode Toggle
Pinned floating header at top of map viewport using the shared **Unified Segmented Control** (`#EFEDE6` track, `#161A17` active capsule, `Semantics(selected: ...)`, without `FittedBox` text squishing):
- Left segment: `Мои маршруты`
- Right segment: `Пункты РСО`
Switching modes preserves the current map camera center/zoom and swaps the active overlay layers and bottom sheet controls.

### 5.2 Mode A: `Мои маршруты` (Route Tracking & Transport Annotation)
1. **Sub-Header Controls**:
   - **Date Selector Chips**: `Сегодня` | `Вчера` (`showCheckmark: false`, high-contrast active inversion; enforces the 48-hour server edit window; older dates are viewed read-only via Stats History).
   - **GPS Status Badge (right-aligned, `48 dp` tap area)**:
     - When `is_gps_tracking_enabled == true`: `"GPS ({gps_interval_seconds} с)"` with active green dot — tapping opens quick interval sheet (`5 с`, `15 с`, `30 с`, `60 с`).
     - When `is_gps_tracking_enabled == false`: `"GPS выкл."` — tapping triggers permission & enables tracking.
2. **Route Polyline & Segment Visual Encoding**:
   - **Unallocated Walking (`motion_class == walking`, not yet annotated)**: Dashed `#161A17` line (`4 dp` stroke) with accessible tappable start/end waypoint handles (`A`/`B` with explicit `Semantics` labels).
   - **Annotated Walking (`route_segment_allocations`)**: Solid `6 dp` line colored by the transport palette (`#2B6CB0` bus, `#5F6660` tram/metro, `#B87314` EV/bike, `stage.primary` walking) with an unambiguous saved-CO₂ badge (e.g. `"Вместо автобуса · −62 г CO₂"` with `phosphor_flutter` icon, making clear that CO₂ was *saved*, not emitted). Visually separate the segment end marker from the current geolocation dot.
   - **Indoor Pacing (`motion_class == indoor_pacing`, `delta_steps > 0, delta_d ~ 0`)**: Dotted `#8A918B` cluster marker with tooltip `"Ходьба в помещении (учтена в общем числе шагов)"`.
   - **Suspected Vehicle Ride (`motion_class == vehicle_suspected`, `delta_d >> 0, delta_steps ~ 0`)**: Thin `#8A918B` muted line; tapping shows inline banner `"Участок на транспорте (высокая скорость без шагов) не может быть отмечен как пеший."`
   - **Bottom Route Summary & Loading State**: No raw index leaks (`A #0 — B #6`) and no line breaks between number and unit (`293\u00A0г`); format cleanly (`"14 точек · 2,4 км"`, `"Экономия 293 г CO₂"`). Wrap loading text inside `Row` with `Expanded`/`Flexible` to prevent `RenderFlex overflow` and render shimmer while loading. Ensure `RangeSlider` provides `semanticFormatterCallback` and `inactiveColor` contrast `>= 3:1`.
3. **Transport Replacement Bottom Sheet (`TransportAllocationBottomSheet`)**:
   - Opens when user taps an unallocated walking segment or adjusts start/end sequence sliders (`start_seq_no` .. `end_seq_no`).
   - **Title**: `"Участок маршрута: {segment_distance_m} м ({segment_steps} шагов)"`
   - **Subtitle**: `"Укажите, вместо какого транспорта вы прошли пешком:"`
   - **Primary Transport Chips (`showCheckmark: false`)**:
     - `Автобус (82 г/км)` (`bus`)
     - `Метро (28 г/км)` (`metro`)
     - `Трамвай (35 г/км)` (`tram`)
     - `Мой авто ({user_car_g_km} г/км)` (`personal_car` — if not configured, shows subtitle `"Настроить авто"` or defaults to `192 г/км`)
     - `Авто (средний)` (expands the 4 average car presets below)
   - **Secondary Average Car Presets Row (shown when `Авто (средний)` is active)**:
     - `Компакт (145 г/км)` (`car_compact`), `Седан (192 г/км)` (`car_sedan`), `Кроссовер (255 г/км)` (`car_suv`), `Электро (58 г/км)` (`car_ev`).
   - **Real-Time Hybrid CO₂ Delta Preview Box**:
     - `"Экономия по выбранному транспорту: {exact_co2_g} г CO₂"`
     - `"Прирост к базовому авторасчёту: +{delta_co2_g} г CO₂"`
   - **Buttons**:
     - Primary: `"Сохранить участок"` -> dispatches `PUT /api/v1/activity/daily/{activity_date}/allocations` with UUIDv7 `Idempotency-Key`.
     - Secondary (if editing existing allocation): `"Удалить разметку участка"` -> dispatches `DELETE /api/v1/activity/daily/{activity_date}/allocations/{allocation_id}`.
4. **Empty State when GPS is Disabled**:
   - Clean `#FFFFFF` bottom card over map:
     - **Title**: `"Геолокация маршрутов выключена"`
     - **Body**: `"Сейчас эковклад рассчитывается автоматически по шагам. Включите запись маршрута, чтобы отмечать реальные пешие участки на карте и получать точный расчёт."`
     - **Primary Button**: `"Включить запись GPS-маршрута"`

### 5.3 Mode B: `Пункты РСО` (Recycling & Waste Map)
1. **Fraction Filter Bar (Horizontal Scroll Chips below Mode Toggle, `showCheckmark: false`)**:
   - `"Все"`, `"Пластик"` (`plastic`), `"Стекло"` (`glass`), `"Бумага"` (`paper`), `"Металл"` (`metal`), `"Тетрапак"` (`tetra_pak`), `"Батарейки"` (`batteries`), `"Электроника"` (`electronics`), `"Одежда"` (`clothes`), `"Опасные"` (`hazardous`), `"Крышечки"` (`caps`), `"Фандоматы"` (`mixed_recyclables`), `"Урны"` (`general_bin`).
2. **Map Pins, Clustering, Loading Overlay & Legal Attribution**:
   - Uses `flutter_map_marker_cluster` to group dense points into clean circular count badges (`#161A17` fill, `#FFFFFF` count).
   - Individual pins differentiate status by color without overlapping black badges on icons: `stage.primary` for verified active points, `#B87314` (`warning`) for unverified / `trust_score < 50`, and `#8A918B` (`inkTertiary`) for inactive points.
   - Loading pill uses `Semantics(liveRegion: true)`. Static map buttons (geolocation, `+ Предложить точку`) have no heavy drop shadows and maintain clear vertical margin above the bottom nav bar.
   - **Mandatory Legal Attribution Strip** anchored above bottom nav bar: `"© Участники OpenStreetMap (ODbL 1.0) · data.mos.ru · Муниципальные реестры"`.
3. **Waste Point Detail Sheet (`WastePointDetailSheet`)**:
   - When mounted in a `Stack` over the map, wrap in `Semantics(scopesRoute: true, explicitChildNodes: true)` so TalkBack/screen-reader focus cannot fall through to map markers behind it.
   - **Header**: `{title}` + Trust Badge (`"Доверие {trust_score}%"`).
   - **Freshness Subtitle**: `"Проверено {days_ago} дн. назад · Подтверждений: {confirmations_count}"` (or `"Ещё не проверялось пользователями"` if `last_verified_at == null`).
   - **Metadata Rows**: Address (`{address_text}`), Operator (`{operator_name}`), Schedule (`{opening_hours}`), Source attribution (`{attribution_text}`).
   - **Accepted Fractions**: Wrap of neutral `#EFEDE6` pills with Russian fraction names.
   - **External Navigation CTA**: `"Построить маршрут во внешнем навигаторе"` — opens chooser for `yandexmaps://maps.yandex.ru/?rtext=~{lat},{lon}&rtt=pd`, `dgis://2gis.ru/routeSearch/rsType/pedestrian/to/{lon},{lat}`, or system `geo:{lat},{lon}`.
   - **Crowdsourced Verification Section (`"Актуальна ли точка?"`)**:
     - 4 action chips (`POST /api/v1/map/waste-points/{point_id}/reports`) with `phosphor_flutter` icons:
       1. `"Работает"` (`confirm_working`, `+15` + eco-point glyph)
       2. `"Переполнен"` (`overflowing`)
       3. `"Закрыт / Нет бака"` (`missing_bin`)
       4. `"Неверные фракции"` (`wrong_fractions`)
4. **Suggest New Point Flow (`+ Предложить точку`)**:
   - Action pill `"+ Предложить точку"` in bottom-right corner of map.
   - Opens `SuggestWastePointModal` with draggable center map crosshair, title input, fraction multi-select chips, optional opening hours/comment, and `"Отправить на карту"` (`POST /api/v1/map/waste-points/suggestions`).

---

## 6. Tab 1 — Stats & Social Challenges (`/stats`)

### 6.1 Emissions 7-Day Card & Drilldown (`/stats/emissions`)
- **Overview Card on Tab 1**:
  - Header: `"Сэкономлено CO₂ за 7 дней"` · `"{formatted_grams} г"` (non-breaking space thousands separator).
  - Stacked bar chart (`fl_chart`) colored with the current `EcoStage` palette (`stage.primary` / `stage.chartFill` for GPS-allocated savings and `stage.softTint` / `#D6DBD6` for step auto-calculated baseline; today's bar reflects `dailyProgress`).
  - Tap opens `EmissionsDrilldownScreen`:
    - Unified segmented control: `Дни | Недели | Месяцы` (`GET /api/v1/stats/emissions?period=...`), Russian date range labels (`27 ноя – 3 дек`, `6 июл – 3 дек` — never ISO ranges).
    - Interactive bar chart in `EcoStage` tones (including `Stage 4` at `50+ кг`) with touch tooltip (`"{ru_date}: {formatted_g} г CO₂ ({formatted_steps} шагов)"`) and clean unbordered `"Среднее"` summary.
    - **Transport Replacement Donut Chart**: Breakdown of CO₂ saved by transport mode (`Автобус`, `Метро`, `Трамвай`, `Мой авто`, `Авто (средний)`, `Авторасчёт по шагам`) using distinct palette colors (`stage.primary`, `#2B6CB0`, `#5F6660`, `#B87314`, `#161A17`) so sectors never blend together.

### 6.2 Activity History Preview & Drilldown (`/stats/history`)
- **Overview Card**: Shows last 3 days of activity in a clean `#FFFFFF` section with a single header navigation affordance (no duplicated `>` + `"Вся история активности →"` links).
- **Drilldown Screen (`ActivityHistoryDrilldownScreen`)**:
  - Unified segmented control `Дни | Недели | Месяцы`:
    - `Дни` renders paginated daily rows from `GET /api/v1/stats/history`.
    - `Недели` and `Месяцы` render server-aggregated period buckets from `GET /api/v1/stats/emissions?period=weeks|months` (`emissions.buckets`) — never daily rows under a weekly/monthly header.
  - Grouped `#FFFFFF` list with `1 dp #E3E0D7` dividers, Russian dates (`Сегодня`, `Вчера`, `1 дек`), comma decimals (`5,8 км`), eco-point glyph, and clean calculation badges (`"Подтверждено по GPS"` vs `"Авторасчёт по шагам"` — no `80% × 0.7` formula leak).
  - Tapping Today or Yesterday opens Tab 2 `/map?mode=routes&date={activity_date}` for editing.

### 6.3 Neutral Eco-Equivalents Tiles & Consolidated Drilldown (`/stats/equivalents`)
Displays 3 unified neutral `#FFFFFF` tiles (zero 3-color pastel backgrounds) with `phosphor_flutter` icons and `EcoStage` accents (`GET /api/v1/stats/equivalents`), showing **exact server-computed metrics** (formatted with `\u00A0` and comma decimals):
1. **Forest (`Лес`)**: `"{trees_ru} дерева"` — `"Поглощают столько же CO₂ в год"`
2. **Gasoline & Car (`Бензин и Авто`)**: `"{car_km_ru} км на авто"` — `"Не сожжено {liters_ru} л топлива"`
3. **Clean Air & Energy (`Воздух и Энергия`)**: `"{charges_formatted} зарядок смартфона"` — `"Или {led_hours_formatted} ч работы LED-лампы"`

Tapping any tile opens the consolidated `EcoEquivalentsDrilldownScreen` with non-clipping `AppBar` title **`"Эко-эквивалент"`** (optionally highlighting the tapped metric row via `stage.softTint`):
- Unified segmented control: `Эта неделя | Всё время` (replacing `TabBar`).
- Top hero block in `EcoStage` tones with accurate period title (`"За эту неделю"` + Russian week range vs `"За всё время"`).
- Grouped `#FFFFFF` section listing all exact physical equivalents — including gasoline liters saved (`gasolineLitersSaved`), fuel savings (`fuelRubSaved`), forest area (`forestAreaSqm`), and clean air (`cleanAirCubicMeters`) derived from `specs/02-domain-math-and-algorithms.md`.

### 6.4 Weekly Friends CO₂ Leaderboard Card
- **Header**: `"Рейтинг друзей за неделю (CO₂)"`
- **Rows (`GET /api/v1/friends/leaderboard`)**:
  - Displays rank `#1..#N`, avatar, `display_name`, `EcoStage`-tinted horizontal progress bar proportional to the leader's `weekly_co2_saved_grams`, and formatted gram readout (`5\u00A0420 г`).
  - **Rank #1 Leader Badge**: Clean `phosphor_flutter` trophy/medal pill `"Лидер недели"` in `#FDF3E3` / `#B87314` (no `👑` emoji).
  - If a friend disabled `is_stats_visible_to_friends`, their row displays `"Статистика скрыта"`.

### 6.5 Cooperative "Shared Forest" Weekly Challenge Card
- **Header**: `"Кооперативный челлендж: «Общий лес»"`
- **Reward Badge**: Non-clipping pill `"+50"` + eco-point glyph + `" каждому за цель"`.
- **Progress Section (`GET /api/v1/challenges/shared-forest/current`)**:
  - `EcoStage` progress bar with rounded kg readout (e.g. `"78,4 / 100 кг CO₂"`).
  - Subtitle: `"Высажено виртуальных деревьев: {trees_equivalent_planted} · Ваш вклад: {my_contributed_co2_grams} г"`
  - Do **not** duplicate the top-3 friends strip already shown in the Weekly Leaderboard directly above.

---

## 7. Tab 4 — Shop & Orders (`/shop`)

### 7.1 Catalog Screen (`/shop`)
- **OpenAPI DTO Parity**: Keep `fictional_shop_banner_ru` and `is_fictional_disclaimer` in Dart models for contract parity, but do **not** render the top demo disclaimer banner in production UI.
- **Top Bar**:
  - Balance pill (`1\u00A0850` + single eco-point glyph on the right, no double stars `☆ ... ★`).
  - Search field (`"Поиск купонов и эко-товаров"` without trailing ellipsis).
  - Quick buttons `"QR-купоны"` / `"Промокоды"` (with `phosphor_flutter` icons, no text `→`) and `"Корзина ({cart_count})"`.
- **Category Filter Chips (Single-line horizontal scroll, `showCheckmark: false`)**:
  - `"Все"`, `"Виртуальные бонусы"`, `"Гардероб зверька"`, `"Еда и напитки"`, `"Товары для дома"`, `"Микромобильность"`.
- **2-Column Vertical Ticket Grid (`GET /api/v1/shop/items`)**:
  - Cards on `#FFFFFF` (`radius 16 dp`, zero shadow, aspect ratio ~`0.64`):
    - Top media zone (~46% height): `#F3F1EA` container with vector visual/logo and inverted top-left price pill (`#161A17` fill, `#FFFFFF` price + eco-point glyph). Do **not** add a Favorites heart button (not present in locked OpenAPI/SQLite contracts).
    - Middle divider: horizontal dashed perforation (`1 dp #E3E0D7`) with side semicircular notches and `10–12 dp` vertical breathing room.
    - Bottom content zone: partner/category overline (`micro`, no service disclaimer), item title (up to 2 lines with `ellipsis`, clean Russian e.g. `"Заморозка серии (+1 день)"` instead of `"стрика"`), stock line **only** for genuinely limited partner coupons (omit `"Осталось: N шт."` on virtual items & accessories), and full-width `"В корзину"` CTA (or compact `- 1 +` stepper when in cart).
  - Tapping a card opens `ShopItemDetailModal` with full description, daily limit (`"Лимит: до {max_per_user_per_day} шт. в день"`), and `"Добавить в корзину"`.

### 7.2 Full-Screen Cart (`/shop/cart`)
- **AppBar**: Back button, Title `"Корзина"`, Right trash icon with confirmation dialog before clearing the cart.
- **Line Items**: Grouped inside a single `#FFFFFF` section with `1 dp #E3E0D7` dividers, compact left thumbnail, title, partner subtitle, unit price + eco-point glyph (omit redundant `× 1 =` when quantity is `1`), and `#EFEDE6` stepper (`- 1 +`, showing trash icon at `qty == 1`, bounded by `1..max_per_user_per_day`).
- **Sticky Bottom Summary Bar (`#FFFFFF`, `1 dp #E3E0D7` top hairline, `SafeArea`)**:
  - `"Ваш баланс: {formatted_balance}"` + eco-point glyph
  - If `cart_total_points > points_balance`: Inline `#C83E37` warning `"Нехватка {formatted_deficit}"` + disabled CTA.
  - Primary CTA (single non-duplicated total): `"Оформить заказ · {formatted_total}"` + eco-point glyph -> calls `POST /api/v1/shop/orders` with UUIDv7 `Idempotency-Key` (guarded against double-tap while `isCheckingOut == true`).

### 7.3 Full-Screen Orders & Point Ledger (`/shop/orders/qr`, `/shop/orders/promo`, `/ledger`)
- **Orders AppBar & Switch**: Back button, Title `"Мои заказы"`, Unified Segmented Control `QR-купоны | Промокоды`.
- **Ticket-Style Order Cards**: Match the catalog ticket aesthetic, show partner name (resolved from catalog by `shopItemId` with safe fallback), expiration date (`expiresAt`), and calm non-clickable status badge (`stage.softTint` + `stage.primary` for `Активен`, muted for `Использован`). Include a clear empty state with CTA back to Shop.
  - **QR Orders (`OrdersQrScreen`)**: Button `"Показать QR-код"` opens the shared centered blurred QR modal (Section 1.3) with auto-brightness and tap-to-copy (no hardcoded `"Демонстрационный QR-код"` caption).
  - **Promo Orders (`OrdersPromoScreen`)**: Render `coupon_code` in a single non-wrapping `#EFEDE6` row (`maxLines: 1`, `tabularFigures`, never breaking mid-code) with tap-to-copy confirmed via `EcoTopBannerOverlay`.
- **Point Ledger (`/ledger`)**:
  - Header with current balance, filter switcher (`Все | Начисления | Списания`), grouped into `#FFFFFF` sections by Russian dates (`Сегодня`, `Вчера`, `3 дек`).
  - Filter out zero-delta rows (`pointsDelta == 0`), format negative deltas without a space after minus (`−250`), use non-breaking spaces in step counts (`7\u00A0820 шагов`), omit tautological subtitles, and color-code credits (`stage.primary`) vs debits (`#161A17`).

---

## 8. Tab 5 — Profile & Settings (`/profile`)

### 8.1 Profile Header Card
- Clean `#FFFFFF` card (no nested `#ECECEC` inside `#D9D9D9`), avatar circle (`64x64 dp`, tappable to cycle vector avatar seeds), editable `display_name`, provider badge (`Яндекс ID`, `VK ID`, or `Google`), and single-line non-wrapping copyable `friend_code` pill (copy confirmed via `EcoTopBannerOverlay`).

### 8.2 4-Icon Rewards Strip & Screen (`/profile/badges`)
- Clean `#FFFFFF` card displaying 4 preview icons (unlocked in `stage.primary`, locked in `#8A918B`, no `sparkles` icon) + `"Награды"`.
- Tapping opens `BadgesAndAccessoriesScreen` with short non-clipping `AppBar` title **`"Награды"`** and Unified Segmented Control **`Достижения | Гардероб`**:
  - **Tab 1 `Достижения`**: `#FFFFFF` cards/section with `EcoStage` progress bars, `Получено` badge (`stage.softTint` + `stage.primary`), normalized progress units without overflow (`10\u00A0000 / 10\u00A0000 шагов`, `18,45 / 50 кг CO₂`), and `+150` + eco-point glyph.
  - **Tab 2 `Гардероб`**: Live `FoxMascotWidget` preview stage + grouped `#FFFFFF` list with Russian slot names (`На шею`, `На голову`, `На глаза`, `Аура` — never raw DB keys `neck`/`head`/`eyes`/`aura`), clean hyphenation (`Вязаный эко-шарф`), clear visual distinction between primary `"Надеть"` and secondary `"Снять"` (`#EFEDE6`), and explicit unlock condition (level or shop price) instead of a dead-end `"Закрыто"` label.

### 8.3 Grouped Navigation Section: Friends, My Vehicle & Recycling Map Shortcut
Combine `"Друзья"`, `"Мой авто"`, and `"Карта пунктов РСО"` into a single grouped `#FFFFFF` section with `1 dp #E3E0D7` dividers and non-clipping subtitles:

1. **Friends (`Друзья`) -> `/profile/friends` (`FriendsScreen`)**:
   - **Top Card**: Own single-line `friend_code`, compact single-line button pair `"Мой QR"` (opens shared centered blurred QR modal from Section 1.3) and `"Сканировать"` (`maxLines: 1`, never wrapping mid-word), plus friend code input and `"Отправить заявку"`.
   - **Incoming Requests (`Входящие заявки`)**: Grouped `#FFFFFF` section with `"Принять"` button and compact `X` (`48x48 dp`) decline icon so names fit cleanly on one line.
   - **Accepted Friends (`Мои друзья`)**: Grouped `#FFFFFF` section showing avatar, `display_name`, clean Russian meta (`"11 дн. подряд · 5\u00A0420 г CO₂ за нед."` — no `"Стрик"`), fallback `"Статистика скрыта"` whenever `weeklyCo2SavedGrams == null` (never `"null г CO₂"`), compact right-aligned wake-up mascot action, and `48x48 dp` remove icon.
2. **My Vehicle (`Мой авто`) -> `/profile/vehicle` (`MyVehicleScreen`)**:
   - **Fields**:
     - Vehicle Name (`"Название авто"`, default `"Мой автомобиль"`).
     - Fuel Type (`"Тип топлива"`): single-line/clean chips (`showCheckmark: false`) with concise labels (`АИ-92`, `АИ-95`, `АИ-98`, `Дизель`, `Пропан`, `Метан`, `Гибрид`, `Электро`).
     - Consumption per 100 km slider (`0.1 – 50.0`, aligned with `VehicleCubit` domain validation, with `semanticFormatterCallback`) & numeric input (with `errorMaxLines` and dynamic unit `л / 100 км` or `кВт·ч / 100 км`, without duplicating label/value).
   - **Live Formula Readout Card**: Clean human-readable total (`"Расчётный выброс: 191 г CO₂ / км"` — omit 5-decimal `г / м` leak).
   - **Buttons**: Primary `"Сохранить автомобиль"` (`PUT /api/v1/users/me/vehicle`) and destructive `"Удалить авто"` styled with `#C83E37` / `#FCECEB` and trash icon (`DELETE /api/v1/users/me/vehicle`).
3. **Recycling Map Shortcut (`Карта пунктов РСО`)**: Navigates directly to Tab 2 (`Index 1`) with `mode = Recycling Map` (`/map?mode=rso`).

### 8.4 Sliders, GPS Preferences, Privacy & 152-FZ Legal Controls
Grouped inside clean `#FFFFFF` sections with active switches in `stage.primary`:
- **Eco-Goals Sliders (`Мои дневные цели`)**: Formatted targets (`10\u00A0000 шагов`, `1\u00A0500 г CO₂`; steps `3\u00A0000–20\u00A0000`, CO₂ `500–5\u00A0000 г`).
- **GPS Tracking Preferences (`Настройки трекинга`)**: Switch `"Записывать маршрут GPS"` + single-line non-wrapping chips `5 с`, `15 с`, `30 с`, `60 с` (`showCheckmark: false`).
- **Privacy & Notifications**:
  - Switch `"Делиться статистикой с друзьями"` (`is_stats_visible_to_friends`).
  - Switch `"Уведомления"` with subtitle `"Напоминания и пинги друзей"`.
- **152-FZ Personal Data & Account Management**:
  1. `"Политика конфиденциальности и согласия"` -> opens sheet showing policy text and timestamped entries from `GET /api/v1/users/me/consents`.
  2. `"Отозвать согласие на обработку данных"` -> opens confirmation dialog warning that step/GPS processing will pause until re-granted (`POST /api/v1/users/me/consents` with `action = "revoked"`).
  3. `"Удалить аккаунт"` (styled in `#C83E37` with trash icon, without `(ст. 21 152-ФЗ)` in the button title) -> opens 2-step destructive confirmation modal requiring user to type `"DELETE_MY_DATA_152FZ"`, calls `DELETE /api/v1/users/me`, and displays the cryptographic deletion receipt (`receipt_id`, `anonymized_user_hash`, `verification_signature`).
  4. `"Выйти из аккаунта"` -> calls `POST /api/v1/auth/logout`, fully completes local cleanup and `AuthUnauthenticated` transition before recreating session BLoCs/router.

---

## 9. Exhaustive Screen State Matrix

Every screen and modal MUST implement all 5 deterministic states below:

| Screen / Modal | Loading State | Empty State | Error State (`error_catalog.json`) | Offline State (SQLite WAL + Outbox) | Populated State |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Onboarding & In-Place OAuth (`/onboarding?step=3`)** | Spinner inside active OAuth button; other buttons disabled | N/A (static onboarding content always present) | Animated top `EcoTopBanner` (`liveRegion: true`) with `OAUTH_CODE_EXCHANGE_FAILED` or `OAUTH_PKCE_VERIFICATION_FAILED` copy | Banner `"Нет подключения к сети. Для первого входа требуется интернет."` | 3 unified OAuth buttons replacing `"Начать >"` + unchecked-by-default 152-FZ consent gate + Google formal phone modal when required |
| **Tab 3: Home Screen** | Shimmer skeleton placeholders (`#EFEDE6` -> `#F7F6F2`) for balance, streak, and 2 Today cards; mascot in idle breathing | `"Сегодня шагов пока нет"` `#FFFFFF` card when `validated_steps == 0`; mascot in `sleepy` state | Animated top banner with `ui_message_ru`; retains last known SQLite profile & step summary | Renders `local_user_profile` + `local_daily_step_summaries`; shows `"Сохранено офлайн"` pill | Formatted points + eco-point glyph, streak, two-layer greening hero stage with interactive `FoxMascotWidget`, 2 expandable `#FFFFFF` Today cards |
| **Tab 2: Map (`Мои маршруты`)** | Map tiles + overflow-safe top shimmer bar `"Загрузка маршрута за день..."` | If GPS off: `"Геолокация маршрутов выключена"` card; if 0 GPS points: `"Маршрут за день ещё не записан"` | Inline or top banner (`EDIT_WINDOW_EXPIRED`, `SEGMENT_OVERLAP_CONFLICT`, `SEGMENT_CONTAINS_VEHICLE_MOTION`) | Renders cached tiles (`flutter_map_cache`) + `local_gps_track_points` + `local_route_segment_allocations`; queues saves in outbox | Transport-colored polylines, accessible `A`/`B` handles, clear saved-CO₂ badges, `TransportAllocationBottomSheet` |
| **Tab 2: Map (`Пункты РСО`)** | Non-blocking top progress pill (`Semantics(liveRegion: true)`) `"Загрузка пунктов РСО..."` over map | Floating pill `"В этой области карты пункты РСО не найдены"` with button `"Сбросить фильтры"` | Top banner (`BBOX_AREA_TOO_LARGE_FOR_ZOOM`, `REPORT_USER_TOO_FAR_FROM_POINT`) | Queries `cached_waste_points` by lat/lon bounds; queues new reports in `pending_waste_point_reports` | Color-coded status pins, clustered count badges, horizontal fraction chips, ODbL attribution bar, focus-scoped `WastePointDetailSheet` |
| **Tab 1: Stats & Drilldowns** | Shimmer bar chart + neutral skeleton cards | Zero-height baseline bars with prompt `"Начните шагать, чтобы увидеть графики CO₂"` | Animated top banner with retry button `"Повторить загрузку"` | Renders `cached_weekly_stats_snapshot` and `cached_friends_leaderboard` with offline timestamp | 7-day `EcoStage` bar chart, segmented drilldowns (`Дни/Недели/Месяцы` using `emissions.buckets`), transport-colored donut, consolidated `Эко-эквивалент`, Leaderboard, Shared Forest |
| **Tab 4: Shop, Cart & Orders** | 2-column ticket card grid shimmer | `"По вашему запросу товары не найдены"` with button `"Показать все категории"` (and empty state on Orders) | Inline/banner on checkout (`INSUFFICIENT_POINTS_BALANCE`, `SHOP_DAILY_USER_LIMIT_EXCEEDED`, `SHOP_ITEM_OUT_OF_STOCK`) | Catalog browsing from cache; checkout button shows `"Для оформления заказа требуется подключение к серверу"` | 2-column ticket catalog, grouped `#FFFFFF` Cart with sticky footer, ticket Orders with partner & expiry, centered blurred QR modal, filtered Point Ledger |
| **Tab 5: Profile, Friends & Vehicle** | Profile header + grouped settings list shimmer | Friends list empty: `"У вас пока нет друзей. Поделитесь кодом {friend_code} или отсканируйте QR!"` | Inline validation on vehicle consumption (`INVALID_VEHICLE_CONSUMPTION`) or friend code (`FRIEND_CODE_NOT_FOUND`, `WAKEUP_NUDGE_DAILY_COOLDOWN`) | Reads `local_user_profile`, `local_user_vehicle`, `cached_badges_and_inventory`; queues settings/vehicle edits in outbox | Editable profile, `"Награды"` strip/screen, grouped Friends/Vehicle/RSO section, Friends QR/nudge with null-safe privacy copy, `0.1–50.0` Vehicle calculator, 152-FZ controls |
