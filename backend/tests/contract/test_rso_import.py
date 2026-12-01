import os
from uuid import UUID, uuid4, uuid7

import asyncpg
import pytest

from app.api.v1.map_rso_models import SuggestWastePointRequest
from app.application.map_rso_service import suggest_point
from app.etl.deduplicator import SourceRecord, import_record
from app.etl.osm_pbf_ingestor import normalize_osm
from app.infrastructure.db.pool import configure_connection

pytestmark = pytest.mark.skipif("TEST_DATABASE_URL" not in os.environ, reason="requires PostGIS")


@pytest.mark.asyncio
async def test_osm_import_deduplicates_and_preserves_trust_on_repeat() -> None:
    records = [
        normalize_osm(
            {
                "id": uuid4().hex,
                "geometry": {"type": "Point", "coordinates": [37.6 + offset, 55.7]},
                "properties": {"amenity": "recycling", "recycling:glass": "yes"},
            }
        )
        for offset in (0, 0.0001)
    ]
    connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
    await configure_connection(connection)
    transaction = connection.transaction()
    await transaction.start()
    try:
        for record in records:
            assert record is not None
            assert await import_record(connection, record, (37, 55, 38, 56))
        external_ids = [record.external_id for record in records if record is not None]
        links = await connection.fetch(
            """
            SELECT l.waste_point_id, l.match_distance_m
            FROM point_source_links l JOIN rso_source_records s ON s.id = l.source_record_id
            WHERE s.external_record_id = ANY($1::varchar[]) ORDER BY l.match_distance_m
            """,
            external_ids,
        )
        assert len(links) == 2
        assert links[0]["waste_point_id"] == links[1]["waste_point_id"]
        assert 0 < links[1]["match_distance_m"] < 20
        point_id = links[0]["waste_point_id"]
        await connection.execute(
            "UPDATE waste_points SET trust_score = 72, confirmations_count = 3 WHERE id = $1",
            point_id,
        )
        first = records[0]
        assert first is not None
        assert await import_record(connection, first, (37, 55, 38, 56))
        stats = await connection.fetchrow(
            "SELECT trust_score, confirmations_count FROM waste_points WHERE id = $1", point_id
        )
        assert stats is not None
        assert (stats["trust_score"], stats["confirmations_count"]) == (72, 3)
    finally:
        await transaction.rollback()
        await connection.close()


async def test_repeat_moscow_fandomat_import_keeps_original_point() -> None:
    record = SourceRecord(
        source="data_mos_ru",
        external_id=uuid4().hex,
        raw_tags={},
        geometry={"type": "Point", "coordinates": [37.6, 55.8]},
        title="Пункт Фандомат",
        fractions=["plastic"],
        point_class="recycling",
    )
    connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
    await configure_connection(connection)
    transaction = connection.transaction()
    await transaction.start()
    try:
        bounds = (37, 55, 38, 56)
        assert await import_record(connection, record, bounds)
        original = await connection.fetchval(
            """
            SELECT l.waste_point_id FROM point_source_links l
            JOIN rso_source_records s ON l.source_record_id = s.id WHERE s.external_record_id = $1
            """,
            record.external_id,
        )
        assert await import_record(connection, record, bounds)
        assert original is not None
        assert (
            await connection.fetchval(
                """
            SELECT l.waste_point_id FROM point_source_links l
            JOIN rso_source_records s ON l.source_record_id = s.id WHERE s.external_record_id = $1
            """,
                record.external_id,
            )
            == original
        )
    finally:
        await transaction.rollback()
        await connection.close()


async def test_suggestion_links_to_nearest_point_across_antimeridian() -> None:
    connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
    await configure_connection(connection)
    transaction = connection.transaction()
    await transaction.start()
    try:
        user_id = uuid7()
        suffix = uuid4().hex.upper()
        await connection.execute(
            "INSERT INTO users (id, display_name, friend_code) VALUES ($1, 'RSO test', $2)",
            user_id,
            f"ECO-{suffix[:4]}-{suffix[4:8]}",
        )
        lat = 17.25
        near: list[UUID] = []
        for lon in (179.99994, 179.99997):
            point_id = await connection.fetchval(
                """
                INSERT INTO waste_points (title, accepted_fractions, geom)
                VALUES ('Antimeridian point', ARRAY['caps']::waste_fraction_code[],
                        ST_SetSRID(ST_MakePoint($1, $2), 4326))
                RETURNING id
                """,
                lon,
                lat,
            )
            near.append(point_id)
        suggested = await suggest_point(
            connection,
            user_id,
            uuid7(),
            SuggestWastePointRequest(
                title="Antimeridian suggestion",
                accepted_fractions=["caps"],
                lat=lat,
                lon=-179.99998,
            ),
        )
        assert suggested.id == near[1]
        assert len(suggested.sources) == 1
        assert 0 < suggested.sources[0].match_distance_m < 15
    finally:
        await transaction.rollback()
        await connection.close()


@pytest.mark.parametrize("hazardous_first", [False, True])
async def test_import_keeps_hazardous_collection_separate(hazardous_first: bool) -> None:
    records = [
        normalize_osm(
            {
                "id": uuid4().hex,
                "geometry": {"type": "Point", "coordinates": [37.42 + offset, 55.42]},
                "properties": {
                    "amenity": "recycling",
                    "recycling:batteries": "yes",
                    **extra,
                },
            }
        )
        for offset, extra in ((0, {"recycling:glass": "yes"}), (0.00005, {}))
    ]
    if hazardous_first:
        records.reverse()
    connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
    await configure_connection(connection)
    transaction = connection.transaction()
    await transaction.start()
    try:
        for record in records:
            assert record is not None
            assert await import_record(connection, record, (37, 55, 38, 56))
        links = await connection.fetch(
            """
            SELECT l.waste_point_id
            FROM point_source_links l JOIN rso_source_records s ON s.id = l.source_record_id
            WHERE s.external_record_id = ANY($1::varchar[])
            """,
            [record.external_id for record in records if record is not None],
        )
        assert len({row["waste_point_id"] for row in links}) == 2
    finally:
        await transaction.rollback()
        await connection.close()
