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
