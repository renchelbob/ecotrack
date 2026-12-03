from dataclasses import dataclass
from decimal import Decimal
from enum import StrEnum
from typing import Literal

TrackPointMotionClass = Literal[
    "unknown", "walking", "indoor_pacing", "vehicle_suspected", "stationary"
]


class WastePointStatus(StrEnum):
    ACTIVE = "active"
    UNVERIFIED = "unverified"
    TEMPORARILY_CLOSED = "temporarily_closed"
    REMOVED = "removed"


@dataclass(frozen=True, slots=True)
class EcoEquivalentsVO:
    total_co2_saved_grams: int
    trees_planted_equivalent: Decimal
    car_km_avoided: Decimal
    smartphone_charges_equivalent: int
    plastic_bottles_recycled_equivalent: int
    led_bulb_hours_equivalent: int
