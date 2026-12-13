"""
Shared trip billing & settlement utilities for Pondy Tours & Travels.

100% Database-Driven: All rates and allowances are read strictly from `pricing.VehiclePricing`.
No hardcoded fallback tariffs exist in runtime billing logic.
"""

from pricing.models import VehiclePricing


class PricingNotConfiguredError(Exception):
    """Raised when active pricing is missing in the PostgreSQL VehiclePricing table."""


def round_inr(value):
    """Safely convert numeric/decimal input to a non-negative rounded integer INR amount."""
    try:
        return max(0, int(round(float(value or 0))))
    except (ValueError, TypeError):
        return 0


def _get_pricing_row(vehicle_type):
    code = (vehicle_type or "").strip().lower()
    if not code:
        raise PricingNotConfiguredError("Vehicle category is required.")
    vp = VehiclePricing.objects.filter(vehicle_code__iexact=code, is_active=True).first()
    if not vp:
        vp = VehiclePricing.objects.filter(vehicle_code__iexact=code).first()
    if not vp:
        raise PricingNotConfiguredError(
            f"Pricing for '{code}' is not configured in database. Please contact Admin."
        )
    return vp


def compute_quoted_fare(trip_type, vehicle_type, distance_km=0):
    """
    Calculate canonical fare on the backend strictly from VehiclePricing in DB
    and return an immutable pricing snapshot.
    """
    t_type = "round" if str(trip_type or "").lower().startswith("round") else "oneway"
    vp = _get_pricing_row(vehicle_type)
    code = vp.vehicle_code.lower()

    oneway_rate = float(vp.oneway_rate_per_km)
    round_rate = float(vp.roundtrip_rate_per_km)
    min_oneway = int(vp.min_oneway_km)
    min_round = int(vp.min_roundtrip_km)
    std_allowance = round_inr(vp.driver_allowance_per_day)
    over_400_allowance = round_inr(vp.over_400km_driver_allowance)

    try:
        raw_dist = max(0.0, float(distance_km or 0.0))
    except (ValueError, TypeError):
        raw_dist = 0.0

    min_km = min_round if t_type == "round" else min_oneway
    rate_per_km = round_rate if t_type == "round" else oneway_rate
    effective_km = max(raw_dist, float(min_km)) if raw_dist > 0 else float(min_km)

    base_fare = round_inr(effective_km * rate_per_km)
    driver_allowance = over_400_allowance if effective_km >= 400 else std_allowance
    estimated_fare = base_fare + driver_allowance

    return {
        "tripType": t_type,
        "vehicleCode": code,
        "distanceKm": round(raw_dist, 1),
        "effectiveKm": round(effective_km, 1),
        "ratePerKm": rate_per_km,
        "minKm": min_km,
        "baseFare": base_fare,
        "driverAllowance": driver_allowance,
        "estimatedFare": estimated_fare,
        "pricingSnapshot": {
            "vehicleCode": code,
            "tripType": t_type,
            "onewayRatePerKm": oneway_rate,
            "roundtripRatePerKm": round_rate,
            "minKmApplied": min_km,
            "distanceInputKm": round(raw_dist, 1),
            "effectiveKm": round(effective_km, 1),
            "driverAllowance": driver_allowance,
            "baseFare": base_fare,
            "quotedTotal": estimated_fare,
            "defaultToll": round_inr(vp.default_toll),
            "defaultParking": round_inr(vp.default_parking),
            "defaultPermit": round_inr(vp.default_permit),
            "hillStationSurcharge": round_inr(vp.hill_station_surcharge),
            "waitingChargePerHour": round_inr(vp.waiting_charge_per_hour),
        },
    }


def get_default_driver_allowance(vehicle_type):
    """Look up daily driver allowance strictly from VehiclePricing table in DB."""
    vp = _get_pricing_row(vehicle_type)
    return round_inr(vp.driver_allowance_per_day)


def split_initial_fare_and_allowance(total_estimated_fare, vehicle_type, override_allowance=None):
    """
    Split a quoted total fare into `(base_fare, driver_allowance)` using DB allowance
    without changing the quoted customer total.
    """
    total = round_inr(total_estimated_fare)
    if override_allowance is not None and str(override_allowance).strip() != "":
        allowance = round_inr(override_allowance)
    else:
        allowance = get_default_driver_allowance(vehicle_type)
    if total <= 0:
        return 0, allowance
    if total >= allowance:
        return total - allowance, allowance
    return total, 0


def get_booking_billing_snapshot(booking):
    """
    Compute canonical, rounded INR itemized billing fields for any Booking,
    including legacy rows created before itemized columns existed.
    """
    toll = round_inr(getattr(booking, "toll_charges", 0))
    other = round_inr(getattr(booking, "other_charges", 0))
    advance = round_inr(getattr(booking, "advance_paid", 0))
    allowance_raw = getattr(booking, "driver_allowance", None)
    base_raw = getattr(booking, "base_fare", None)

    legacy_total = round_inr(
        booking.actual_fare if booking.actual_fare is not None else getattr(booking.lead, "estimated_fare", 0)
    )

    if base_raw is not None:
        base_fare = round_inr(base_raw)
        allowance = round_inr(allowance_raw)
        total_fare = base_fare + allowance + toll + other
    else:
        if round_inr(allowance_raw) > 0:
            allowance = round_inr(allowance_raw)
        else:
            try:
                allowance = get_default_driver_allowance(getattr(booking.lead, "vehicle_type", ""))
            except PricingNotConfiguredError:
                allowance = 0
        non_extras = max(0, legacy_total - toll - other)
        if non_extras >= allowance:
            base_fare = non_extras - allowance
        else:
            base_fare = non_extras
            allowance = 0
        total_fare = base_fare + allowance + toll + other if legacy_total > 0 else 0

    balance = max(0, total_fare - advance)

    return {
        "baseFare": base_fare,
        "driverAllowance": allowance,
        "startingTotal": base_fare + allowance,
        "tollCharges": toll,
        "otherCharges": other,
        "otherChargesNote": getattr(booking, "other_charges_note", None) or "",
        "actualFare": total_fare,
        "advancePaid": advance,
        "balanceAmount": balance,
    }


def apply_booking_billing_update(booking, *, base_fare=None, driver_allowance=None, toll_charges=None, other_charges=None, other_charges_note=None, advance_paid=None, override_balance=None):
    """
    Update itemized charges on `booking` and recalculate `actual_fare` and `balance_amount`.
    Returns the updated billing snapshot dict.
    """
    snap = get_booking_billing_snapshot(booking)

    new_base = round_inr(base_fare) if base_fare is not None else snap["baseFare"]
    new_allowance = round_inr(driver_allowance) if driver_allowance is not None else snap["driverAllowance"]
    new_toll = round_inr(toll_charges) if toll_charges is not None else snap["tollCharges"]
    new_other = round_inr(other_charges) if other_charges is not None else snap["otherCharges"]
    new_advance = round_inr(advance_paid) if advance_paid is not None else snap["advancePaid"]

    new_total = new_base + new_allowance + new_toll + new_other
    new_balance = round_inr(override_balance) if override_balance is not None else max(0, new_total - new_advance)

    booking.base_fare = new_base
    booking.driver_allowance = new_allowance
    booking.toll_charges = new_toll
    booking.other_charges = new_other
    if other_charges_note is not None:
        booking.other_charges_note = str(other_charges_note).strip() or None
    booking.actual_fare = new_total
    booking.advance_paid = new_advance
    booking.balance_amount = new_balance

    return get_booking_billing_snapshot(booking)
