"""Partner ride parsing and fleet document compliance helpers."""

import re
from datetime import datetime
from django.utils import timezone
from .billing_utils import round_inr


VEHICLE_TYPE_ALIASES = [
    ('crysta', ['crysta', 'innova crysta', 'hycross']),
    ('innova', ['innova', '6+1', '7+1', 'xylo']),
    ('suv', ['suv', 'muv', 'ertiga', 'marazzo', 'xl6', 'carens', 'tavera']),
    ('tempo', ['tempo', 'traveller', '12 seater', '14 seater', 'minibus']),
    ('sedan', ['sedan', 'dzire', 'swift', 'etios', 'aura', 'xcent', 'amaze', 'verito', 'sunny']),
]

SOURCE_ALIASES = [
    ('makemytrip', ['makemytrip', 'mmt', 'make my trip']),
    ('goibibo', ['goibibo', 'go-ibibo', 'goi']),
    ('savaari', ['savaari']),
    ('cabbazar', ['cabbazar', 'cab bazar']),
    ('b2b_agent', ['b2b', 'agent', 'vendor', 'partner']),
    ('phone_whatsapp', ['whatsapp', 'wa', 'call', 'phone']),
]


def _normalize_date_str(raw_date):
    if not raw_date:
        return ''
    text = raw_date.strip()
    for fmt in (
        '%Y-%m-%d',
        '%d-%m-%Y',
        '%d/%m/%Y',
        '%d-%m-%y',
        '%d/%m/%y',
        '%d %b %Y',
        '%d %B %Y',
        '%d-%b-%Y',
        '%d-%b-%y',
    ):
        try:
            return datetime.strptime(text, fmt).strftime('%Y-%m-%d')
        except ValueError:
            continue
    return ''


def _extract_amount(patterns, text):
    for pat in patterns:
        m = re.search(pat, text, re.IGNORECASE | re.MULTILINE)
        if m:
            num_str = m.group(1).replace(',', '').strip()
            try:
                return round_inr(float(num_str))
            except (TypeError, ValueError):
                continue
    return 0


def parse_partner_booking_text(raw_text):
    """Extract booking fields from pasted MakeMyTrip/Goibibo/B2B WhatsApp or SMS dispatch text."""
    text = (raw_text or '').strip()
    lower = text.lower()

    source = 'b2b_agent'
    for src_code, keywords in SOURCE_ALIASES:
        if any(k in lower for k in keywords):
            source = src_code
            break

    # External Booking Ref
    external_ref = ''
    ref_match = re.search(
        r'(?:booking\s*(?:id|ref|no\.?)|ref(?:erence)?(?:\s*id|\s*no\.?)?|pnr|trip\s*id)\s*[:#\-]?\s*([A-Z0-9\-/]{4,30})',
        text,
        re.IGNORECASE,
    )
    if ref_match:
        external_ref = ref_match.group(1).strip()
    else:
        prefix_ref = re.search(
            r'\b((?:MMT|GOI|SAV|CB|B2B)[A-Z0-9\-]{2,18}\d[A-Z0-9\-]*)\b',
            text,
            re.IGNORECASE,
        )
        if prefix_ref:
            external_ref = prefix_ref.group(1).strip().upper()

    # Phone number (10 digits, optional +91 prefix)
    phone = ''
    phone_match = re.search(r'(?:\+91[\s\-]?|0)?([6-9]\d{9})\b', text)
    if phone_match:
        phone = phone_match.group(1)

    # Customer Name
    customer_name = ''
    name_match = re.search(
        r'(?:customer|guest|pax|passenger|client|name)\s*(?:name)?\s*[:\-]\s*([^\n,|]+)',
        text,
        re.IGNORECASE,
    )
    if name_match:
        candidate = name_match.group(1).strip()
        candidate = re.sub(r'(?:\+91[\s\-]?|0)?[6-9]\d{9}', '', candidate).strip(' -/,|')
        customer_name = candidate[:120]

    # Pickup & Drop
    pickup = ''
    drop = ''
    pickup_match = re.search(
        r'(?:pickup|pick\s*up|from|origin|boarding)\s*(?:location|address|point)?\s*[:\-]\s*([^\n]+)',
        text,
        re.IGNORECASE,
    )
    drop_match = re.search(
        r'(?:drop(?:\s*off)?|to|destination)\s*(?:location|address|point)?\s*[:\-]\s*([^\n]+)',
        text,
        re.IGNORECASE,
    )
    if pickup_match:
        pickup = pickup_match.group(1).strip()
    if drop_match:
        drop = drop_match.group(1).strip()

    if not (pickup and drop):
        route_match = re.search(
            r'\b([A-Za-z][A-Za-z\s\.]{2,35}?)\s*(?:->|=>|→|\bto\b)\s*([A-Za-z][A-Za-z\s\.]{2,35})(?:\n|,|$|\||;)',
            text,
            re.IGNORECASE,
        )
        if route_match:
            if not pickup:
                pickup = route_match.group(1).strip(' .,-')
            if not drop:
                drop = route_match.group(2).strip(' .,-')

    # Date
    travel_date = ''
    date_match = re.search(
        r'\b(\d{4}[-/]\d{1,2}[-/]\d{1,2}|\d{1,2}[-/]\d{1,2}[-/]\d{2,4}|\d{1,2}[\s\-][A-Za-z]{3,9}[\s\-]\d{2,4})\b',
        text,
    )
    if date_match:
        travel_date = _normalize_date_str(date_match.group(1))

    # Time
    preferred_time = ''
    time_match = re.search(r'\b(\d{1,2}[:.]\d{2}\s*(?:AM|PM|am|pm)?)\b', text)
    if time_match:
        preferred_time = time_match.group(1).replace('.', ':').strip().upper()

    # Trip Type
    trip_type = (
        'round'
        if re.search(r'\b(round(?:\s*trip)?|two[\s\-]?way|return(?:\s*trip)?|rt)\b', lower)
        else 'oneway'
    )

    # Vehicle Type
    vehicle_type = 'sedan'
    for v_code, aliases in VEHICLE_TYPE_ALIASES:
        if any(alias in lower for alias in aliases):
            vehicle_type = v_code
            break

    # Financials
    base_fare = _extract_amount([
        r'(?:base\s*fare|cab\s*fare|package\s*amount|tariff)\s*[:\-]?\s*(?:₹|rs\.?|inr)?\s*([\d,]+(?:\.\d{1,2})?)',
    ], text)
    driver_allowance = _extract_amount([
        r'(?:driver\s*allowance|bata|batta|da)\s*[:\-]?\s*(?:₹|rs\.?|inr)?\s*([\d,]+(?:\.\d{1,2})?)',
    ], text)
    toll_charges = _extract_amount([
        r'(?:toll(?:\s*charges?)?)\s*[:\-]?\s*(?:₹|rs\.?|inr)?\s*([\d,]+(?:\.\d{1,2})?)',
    ], text)
    total_fare = _extract_amount([
        r'(?:total\s*fare|grand\s*total|gross\s*fare|total\s*amount|(?<!base\s)fare|(?<!cab\s)amount|price|collect)\s*[:\-]?\s*(?:₹|rs\.?|inr)?\s*([\d,]+(?:\.\d{1,2})?)',
        r'(?:₹|rs\.?|inr)\s*([\d,]+(?:\.\d{1,2})?)',
    ], text)

    if total_fare == 0 and (base_fare > 0 or driver_allowance > 0 or toll_charges > 0):
        total_fare = base_fare + driver_allowance + toll_charges
    elif base_fare == 0 and total_fare > 0:
        base_fare = max(0, total_fare - driver_allowance - toll_charges)

    return {
        'source': source,
        'externalBookingRef': external_ref,
        'customerName': customer_name,
        'customerPhone': phone,
        'pickup': pickup,
        'drop': drop,
        'travelDate': travel_date,
        'preferredTime': preferred_time or '06:00 AM',
        'tripType': trip_type,
        'vehicleType': vehicle_type,
        'baseFare': round_inr(base_fare),
        'driverAllowance': round_inr(driver_allowance),
        'tollCharges': round_inr(toll_charges),
        'totalFare': round_inr(total_fare),
    }


VEHICLE_DOC_FIELDS = [
    ('insurance_expiry', 'Insurance'),
    ('fitness_expiry', 'Fitness (FC)'),
    ('rc_expiry', 'RC'),
    ('permit_expiry', 'Permit'),
    ('puc_expiry', 'PUC'),
]

DRIVER_DOC_FIELDS = [
    ('license_expiry', 'Driving Licence'),
    ('insurance_expiry', 'Insurance'),
    ('fitness_expiry', 'Fitness (FC)'),
]


def _compute_doc_compliance(record, doc_fields, warning_days=30):
    """Evaluate date expiry fields against today and return alerts and severity status."""
    today = timezone.localdate()
    alerts = []
    tracked_count = 0
    has_expired = False
    has_expiring_soon = False

    for field_name, label in doc_fields:
        dt = getattr(record, field_name, None)
        if not dt:
            continue
        tracked_count += 1
        days_left = (dt - today).days
        if days_left < 0:
            has_expired = True
            alerts.append({
                'field': field_name,
                'doc': label,
                'date': str(dt),
                'daysLeft': days_left,
                'severity': 'expired',
            })
        elif days_left <= warning_days:
            has_expiring_soon = True
            alerts.append({
                'field': field_name,
                'doc': label,
                'date': str(dt),
                'daysLeft': days_left,
                'severity': 'expiring_soon',
            })

    alerts.sort(key=lambda item: item['daysLeft'])

    if has_expired:
        status = 'expired'
        first = alerts[0]
        summary = f"{first['doc']} expired {abs(first['daysLeft'])}d ago"
    elif has_expiring_soon:
        status = 'expiring_soon'
        first = alerts[0]
        summary = (
            f"{first['doc']} expires today"
            if first['daysLeft'] == 0
            else f"{first['doc']} expires in {first['daysLeft']}d"
        )
    elif tracked_count > 0:
        status = 'compliant'
        summary = f"All {tracked_count} tracked docs valid"
    else:
        status = 'unknown'
        summary = 'No expiry dates set'

    return {
        'complianceStatus': status,
        'alerts': alerts,
        'trackedDocsCount': tracked_count,
        'complianceSummary': summary,
    }


def compute_vehicle_compliance(vehicle, warning_days=30):
    """Evaluate vehicle expiry dates against today and return alerts and severity status."""
    return _compute_doc_compliance(vehicle, VEHICLE_DOC_FIELDS, warning_days=warning_days)


def compute_driver_compliance(driver, warning_days=30):
    """Evaluate driver DL/insurance/fitness expiry dates against today."""
    return _compute_doc_compliance(driver, DRIVER_DOC_FIELDS, warning_days=warning_days)
