# Продуктовая аналитика EcoTrack в Yandex AppMetrica (EC-31)

## 1. Выбор платформы и 152-ФЗ

Для мобильного приложения EcoTrack выбрана **Yandex AppMetrica** вместо Google Analytics, Firebase Analytics, Amplitude и Mixpanel:

- Серверы приема и хранения телеметрии расположены в РФ, данные не передаются за границу. Это закрывает базовые требования 152-ФЗ о локализации и упрощает согласование согласия на обработку данных в онбординге.
- В аналитику отправляются только обезличенные продуктовые события без персональных данных и точных координат.
- Бесплатный тариф AppMetrica покрывает потребности MVP: потоковую приемку событий, сегментацию, воронки, когорты и пользовательские дашборды без лимита на число настроенных событий.
- Взаимодействие с AppMetrica SDK на клиенте идет через переменную окружения `APPMETRICA_API_KEY`. Ключ SDK не хранится в репозитории.

## 2. Проект и доступ для команды

- **Название приложения в AppMetrica:** `EcoTrack`
- **Application ID:** `6397735` (Organization ID: `546028`, часовой пояс `(UTC+03:00) Europe/Moscow`, валюта `RUB`)
- **Дашборд ключевых метрик (`EcoTrack: Ключевые метрики`):**
  `https://appmetrica.yandex.ru/dashboard?dashboardId=f9ba0354-1363-42de-991c-9686b5315c91&appId=6397735&orgId=546028`
- **Отчет по событиям:**
  `https://appmetrica.yandex.ru/statistic?appId=6397735&orgId=546028&reportId=events&period=week`
- **Воронки конверсии:**
  `https://appmetrica.yandex.ru/apps/reports/funnels?appId=6397735&orgId=546028&period=week`

В Yandex AppMetrica нет анонимной публичной ссылки на дашборд. Доступ с правами `Только чтение` выдается по Яндекс-почте в разделе `Настройки -> Управление доступом` (`https://appmetrica.yandex.ru/application/edit?type=grants&appId=6397735&orgId=546028`). Гостевой доступ на чтение выдан аналитику (`kristinaza9idullina@yandex.ru`) и открывается для любого участника команды или проверяющего по запросу.

![Управление доступом в Yandex AppMetrica](screenshots/06_access_settings.png)

## 3. Модель приватности событий

Чтобы телеметрия не содержала персональных данных (152-ФЗ), действуют ограничения на состав полей:

1. **Никаких ПДн:** запрещено передавать ФИО, email, номер телефона, никнейм, ссылки на аватар, OAuth-токены, тексты QR-кодов и промокодов.
2. **Никаких точных геокоординат:** в события не попадают `latitude`, `longitude`, точность GPS и адреса маршрутов.
3. **Укрупненные бакеты и перечисления:** количество шагов и оценка экономии CO2 передаются бакетами (`0_2k`, `2k_5k`, `5k_10k`, `10k_plus`; `0_100`, `100_300`, `300_plus`), а режимы транспорта, типы наград и репортов РСО строго по схемам `contracts/openapi.yaml`.
4. **Обезличенный идентификатор профиля:** для склейки воронок используется суррогатный UUID-профиля без связи с учетными записями соцсетей.

## 4. Таксономия событий

Ниже приведена схема из 16 продуктовых событий, синхронизированная с экранами `screens/`, `specs/01-product-and-ux-spec.md` и `contracts/openapi.yaml`. После финализации матрицы событий аналитиком набор параметров уточняется без изменения клиентской модели приватности.

| # | Событие | Экран | Допустимые параметры (без ПДн) | Назначение |
|---|---------|-------|---------------------------------|------------|
| 1 | `onboarding_started` | `07_Onboarding` | `source`: `qr_coffee` \| `telegram` \| `organic` | Точка входа нового пользователя |
| 2 | `onboarding_step_viewed` | `07_Onboarding` .. `09_Onboarding` | `step`: `1` \| `2` \| `3` | Просмотр шагов онбординга |
| 3 | `consent_152fz_accepted` | `09_Onboarding` | `policy_version`: `2026-11`, `gps_enabled`: bool | Принятие политики 152-ФЗ |
| 4 | `auth_oauth_completed` | `09_Onboarding` | `provider`: `yandex` \| `vk` \| `google` | Завершение OAuth на 3 экране онбординга |
| 5 | `sensor_permission_granted` | `08_Onboarding` | `sensor_type`: `pedometer` \| `health_connect`, `gps_opt_in`: bool | Выдача доступа к шагомеру и геолокации |
| 6 | `home_viewed` | `14_Main` | `mascot_stage`: `0..4`, `has_active_streak`: bool | Открытие главного экрана с маскотом |
| 7 | `steps_synced` | `14_Main` | `steps_bucket`, `co2_grams_bucket`, `offline_replay`: bool | Синхронизация бакета шагов и CO2 |
| 8 | `route_transport_annotated` | `15_Calc` | `transport_mode`: `bus` \| `metro` \| `tram` \| `personal_car` \| `car_compact` \| `car_sedan` \| `car_suv` \| `car_ev`, `day_scope`: `today` \| `yesterday` | Разметка способа передвижения по `TransportModeCode` |
| 9 | `stats_viewed` | `16_Stats` .. `18_Stats` | `period`: `days` \| `weeks` \| `months` | Просмотр статистики CO2, рейтинга друзей и челленджа «Общий лес» |
| 10 | `rso_map_opened` | `15_Calc` (РСО) | `fraction_filter`: `all` \| `plastic` \| `glass` \| `paper` \| `metal` \| `tetra_pak` \| `batteries` \| `electronics` \| `clothes` \| `hazardous` \| `caps` \| `mixed_recyclables` \| `general_bin` | Открытие карты пунктов РСО с фильтром по фракциям |
| 11 | `rso_point_verified` | `15_Calc` (РСО) | `report_type`: `confirm_working` \| `overflowing` \| `missing_bin` \| `wrong_fractions`, `fraction` | Верификация и отправка отчета по пункту РСО |
| 12 | `shop_catalog_viewed` | `20_Shop` | `category`: `all` \| `virtual_bonuses` \| `mascot_wardrobe` \| `food_drinks` \| `home_goods` \| `micromobility` | Открытие витрины наград (6 чипов категорий) |
| 13 | `shop_cart_added` | `20_Shop` .. `21_Shop` | `item_type`: `partner_coupon` \| `partner_qr` \| `virtual_streak_freeze` \| `virtual_eco_donation` \| `mascot_accessory`, `points_cost` | Добавление награды в корзину |
| 14 | `shop_order_completed` | `21_Shop` | `item_type`: `partner_coupon` \| `partner_qr` \| `virtual_streak_freeze` \| `virtual_eco_donation` \| `mascot_accessory`, `points_spent`, `items_count` | Оформление обмена эко-баллов |
| 15 | `coupon_qr_opened` | `22_Shop` .. `23_Shop` | `delivery_type`: `qr` \| `promo`, `offline_cached`: bool | Предъявление купона на кассе или в офлайне |
| 16 | `friend_nudge_sent` | `19_Profile` | `channel`: `push` | Социальный пинг друзей из профиля |

## 5. Тестовый поток событий

Чтобы графики и воронки в AppMetrica показывали распределенную аудиторию, собран временный Android-сидер на официальном SDK `io.appmetrica.analytics:analytics:7.2.0` с независимыми `applicationId` (`.u02`..`.u15` поверх базовой сборки). Это позволило получить отдельные `device_id` на каждом профиле и смоделировать отвалы на шагах воронок.

На недельном срезе с 29 ноября по 5 декабря в отчете `События` зафиксированы все 16 типов событий: 154 события от 10 пользователей в таблице событий (`8` пользователей в агрегированном виджете `Пользователи`, среднее `2,50` сессии на пользователя). После прогона эмулятор остановлен, временный код сидера в репозиторий не добавлялся.

![Живой поток событий в отчете AppMetrica](screenshots/02_events.png)

## 6. Настроенные воронки конверсии и дашборд

В AppMetrica настроены 3 продуктовые воронки (атрибуция `Из одной сессии`, расчет `По пользователям`, события между шагами разрешены):

1. **`1. Онбординг и активация (152-ФЗ)`**:
   `onboarding_started` -> `consent_152fz_accepted` -> `auth_oauth_completed` -> `sensor_permission_granted` -> `steps_synced`.
   Итоговая конверсия на срезе: `55,56 %` (`9 -> 8 -> 6 -> 6 -> 5`).

![Воронка 1: Онбординг и активация (152-ФЗ)](screenshots/03_funnel_onboarding.png)

2. **`2. Магазин и получение купона`**:
   `home_viewed` -> `shop_catalog_viewed` -> `shop_cart_added` -> `shop_order_completed` -> `coupon_qr_opened` (Aha-момент обмена эко-баллов на награду).
   Итоговая конверсия на срезе: `50 %` (`6 -> 4 -> 4 -> 4 -> 3`).

![Воронка 2: Магазин и получение купона](screenshots/04_funnel_shop.png)

3. **`3. Статистика и карта РСО`**:
   `home_viewed` -> `stats_viewed` -> `rso_map_opened` -> `rso_point_verified`.
   Итоговая конверсия на срезе: `33,33 %` (`6 -> 4 -> 4 -> 2`).

![Воронка 3: Статистика и карта РСО](screenshots/05_funnel_rso.png)

В пользовательском workspace **`EcoTrack: Ключевые метрики`** за период `Неделя` выведены все 7 виджетов: 3 воронки конверсии (`1. Онбординг и активация (152-ФЗ)`, `2. Магазин и получение купона`, `3. Статистика и карта РСО`), `Retention`, график топ-5 событий (`Топ событий EcoTrack (без ПДн)`), `Сессий на пользователя` и `Пользователи`.

![Дашборд EcoTrack: Ключевые метрики](screenshots/01_dashboard.png)
