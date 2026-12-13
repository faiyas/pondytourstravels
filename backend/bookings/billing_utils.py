"""
Shared trip billing & settlement utilities for Pondy Tours & Travels.

Ensures consistent integer-rounded INR (₹) calculations across:
- Website enquiry creation (`leads/views.py`)
- Driver trip start (`base_fare` + `driver_allowance`) & closing (`toll_charges` + `other_charges`)
- Admin Dispatch Voucher edits (`admin_api.py`)
- Customer trip receipts (`driver_auth_api.py`)
"""

from pricing.models import VehiclePricing

DEFAULT_ALLOWANCE_BY_VEHICLE = {
    "sedan": 400,
    "muv": 400,
    "ertiga": 400,
    "innova": 500,
    "crysta": 500,
}


def round_inr(value):
    """Safely convert numeric/decimal input to a non-negative rounded integer INR amount."""
    try:
        return max(0, int(round(float(value or 0))))
    except (ValueError, TypeError):
        return 0


DEFAULT_RATES_BY_VEHICLE = {
    "sedan": {"oneway": 15.0, "round": 12.0, "min_oneway": 130, "min_round": 250, "allowance": 400, "over400": 600},
    "muv": {"oneway": 19.0, "round": 16.0, "min_oneway": 130, "min_round": 250, "allowance": 400, "over400": 600},
    "ertiga": {"oneway": 19.0, "round": 16.0, "min_oneway": 130, "min_round": 250, "allowance": 400, "over400": 600},
    "innova": {"oneway": 20.0, "round": 18.0, "min_oneway": 130, "min_round": 250, "allowance": 500, "over400": 700},
    "crysta": {"oneway": 23.0, "round": 21.0, "min_oneway": 130, "min_round": 250, "allowance": 500, "over400": 700},
}


def compute_quoted_fare(trip_type, vehicle_type, distance_km=0):
    """
    Calculate canonical fare on the backend using VehiclePricing rates and return an immutable pricing snapshot.
    Prevents client-side fare tampering and freezes historical quotes against future tariff edits.
    """
    t_type = "round" if str(trip_type or "").lower().startswith("round") else "oneway"
    code = (vehicle_type or "sedan").strip().lower()
    fallback = DEFAULT_RATES_BY_VEHICLE.get(code, DEFAULT_RATES_BY_VEHICLE["sedan"])

    vp = VehiclePricing.objects.filter(vehicle_code__iexact=code).first()
    oneway_rate = float(vp.oneway_rate_per_km) if vp else fallback["oneway"]
    round_rate = float(vp.roundtrip_rate_per_km) if vp else fallback["round"]
    min_oneway = int(vp.min_oneway_km) if vp else fallback["min_oneway"]
    min_round = int(vp.min_roundtrip_km) if vp else fallback["min_round"]
    std_allowance = round_inr(vp.driver_allowance_per_day) if vp else fallback["allowance"]
    over_400_allowance = round_inr(vp.over_400km_driver_allowance) if vp else fallback["over400"]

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
            "defaultToll": round_inr(vp.default_toll) if vp else 0,
            "defaultParking": round_inr(vp.default_parking) if vp else 0,
            "defaultPermit": round_inr(vp.default_permit) if vp else 0,
            "hillStationSurcharge": round_inr(vp.hill_station_surcharge) if vp else 0,
            "waitingChargePerHour": round_inr(vp.waiting_charge_per_hour) if vp else 0,
        },
    }


def get_default_driver_allowance(vehicle_type):
    """Look up daily driver allowance from VehiclePricing table, with safe defaults."""
    code = (vehicle_type or "sedan").strip().lower()
    try:
        vp = VehiclePricing.objects.filter(vehicle_code__iexact=code).first()
        if vp and vp.driver_allowance_per_day is not None:
            return round_inr(vp.driver_allowance_per_day)
    except Exception:
        pass
    return DEFAULT_ALLOWANCE_BY_VEHICLE.get(code, 400)


def split_initial_fare_and_allowance(total_estimated_fare, vehicle_type):
    """
    Split a quoted total fare into `(base_fare, driver_allowance)` without
    changing the quoted customer total.
    """
    total = round_inr(total_estimated_fare)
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
        # Legacy record fallback: infer base_fare and allowance cleanly from total
        allowance = round_inr(allowance_raw) if round_inr(allowance_raw) > 0 else get_default_driver_allowance(
            getattr(booking.lead, "vehicle_type", "sedan")
        )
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
