from decimal import Decimal
from typing import Literal

import icontract

from app.domain.models import WastePointStatus

ReportType = Literal[
    "confirm_working",
    "overflowing",
    "missing_bin",
    "wrong_fractions",
    "inaccessible",
    "photo_update",
]
BASE_TRUST_DELTA: dict[ReportType, Decimal] = {
    "confirm_working": Decimal(10),
    "overflowing": Decimal(-8),
    "missing_bin": Decimal(-25),
    "wrong_fractions": Decimal(-15),
    "inaccessible": Decimal(-12),
    "photo_update": Decimal(5),
}


def _valid_current(current: Decimal) -> bool:
    return current.is_finite() and Decimal(0) <= current <= Decimal(100)


def _valid_report_type(report_type: ReportType) -> bool:
    return report_type in BASE_TRUST_DELTA


def _valid_result(
    status: WastePointStatus, result: tuple[Decimal, Decimal, WastePointStatus]
) -> bool:
    delta, trust, updated = result
    return (
        -30 <= delta <= 20
        and 0 <= trust <= 100
        and (
            trust >= 25
            or status != WastePointStatus.ACTIVE
            or updated == WastePointStatus.UNVERIFIED
        )
        and (
            trust < 50
            or status != WastePointStatus.UNVERIFIED
            or updated == WastePointStatus.ACTIVE
        )
        and (not 25 <= trust < 50 or updated == status)
    )


@icontract.require(_valid_current)
@icontract.require(_valid_report_type)
@icontract.ensure(_valid_result)
def compute_new_trust_score(
    current: Decimal, report_type: ReportType, status: WastePointStatus = WastePointStatus.ACTIVE
) -> tuple[Decimal, Decimal, WastePointStatus]:
    delta = BASE_TRUST_DELTA[report_type]
    trust = min(Decimal(100), max(Decimal(0), current + delta))
    if status == WastePointStatus.ACTIVE and trust < 25:
        status = WastePointStatus.UNVERIFIED
    elif status == WastePointStatus.UNVERIFIED and trust >= 50:
        status = WastePointStatus.ACTIVE
    return delta, trust, status
