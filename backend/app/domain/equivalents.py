from decimal import ROUND_HALF_UP, Decimal

import icontract

from app.domain.models import EcoEquivalentsVO


def _valid_grams(total_co2_saved_grams: int) -> bool:
    return total_co2_saved_grams >= 0


def _valid_equivalents(total_co2_saved_grams: int, result: EcoEquivalentsVO) -> bool:
    return (
        result.trees_planted_equivalent >= 0
        and result.car_km_avoided >= 0
        and result.smartphone_charges_equivalent >= 0
        and (total_co2_saved_grams != 0 or result.trees_planted_equivalent == 0)
    )


@icontract.require(_valid_grams)
@icontract.ensure(_valid_equivalents)
def compute_eco_equivalents(total_co2_saved_grams: int) -> EcoEquivalentsVO:
    value = Decimal(total_co2_saved_grams)
    return EcoEquivalentsVO(
        total_co2_saved_grams=total_co2_saved_grams,
        trees_planted_equivalent=(value / 20_000).quantize(Decimal(".01"), rounding=ROUND_HALF_UP),
        car_km_avoided=(value / 192).quantize(Decimal(".1"), rounding=ROUND_HALF_UP),
        smartphone_charges_equivalent=total_co2_saved_grams * 100 // 822,
        plastic_bottles_recycled_equivalent=total_co2_saved_grams * 100 // 8_280,
        led_bulb_hours_equivalent=total_co2_saved_grams * 100 // 340,
    )
