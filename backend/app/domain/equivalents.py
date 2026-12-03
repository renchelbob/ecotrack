from decimal import Decimal

import icontract

from app.domain.models import EcoEquivalentsVO


def _valid_grams(total_co2_saved_grams: int) -> bool:
    return total_co2_saved_grams >= 0


def _valid_equivalents(total_co2_saved_grams: int, result: EcoEquivalentsVO) -> bool:
    return (
        result.trees_planted_equivalent >= 0
        and result.car_km_avoided >= 0
        and result.smartphone_charges_equivalent >= 0
        and result.plastic_bottles_recycled_equivalent >= 0
        and result.led_bulb_hours_equivalent >= 0
        and result.total_co2_saved_grams == total_co2_saved_grams
        and (
            total_co2_saved_grams != 0
            or all(
                (
                    result.trees_planted_equivalent == 0,
                    result.car_km_avoided == 0,
                    result.smartphone_charges_equivalent == 0,
                    result.plastic_bottles_recycled_equivalent == 0,
                    result.led_bulb_hours_equivalent == 0,
                )
            )
        )
    )


def _counts_are_nonnegative(result: tuple[int, int, int, int, int]) -> bool:
    trees, car_km, charges, bottles, hours = result
    return trees >= 0 and car_km >= 0 and charges >= 0 and bottles >= 0 and hours >= 0


@icontract.require(_valid_grams)
@icontract.ensure(_counts_are_nonnegative)
def _equivalent_counts(total_co2_saved_grams: int) -> tuple[int, int, int, int, int]:
    """Return hundredths of trees, tenths of kilometres and three whole counts."""
    grams = total_co2_saved_grams
    return (
        (grams + 100) // 200,
        (grams * 10 + 96) // 192,
        grams * 100 // 822,
        grams * 100 // 8_280,
        grams * 100 // 340,
    )


@icontract.require(_valid_grams)
@icontract.ensure(_valid_equivalents)
def compute_eco_equivalents(total_co2_saved_grams: int) -> EcoEquivalentsVO:
    trees, car_km, charges, bottles, hours = _equivalent_counts(total_co2_saved_grams)
    return EcoEquivalentsVO(
        total_co2_saved_grams=total_co2_saved_grams,
        trees_planted_equivalent=Decimal(trees).scaleb(-2),
        car_km_avoided=Decimal(car_km).scaleb(-1),
        smartphone_charges_equivalent=charges,
        plastic_bottles_recycled_equivalent=bottles,
        led_bulb_hours_equivalent=hours,
    )
