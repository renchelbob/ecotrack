from datetime import date
from html import escape
from typing import Any
from uuid import UUID

from app.application.media_service import MediaSummary

ITEM_TYPES: tuple[tuple[str, str], ...] = (
    ("partner_coupon", "Промокод партнёра (partner_coupon)"),
    ("partner_qr", "QR-купон партнёра (partner_qr)"),
    ("virtual_streak_freeze", "Заморозка серии (virtual_streak_freeze)"),
    ("virtual_eco_donation", "Эко-вклад (virtual_eco_donation)"),
    ("mascot_accessory", "Аксессуар зверька (mascot_accessory)"),
)

CSS = """
:root{--bg:#f8fafc;--card:#fff;--ink:#0f172a;--muted:#475569;--line:#e2e8f0;
--accent:#15803d;--accent-h:#166534;--danger:#b91c1c;--ok:#dcfce7;--err:#fee2e2}
*{box-sizing:border-box}
body{margin:0;font:14px/1.45 Inter,system-ui,sans-serif;background:var(--bg);color:var(--ink)}
.wrap{max-width:1240px;margin:0 auto;padding:20px 24px 64px}
header{display:flex;flex-wrap:wrap;gap:16px;align-items:center;justify-content:space-between;
padding-bottom:16px;border-bottom:1px solid var(--line);margin-bottom:20px}
header h1{margin:0;font-size:20px;font-weight:700;letter-spacing:-0.01em}
nav{display:flex;gap:8px;flex-wrap:wrap}
nav a{padding:6px 12px;border:1px solid var(--line);border-radius:6px;background:var(--card);
color:var(--ink);text-decoration:none;font-weight:500}
nav a:hover{border-color:#94a3b8}
.stats{display:flex;gap:12px;flex-wrap:wrap;margin-bottom:20px}
.stat{background:var(--card);border:1px solid var(--line);border-radius:8px;
padding:12px 16px;min-width:140px}
.stat b{display:block;font-size:20px;font-variant-numeric:tabular-nums}
.stat span{color:var(--muted);font-size:12px}
.flash{padding:10px 14px;border-radius:6px;margin-bottom:16px;
border:1px solid var(--line);font-weight:500}
.flash.ok{background:var(--ok);color:#14532d;border-color:#86efac}
.flash.err{background:var(--err);color:#7f1d1d;border-color:#fca5a5}
section{background:var(--card);border:1px solid var(--line);border-radius:8px;
padding:18px 20px;margin-bottom:24px}
h2{margin:0 0 14px;font-size:16px;font-weight:700}
h3{margin:0 0 12px;font-size:14px;font-weight:600;color:var(--muted)}
form.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:10px 14px;
padding:14px;background:#f8fafc;border:1px solid var(--line);border-radius:6px;margin-bottom:18px}
.field{display:flex;flex-direction:column;gap:4px}
.field.wide{grid-column:1/-1}
label{font-size:12px;font-weight:600;color:var(--muted)}
input,select,textarea{font:inherit;padding:7px 9px;border:1px solid #cbd5e1;
border-radius:5px;background:#fff;color:var(--ink)}
textarea{min-height:56px;resize:vertical}
.actions{grid-column:1/-1;display:flex;gap:8px;align-items:center;margin-top:4px}
button,.btn{font:inherit;font-weight:600;padding:7px 14px;border-radius:6px;
border:1px solid var(--line);background:#fff;color:var(--ink);cursor:pointer;
text-decoration:none;display:inline-block}
button.primary{background:var(--accent);color:#fff;border-color:var(--accent)}
button.primary:hover{background:var(--accent-h)}
button.sm,.btn.sm{padding:4px 9px;font-size:12px}
button.danger{color:var(--danger);border-color:#fecaca}
table{width:100%;border-collapse:collapse;font-size:13px}
th,td{text-align:left;padding:9px 8px;border-bottom:1px solid var(--line);vertical-align:middle}
th{font-size:11px;text-transform:uppercase;letter-spacing:0.04em;color:var(--muted);font-weight:600}
.num{font-variant-numeric:tabular-nums;white-space:nowrap}
.thumb{width:36px;height:36px;border-radius:8px;border:1px solid var(--line);
object-fit:cover;background:#fff;display:block}
.thumb-ph{width:36px;height:36px;border-radius:8px;border:1px solid var(--line);
background:#f1f5f9;color:var(--muted);display:flex;align-items:center;
justify-content:center;font-size:11px;font-weight:600}
.badge{display:inline-block;padding:2px 7px;border-radius:4px;font-size:11px;font-weight:600}
.badge.on{background:var(--ok);color:#14532d}
.badge.off{background:#f1f5f9;color:var(--muted)}
.sub{color:var(--muted);font-size:12px}
.row-actions{display:flex;gap:6px;white-space:nowrap}
.media-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(160px,1fr));gap:12px}
.media-card{border:1px solid var(--line);border-radius:8px;padding:10px;display:flex;
flex-direction:column;gap:8px;align-items:center;background:#fff}
.media-card img{width:72px;height:72px;border-radius:12px;
border:1px solid var(--line);object-fit:cover}
.media-card code{font-size:11px;word-break:break-all;text-align:center;color:var(--muted)}
"""


def _esc(value: Any) -> str:
    return escape("" if value is None else str(value), quote=True)


def _thumb_html(key: str) -> str:
    if key.startswith(("/media/", "http://", "https://")):
        return f'<img class="thumb" src="{_esc(key)}" alt="">'
    short = _esc(key[:4].upper() if key else "—")
    return f'<div class="thumb-ph" title="{_esc(key)}">{short}</div>'


def _option(value: str, label: str, selected: bool) -> str:
    sel = " selected" if selected else ""
    return f'<option value="{_esc(value)}"{sel}>{_esc(label)}</option>'


def _status_badge(active: bool) -> str:
    if active:
        return '<span class="badge on">Активен</span>'
    return '<span class="badge off">Скрыт</span>'


def _render_item_form(
    partners: list[dict[str, Any]],
    editing: dict[str, Any] | None,
) -> str:
    e = editing or {}
    item_id = str(e["id"]) if "id" in e else ""
    heading = f"Редактирование товара: {_esc(e['title'])}" if item_id else "Новый товар / купон"
    partner_opts = [
        _option("", "— Без партнёра (виртуальный / маскот) —", e.get("partner_id") is None)
    ]
    for p in partners:
        pid = str(p["id"])
        lbl = f"{p['name']} ({p['category_name']})"
        partner_opts.append(_option(pid, lbl, str(e.get("partner_id")) == pid))
    type_opts = [
        _option(code, label, e.get("item_type", "partner_coupon") == code)
        for code, label in ITEM_TYPES
    ]
    cancel = '<a class="btn" href="/admin#items">Отмена</a>' if item_id else ""
    stock_val = "" if e.get("stock_quantity") is None else str(e["stock_quantity"])
    submit_txt = "Сохранить изменения" if item_id else "Добавить товар"
    sku_val = _esc(e.get("sku", ""))
    title_val = _esc(e.get("title", ""))
    sub_val = _esc(e.get("subtitle", ""))
    price_val = _esc(e.get("price_points", 300))
    daily_val = _esc(e.get("max_per_user_per_day", 2))
    sort_val = _esc(e.get("sort_order", 10))
    img_val = _esc(e.get("image_asset_key", ""))
    desc_val = _esc(e.get("description", ""))
    return f"""
    <h3>{heading}</h3>
    <form class="grid" method="post" action="/admin/items/save" enctype="multipart/form-data">
      <input type="hidden" name="item_id" value="{_esc(item_id)}">
      <div class="field"><label>Партнёр</label>
        <select name="partner_id">{"".join(partner_opts)}</select></div>
      <div class="field"><label>Тип товара</label>
        <select name="item_type">{"".join(type_opts)}</select></div>
      <div class="field"><label>SKU (уникальный код)</label>
        <input name="sku" required maxlength="64"
               placeholder="PROMO-VKUSVILL-200" value="{sku_val}"></div>
      <div class="field"><label>Название</label>
        <input name="title" required maxlength="120"
               placeholder="Скидка 200 ₽ во ВкусВилл" value="{title_val}"></div>
      <div class="field"><label>Подзаголовок</label>
        <input name="subtitle" required maxlength="160"
               placeholder="Заказ от 1 000 ₽" value="{sub_val}"></div>
      <div class="field"><label>Цена (баллы)</label>
        <input name="price_points" type="number" min="1" required value="{price_val}"></div>
      <div class="field"><label>Остаток (пусто = безлимит)</label>
        <input name="stock_quantity" type="number" min="0" value="{_esc(stock_val)}"></div>
      <div class="field"><label>Лимит в день на юзера</label>
        <input name="max_per_user_per_day" type="number" min="1" max="50"
               required value="{daily_val}"></div>
      <div class="field"><label>Порядок сортировки</label>
        <input name="sort_order" type="number" min="0" max="999"
               required value="{sort_val}"></div>
      <div class="field"><label>Ключ/URL картинки (пусто = лого партнёра)</label>
        <input name="image_asset_key" maxlength="128"
               placeholder="/media/vkusvill.webp" value="{img_val}"></div>
      <div class="field"><label>Или загрузить картинку (auto WebP 256px)</label>
        <input name="image_file" type="file" accept="image/*"></div>
      <div class="field wide"><label>Описание</label>
        <textarea name="description" required>{desc_val}</textarea></div>
      <div class="actions">
        <button class="primary" type="submit">{submit_txt}</button>
        {cancel}
      </div>
    </form>
    """


def _render_items_table(items: list[dict[str, Any]], partner_names: dict[UUID, str]) -> str:
    rows: list[str] = []
    for it in items:
        pid = it["partner_id"]
        pname = partner_names.get(pid, "Внутренний") if pid is not None else "Внутренний"
        stock = "∞" if it["stock_quantity"] is None else str(it["stock_quantity"])
        active = bool(it["is_active"])
        badge = _status_badge(active)
        toggle_label = "Скрыть" if active else "Включить"
        title_cell = (
            f"<b>{_esc(it['title'])}</b>"
            f'<div class="sub">{_esc(it["subtitle"])} · <code>{_esc(it["sku"])}</code></div>'
        )
        rows.append(
            f"<tr>"
            f"<td>{_thumb_html(str(it['image_asset_key']))}</td>"
            f"<td>{title_cell}</td>"
            f'<td>{_esc(pname)}<div class="sub">{_esc(it["item_type"])}</div></td>'
            f'<td class="num"><b>{it["price_points"]}</b></td>'
            f'<td class="num">{stock}</td>'
            f'<td class="num">{it["max_per_user_per_day"]}/д</td>'
            f"<td>{badge}</td>"
            f'<td><div class="row-actions">'
            f'<a class="btn sm" href="/admin?edit_item={it["id"]}#items">Изм.</a>'
            f'<form method="post" action="/admin/items/{it["id"]}/toggle">'
            f'<button class="sm" type="submit">{toggle_label}</button></form>'
            f"</div></td></tr>"
        )
    return (
        "<table><thead><tr>"
        "<th>Лого</th><th>Предложение</th><th>Партнёр / Тип</th><th>Цена</th>"
        "<th>Остаток</th><th>Лимит</th><th>Статус</th><th>Действия</th>"
        f"</tr></thead><tbody>{''.join(rows)}</tbody></table>"
    )


def _render_partner_form(editing: dict[str, Any] | None) -> str:
    e = editing or {}
    pid = str(e["id"]) if "id" in e else ""
    heading = f"Редактирование партнёра: {_esc(e['name'])}" if pid else "Новый партнёр"
    cancel = '<a class="btn" href="/admin#partners">Отмена</a>' if pid else ""
    disclaimer = _esc(e.get("is_fictional_disclaimer", "Демонстрационный партнёр EcoTrack"))
    submit_txt = "Сохранить партнёра" if pid else "Добавить партнёра"
    slug_val = _esc(e.get("slug", ""))
    name_val = _esc(e.get("name", ""))
    cat_val = _esc(e.get("category_name", ""))
    logo_val = _esc(e.get("logo_asset_key", ""))
    desc_val = _esc(e.get("description", ""))
    return f"""
    <h3>{heading}</h3>
    <form class="grid" method="post" action="/admin/partners/save" enctype="multipart/form-data">
      <input type="hidden" name="partner_id" value="{_esc(pid)}">
      <div class="field"><label>Slug (латиница)</label>
        <input name="slug" required maxlength="64"
               placeholder="vkusvill" value="{slug_val}"></div>
      <div class="field"><label>Название</label>
        <input name="name" required maxlength="100"
               placeholder="ВкусВилл" value="{name_val}"></div>
      <div class="field"><label>Категория</label>
        <input name="category_name" required maxlength="64"
               placeholder="Продукты" value="{cat_val}"></div>
      <div class="field"><label>URL/ключ логотипа</label>
        <input name="logo_asset_key" maxlength="128"
               placeholder="/media/vkusvill.webp" value="{logo_val}"></div>
      <div class="field"><label>Загрузить логотип (PNG/JPG/WebP)</label>
        <input name="logo_file" type="file" accept="image/*"></div>
      <div class="field"><label>Пометка (disclaimer)</label>
        <input name="disclaimer" required maxlength="255" value="{disclaimer}"></div>
      <div class="field wide"><label>Описание партнёра</label>
        <textarea name="description" required>{desc_val}</textarea></div>
      <div class="actions">
        <button class="primary" type="submit">{submit_txt}</button>
        {cancel}
      </div>
    </form>
    """


def _render_partners_table(partners: list[dict[str, Any]]) -> str:
    rows: list[str] = []
    for p in partners:
        active = bool(p["is_active"])
        badge = _status_badge(active)
        toggle_label = "Скрыть" if active else "Включить"
        name_cell = f'<b>{_esc(p["name"])}</b><div class="sub"><code>{_esc(p["slug"])}</code></div>'
        rows.append(
            f"<tr>"
            f"<td>{_thumb_html(str(p['logo_asset_key']))}</td>"
            f"<td>{name_cell}</td>"
            f"<td>{_esc(p['category_name'])}</td>"
            f"<td><code>{_esc(p['logo_asset_key'])}</code></td>"
            f"<td>{badge}</td>"
            f'<td><div class="row-actions">'
            f'<a class="btn sm" href="/admin?edit_partner={p["id"]}#partners">Изм.</a>'
            f'<form method="post" action="/admin/partners/{p["id"]}/toggle">'
            f'<button class="sm" type="submit">{toggle_label}</button></form>'
            f"</div></td></tr>"
        )
    return (
        "<table><thead><tr>"
        "<th>Лого</th><th>Партнёр</th><th>Категория</th><th>Путь логотипа</th>"
        f"<th>Статус</th><th>Действия</th></tr></thead><tbody>{''.join(rows)}</tbody></table>"
    )


def _render_media_section(media: list[MediaSummary]) -> str:
    cards: list[str] = []
    for item in media:
        kb = f"{item.size_bytes / 1024:.1f} КБ"
        url = f"/media/{item.key}"
        cards.append(
            f'<div class="media-card">'
            f'<img src="{_esc(url)}" alt="">'
            f"<code>{_esc(url)}</code>"
            f'<span class="sub">{kb}</span>'
            f'<form method="post" action="/admin/media/{_esc(item.key)}/delete">'
            f'<button class="sm danger" type="submit">Удалить</button></form>'
            f"</div>"
        )
    return f"""
    <form class="grid" method="post" action="/admin/media/upload" enctype="multipart/form-data">
      <div class="field"><label>Имя файла (латиница, опционально)</label>
        <input name="custom_key" maxlength="80" placeholder="ozon"></div>
      <div class="field"><label>Изображение (PNG/JPG/WebP, до 5 МБ)</label>
        <input name="file" type="file" accept="image/*" required></div>
      <div class="actions">
        <button class="primary" type="submit">Загрузить логотип в Neon</button>
      </div>
    </form>
    <div class="media-grid">{"".join(cards)}</div>
    """


def _render_challenge_form(editing: dict[str, Any] | None) -> str:
    e = editing or {}
    cid = str(e["id"]) if "id" in e else ""
    heading = (
        f"Редактирование события: {_esc(e['title_ru'])}"
        if cid
        else "Новое / обновить недельное событие"
    )
    cancel = '<a class="btn" href="/admin#challenges">Отмена</a>' if cid else ""
    default_date = str(e["week_start_date"]) if "week_start_date" in e else date.today().isoformat()
    title_val = _esc(e.get("title_ru", ""))
    target_val = _esc(e.get("target_co2_saved_grams", 10000))
    reward_val = _esc(e.get("reward_points", 100))
    submit_txt = "Сохранить событие" if cid else "Создать / обновить событие"
    return f"""
    <h3>{heading}</h3>
    <form class="grid" method="post" action="/admin/challenges/save">
      <input type="hidden" name="challenge_id" value="{_esc(cid)}">
      <div class="field"><label>Любая дата нужной недели</label>
        <input name="week_date" type="date" required value="{_esc(default_date)}"></div>
      <div class="field"><label>Название события</label>
        <input name="title_ru" required maxlength="120"
               placeholder="Зелёная неделя в Кирове" value="{title_val}"></div>
      <div class="field"><label>Цель CO₂ (граммы, 1000 = 1 кг)</label>
        <input name="target_co2_saved_grams" type="number" min="100"
               required value="{target_val}"></div>
      <div class="field"><label>Награда каждому участнику (баллы)</label>
        <input name="reward_points" type="number" min="1" max="10000"
               required value="{reward_val}"></div>
      <div class="actions">
        <button class="primary" type="submit">{submit_txt}</button>
        {cancel}
      </div>
    </form>
    """


def _render_challenges_table(challenges: list[dict[str, Any]]) -> str:
    rows: list[str] = []
    for ch in challenges:
        done = bool(ch["is_completed"])
        badge = (
            '<span class="badge on">Выполнен</span>'
            if done
            else '<span class="badge off">Активно</span>'
        )
        cur = int(ch["current_co2_saved_grams"])
        tgt = int(ch["target_co2_saved_grams"])
        pct = min(100, int(cur * 100 / tgt)) if tgt > 0 else 0
        week_lbl = f"{ch['iso_year']}-W{int(ch['iso_week']):02d}"
        dates_lbl = f"{ch['week_start_date']} .. {ch['week_end_date']}"
        progress = f"{cur / 1000:.2f} / {tgt / 1000:.2f} кг ({pct}%)"
        rows.append(
            f"<tr>"
            f'<td class="num"><b>{_esc(week_lbl)}</b>'
            f'<div class="sub">{_esc(dates_lbl)}</div></td>'
            f"<td><b>{_esc(ch['title_ru'])}</b></td>"
            f'<td class="num">{progress}</td>'
            f'<td class="num"><b>+{ch["reward_points"]}</b></td>'
            f'<td class="num">{ch["participants_count"]}</td>'
            f"<td>{badge}</td>"
            f'<td><a class="btn sm" href="/admin?edit_challenge={ch["id"]}#challenges">'
            f"Изм.</a></td></tr>"
        )
    return (
        "<table><thead><tr>"
        "<th>Неделя</th><th>Название</th><th>Прогресс CO₂</th><th>Награда</th>"
        f"<th>Участники</th><th>Статус</th><th>Действия</th>"
        f"</tr></thead><tbody>{''.join(rows)}</tbody></table>"
    )


def _render_experiment(counts: dict[str, int], csrf_token: str) -> str:
    return f"""<section id="experiment">
    <h2>A/B-тест EC-31</h2>
    <div class="stats">
      <div class="stat"><b>{counts["A"]}</b><span>Группа A</span></div>
      <div class="stat"><b>{counts["B"]}</b><span>Группа B</span></div>
    </div>
    <form class="grid" method="post" action="/admin/experiment/group">
      <input type="hidden" name="csrf_token" value="{_esc(csrf_token)}">
      <label class="field">Анонимный ID пользователя
        <input name="anon_user_id" required maxlength="36" placeholder="UUID">
      </label>
      <label class="field">Группа
        <select name="ab_group"><option value="A">A</option><option value="B">B</option></select>
      </label>
      <div class="actions"><button class="primary" type="submit">Назначить группу</button></div>
    </form>
  </section>"""


def render_admin_page(
    *,
    partners: list[dict[str, Any]],
    items: list[dict[str, Any]],
    media: list[MediaSummary],
    challenges: list[dict[str, Any]],
    experiment_counts: dict[str, int],
    experiment_csrf_token: str,
    edit_item: dict[str, Any] | None = None,
    edit_partner: dict[str, Any] | None = None,
    edit_challenge: dict[str, Any] | None = None,
    msg: str | None = None,
    err: str | None = None,
) -> str:
    partner_names = {p["id"]: str(p["name"]) for p in partners}
    flash = ""
    if msg:
        flash = f'<div class="flash ok">{_esc(msg)}</div>'
    elif err:
        flash = f'<div class="flash err">{_esc(err)}</div>'
    active_items = sum(1 for it in items if it["is_active"])
    active_partners = sum(1 for p in partners if p["is_active"])
    media_kb = sum(m.size_bytes for m in media) / 1024
    return f"""<!doctype html>
<html lang="ru"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>EcoTrack Admin</title><style>{CSS}</style></head>
<body><div class="wrap">
  <header>
    <h1>EcoTrack · Админка</h1>
    <nav>
      <a href="#items">Товары ({len(items)})</a>
      <a href="#partners">Партнёры ({len(partners)})</a>
      <a href="#challenges">События ({len(challenges)})</a>
      <a href="#media">Медиа ({len(media)})</a>
      <a href="#experiment">A/B-тест</a>
    </nav>
  </header>
  {flash}
  <div class="stats">
    <div class="stat"><b>{active_items} / {len(items)}</b><span>Активных товаров</span></div>
    <div class="stat"><b>{active_partners} / {len(partners)}</b>
      <span>Активных партнёров</span></div>
    <div class="stat"><b>{len(challenges)}</b><span>Совместных событий</span></div>
    <div class="stat"><b>{len(media)}</b><span>Логотипов ({media_kb:.1f} КБ в Neon)</span></div>
  </div>
  {_render_experiment(experiment_counts, experiment_csrf_token)}
  <section id="items">
    <h2>Товары и купоны</h2>
    {_render_item_form(partners, edit_item)}
    {_render_items_table(items, partner_names)}
  </section>
  <section id="partners">
    <h2>Партнёры</h2>
    {_render_partner_form(edit_partner)}
    {_render_partners_table(partners)}
  </section>
  <section id="challenges">
    <h2>Совместные события (Общий лес · CO₂)</h2>
    {_render_challenge_form(edit_challenge)}
    {_render_challenges_table(challenges)}
  </section>
  <section id="media">
    <h2>Медиатека логотипов (PostgreSQL / Neon)</h2>
    {_render_media_section(media)}
  </section>
</div></body></html>"""
