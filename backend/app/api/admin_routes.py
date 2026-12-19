import hmac
import secrets
from datetime import date, timedelta
from typing import Annotated, Any
from urllib.parse import urlencode
from uuid import UUID

import asyncpg
from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import HTMLResponse, RedirectResponse
from fastapi.security import HTTPBasic, HTTPBasicCredentials

from app.api.admin_views import render_admin_page
from app.api.dependencies import AppSettings, Db
from app.application import media_service
from app.config import Settings
from app.application.auth_service import signing_key
from app.infrastructure.db.repositories import experiment_repo, social_repo

router = APIRouter(prefix="/admin", include_in_schema=False)
basic_auth = HTTPBasic(auto_error=False)
VALID_ITEM_TYPES = frozenset(
    {
        "partner_coupon",
        "partner_qr",
        "virtual_streak_freeze",
        "virtual_eco_donation",
        "mascot_accessory",
    }
)


def require_admin(
    request: Request,
    credentials: Annotated[HTTPBasicCredentials | None, Depends(basic_auth)],
) -> str:
    settings: Settings = request.app.state.settings
    expected_pw = settings.admin_password
    if expected_pw is None or not expected_pw.get_secret_value():
        raise HTTPException(status_code=503, detail="Admin panel is not configured")
    if credentials is None:
        raise HTTPException(
            status_code=401,
            detail="Authentication required",
            headers={"WWW-Authenticate": 'Basic realm="EcoTrack Admin"'},
        )
    user_ok = secrets.compare_digest(
        credentials.username.encode("utf-8"), settings.admin_username.encode("utf-8")
    )
    pass_ok = secrets.compare_digest(
        credentials.password.encode("utf-8"), expected_pw.get_secret_value().encode("utf-8")
    )
    if not (user_ok and pass_ok):
        raise HTTPException(
            status_code=401,
            detail="Invalid admin credentials",
            headers={"WWW-Authenticate": 'Basic realm="EcoTrack Admin"'},
        )
    return credentials.username


AdminUser = Annotated[str, Depends(require_admin)]


def _experiment_csrf_token(settings: Settings) -> str:
    return hmac.digest(
        signing_key(settings).encode("utf-8"), b"ecotrack:admin:ec31:set-group", "sha256"
    ).hex()


def _redirect(
    anchor: str = "", *, msg: str | None = None, err: str | None = None
) -> RedirectResponse:
    params: dict[str, str] = {}
    if msg:
        params["msg"] = msg
    if err:
        params["err"] = err
    query = f"?{urlencode(params)}" if params else ""
    frag = f"#{anchor}" if anchor else ""
    return RedirectResponse(url=f"/admin{query}{frag}", status_code=303)


def _parse_optional_uuid(raw: str) -> UUID | None:
    cleaned = raw.strip()
    return UUID(cleaned) if cleaned else None


def _parse_optional_int(raw: str) -> int | None:
    cleaned = raw.strip()
    if not cleaned:
        return None
    value = int(cleaned)
    if value < 0:
        raise ValueError("Остаток не может быть отрицательным")
    return value


async def _store_uploaded_logo(
    connection: asyncpg.Connection, upload: UploadFile | None, preferred_name: str
) -> str | None:
    if upload is None or not upload.filename:
        return None
    raw = await upload.read()
    if not raw:
        return None
    key_source = preferred_name.strip() or upload.filename
    key = media_service.normalize_media_key(key_source)
    webp = await media_service.encode_logo_webp(raw)
    return await media_service.upsert_media(connection, key, webp)


@router.get("", response_class=HTMLResponse)
async def admin_dashboard(
    _admin: AdminUser,
    connection: Db,
    settings: AppSettings,
    edit_item: UUID | None = None,
    edit_partner: UUID | None = None,
    edit_challenge: UUID | None = None,
    msg: str | None = None,
    err: str | None = None,
) -> HTMLResponse:
    partner_rows = await connection.fetch(
        "SELECT * FROM shop_partners ORDER BY is_active DESC, name ASC"
    )
    item_rows = await connection.fetch(
        "SELECT * FROM shop_items ORDER BY sort_order ASC, title ASC"
    )
    challenge_rows = await connection.fetch(
        """
        SELECT c.*, COALESCE(cnt.participants_count, 0) AS participants_count
        FROM shared_forest_challenges c
        LEFT JOIN (
            SELECT challenge_id, count(*) AS participants_count
            FROM shared_forest_contributions
            GROUP BY challenge_id
        ) cnt ON cnt.challenge_id = c.id
        ORDER BY c.iso_year DESC, c.iso_week DESC
        LIMIT 24
        """
    )
    media = await media_service.list_media(connection)
    partners: list[dict[str, Any]] = [dict(r) for r in partner_rows]
    items: list[dict[str, Any]] = [dict(r) for r in item_rows]
    challenges: list[dict[str, Any]] = [dict(r) for r in challenge_rows]
    editing_item = next((it for it in items if it["id"] == edit_item), None)
    editing_partner = next((p for p in partners if p["id"] == edit_partner), None)
    editing_challenge = next((c for c in challenges if c["id"] == edit_challenge), None)
    html = render_admin_page(
        partners=partners,
        items=items,
        media=media,
        challenges=challenges,
        experiment_counts=await experiment_repo.group_counts(connection),
        experiment_csrf_token=_experiment_csrf_token(settings),
        edit_item=editing_item,
        edit_partner=editing_partner,
        edit_challenge=editing_challenge,
        msg=msg,
        err=err,
    )
    return HTMLResponse(content=html, headers={"Cache-Control": "no-store"})


@router.post("/experiment/group")
async def save_experiment_group(
    _admin: AdminUser,
    connection: Db,
    settings: AppSettings,
    anon_user_id: Annotated[UUID, Form()],
    ab_group: Annotated[experiment_repo.ExperimentGroup, Form()],
    csrf_token: Annotated[str, Form(max_length=64)],
) -> RedirectResponse:
    if not secrets.compare_digest(
        csrf_token.encode("utf-8"), _experiment_csrf_token(settings).encode("ascii")
    ):
        raise HTTPException(status_code=403, detail="Invalid form token")
    if not await experiment_repo.set_group(connection, anon_user_id, ab_group):
        return _redirect("experiment", err="Анонимный ID не найден")
    return _redirect("experiment", msg=f"Назначена группа {ab_group}")


@router.post("/partners/save")
async def save_partner(
    _admin: AdminUser,
    connection: Db,
    partner_id: Annotated[str, Form()] = "",
    slug: Annotated[str, Form()] = "",
    name: Annotated[str, Form()] = "",
    category_name: Annotated[str, Form()] = "",
    description: Annotated[str, Form()] = "",
    disclaimer: Annotated[str, Form()] = "Демонстрационный партнёр EcoTrack",
    logo_asset_key: Annotated[str, Form()] = "",
    logo_file: Annotated[UploadFile | None, File()] = None,
) -> RedirectResponse:
    try:
        clean_slug = slug.strip().lower()
        uploaded = await _store_uploaded_logo(connection, logo_file, clean_slug)
        logo_key = uploaded or logo_asset_key.strip() or f"partner_{clean_slug}"
        pid = _parse_optional_uuid(partner_id)
        if pid is None:
            await connection.execute(
                """
                INSERT INTO shop_partners (
                    slug, name, category_name, logo_asset_key,
                    description, is_fictional_disclaimer
                )
                VALUES ($1, $2, $3, $4, $5, $6)
                """,
                clean_slug,
                name.strip(),
                category_name.strip(),
                logo_key,
                description.strip(),
                disclaimer.strip(),
            )
            return _redirect("partners", msg=f"Партнёр «{name.strip()}» добавлен")
        await connection.execute(
            """
            UPDATE shop_partners
            SET slug = $2, name = $3, category_name = $4, logo_asset_key = $5,
                description = $6, is_fictional_disclaimer = $7
            WHERE id = $1
            """,
            pid,
            clean_slug,
            name.strip(),
            category_name.strip(),
            logo_key,
            description.strip(),
            disclaimer.strip(),
        )
        return _redirect("partners", msg=f"Партнёр «{name.strip()}» обновлён")
    except (ValueError, asyncpg.PostgresError) as exc:
        return _redirect("partners", err=f"Ошибка сохранения партнёра: {exc}")


@router.post("/partners/{partner_id}/toggle")
async def toggle_partner(_admin: AdminUser, partner_id: UUID, connection: Db) -> RedirectResponse:
    await connection.execute(
        "UPDATE shop_partners SET is_active = NOT is_active WHERE id = $1",
        partner_id,
    )
    return _redirect("partners", msg="Статус партнёра обновлён")


async def _resolve_item_image(
    connection: asyncpg.Connection,
    uploaded: str | None,
    raw_key: str,
    partner_uuid: UUID | None,
    sku: str,
) -> str:
    if uploaded:
        return uploaded
    if raw_key.strip():
        return raw_key.strip()
    if partner_uuid is not None:
        partner_logo = await connection.fetchval(
            "SELECT logo_asset_key FROM shop_partners WHERE id = $1", partner_uuid
        )
        if isinstance(partner_logo, str) and partner_logo:
            return partner_logo
    return f"shop_{sku.lower()}"


@router.post("/items/save")
async def save_item(
    _admin: AdminUser,
    connection: Db,
    item_id: Annotated[str, Form()] = "",
    partner_id: Annotated[str, Form()] = "",
    item_type: Annotated[str, Form()] = "partner_coupon",
    sku: Annotated[str, Form()] = "",
    title: Annotated[str, Form()] = "",
    subtitle: Annotated[str, Form()] = "",
    description: Annotated[str, Form()] = "",
    price_points: Annotated[int, Form()] = 300,
    stock_quantity: Annotated[str, Form()] = "",
    max_per_user_per_day: Annotated[int, Form()] = 2,
    sort_order: Annotated[int, Form()] = 10,
    image_asset_key: Annotated[str, Form()] = "",
    image_file: Annotated[UploadFile | None, File()] = None,
) -> RedirectResponse:
    try:
        if item_type not in VALID_ITEM_TYPES:
            raise ValueError("Недопустимый тип товара")
        clean_sku = sku.strip().upper()
        partner_uuid = _parse_optional_uuid(partner_id)
        stock = _parse_optional_int(stock_quantity)
        uploaded = await _store_uploaded_logo(connection, image_file, clean_sku)
        img_key = await _resolve_item_image(
            connection, uploaded, image_asset_key, partner_uuid, clean_sku
        )
        iid = _parse_optional_uuid(item_id)
        if iid is None:
            await connection.execute(
                """
                INSERT INTO shop_items (
                    partner_id, sku, item_type, title, subtitle, description,
                    price_points, stock_quantity, max_per_user_per_day,
                    image_asset_key, sort_order
                ) VALUES ($1, $2, $3::shop_item_type, $4, $5, $6, $7, $8, $9, $10, $11)
                """,
                partner_uuid,
                clean_sku,
                item_type,
                title.strip(),
                subtitle.strip(),
                description.strip(),
                price_points,
                stock,
                max_per_user_per_day,
                img_key,
                sort_order,
            )
            return _redirect("items", msg=f"Товар «{title.strip()}» добавлен")
        await connection.execute(
            """
            UPDATE shop_items
            SET partner_id = $2, sku = $3, item_type = $4::shop_item_type,
                title = $5, subtitle = $6, description = $7, price_points = $8,
                stock_quantity = $9, max_per_user_per_day = $10,
                image_asset_key = $11, sort_order = $12
            WHERE id = $1
            """,
            iid,
            partner_uuid,
            clean_sku,
            item_type,
            title.strip(),
            subtitle.strip(),
            description.strip(),
            price_points,
            stock,
            max_per_user_per_day,
            img_key,
            sort_order,
        )
        return _redirect("items", msg=f"Товар «{title.strip()}» обновлён")
    except (ValueError, asyncpg.PostgresError) as exc:
        return _redirect("items", err=f"Ошибка сохранения товара: {exc}")


@router.post("/items/{item_id}/toggle")
async def toggle_item(_admin: AdminUser, item_id: UUID, connection: Db) -> RedirectResponse:
    await connection.execute(
        "UPDATE shop_items SET is_active = NOT is_active WHERE id = $1",
        item_id,
    )
    return _redirect("items", msg="Статус товара обновлён")


@router.post("/challenges/save")
async def save_challenge(
    _admin: AdminUser,
    connection: Db,
    challenge_id: Annotated[str, Form()] = "",
    week_date: Annotated[str, Form()] = "",
    title_ru: Annotated[str, Form()] = "",
    target_co2_saved_grams: Annotated[int, Form()] = 10000,
    reward_points: Annotated[int, Form()] = 100,
) -> RedirectResponse:
    try:
        day = date.fromisoformat(week_date.strip())
        iso = day.isocalendar()
        week_start = day - timedelta(days=day.weekday())
        week_end = week_start + timedelta(days=6)
        cid = _parse_optional_uuid(challenge_id)
        async with connection.transaction():
            if cid is None:
                saved_id = await connection.fetchval(
                    """
                    INSERT INTO shared_forest_challenges (
                        iso_year, iso_week, week_start_date, week_end_date,
                        title_ru, target_co2_saved_grams, reward_points
                    ) VALUES ($1, $2, $3, $4, $5, $6, $7)
                    ON CONFLICT (iso_year, iso_week) DO UPDATE
                    SET title_ru = EXCLUDED.title_ru,
                        target_co2_saved_grams = EXCLUDED.target_co2_saved_grams,
                        reward_points = EXCLUDED.reward_points
                    RETURNING id
                    """,
                    iso.year,
                    iso.week,
                    week_start,
                    week_end,
                    title_ru.strip(),
                    target_co2_saved_grams,
                    reward_points,
                )
            else:
                saved_id = await connection.fetchval(
                    """
                    UPDATE shared_forest_challenges
                    SET iso_year = $2, iso_week = $3, week_start_date = $4,
                        week_end_date = $5, title_ru = $6,
                        target_co2_saved_grams = $7, reward_points = $8
                    WHERE id = $1
                    RETURNING id
                    """,
                    cid,
                    iso.year,
                    iso.week,
                    week_start,
                    week_end,
                    title_ru.strip(),
                    target_co2_saved_grams,
                    reward_points,
                )
            if isinstance(saved_id, UUID):
                await social_repo.complete_challenge(connection, saved_id)
        return _redirect("challenges", msg=f"Событие «{title_ru.strip()}» сохранено")
    except (ValueError, asyncpg.PostgresError) as exc:
        return _redirect("challenges", err=f"Ошибка сохранения события: {exc}")


@router.post("/media/upload")
async def upload_media(
    _admin: AdminUser,
    connection: Db,
    file: Annotated[UploadFile, File()],
    custom_key: Annotated[str, Form()] = "",
) -> RedirectResponse:
    try:
        url = await _store_uploaded_logo(connection, file, custom_key)
        if url is None:
            return _redirect("media", err="Файл пуст")
        return _redirect("media", msg=f"Логотип загружен: {url}")
    except (ValueError, asyncpg.PostgresError) as exc:
        return _redirect("media", err=f"Ошибка загрузки логотипа: {exc}")


@router.post("/media/{key}/delete")
async def remove_media(_admin: AdminUser, key: str, connection: Db) -> RedirectResponse:
    deleted = await media_service.delete_media(connection, key)
    if not deleted:
        return _redirect("media", err=f"Файл {key} не найден")
    return _redirect("media", msg=f"Файл /media/{key} удалён")
