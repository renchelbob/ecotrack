# Журнал изменений (Changelog)

Формат документа основан на [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/), проект придерживается [SemVer 2.0.0](https://semver.org/lang/ru/).

## [Unreleased]

### Added
- Полная реализация FastAPI + asyncpg + PostGIS бэкенда (`backend/`) с миграциями Alembic `0001`–`0007`, OAuth, шаговым/маршрутным трекингом, 152-ФЗ удалением аккаунта, картой РСО и магазином бонусов.
- Веб-админка `/admin` (HTTP Basic Auth) для управления партнёрами, товарами магазина, медиатекой логотипов (`shop_media`, `GET /media/{key}`, автооптимизация в `256×256` WebP) и еженедельными совместными событиями «Общий лес» с настраиваемой целью CO₂ и наградой в баллах (`0006_shop_media`, `0007_challenge_reward_points`).
- Облачный тестовый стенд `staging` на Render + Neon (`scripts/devops/Dockerfile.render`) и проверка живого `/healthz` + `/readyz` в `.github/workflows/cd.yml`.
- Продуктовая аналитика и план A/B-теста (`docs/lab8/README.md` + 6 скриншотов стенда Yandex AppMetrica, PR #11).

### Removed
- Из каталога `screens/` удалены черновики (`01..06`, `10..13`), 23 дубликата `screen_*.png`, устаревший Kotlin-файл `EcoTrackDesignTokens.kt`, а также неиспользуемые `index.html`, `css/index.html` и `screens_layout_specs.css`; оставлены 13 финальных экранов и общая панорама `wireframes.png`.

## [0.1.1] — 2026-11-23

### Fixed
- Расширена колонка `users.friend_code` с `VARCHAR(12)` до `VARCHAR(13)` в `contracts/schema.sql` для соответствия шаблону `^ECO-[A-Z0-9]{4}-[A-Z0-9]{4}$` (по согласованному `CONTRACT_RFC`).

### Added
- В `scripts/verify_postgis_smoke.sql` добавлены smoke-проверки вставки в `users`, начисления в `point_ledger`, триггеров `trg_point_ledger_sync_balance` и `trg_point_ledger_immutable`, ограничения `CHECK (points_balance >= 0)` и каскадного удаления аккаунта по 152-ФЗ.

## [0.1.0] — 2026-11-23

### Added
- Регламент командной разработки по модели Atlassian Gitflow (`docs/GIT_FLOW.md`).
- Регламент работы с конфигурациями, секретами и релизами (`docs/RELEASE_AND_CONFIG.md`).
- Пайплайн непрерывной интеграции `.github/workflows/ci.yml` (`Contracts & Config Gate`, `PostGIS 17 Schema Smoke`, `Code Quality Gates`, `Docker Runtime Build`).
- Пайплайн поставки `.github/workflows/cd.yml` (staging-сборка в GHCR + deploy-bundle, production release по тегам `v*.*.*`).
- Скрипт проверки PostGIS-инвариантов, триггеров и ограничений целостности `scripts/verify_postgis_smoke.sql`.
- Шаблон Pull Request (`.github/PULL_REQUEST_TEMPLATE.md`) и файл владельцев кода (`.github/CODEOWNERS`).

## [0.0.1] — 2026-11-19

### Added
- Инициализирован Contract-First монорепозиторий `ecotrack` (ветка `main`, коммит `9d310d7`):
  - канонические контракты `contracts/schema.sql`, `contracts/client_sqlite_schema.sql`, `contracts/openapi.yaml`, `contracts/error_catalog.json`;
  - технические спецификации `specs/01..08` и скрипт проверки паритета `scripts/verify_contracts.py`;
  - каркасы `backend/`, `mobile/`, `docker-compose.yml`, `Makefile`, `.env.example` и 23 экрана в `screens/`.
