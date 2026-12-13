"""
Central operational notification & privacy utility helpers.
Provides PII-safe logging, Aadhaar masking, and unified dispatch notification hooks.
"""

import logging

logger = logging.getLogger('pondy.operations')


def mask_aadhaar(value):
    """Return masked Aadhaar representation keeping only the last 4 digits."""
    raw = str(value or '').strip()
    if not raw:
        return None
    digits = ''.join(ch for ch in raw if ch.isdigit())
    if len(digits) <= 4:
        return f"XXXX-{digits}" if digits else None
    return f"XXXX-XXXX-{digits[-4:]}"


def mask_phone_for_log(phone):
    """Mask phone numbers in logs so full PII is not written to stdout."""
    digits = ''.join(ch for ch in str(phone or '') if ch.isdigit())
    if len(digits) < 4:
        return '****'
    return f"******{digits[-4:]}"


def emit_booking_notification(event_type, booking=None, driver=None, actor=None, extra=None):
    """
    Central hook for booking/driver operational notifications.
    Currently emits sanitized structured operational logs (no passwords/tokens/full PII)
    and returns structured notification payload metadata.
    """
    payload = {
        'event': event_type,
        'actor': actor or 'system',
        'bookingId': getattr(booking, 'booking_id', None) if booking else None,
        'bookingStatus': getattr(booking, 'status', None) if booking else None,
        'driverId': getattr(driver, 'id', None) if driver else None,
        'extra': extra or {},
    }
    logger.info("notify event=%s booking=%s status=%s actor=%s", payload['event'], payload['bookingId'], payload['bookingStatus'], payload['actor'])
    return payload
