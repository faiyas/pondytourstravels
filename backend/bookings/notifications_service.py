"""
Central operational notification, audit logging & privacy utility helpers.
Provides PII-safe logging, Aadhaar masking, persistent in-app notification inbox delivery,
and AdminActivityLog persistence.
"""

import logging

logger = logging.getLogger('pondy.operations')


def mask_aadhaar(value):
    """Return masked Aadhaar representation keeping only the last 4 digits."""
    from .kyc_crypto import decrypt_kyc_secret
    raw = str(decrypt_kyc_secret(value) or '').strip()
    if not raw:
        return None
    digits = ''.join(ch for ch in raw if ch.isdigit())
    if len(digits) <= 4:
        return f"XXXX-{digits}" if digits else None
    return f"XXXX-XXXX-{digits[-4:]}"


def mask_phone_for_log(phone):
    """Mask phone numbers in logs and optional PII-redacted exports."""
    digits = ''.join(ch for ch in str(phone or '') if ch.isdigit())
    if len(digits) < 4:
        return '****'
    return f"******{digits[-4:]}"


def _clean_last10(phone):
    digits = ''.join(ch for ch in str(phone or '') if ch.isdigit())
    return digits[-10:] if len(digits) >= 10 else ''


def log_admin_activity(request, action, target_type='', target_id='', details=''):
    """Persist an auditable admin action row without exposing PII/secrets."""
    try:
        from .models import AdminActivityLog
        actor = getattr(getattr(request, 'user', None), 'username', None) or 'admin'
        ip = request.META.get('HTTP_X_FORWARDED_FOR', '').split(',')[0].strip() or request.META.get('REMOTE_ADDR')
        AdminActivityLog.objects.create(
            actor_username=actor[:150],
            action=str(action)[:80],
            target_type=str(target_type)[:60],
            target_id=str(target_id)[:80],
            details=str(details)[:1000],
            ip_address=ip or None,
        )
    except Exception:
        logger.exception("Failed writing AdminActivityLog action=%s", action)


def _create_notification(role, recipient_id, event_type, title, message, booking=None):
    try:
        from .models import AppNotification
        AppNotification.objects.create(
            recipient_role=role,
            recipient_id=recipient_id,
            booking=booking,
            event_type=event_type[:60],
            title=title[:160],
            message=message,
        )
    except Exception:
        logger.exception("Failed persisting AppNotification event=%s role=%s", event_type, role)


def emit_booking_notification(event_type, booking=None, driver=None, actor=None, extra=None):
    """
    Central hook for booking/driver operational notifications.
    Emits sanitized operational logs AND creates persistent Customer / Driver / Admin inbox notifications.
    """
    payload = {
        'event': event_type,
        'actor': actor or 'system',
        'bookingId': getattr(booking, 'booking_id', None) if booking else None,
        'bookingStatus': getattr(booking, 'status', None) if booking else None,
        'driverId': getattr(driver, 'id', None) if driver else None,
        'extra': extra or {},
    }
    logger.info(
        "notify event=%s booking=%s status=%s actor=%s",
        payload['event'],
        payload['bookingId'],
        payload['bookingStatus'],
        payload['actor'],
    )

    try:
        if booking is not None and getattr(booking, 'lead', None) is not None:
            from .models import Customer
            bid = booking.booking_id
            route = f"{booking.lead.pickup} -> {booking.lead.drop}"
            cust_phone = _clean_last10(booking.lead.customer_phone)
            cust = getattr(booking.lead, 'customer', None) or (
                Customer.objects.filter(phone__endswith=cust_phone).first() if cust_phone else None
            )

            if event_type == 'booking_created':
                _create_notification(
                    'admin', None, event_type,
                    f"New Enquiry {bid}",
                    f"{booking.lead.customer_name} requested {route} on {booking.lead.travel_date}.",
                    booking=booking,
                )
            elif event_type in ('booking_confirmed', 'booking_driver_assigned', 'driver_assigned'):
                drv_label = booking.driver_name or (driver.name if driver else 'Driver')
                if cust:
                    _create_notification(
                        'customer', cust.id, event_type,
                        f"Trip Update • {bid}",
                        f"Booking {bid} ({route}) status: {booking.status.replace('_', ' ').title()}. Cab: {drv_label} ({booking.vehicle_number or 'TBA'}).",
                        booking=booking,
                    )
                if driver:
                    _create_notification(
                        'driver', driver.id, 'driver_assigned',
                        f"New Duty Assigned • {bid}",
                        f"Pickup {booking.lead.pickup} -> {booking.lead.drop} on {booking.lead.travel_date} ({booking.lead.preferred_time}).",
                        booking=booking,
                    )
            elif event_type == 'trip_started':
                if cust:
                    _create_notification(
                        'customer', cust.id, event_type,
                        f"Trip Started • {bid}",
                        f"Your Pondy Tours cab has started the journey ({route}). Track live cab anytime.",
                        booking=booking,
                    )
            elif event_type in ('trip_completed', 'booking_completed'):
                if cust:
                    _create_notification(
                        'customer', cust.id, event_type,
                        f"Trip Completed • {bid}",
                        f"Journey {route} completed. Final Fare: ₹{int(round(float(booking.actual_fare or 0)))}. Thank you for riding with Pondy Tours!",
                        booking=booking,
                    )
            elif event_type in ('booking_cancelled', 'customer_cancellation_requested'):
                _create_notification(
                    'admin', None, event_type,
                    f"Cancellation Update • {bid}",
                    f"{bid} ({route}) marked {booking.status}.",
                    booking=booking,
                )
                if cust:
                    _create_notification(
                        'customer', cust.id, event_type,
                        f"Cancellation Update • {bid}",
                        f"Booking {bid} status updated: {booking.status}.",
                        booking=booking,
                    )
            elif event_type == 'booking_correction':
                _create_notification(
                    'admin', None, event_type,
                    f"Audit Correction • {bid}",
                    f"Authorized correction saved on {bid} by {actor}.",
                    booking=booking,
                )
    except Exception:
        logger.exception("Notification fanout error event=%s", event_type)

    return payload
