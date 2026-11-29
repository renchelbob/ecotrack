from decimal import Decimal

import pytest

from app.domain.motion_classifier import (
    MotionRejected,
    classify_interval,
    compute_reboot_safe_step_delta,
)


def test_reboot_uses_counter_since_restart() -> None:
    steps = compute_reboot_safe_step_delta(100, 10)
    assert steps == 10
    assert classify_interval(Decimal(15), Decimal(12), steps, Decimal(5)) == "walking"


def test_vehicle_motion_and_poor_accuracy() -> None:
    assert classify_interval(Decimal(30), Decimal(120), 1, Decimal(5)) == "vehicle_suspected"
    assert classify_interval(Decimal(30), Decimal(120), 1, Decimal(66)) == "unknown"


@pytest.mark.parametrize(
    ("distance", "elapsed", "steps", "error_code"),
    [
        (300, 5, 10, "ANTIFRAUD_SPEED_SPOOFING_DETECTED"),
        (30, 15, 100, "ANTIFRAUD_STEP_SPIKE_DETECTED"),
    ],
)
def test_excessive_speed_and_cadence_are_rejected(
    distance: int, elapsed: int, steps: int, error_code: str
) -> None:
    with pytest.raises(MotionRejected, match=error_code):
        classify_interval(Decimal(elapsed), Decimal(distance), steps, Decimal(5))
