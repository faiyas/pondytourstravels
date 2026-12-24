import json
import re
import secrets
import datetime
import urllib.request
from urllib.parse import quote
from django.contrib.auth import authenticate
from django.db import transaction
from django.db.models import Q
from django.utils import timezone
from django.contrib.auth.hashers import make_password, check_password
from rest_framework import status
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.authtoken.models import Token

from .models import Driver, Vehicle, Booking, Customer, AppNotification
from .nvidia_ai_verifier import run_ai_verification_async
from .billing_utils import get_booking_billing_snapshot, apply_booking_billing_update, round_inr
from .notifications_service import emit_booking_notification, mask_aadhaar
from .kyc_crypto import encrypt_kyc_secret, decrypt_kyc_secret
from .partner_utils import compute_driver_compliance

KYC_FILE_FIELDS = {
    'vehicleFrontPhoto': 'vehicle_front_photo',
    'vehicleInteriorPhoto': 'vehicle_interior_photo',
    'rcDocument': 'rc_document',
    'insuranceDocument': 'insurance_document',
    'licenseDocument': 'license_document',
}

BASE64_KYC_PREFIX_RE = re.compile(r'^data:(image/(jpeg|jpg|png|webp)|application/pdf);base64,[A-Za-z0-9+/=\s]+$')
MAX_KYC_BASE64_LEN = 2_500_000  # ~1.8 MB optimized binary payload


def serialize_driver_kyc_meta(driver, include_files=True):
    """Return KYC file availability and (optionally) decrypted optimized base64 KYC/vehicle images."""
    files = {}
    files_status = {}
    for camel_key, model_field in KYC_FILE_FIELDS.items():
        raw_val = getattr(driver, model_field, None)
        has_file = bool(isinstance(raw_val, str) and raw_val.strip())
        files_status[camel_key] = has_file
        if include_files and has_file:
            decrypted = decrypt_kyc_secret(raw_val)
            files[camel_key] = decrypted if (isinstance(decrypted, str) and decrypted.startswith('data:')) else None
        else:
            files[camel_key] = None
    return {
        'kycFiles': files,
        'kycFilesStatus': files_status,
        'aiVerificationStatus': getattr(driver, 'ai_verification_status', 'not_run'),
        'aiVerificationScore': getattr(driver, 'ai_verification_score', None),
        'aiVerificationReport': getattr(driver, 'ai_verification_report', None) or {},
        'aiVerifiedAt': driver.ai_verified_at.isoformat() if getattr(driver, 'ai_verified_at', None) else None,
    }

def clean_phone(phone_str):
    if not phone_str:
        return ""
    digits = ''.join(c for c in str(phone_str) if c.isdigit())
    if len(digits) > 10 and digits.startswith('91'):
        digits = digits[2:]
    return digits[-10:] if len(digits) >= 10 else digits

def get_authenticated_driver(request):
    auth_header = request.headers.get('Authorization') or request.META.get('HTTP_AUTHORIZATION', '')
    bearer_token = auth_header.replace('Bearer ', '').strip() if auth_header.startswith('Bearer ') else auth_header.strip()
    token = (
        request.headers.get('Driver-Token')
        or bearer_token
        or request.GET.get('token')
    )
    if not token:
        return None
    try:
        return Driver.objects.get(session_token=token)
    except Driver.DoesNotExist:
        return None

def get_authenticated_customer(request):
    auth_header = request.headers.get('Authorization') or request.META.get('HTTP_AUTHORIZATION', '')
    bearer_token = auth_header.replace('Bearer ', '').strip() if auth_header.startswith('Bearer ') else auth_header.strip()
    token = (
        request.headers.get('Customer-Token')
        or bearer_token
        or request.GET.get('token')
    )
    if not token:
        return None
    try:
        return Customer.objects.get(session_token=token)
    except Customer.DoesNotExist:
        return None

# ============================================================================
# DRIVER AUTHENTICATION (MOBILE + PASSWORD ONLY - NO EMAIL)
# ============================================================================

@api_view(['POST'])
@permission_classes([AllowAny])
def driver_register(request):
    """
    Onboard a new driver via mobile number & password.
    No email required. Mobile number is marked unverified by default.
    """
    data = request.data
    name = data.get('name', '').strip()
    phone = clean_phone(data.get('phone', ''))
    password = data.get('password', '').strip()
    confirm_password = data.get('confirmPassword', '').strip()
    recovery_pin = data.get('recoveryPin', '').strip()

    if not name or len(name) < 2:
        return Response({'success': False, 'error': 'Please provide a valid full name.'}, status=status.HTTP_400_BAD_REQUEST)
    if not phone or len(phone) < 10:
        return Response({'success': False, 'error': 'Please provide a valid 10-digit mobile number.'}, status=status.HTTP_400_BAD_REQUEST)
    if not password or len(password) < 6:
        return Response({'success': False, 'error': 'Password must be at least 6 characters long.'}, status=status.HTTP_400_BAD_REQUEST)
    if password != confirm_password:
        return Response({'success': False, 'error': 'Passwords do not match.'}, status=status.HTTP_400_BAD_REQUEST)
    if recovery_pin and (not recovery_pin.isdigit() or len(recovery_pin) != 4):
        return Response({'success': False, 'error': 'Security PIN must be exactly 4 digits.'}, status=status.HTTP_400_BAD_REQUEST)

    # Check existing mobile number
    if Driver.objects.filter(phone__endswith=phone).exists():
        return Response({'success': False, 'error': 'A driver account with this mobile number already exists. Please log in.'}, status=status.HTTP_400_BAD_REQUEST)

    formatted_phone = f"+91 {phone}"
    session_token = secrets.token_hex(24)

    driver = Driver.objects.create(
        name=name,
        phone=formatted_phone,
        password_hash=make_password(password),
        recovery_pin_hash=make_password(recovery_pin) if recovery_pin else None,
        is_phone_verified=False,
        session_token=session_token,
        status='pending',
        documents_approved=False,
        onboarding_step=2,
        last_login_at=timezone.now(),
    )

    return Response({
        'success': True,
        'token': session_token,
        'driver': {
            'id': driver.id,
            'name': driver.name,
            'phone': driver.phone,
            'status': driver.status,
            'onboardingStep': driver.onboarding_step,
            'documentsApproved': driver.documents_approved,
        },
        'message': 'Driver registered successfully. Please complete your profile.'
    }, status=status.HTTP_201_CREATED)


@api_view(['POST'])
@permission_classes([AllowAny])
def driver_login(request):
    """
    Authenticate driver using mobile number & password.
    """
    data = request.data
    phone = clean_phone(data.get('phone', ''))
    password = data.get('password', '').strip()

    if not phone or len(phone) < 10 or not password:
        return Response({'success': False, 'error': 'Please enter both mobile number and password.'}, status=status.HTTP_400_BAD_REQUEST)

    driver = Driver.objects.filter(phone__endswith=phone).first()
    if not driver or not driver.password_hash:
        return Response({'success': False, 'error': 'Invalid mobile number or password.'}, status=status.HTTP_401_UNAUTHORIZED)

    if not check_password(password, driver.password_hash):
        return Response({'success': False, 'error': 'Invalid mobile number or password.'}, status=status.HTTP_401_UNAUTHORIZED)

    if driver.status == 'suspended':
        return Response({'success': False, 'error': 'Your driver account has been suspended. Please contact dispatch support at +91 90252 32453.'}, status=status.HTTP_403_FORBIDDEN)

    session_token = secrets.token_hex(24)
    driver.session_token = session_token
    driver.last_login_at = timezone.now()
    driver.save(update_fields=['session_token', 'last_login_at'])

    return Response({
        'success': True,
        'token': session_token,
        'driver': {
            'id': driver.id,
            'name': driver.name,
            'phone': driver.phone,
            'status': driver.status,
            'onboardingStep': driver.onboarding_step,
            'documentsApproved': driver.documents_approved,
            'adminNotes': driver.admin_review_notes,
            'rating': float(driver.rating),
            'totalTrips': driver.total_trips,
            'vehicleCategory': driver.vehicle_category,
            'vehicleNumber': driver.vehicle_number,
        }
    })


@api_view(['POST'])
@permission_classes([AllowAny])
def driver_reset_password(request):
    """
    Secure password reset for driver preventing unauthorized account takeover.
    Requires either current password verification or matching 4-digit Security PIN.
    """
    data = request.data
    phone = clean_phone(data.get('phone', ''))
    new_password = data.get('newPassword', '').strip()
    confirm_password = data.get('confirmPassword', '').strip()
    current_password = data.get('currentPassword', '').strip()
    recovery_pin = data.get('recoveryPin', '').strip()

    if not phone or len(phone) < 10:
        return Response({'success': False, 'error': 'Please enter a valid 10-digit mobile number.'}, status=status.HTTP_400_BAD_REQUEST)
    if not new_password or len(new_password) < 6:
        return Response({'success': False, 'error': 'Password must be at least 6 characters long.'}, status=status.HTTP_400_BAD_REQUEST)
    if new_password != confirm_password:
        return Response({'success': False, 'error': 'Passwords do not match.'}, status=status.HTTP_400_BAD_REQUEST)

    driver = Driver.objects.filter(phone__endswith=phone).first()
    if not driver:
        return Response({'success': False, 'error': 'Driver account not found with this mobile number.'}, status=status.HTTP_404_NOT_FOUND)

    verified = False
    if current_password and driver.password_hash and check_password(current_password, driver.password_hash):
        verified = True
    elif recovery_pin and driver.recovery_pin_hash and check_password(recovery_pin, driver.recovery_pin_hash):
        verified = True

    if not verified:
        return Response({
            'success': False,
            'error': 'Verification failed. Enter your current password or 4-digit Security PIN, or contact Dispatch Desk (+91 90252 32453) to reset.'
        }, status=status.HTTP_403_FORBIDDEN)

    driver.password_hash = make_password(new_password)
    driver.session_token = None
    driver.save(update_fields=['password_hash', 'session_token'])

    return Response({'success': True, 'message': 'Password has been updated. Please log in with your new password.'})


# ============================================================================
# DRIVER ONBOARDING & PROFILE MANAGEMENT
# ============================================================================

@api_view(['GET'])
@permission_classes([AllowAny])
def driver_profile_get(request):
    """
    Get current logged-in driver's profile and KYC document status.
    """
    driver = get_authenticated_driver(request)
    if not driver:
        return Response({'success': False, 'error': 'Authentication required. Please log in.'}, status=status.HTTP_401_UNAUTHORIZED)

    kyc_meta = serialize_driver_kyc_meta(driver)
    return Response({
        'success': True,
        'driver': {
            'id': driver.id,
            'name': driver.name,
            'phone': driver.phone,
            'address': driver.address,
            'city': driver.city,
            'emergencyContact': driver.emergency_contact,
            'experienceYears': driver.experience_years,
            'licenseNumber': driver.license_number,
            'licenseExpiry': str(driver.license_expiry) if driver.license_expiry else None,
            'aadhaarNumber': mask_aadhaar(driver.aadhaar_number),
            'hasAadhaar': bool(driver.aadhaar_number),
            'kycAiConsent': bool(getattr(driver, 'kyc_ai_consent', False)),
            'backgroundGpsConsent': bool(getattr(driver, 'background_gps_consent', False)),
            'vehicleCategory': driver.vehicle_category,
            'vehicleModel': driver.vehicle_model,
            'vehicleNumber': driver.vehicle_number,
            'rcNumber': driver.rc_number,
            'insuranceExpiry': str(driver.insurance_expiry) if driver.insurance_expiry else None,
            'fitnessExpiry': str(driver.fitness_expiry) if driver.fitness_expiry else None,
            'onboardingStep': driver.onboarding_step,
            'documentsApproved': driver.documents_approved,
            'status': driver.status,
            'adminNotes': driver.admin_review_notes,
            'rating': float(driver.rating),
            'totalTrips': driver.total_trips,
            **compute_driver_compliance(driver),
            **kyc_meta,
        }
    })


@api_view(['POST', 'PATCH'])
@permission_classes([AllowAny])
def driver_profile_update(request):
    """
    Update driver personal profile, contact, expiry dates, and background GPS consent.
    Preserves approval status for non-document profile edits.
    """
    driver = get_authenticated_driver(request)
    if not driver:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    data = request.data
    driver.address = data.get('address', driver.address)
    driver.city = data.get('city', driver.city or 'Pondicherry')
    driver.emergency_contact = data.get('emergencyContact', driver.emergency_contact)
    if 'experienceYears' in data:
        try:
            driver.experience_years = int(data.get('experienceYears') or 1)
        except (TypeError, ValueError):
            pass
    if 'licenseExpiry' in data:
        driver.license_expiry = data.get('licenseExpiry') or None
    if 'insuranceExpiry' in data:
        driver.insurance_expiry = data.get('insuranceExpiry') or None
    if 'fitnessExpiry' in data:
        driver.fitness_expiry = data.get('fitnessExpiry') or None
    if 'backgroundGpsConsent' in data:
        driver.background_gps_consent = bool(data.get('backgroundGpsConsent'))

    if driver.onboarding_step < 3:
        driver.onboarding_step = 3

    driver.save()
    return Response({'success': True, 'message': 'Driver profile saved.', 'onboardingStep': driver.onboarding_step})


@api_view(['POST'])
@permission_classes([AllowAny])
def driver_documents_submit(request):
    """
    Steps 3 & 4: Submit Driving Licence, Aadhaar, Vehicle Reg, RC, compliance dates,
    and optimized base64 vehicle/document photos for NVIDIA AI verification + Admin review.
    Sets onboarding_step to 5 (Submitted for Admin Review).
    """
    driver = get_authenticated_driver(request)
    if not driver:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    data = request.data
    driver.license_number = (data.get('licenseNumber') or '').strip().upper()
    if 'licenseExpiry' in data:
        driver.license_expiry = data.get('licenseExpiry') or None
    raw_aadhaar = (data.get('aadhaarNumber') or '').strip()
    if raw_aadhaar and not raw_aadhaar.startswith('XXXX'):
        driver.aadhaar_number = encrypt_kyc_secret(raw_aadhaar)
    
    driver.vehicle_category = data.get('vehicleCategory') or 'sedan'
    driver.vehicle_model = (data.get('vehicleModel') or '').strip()
    driver.vehicle_number = (data.get('vehicleNumber') or '').strip().upper()
    driver.rc_number = (data.get('rcNumber') or '').strip().upper()
    if 'insuranceExpiry' in data:
        driver.insurance_expiry = data.get('insuranceExpiry') or None
    if 'fitnessExpiry' in data:
        driver.fitness_expiry = data.get('fitnessExpiry') or None
    if 'kycAiConsent' in data:
        driver.kyc_ai_consent = bool(data.get('kycAiConsent'))

    # Validate & encrypt optimized base64 KYC/Vehicle images at rest
    kyc_payload = data.get('kycFiles') if isinstance(data.get('kycFiles'), dict) else {}
    uploaded_any = False
    for camel_key, model_field in KYC_FILE_FIELDS.items():
        b64_val = kyc_payload.get(camel_key) or data.get(camel_key)
        if b64_val and isinstance(b64_val, str) and b64_val.strip():
            cleaned_val = b64_val.strip()
            if not BASE64_KYC_PREFIX_RE.match(cleaned_val):
                return Response({
                    'success': False,
                    'error': f'Invalid optimized base64 format for {camel_key}. Upload JPG, PNG, WebP, or PDF.',
                }, status=status.HTTP_400_BAD_REQUEST)
            if len(cleaned_val) > MAX_KYC_BASE64_LEN:
                return Response({
                    'success': False,
                    'error': f'Optimized image for {camel_key} is still too large. Please pick a smaller image.',
                }, status=status.HTTP_400_BAD_REQUEST)
            setattr(driver, model_field, encrypt_kyc_secret(cleaned_val))
            uploaded_any = True

    driver.onboarding_step = 5
    driver.status = 'pending'
    driver.documents_approved = False
    if uploaded_any:
        driver.ai_verification_status = 'not_run'
    driver.save()

    # Link or register vehicle in fleet roster
    if driver.vehicle_number:
        v_obj, _ = Vehicle.objects.get_or_create(
            registration_number=driver.vehicle_number,
            defaults={
                'category': driver.vehicle_category,
                'model_name': driver.vehicle_model or 'Registered Cab',
                'assigned_driver': driver,
                'insurance_expiry': driver.insurance_expiry,
                'fitness_expiry': driver.fitness_expiry,
                'status': 'active',
            }
        )
        v_obj.assigned_driver = driver
        v_obj.save()

    ai_started = run_ai_verification_async(driver.id) if uploaded_any else False

    return Response({
        'success': True,
        'message': 'Driver documents & vehicle submitted for admin approval!',
        'onboardingStep': 5,
        'status': driver.status,
        'aiScanTriggered': ai_started,
    })


# ============================================================================
# DRIVER DUTY OPPORTUNITIES & ACTIVE JOURNEYS
# ============================================================================

@api_view(['GET'])
@permission_classes([AllowAny])
def driver_duties_list(request):
    """
    View assigned trip duties. Only approved and legally eligible drivers can view active trips.
    """
    driver = get_authenticated_driver(request)
    if not driver:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    if not driver.documents_approved or driver.status not in ['active', 'on_duty']:
        return Response({
            'success': True,
            'isEligible': False,
            'status': driver.status,
            'message': 'Your account is under document review. Dispatch duties will appear once approved by the admin.',
            'duties': []
        })

    # Find active/completed bookings assigned to this driver by Booking status (excludes cancelled/unconfirmed)
    clean_p = clean_phone(driver.phone)
    assigned_bookings = Booking.objects.filter(
        status__in=['confirmed', 'driver_assigned', 'in_progress', 'completed']
    ).select_related('lead').order_by('-created_at')

    matching_duties = []
    for b in assigned_bookings:
        is_assigned = (b.driver_id == driver.id) or (b.driver_phone and clean_phone(b.driver_phone) == clean_p)
        if is_assigned:
            billing = get_booking_billing_snapshot(b)
            matching_duties.append({
                'id': b.id,
                'bookingId': b.booking_id,
                'customerName': b.lead.customer_name,
                'customerPhone': b.lead.customer_phone,
                'pickup': b.lead.pickup,
                'drop': b.lead.drop,
                'optionalStops': getattr(b.lead, 'optional_stops', None),
                'tripType': b.lead.trip_type,
                'travelDate': str(b.lead.travel_date),
                'preferredTime': str(b.lead.preferred_time),
                'returnDate': str(b.lead.return_date) if getattr(b.lead, 'return_date', None) else None,
                'returnTime': str(b.lead.return_time) if getattr(b.lead, 'return_time', None) else None,
                'vehicleType': b.lead.vehicle_type,
                'passengerCount': getattr(b.lead, 'passenger_count', 1),
                'luggageInfo': getattr(b.lead, 'luggage_info', None),
                'vehicleNumber': b.vehicle_number or driver.vehicle_number,
                'status': b.status,
                'adminNotes': b.admin_notes,
                'startedAt': b.started_at.isoformat() if getattr(b, 'started_at', None) else None,
                'completedAt': b.completed_at.isoformat() if getattr(b, 'completed_at', None) else None,
                **billing,
            })

    return Response({
        'success': True,
        'isEligible': True,
        'status': driver.status,
        'duties': matching_duties,
    })


@api_view(['POST'])
@permission_classes([AllowAny])
def driver_duty_update_status(request, pk):
    """
    Allows approved, assigned driver to:
    1) Start journey (`in_progress`) with Base Fare + Driver Allowance.
    2) Close / complete trip (`completed`) with Toll Charges + Other Charges & note.
    """
    driver = get_authenticated_driver(request)
    if not driver:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    if not driver.documents_approved or driver.status not in ['active', 'on_duty']:
        return Response({'success': False, 'error': 'Driver account is not approved for trip updates.'}, status=status.HTTP_403_FORBIDDEN)

    data = request.data
    new_status = data.get('status')
    if new_status not in ['in_progress', 'completed']:
        return Response({'success': False, 'error': 'Invalid status update.'}, status=status.HTTP_400_BAD_REQUEST)

    actor = f"driver:{driver.name}"
    with transaction.atomic():
        try:
            booking = Booking.objects.select_for_update().select_related('lead').get(pk=pk)
        except Booking.DoesNotExist:
            return Response({'success': False, 'error': 'Booking voucher not found.'}, status=status.HTTP_404_NOT_FOUND)

        clean_p = clean_phone(driver.phone)
        is_assigned = (booking.driver_id == driver.id) or (booking.driver_phone and clean_phone(booking.driver_phone) == clean_p)
        if not is_assigned:
            return Response({'success': False, 'error': 'Permission denied. This duty is not assigned to you.'}, status=status.HTTP_403_FORBIDDEN)

        if booking.status == 'cancelled':
            return Response({'success': False, 'error': 'Cancelled bookings cannot be updated.'}, status=status.HTTP_400_BAD_REQUEST)

        prev_status = booking.status
        history = getattr(booking, 'status_history', []) or []

        if new_status == 'in_progress':
            if prev_status in ('in_progress', 'completed'):
                return Response({'success': False, 'error': f'Trip is already {prev_status}.'}, status=status.HTTP_400_BAD_REQUEST)
            req_base = data.get('baseFare')
            req_allowance = data.get('driverAllowance')
            for val_name, val in [('baseFare', req_base), ('driverAllowance', req_allowance)]:
                if val is not None and float(val or 0) < 0:
                    return Response({'success': False, 'error': f'{val_name} cannot be negative.'}, status=status.HTTP_400_BAD_REQUEST)

            snap = apply_booking_billing_update(
                booking,
                base_fare=req_base,
                driver_allowance=req_allowance,
            )
            if not booking.started_at:
                booking.started_at = timezone.now()
            booking.status = 'in_progress'
            if booking.driver_id is None:
                booking.driver = driver
            history.append({
                'from': prev_status,
                'to': 'in_progress',
                'actor': actor,
                'timestamp': timezone.now().isoformat(),
                'note': (
                    f"Driver {driver.name} started trip "
                    f"(Base Fare ₹{snap['baseFare']} + Driver Allowance ₹{snap['driverAllowance']} = ₹{snap['startingTotal']})"
                ),
            })
            booking.status_history = history
            booking.save()

            driver.status = 'on_duty'
            driver.save(update_fields=['status'])

            emit_booking_notification('trip_started', booking=booking, driver=driver, actor=actor)
            return Response({
                'success': True,
                'bookingStatus': booking.status,
                'billing': snap,
            })

        # new_status == 'completed' (Closing trip with Toll & Other charges)
        if prev_status == 'completed':
            return Response({'success': False, 'error': 'Trip is already completed and closed.'}, status=status.HTTP_400_BAD_REQUEST)

        try:
            toll_val = data.get('tollCharges', booking.toll_charges or 0)
            other_val = data.get('otherCharges', booking.other_charges or 0)
            if float(toll_val or 0) < 0 or float(other_val or 0) < 0:
                return Response({'success': False, 'error': 'Toll and other charges cannot be negative.'}, status=status.HTTP_400_BAD_REQUEST)
        except (ValueError, TypeError):
            return Response({'success': False, 'error': 'Please enter valid numeric amounts for toll and other charges.'}, status=status.HTTP_400_BAD_REQUEST)

        snap = apply_booking_billing_update(
            booking,
            base_fare=data.get('baseFare'),
            driver_allowance=data.get('driverAllowance'),
            toll_charges=round_inr(toll_val),
            other_charges=round_inr(other_val),
            other_charges_note=data.get('otherChargesNote', booking.other_charges_note),
        )
        booking.status = 'completed'
        booking.completed_at = timezone.now()
        if booking.driver_id is None:
            booking.driver = driver

        extra_note = f" ({snap['otherChargesNote']})" if snap['otherChargesNote'] else ""
        history.append({
            'from': prev_status,
            'to': 'completed',
            'actor': actor,
            'timestamp': timezone.now().isoformat(),
            'note': (
                f"Driver {driver.name} closed trip — Base ₹{snap['baseFare']}, "
                f"Allowance ₹{snap['driverAllowance']}, Toll ₹{snap['tollCharges']}, "
                f"Other ₹{snap['otherCharges']}{extra_note} | Final Total ₹{snap['actualFare']}"
            ),
        })
        booking.status_history = history
        booking.save()

        driver.total_trips = (driver.total_trips or 0) + 1
        driver.status = 'active'
        driver.save(update_fields=['total_trips', 'status'])

    emit_booking_notification('trip_completed', booking=booking, driver=driver, actor=actor)
    return Response({
        'success': True,
        'bookingStatus': booking.status,
        'billing': snap,
    })


# ============================================================================
# CUSTOMER AUTHENTICATION (MOBILE + PASSWORD - NO EMAIL DEPENDENCY)
# ============================================================================

def _link_customer_leads(customer, extra_phone=None):
    """Attach unlinked historical Lead records matching customer phone to preserve continuity."""
    try:
        from leads.models import Lead
        for raw_p in (customer.phone, extra_phone):
            digits = clean_phone(raw_p or '')
            if len(digits) >= 10:
                Lead.objects.filter(customer__isnull=True, customer_phone__endswith=digits).update(customer=customer)
    except Exception:
        pass


def _is_customer_booking_owner(booking, customer, phone_suffix):
    lead = getattr(booking, 'lead', None)
    if not lead:
        return False
    if lead.customer_id == customer.id:
        return True
    return bool(phone_suffix and lead.customer_phone and lead.customer_phone.endswith(phone_suffix))


@api_view(['POST'])
@permission_classes([AllowAny])
def customer_register(request):
    """
    Register customer using mobile number & password without email requirement.
    """
    data = request.data
    name = data.get('name', '').strip()
    phone = clean_phone(data.get('phone', ''))
    password = data.get('password', '').strip()
    confirm_password = data.get('confirmPassword', '').strip()
    recovery_pin = data.get('recoveryPin', '').strip()

    if not name or len(name) < 2:
        return Response({'success': False, 'error': 'Please provide your full name.'}, status=status.HTTP_400_BAD_REQUEST)
    if not phone or len(phone) < 10:
        return Response({'success': False, 'error': 'Please enter a valid 10-digit mobile number.'}, status=status.HTTP_400_BAD_REQUEST)
    if not password or len(password) < 6:
        return Response({'success': False, 'error': 'Password must be at least 6 characters long.'}, status=status.HTTP_400_BAD_REQUEST)
    if password != confirm_password:
        return Response({'success': False, 'error': 'Passwords do not match.'}, status=status.HTTP_400_BAD_REQUEST)

    if Customer.objects.filter(phone__endswith=phone).exists():
        return Response({'success': False, 'error': 'An account already exists with this mobile number. Please log in.'}, status=status.HTTP_400_BAD_REQUEST)

    formatted_phone = f"+91 {phone}"
    session_token = secrets.token_hex(24)

    customer = Customer.objects.create(
        name=name,
        phone=formatted_phone,
        email=(data.get('email') or '').strip() or None,
        password_hash=make_password(password),
        recovery_pin_hash=make_password(recovery_pin) if recovery_pin else None,
        is_phone_verified=False,
        session_token=session_token,
        last_login_at=timezone.now(),
    )
    _link_customer_leads(customer)

    return Response({
        'success': True,
        'token': session_token,
        'customer': {
            'id': customer.id,
            'name': customer.name,
            'phone': customer.phone,
            'email': customer.email,
        },
        'message': 'Account created successfully!'
    }, status=status.HTTP_201_CREATED)


@api_view(['POST'])
@permission_classes([AllowAny])
def customer_login(request):
    """
    Login customer using mobile number & password.
    """
    data = request.data
    phone = clean_phone(data.get('phone', ''))
    password = data.get('password', '').strip()

    if not phone or len(phone) < 10 or not password:
        return Response({'success': False, 'error': 'Please enter your mobile number and password.'}, status=status.HTTP_400_BAD_REQUEST)

    customer = Customer.objects.filter(phone__endswith=phone).first()
    if not customer or not check_password(password, customer.password_hash):
        return Response({'success': False, 'error': 'Invalid mobile number or password.'}, status=status.HTTP_401_UNAUTHORIZED)

    session_token = secrets.token_hex(24)
    customer.session_token = session_token
    customer.last_login_at = timezone.now()
    customer.save(update_fields=['session_token', 'last_login_at'])
    _link_customer_leads(customer)

    return Response({
        'success': True,
        'token': session_token,
        'customer': {
            'id': customer.id,
            'name': customer.name,
            'phone': customer.phone,
            'email': customer.email,
        }
    })


@api_view(['GET', 'PATCH', 'DELETE'])
@permission_classes([AllowAny])
def customer_profile_manage(request):
    """
    Retrieve, update (name, mobile, email), or permanently delete an authenticated customer account.
    """
    customer = get_authenticated_customer(request)
    if not customer:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    if request.method == 'GET':
        return Response({
            'success': True,
            'customer': {
                'id': customer.id,
                'name': customer.name,
                'phone': customer.phone,
                'email': customer.email,
            }
        })

    if request.method == 'DELETE':
        pwd = (request.data.get('password') or '').strip() if isinstance(request.data, dict) else ''
        confirm_flag = bool(request.data.get('confirm')) if isinstance(request.data, dict) else False
        if pwd:
            if not check_password(pwd, customer.password_hash):
                return Response({'success': False, 'error': 'Incorrect password.'}, status=status.HTTP_403_FORBIDDEN)
        elif not confirm_flag:
            return Response({'success': False, 'error': 'Please enter your password or confirm deletion.'}, status=status.HTTP_400_BAD_REQUEST)
        customer.delete()
        return Response({'success': True, 'message': 'Your customer account has been permanently deleted.'})

    data = request.data or {}
    if 'name' in data:
        new_name = (data.get('name') or '').strip()
        if len(new_name) < 2:
            return Response({'success': False, 'error': 'Please enter a valid full name.'}, status=status.HTTP_400_BAD_REQUEST)
        customer.name = new_name

    if 'phone' in data:
        cleaned_p = clean_phone(data.get('phone', ''))
        if len(cleaned_p) < 10:
            return Response({'success': False, 'error': 'Please enter a valid 10-digit mobile number.'}, status=status.HTTP_400_BAD_REQUEST)
        if Customer.objects.filter(phone__endswith=cleaned_p).exclude(pk=customer.pk).exists():
            return Response({'success': False, 'error': 'Another customer account already uses this mobile number.'}, status=status.HTTP_409_CONFLICT)
        _link_customer_leads(customer, extra_phone=customer.phone)
        customer.phone = f"+91 {cleaned_p}"

    if 'email' in data:
        raw_email = (data.get('email') or '').strip()
        if raw_email and '@' not in raw_email:
            return Response({'success': False, 'error': 'Please enter a valid email address.'}, status=status.HTTP_400_BAD_REQUEST)
        customer.email = raw_email or None

    customer.save()
    _link_customer_leads(customer)
    return Response({
        'success': True,
        'message': 'Profile updated successfully.',
        'customer': {
            'id': customer.id,
            'name': customer.name,
            'phone': customer.phone,
            'email': customer.email,
        }
    })


@api_view(['POST'])
@permission_classes([AllowAny])
def customer_reset_password(request):
    """
    Secure password reset for customer preventing unauthorized account takeover.
    Requires either:
    1) Current password verification, or
    2) Matching security recovery PIN set during registration.
    """
    data = request.data
    phone = clean_phone(data.get('phone', ''))
    new_password = data.get('newPassword', '').strip()
    confirm_password = data.get('confirmPassword', '').strip()
    current_password = data.get('currentPassword', '').strip()
    recovery_pin = data.get('recoveryPin', '').strip()

    if not phone or len(phone) < 10:
        return Response({'success': False, 'error': 'Please enter your 10-digit mobile number.'}, status=status.HTTP_400_BAD_REQUEST)
    if not new_password or len(new_password) < 6:
        return Response({'success': False, 'error': 'New password must be at least 6 characters long.'}, status=status.HTTP_400_BAD_REQUEST)
    if new_password != confirm_password:
        return Response({'success': False, 'error': 'Passwords do not match.'}, status=status.HTTP_400_BAD_REQUEST)

    customer = Customer.objects.filter(phone__endswith=phone).first()
    if not customer:
        return Response({'success': False, 'error': 'No account found with this mobile number.'}, status=status.HTTP_404_NOT_FOUND)

    # Verification: must match either current password or recovery PIN
    verified = False
    if current_password and check_password(current_password, customer.password_hash):
        verified = True
    elif recovery_pin and customer.recovery_pin_hash and check_password(recovery_pin, customer.recovery_pin_hash):
        verified = True

    if not verified:
        return Response({
            'success': False,
            'error': 'Verification failed. Please provide your current password or 4-digit security PIN to reset your password, or contact 24/7 Dispatch Desk at +91 90252 32453 for identity assistance.'
        }, status=status.HTTP_403_FORBIDDEN)

    customer.password_hash = make_password(new_password)
    customer.session_token = secrets.token_hex(24)
    customer.save(update_fields=['password_hash', 'session_token'])

    return Response({
        'success': True,
        'message': 'Password reset successfully. Please log in with your new password.'
    })


@api_view(['GET'])
@permission_classes([AllowAny])
def customer_bookings_list(request):
    """
    View customer's trips and booking vouchers matching their mobile number.
    Only exposes assigned driver contact details when trip has an assigned driver.
    """
    customer = get_authenticated_customer(request)
    if not customer:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    from leads.models import Lead
    phone_suffix = clean_phone(customer.phone)
    _link_customer_leads(customer)
    customer_leads = Lead.objects.filter(
        Q(customer=customer) | Q(customer_phone__endswith=phone_suffix)
    ).select_related('booking').order_by('-created_at')

    trips = []
    for l in customer_leads:
        b = getattr(l, 'booking', None)
        
        # Privacy guard: only reveal driver phone and vehicle number if driver is actively assigned or trip ongoing/completed
        has_driver = bool(b and b.driver_name and b.status in ['driver_assigned', 'in_progress', 'completed'])
        billing = get_booking_billing_snapshot(b) if b else {
            'baseFare': round_inr(l.estimated_fare),
            'driverAllowance': 0,
            'startingTotal': round_inr(l.estimated_fare),
            'tollCharges': 0,
            'otherCharges': 0,
            'otherChargesNote': '',
            'actualFare': round_inr(l.estimated_fare),
            'advancePaid': 0,
            'balanceAmount': round_inr(l.estimated_fare),
        }

        trips.append({
            'id': b.id if b else l.id,
            'leadId': l.id,
            'bookingId': b.booking_id if b else f"PTB-{l.id + 1000}",
            'customerName': l.customer_name,
            'customerPhone': l.customer_phone,
            'pickup': l.pickup,
            'drop': l.drop,
            'optionalStops': getattr(l, 'optional_stops', None),
            'tripType': l.trip_type,
            'travelDate': str(l.travel_date),
            'preferredTime': str(l.preferred_time),
            'returnDate': str(l.return_date) if getattr(l, 'return_date', None) else None,
            'returnTime': str(l.return_time) if getattr(l, 'return_time', None) else None,
            'vehicleType': l.vehicle_type,
            'passengerCount': getattr(l, 'passenger_count', 1),
            'luggageInfo': getattr(l, 'luggage_info', None),
            'status': b.status if b else l.status,
            'driverName': b.driver_name if has_driver else None,
            'driverPhone': b.driver_phone if has_driver else None,
            'vehicleNumber': b.vehicle_number if has_driver else None,
            'fare': billing['actualFare'],
            **billing,
            'cancellationRequested': getattr(b, 'cancellation_requested', False) if b else False,
            'cancellationRequestReason': getattr(b, 'cancellation_request_reason', None) if b else None,
            'customerRating': getattr(b, 'customer_rating', None) if b else None,
            'customerFeedback': getattr(b, 'customer_feedback', None) if b else None,
            'createdAt': (b.created_at if b else l.created_at).isoformat(),
        })

    return Response({'success': True, 'trips': trips})


@api_view(['POST'])
@permission_classes([AllowAny])
def customer_cancel_booking(request, pk):
    """
    Allows authenticated customer to submit a cancellation request for their booking.
    """
    customer = get_authenticated_customer(request)
    if not customer:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    phone_suffix = clean_phone(customer.phone)
    reason = request.data.get('reason', '').strip()
    if not reason:
        return Response({'success': False, 'error': 'Please provide a reason for cancellation.'}, status=status.HTTP_400_BAD_REQUEST)

    actor = f"customer:{customer.name}"
    with transaction.atomic():
        try:
            booking = Booking.objects.select_for_update().select_related('lead').get(pk=pk)
        except Booking.DoesNotExist:
            return Response({'success': False, 'error': 'Booking not found.'}, status=status.HTTP_404_NOT_FOUND)

        if not _is_customer_booking_owner(booking, customer, phone_suffix):
            return Response({'success': False, 'error': 'Permission denied. This booking does not belong to your account.'}, status=status.HTTP_403_FORBIDDEN)

        if booking.status in ['completed', 'cancelled']:
            return Response({'success': False, 'error': f'Booking is already {booking.status}.'}, status=status.HTTP_400_BAD_REQUEST)

        booking.cancellation_requested = True
        booking.cancellation_request_reason = reason
        booking.cancellation_reason = f"Customer cancellation request: {reason}"

        if booking.status in ['pending', 'quotation_sent']:
            booking.status = 'cancelled'

        history = booking.status_history or []
        history.append({
            'status': booking.status,
            'actor': actor,
            'action': 'customer_cancellation_requested',
            'note': f"Cancellation requested by passenger ({customer.name}): {reason}",
            'timestamp': timezone.now().isoformat(),
        })
        booking.status_history = history
        booking.save()

    emit_booking_notification('customer_cancellation_requested', booking=booking, actor=actor)
    return Response({
        'success': True,
        'message': 'Cancellation request submitted successfully. Our dispatch team will process it immediately.',
        'status': booking.status
    })


@api_view(['POST'])
@permission_classes([AllowAny])
def customer_submit_feedback(request, pk):
    """
    Allows customer to submit rating (1-5 stars) and feedback for a completed trip.
    """
    customer = get_authenticated_customer(request)
    if not customer:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    phone_suffix = clean_phone(customer.phone)
    try:
        booking = Booking.objects.select_related('lead', 'driver').get(pk=pk)
    except Booking.DoesNotExist:
        return Response({'success': False, 'error': 'Booking not found.'}, status=status.HTTP_404_NOT_FOUND)

    if not _is_customer_booking_owner(booking, customer, phone_suffix):
        return Response({'success': False, 'error': 'Permission denied.'}, status=status.HTTP_403_FORBIDDEN)

    try:
        rating = int(request.data.get('rating', 5))
        if rating < 1 or rating > 5:
            rating = 5
    except (ValueError, TypeError):
        rating = 5

    feedback_text = request.data.get('feedback', '').strip()

    booking.customer_rating = rating
    booking.customer_feedback = feedback_text
    booking.feedback_submitted_at = timezone.now()
    booking.save(update_fields=['customer_rating', 'customer_feedback', 'feedback_submitted_at'])

    # Update driver rating average if driver exists
    if booking.driver:
        completed_trips_with_ratings = Booking.objects.filter(
            driver=booking.driver,
            status='completed',
            customer_rating__isnull=False
        )
        if completed_trips_with_ratings.exists():
            avg_rating = sum(b.customer_rating for b in completed_trips_with_ratings) / completed_trips_with_ratings.count()
            booking.driver.rating = round(avg_rating, 1)
            booking.driver.save(update_fields=['rating'])

    return Response({
        'success': True,
        'message': 'Thank you for your valuable feedback! It helps us keep our service top-notch.'
    })


@api_view(['POST'])
@permission_classes([AllowAny])
def driver_location_update(request):
    """
    Update driver's live GPS location when the driver opens or uses the Flutter mobile app.
    """
    driver = get_authenticated_driver(request)
    if not driver:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    data = request.data or {}
    update_fields = []

    acc_raw = data.get('accuracyMeters')
    parsed_acc = None
    if acc_raw is not None:
        try:
            parsed_acc = max(0.0, float(acc_raw))
            driver.last_accuracy_meters = round(parsed_acc, 1)
            update_fields.append('last_accuracy_meters')
        except (TypeError, ValueError):
            pass

    lat_raw = data.get('latitude')
    lng_raw = data.get('longitude')
    if lat_raw is not None and lng_raw is not None:
        try:
            lat = float(lat_raw)
            lng = float(lng_raw)
            # Ignore extreme inaccurate cell-tower jumps (>300m) when updating coordinates
            if -90.0 <= lat <= 90.0 and -180.0 <= lng <= 180.0 and (parsed_acc is None or parsed_acc <= 300.0):
                driver.last_latitude = round(lat, 6)
                driver.last_longitude = round(lng, 6)
                driver.last_location_at = timezone.now()
                update_fields.extend(['last_latitude', 'last_longitude', 'last_location_at'])
        except (TypeError, ValueError):
            return Response({'success': False, 'error': 'Invalid coordinates.'}, status=status.HTTP_400_BAD_REQUEST)

    if 'heading' in data and data.get('heading') is not None:
        try:
            driver.last_heading = float(data.get('heading'))
            update_fields.append('last_heading')
        except (TypeError, ValueError):
            pass

    if 'speedKmh' in data and data.get('speedKmh') is not None:
        try:
            driver.last_speed_kmh = max(0.0, float(data.get('speedKmh')))
            update_fields.append('last_speed_kmh')
        except (TypeError, ValueError):
            pass

    if 'isOnline' in data:
        driver.is_online = bool(data.get('isOnline'))
        update_fields.append('is_online')
    elif lat_raw is not None and lng_raw is not None:
        driver.is_online = True
        update_fields.append('is_online')

    if update_fields:
        driver.save(update_fields=list(dict.fromkeys(update_fields)))

    return Response({
        'success': True,
        'isOnline': driver.is_online,
        'latitude': float(driver.last_latitude) if driver.last_latitude is not None else None,
        'longitude': float(driver.last_longitude) if driver.last_longitude is not None else None,
        'accuracyMeters': round(float(driver.last_accuracy_meters), 1) if getattr(driver, 'last_accuracy_meters', None) is not None else None,
        'lastLocationAt': driver.last_location_at.isoformat() if driver.last_location_at else None,
    })


@api_view(['GET'])
@permission_classes([AllowAny])
def customer_track_driver(request, pk):
    """
    Allow passenger to view assigned driver's live cab coordinates while trip is assigned or in progress.
    """
    customer = get_authenticated_customer(request)
    if not customer:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    phone_suffix = clean_phone(customer.phone)
    try:
        booking = Booking.objects.select_related('lead', 'driver').get(pk=pk)
    except Booking.DoesNotExist:
        return Response({'success': False, 'error': 'Booking not found.'}, status=status.HTTP_404_NOT_FOUND)

    if not _is_customer_booking_owner(booking, customer, phone_suffix):
        return Response({'success': False, 'error': 'Permission denied.'}, status=status.HTTP_403_FORBIDDEN)

    if booking.status not in ('driver_assigned', 'in_progress') or not booking.driver:
        return Response({'success': True, 'canTrack': False, 'status': booking.status})

    drv = booking.driver
    has_coords = drv.last_latitude is not None and drv.last_longitude is not None
    seconds_ago = int((timezone.now() - drv.last_location_at).total_seconds()) if drv.last_location_at else None
    return Response({
        'success': True,
        'canTrack': has_coords,
        'status': booking.status,
        'driverName': booking.driver_name or drv.name,
        'driverPhone': booking.driver_phone or drv.phone,
        'vehicleNumber': booking.vehicle_number or drv.vehicle_number,
        'latitude': float(drv.last_latitude) if has_coords else None,
        'longitude': float(drv.last_longitude) if has_coords else None,
        'heading': float(drv.last_heading or 0.0),
        'speedKmh': round(float(drv.last_speed_kmh or 0.0), 1),
        'accuracyMeters': round(float(drv.last_accuracy_meters), 1) if getattr(drv, 'last_accuracy_meters', None) is not None else None,
        'secondsAgo': seconds_ago,
        'isStale': bool(seconds_ago is None or seconds_ago > 300),
        'isOnline': bool(drv.is_online),
        'lastLocationAt': drv.last_location_at.isoformat() if drv.last_location_at else None,
    })


# ============================================================================
# UNIFIED CREDENTIAL LOGIN + FREE REVERSE GEOCODING
# ============================================================================

def _build_driver_auth_payload(driver):
    if not driver.session_token:
        driver.session_token = secrets.token_hex(24)
    driver.last_login_at = timezone.now()
    driver.save(update_fields=['session_token', 'last_login_at'])
    return {
        'role': 'driver',
        'token': driver.session_token,
        'user': {
            'id': driver.id,
            'name': driver.name,
            'phone': driver.phone,
            'status': driver.status,
            'onboardingStep': driver.onboarding_step,
            'documentsApproved': driver.documents_approved,
            'adminNotes': driver.admin_review_notes,
            'rating': float(driver.rating),
            'totalTrips': driver.total_trips,
            'vehicleCategory': driver.vehicle_category,
            'vehicleModel': driver.vehicle_model,
            'vehicleNumber': driver.vehicle_number,
        },
    }


def _build_customer_auth_payload(customer):
    if not customer.session_token:
        customer.session_token = secrets.token_hex(24)
    customer.last_login_at = timezone.now()
    customer.save(update_fields=['session_token', 'last_login_at'])
    return {
        'role': 'customer',
        'token': customer.session_token,
        'user': {
            'id': customer.id,
            'name': customer.name,
            'phone': customer.phone,
            'email': customer.email,
        },
    }


@api_view(['POST'])
@permission_classes([AllowAny])
def unified_login(request):
    """
    Single credential-based login endpoint that detects Admin, Driver, or Customer automatically.
    """
    data = request.data or {}
    identifier = (data.get('identifier') or data.get('username') or data.get('phone') or '').strip()
    password = (data.get('password') or '').strip()

    if not identifier or not password:
        return Response(
            {'success': False, 'error': 'Please enter your mobile number (or admin username) and password.'},
            status=status.HTTP_400_BAD_REQUEST,
        )

    # 1. Check Admin (Django staff/superuser)
    admin_user = authenticate(username=identifier, password=password)
    if admin_user and (admin_user.is_staff or admin_user.is_superuser):
        token, _ = Token.objects.get_or_create(user=admin_user)
        linked_driver_token = None
        linked_driver_user = None
        linked_drv = getattr(admin_user, 'driver_profile', None)
        if linked_drv:
            drv_payload = _build_driver_auth_payload(linked_drv)
            linked_driver_token = drv_payload['token']
            linked_driver_user = drv_payload['user']

        return Response({
            'success': True,
            'role': 'admin',
            'token': token.key,
            'user': {
                'username': admin_user.username,
                'name': admin_user.get_full_name() or admin_user.username,
                'email': admin_user.email,
                'is_staff': admin_user.is_staff,
                'is_superuser': admin_user.is_superuser,
            },
            'linkedDriverToken': linked_driver_token,
            'linkedDriver': linked_driver_user,
        })

    clean_p = clean_phone(identifier)
    matches = []

    if len(clean_p) >= 10:
        drv = Driver.objects.filter(phone__endswith=clean_p).first()
        if drv and drv.password_hash and check_password(password, drv.password_hash):
            if drv.status == 'suspended':
                return Response(
                    {'success': False, 'error': 'Driver account suspended. Call +91 90252 32453 or +91 63740 70342.'},
                    status=status.HTTP_403_FORBIDDEN,
                )
            matches.append(_build_driver_auth_payload(drv))

        cust = Customer.objects.filter(phone__endswith=clean_p).first()
        if cust and check_password(password, cust.password_hash):
            _link_customer_leads(cust)
            matches.append(_build_customer_auth_payload(cust))

    if not matches:
        return Response(
            {'success': False, 'error': 'Invalid mobile number / username or password.'},
            status=status.HTTP_401_UNAUTHORIZED,
        )

    if len(matches) == 1:
        chosen = matches[0]
        return Response({'success': True, **chosen})

    return Response({
        'success': True,
        'requiresRoleChoice': True,
        'roles': matches,
    })


@api_view(['GET'])
@permission_classes([AllowAny])
def reverse_geocode_location(request):
    """
    Reverse geocode latitude & longitude into a readable Indian pickup address using OpenStreetMap Nominatim.
    """
    try:
        lat = float(request.GET.get('lat'))
        lon = float(request.GET.get('lon'))
    except (TypeError, ValueError):
        return Response({'success': False, 'error': 'Valid lat and lon are required.'}, status=status.HTTP_400_BAD_REQUEST)

    fallback_address = f"{lat:.4f}, {lon:.4f}"
    city = ""
    formatted = fallback_address

    try:
        url = f"https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat={lat}&lon={lon}&accept-language=en"
        req = urllib.request.Request(url, headers={'User-Agent': 'PondyToursTravels/1.0 (+https://pondytourstravels.vercel.app)'})
        with urllib.request.urlopen(req, timeout=6) as resp:
            payload = json.loads(resp.read().decode('utf-8'))
            addr = payload.get('address') or {}
            parts = [
                addr.get('suburb') or addr.get('neighbourhood') or addr.get('road'),
                addr.get('city') or addr.get('town') or addr.get('village') or addr.get('state_district'),
                addr.get('state'),
                addr.get('postcode'),
            ]
            cleaned = [str(p).strip() for p in parts if p]
            if cleaned:
                formatted = ", ".join(dict.fromkeys(cleaned))
            elif payload.get('display_name'):
                formatted = str(payload['display_name'])[:140]
            city = addr.get('city') or addr.get('town') or addr.get('state_district') or ''
    except Exception:
        pass

    return Response({
        'success': True,
        'address': formatted,
        'city': city,
        'latitude': lat,
        'longitude': lon,
    })


def _fetch_external_json(url, timeout=7):
    req = urllib.request.Request(
        url,
        headers={'User-Agent': 'PondyToursTravels/1.0 (+https://pondytourstravels.vercel.app)'},
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode('utf-8'))


def _format_nominatim_place(item):
    addr = item.get('address') or {}
    primary = (
        item.get('name')
        or addr.get('city')
        or addr.get('town')
        or addr.get('village')
        or addr.get('suburb')
        or addr.get('state_district')
    )
    city = addr.get('city') or addr.get('town') or addr.get('state_district') or ''
    state = addr.get('state') or ''
    parts = [p for p in [primary, city, state, 'India'] if p]
    deduped = list(dict.fromkeys(str(p).strip() for p in parts if str(p).strip()))
    label = ', '.join(deduped) if deduped else str(item.get('display_name') or '')[:120]
    return {
        'label': label,
        'city': city or (primary or ''),
        'lat': float(item['lat']),
        'lon': float(item['lon']),
    }


@api_view(['GET'])
@permission_classes([AllowAny])
def location_search_places(request):
    """
    Search Indian cities, airports & landmarks for Pickup/Drop autocomplete recommendations.
    """
    q = (request.GET.get('q') or request.GET.get('text') or '').strip()
    if len(q) < 2:
        return Response({'success': True, 'suggestions': []})

    try:
        url = (
            f"https://nominatim.openstreetmap.org/search"
            f"?q={quote(q)}&countrycodes=in&format=jsonv2&addressdetails=1&limit=6&accept-language=en"
        )
        raw = _fetch_external_json(url, timeout=7)
        suggestions = []
        seen_labels = set()
        if isinstance(raw, list):
            for item in raw:
                if 'lat' not in item or 'lon' not in item:
                    continue
                formatted = _format_nominatim_place(item)
                key = formatted['label'].lower()
                if key not in seen_labels:
                    seen_labels.add(key)
                    suggestions.append(formatted)
        return Response({'success': True, 'suggestions': suggestions})
    except Exception:
        return Response(
            {
                'success': False,
                'serverError': True,
                'error': 'Unable to fetch location recommendations right now.',
            },
            status=status.HTTP_503_SERVICE_UNAVAILABLE,
        )


def _geocode_indian_place(text):
    q = (text or '').strip()
    if not q:
        return None
    url = (
        f"https://nominatim.openstreetmap.org/search"
        f"?q={quote(q)}&countrycodes=in&format=jsonv2&addressdetails=1&limit=1&accept-language=en"
    )
    raw = _fetch_external_json(url, timeout=7)
    if isinstance(raw, list) and raw:
        return float(raw[0]['lat']), float(raw[0]['lon'])
    return None


@api_view(['GET'])
@permission_classes([AllowAny])
def location_route_distance(request):
    """
    Calculate real driving road distance (in km) between Pickup and Drop via OSRM.
    Accepts either coordinates or text names.
    """
    p_lat = request.GET.get('pickupLat')
    p_lon = request.GET.get('pickupLon')
    d_lat = request.GET.get('dropLat')
    d_lon = request.GET.get('dropLon')
    pickup_txt = (request.GET.get('pickup') or '').strip()
    drop_txt = (request.GET.get('drop') or '').strip()

    try:
        if p_lat not in (None, '') and p_lon not in (None, ''):
            lat1, lon1 = float(p_lat), float(p_lon)
        else:
            resolved = _geocode_indian_place(pickup_txt)
            if not resolved:
                return Response(
                    {'success': False, 'error': 'Could not locate pickup address. Please select from recommendations.'},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            lat1, lon1 = resolved

        if d_lat not in (None, '') and d_lon not in (None, ''):
            lat2, lon2 = float(d_lat), float(d_lon)
        else:
            resolved_drop = _geocode_indian_place(drop_txt)
            if not resolved_drop:
                return Response(
                    {'success': False, 'error': 'Could not locate drop address. Please select from recommendations.'},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            lat2, lon2 = resolved_drop
    except (TypeError, ValueError):
        return Response({'success': False, 'error': 'Invalid location coordinates.'}, status=status.HTTP_400_BAD_REQUEST)
    except Exception:
        return Response(
            {'success': False, 'serverError': True, 'error': 'Geocoding service temporarily unavailable.'},
            status=status.HTTP_503_SERVICE_UNAVAILABLE,
        )

    try:
        osrm_url = f"https://router.project-osrm.org/route/v1/driving/{lon1},{lat1};{lon2},{lat2}?overview=false"
        route_data = _fetch_external_json(osrm_url, timeout=8)
        routes = route_data.get('routes') or []
        if not routes:
            return Response(
                {'success': False, 'error': 'No driving route found between these two locations.'},
                status=status.HTTP_400_BAD_REQUEST,
            )
        meters = float(routes[0].get('distance') or 0)
        seconds = float(routes[0].get('duration') or 0)
        return Response({
            'success': True,
            'onewayDistanceKm': round(meters / 1000.0, 1),
            'durationMinutes': round(seconds / 60.0),
            'pickupCoords': {'lat': lat1, 'lon': lon1},
            'dropCoords': {'lat': lat2, 'lon': lon2},
        })
    except Exception:
        return Response(
            {'success': False, 'serverError': True, 'error': 'Unable to calculate driving distance right now.'},
            status=status.HTTP_503_SERVICE_UNAVAILABLE,
        )


def _resolve_notification_actor(request):
    """Identify caller role & optional ID from Customer, Driver, or Admin Token headers."""
    auth_header = request.headers.get('Authorization') or request.META.get('HTTP_AUTHORIZATION', '')
    if auth_header.startswith('Token '):
        key = auth_header.replace('Token ', '', 1).strip()
        tok = Token.objects.select_related('user').filter(key=key).first()
        if tok and (tok.user.is_staff or tok.user.is_superuser):
            return 'admin', None

    if request.headers.get('Driver-Token'):
        drv = get_authenticated_driver(request)
        if drv:
            return 'driver', drv.id

    if request.headers.get('Customer-Token'):
        cust = get_authenticated_customer(request)
        if cust:
            return 'customer', cust.id

    if auth_header.startswith('Bearer '):
        drv = get_authenticated_driver(request)
        if drv:
            return 'driver', drv.id
        cust = get_authenticated_customer(request)
        if cust:
            return 'customer', cust.id

    return None, None


@api_view(['GET'])
@permission_classes([AllowAny])
def app_notifications_list(request):
    """Fetch in-app notifications strictly scoped to the authenticated role/account."""
    role, rid = _resolve_notification_actor(request)
    if not role:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    qs = AppNotification.objects.filter(recipient_role=role)
    if role in ('customer', 'driver'):
        qs = qs.filter(recipient_id=rid)
    unread_count = qs.filter(is_read=False).count()
    items = [
        {
            'id': n.id,
            'eventType': n.event_type,
            'title': n.title,
            'message': n.message,
            'isRead': n.is_read,
            'bookingId': n.booking.booking_id if n.booking else None,
            'createdAt': n.created_at.isoformat(),
        }
        for n in qs[:50]
    ]
    return Response({'success': True, 'unreadCount': unread_count, 'notifications': items})


@api_view(['POST'])
@permission_classes([AllowAny])
def app_notifications_mark_read(request):
    """Mark one or all in-app notifications as read for the authenticated caller."""
    role, rid = _resolve_notification_actor(request)
    if not role:
        return Response({'success': False, 'error': 'Authentication required.'}, status=status.HTTP_401_UNAUTHORIZED)

    qs = AppNotification.objects.filter(recipient_role=role, is_read=False)
    if role in ('customer', 'driver'):
        qs = qs.filter(recipient_id=rid)
    notif_id = request.data.get('id') if isinstance(request.data, dict) else None
    if notif_id:
        qs = qs.filter(pk=notif_id)
    updated = qs.update(is_read=True)
    return Response({'success': True, 'markedRead': updated})
