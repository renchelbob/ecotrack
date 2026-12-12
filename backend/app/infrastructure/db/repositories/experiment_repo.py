from typing import Literal
from uuid import UUID

import asyncpg

from app.api.errors import CatalogException
from app.api.v1.auth_models import ContractModel

ExperimentGroup = Literal["A", "B"]


class ExperimentAssignment(ContractModel):
    anon_user_id: UUID
    ab_group: ExperimentGroup


async def load_assignment(connection: asyncpg.Connection, user_id: UUID) -> ExperimentAssignment:
    row = await connection.fetchrow(
        "SELECT anon_user_id, ab_group FROM backend_internal.ab_assignments WHERE user_id = $1",
        user_id,
    )
    if row is None:
        raise CatalogException("INTERNAL_SERVER_ERROR")
    return ExperimentAssignment.model_validate(dict(row))


async def group_counts(connection: asyncpg.Connection) -> dict[str, int]:
    rows = await connection.fetch(
        "SELECT ab_group, count(*) AS users FROM backend_internal.ab_assignments GROUP BY ab_group"
    )
    counts = {"A": 0, "B": 0}
    counts.update({row["ab_group"]: row["users"] for row in rows})
    return counts


async def set_group(
    connection: asyncpg.Connection, anon_user_id: UUID, group: ExperimentGroup
) -> bool:
    updated = await connection.fetchval(
        """
        UPDATE backend_internal.ab_assignments SET manual_group = $2
        WHERE anon_user_id = $1 RETURNING anon_user_id
        """,
        anon_user_id,
        group,
    )
    return updated is not None
