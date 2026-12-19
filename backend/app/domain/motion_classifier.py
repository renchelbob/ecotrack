from decimal import Decimal

import icontract

from app.domain.models import TrackPointMotionClass


class MotionRejected(ValueError):
    """A track interval exceeded the configured measurement limits."""


def _valid_counters(prev_cumulative: int, curr_cumulative: int) -> bool:
    return prev_cumulative >= 0 and curr_cumulative >= 0


def _valid_delta(prev_cumulative: int, curr_cumulative: int, result: int) -> bool:
    if curr_cumulative >= prev_cumulative:
        return result >= 0 and result == curr_cumulative - prev_cumulative
    return result == curr_cumulative


@icontract.require(_valid_counters)
@icontract.ensure(_valid_delta)
def compute_reboot_safe_step_delta(prev_cumulative: int, curr_cumulative: int) -> int:
    if curr_cumulative < prev_cumulative:
        return curr_cumulative
    return curr_cumulative - prev_cumulative


def _valid_measurements(
    delta_t_sec: Decimal, delta_dist_m: Decimal, delta_steps: int, accuracy_m: Decimal
) -> bool:
    return (
        delta_t_sec.is_finite()
        and delta_dist_m.is_finite()
        and accuracy_m.is_finite()
        and 1 <= delta_t_sec <= 1_000_000_000
        and 0 <= delta_dist_m <= 1_000_000_000
        and 0 <= delta_steps <= 1_000_000_000
        and accuracy_m >= 0
    )


def _respects_accuracy(accuracy_m: Decimal, result: TrackPointMotionClass) -> bool:
    return accuracy_m <= 65 or result == "unknown"


def _valid_walking_interval(
    delta_dist_m: Decimal, delta_steps: int, result: TrackPointMotionClass
) -> bool:
    return result != "walking" or (delta_steps >= 4 and delta_dist_m >= 6)


def _reject_anomalies(distance: Decimal, elapsed: Decimal, steps: int) -> None:
    if distance > 50 * elapsed and distance > 250:
        raise MotionRejected("ANTIFRAUD_SPEED_SPOOFING_DETECTED")
    if elapsed >= 10 and steps > Decimal("4.5") * elapsed:
        raise MotionRejected("ANTIFRAUD_STEP_SPIKE_DETECTED")


def _vehicle_motion(distance: Decimal, elapsed: Decimal, steps: int) -> bool:
    return (
        distance > Decimal("6.5") * elapsed
        or (distance >= 25 and steps < 5)
        or (distance >= Decimal("2.5") * elapsed and distance > Decimal("2.2") * steps)
    )


@icontract.require(_valid_measurements)
@icontract.ensure(_respects_accuracy)
@icontract.ensure(_valid_walking_interval)
def classify_interval(
    delta_t_sec: Decimal, delta_dist_m: Decimal, delta_steps: int, accuracy_m: Decimal
) -> TrackPointMotionClass:
    """Classify motion between two GPS points.

    :raises MotionRejected: If the interval exceeds the antifraud limits.
    """
    if accuracy_m > 65:
        return "unknown"
    _reject_anomalies(delta_dist_m, delta_t_sec, delta_steps)
    if _vehicle_motion(delta_dist_m, delta_t_sec, delta_steps):
        return "vehicle_suspected"
    if delta_steps >= 10 and delta_dist_m < 6:
        return "indoor_pacing"
    if delta_steps < 4 and delta_dist_m < 6:
        return "stationary"
    if (
        delta_steps >= 4
        and delta_dist_m >= 6
        and Decimal("0.30") * delta_steps <= delta_dist_m <= Decimal("2.20") * delta_steps
    ):
        return "walking"
    return "unknown"
