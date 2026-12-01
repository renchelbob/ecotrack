from decimal import ROUND_HALF_UP, Decimal

from hypothesis import given, strategies as st

from app.domain.equivalents import compute_eco_equivalents
from app.domain.hybrid_co2 import SegmentEmission, calculate_daily_emissions
from app.domain.models import WastePointStatus
from app.domain.rso_trust import compute_new_trust_score
from app.domain.vehicle_emissions import FuelType, calculate_vehicle_emissions


@given(st.sampled_from(FuelType), st.integers(min_value=1, max_value=5000))
def test_vehicle_units_describe_the_same_emissions(fuel: FuelType, hundredths: int) -> None:
    factors = calculate_vehicle_emissions(fuel, Decimal(hundredths).scaleb(-2))
    assert factors.grams_per_km == 1000 * factors.grams_per_meter > 0


@given(
    st.integers(min_value=0, max_value=100_000),
    st.integers(min_value=40, max_value=120),
    st.lists(st.integers(min_value=0, max_value=100_000), max_size=8),
)
def test_hybrid_preserves_allocated_emissions(
    steps: int, stride_cm: int, segment_metres: list[int]
) -> None:
    segments = tuple(SegmentEmission(Decimal(m), Decimal(1)) for m in segment_metres)
    result = calculate_daily_emissions(steps, stride_cm, segments)
    assert result.total_grams == sum(segment_metres) + result.auto_grams
    assert result.unallocated_distance_m == max(
        0, Decimal(steps * stride_cm) / 100 - sum(segment_metres)
    )
    assert result.is_auto_calculated == (not segment_metres)


def test_trust_replication_respects_both_hysteresis_thresholds() -> None:
    active = WastePointStatus.ACTIVE
    unverified = WastePointStatus.UNVERIFIED
    closed = WastePointStatus.TEMPORARILY_CLOSED
    assert compute_new_trust_score(Decimal("32.99"), "overflowing", active)[2] == unverified
    assert compute_new_trust_score(Decimal(33), "overflowing", active)[2] == active
    assert compute_new_trust_score(Decimal("39.99"), "confirm_working", unverified)[2] == unverified
    assert compute_new_trust_score(Decimal(40), "confirm_working", unverified)[2] == active
    assert compute_new_trust_score(Decimal(0), "overflowing", closed)[2] == closed


@given(st.integers(min_value=0, max_value=2**63 - 1))
def test_equivalent_rounding_matches_decimal_definition(grams: int) -> None:
    result = compute_eco_equivalents(grams)
    assert result.trees_planted_equivalent == (Decimal(grams) / 20_000).quantize(
        Decimal("0.01"), rounding=ROUND_HALF_UP
    )
    assert result.car_km_avoided == (Decimal(grams) / 192).quantize(
        Decimal("0.1"), rounding=ROUND_HALF_UP
    )
