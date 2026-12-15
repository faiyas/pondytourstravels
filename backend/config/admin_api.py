from rest_framework import status
from rest_framework.decorators import api_view, permission_classes, authentication_classes
from rest_framework.permissions import IsAuthenticated, IsAdminUser, AllowAny
from rest_framework.authentication import TokenAuthentication, SessionAuthentication
from rest_framework.response import Response
from rest_framework.authtoken.models import Token
from django.contrib.auth import authenticate
from django.contrib.auth.hashers import make_password
from django.utils import timezone
from django.db import transaction, connection
from django.db.models import Q, Count
from django.http import HttpResponse
import csv
import datetime
import secrets

from leads.models import Lead
from bookings.models import Booking, Driver, Vehicle, Customer, AdminActivityLog
from bookings.driver_auth_api import serialize_driver_kyc_meta, clean_phone, _build_driver_auth_payload
from bookings.nvidia_ai_verifier import verify_driver_vehicle_with_nvidia, get_nvidia_config
from bookings.notifications_service import (
    emit_booking_notification,
    log_admin_activity,
    mask_aadhaar,
    mask_phone_for_log,
)
from bookings.kyc_crypto import encrypt_kyc_secret
from bookings.billing_utils import (
    PricingNotConfiguredError,
    split_initial_fare_and_allowance,
    get_booking_billing_snapshot,
    apply_booking_billing_update,
    round_inr,
)
from bookings.partner_utils import (
    parse_partner_booking_text,
    compute_vehicle_compliance,
    compute_driver_compliance,
)
from pricing.models import VehiclePricing
from analytics.models import AnalyticsEvent
from website_cms.models import SiteSetting

@api_view(['POST'])
@permission_classes([AllowAny])
def admin_login(request):
    """
    Authenticate staff/admin user and return a persistent API Token
    """
    username = request.data.get('username', '').strip()
    password = request.data.get('password', '').strip()

    if not username or not password:
        return Response({'success': False, 'error': 'Please provide both username and password.'}, status=status.HTTP_400_BAD_REQUEST)

    user = authenticate(username=username, password=password)
    if not user:
        return Response({'success': False, 'error': 'Invalid credentials. Please check your username and password.'}, status=status.HTTP_401_UNAUTHORIZED)

    if not user.is_staff and not user.is_superuser:
        return Response({'success': False, 'error': 'Access denied: You do not have staff admin privileges.'}, status=status.HTTP_403_FORBIDDEN)

    token, _ = Token.objects.get_or_create(user=user)
    return Response({
        'success': True,
        'token': token.key,
        'user': {
            'username': user.username,
            'email': user.email,
            'is_staff': user.is_staff,
            'is_superuser': user.is_superuser
        }
    })

@api_view(['GET'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_stats(request):
    """
    Returns KPI metrics for the admin dashboard.
    Accurately separates WhatsApp clicks from confirmed bookings.
    Calculates conversion rate based on confirmed bookings.
    """
    today = timezone.localdate()
    total_leads = Lead.objects.count()
    today_leads = Lead.objects.filter(created_at__date=today).count()
    new_enquiries = Lead.objects.filter(status='enquiry').count()
    whatsapp_clicks = Lead.objects.filter(whatsapp_clicked=True).count()
    
    total_bookings = Booking.objects.count()
    pending_bookings = Booking.objects.filter(status='pending').count()
    active_trips = Booking.objects.filter(status__in=['confirmed', 'driver_assigned', 'in_progress']).count()
    completed_trips = Booking.objects.filter(status='completed').count()
    cancelled_trips = Booking.objects.filter(status='cancelled').count()

    # Confirmed bookings include confirmed, driver_assigned, in_progress, and completed
    confirmed_bookings = Booking.objects.filter(status__in=['confirmed', 'driver_assigned', 'in_progress', 'completed']).count()

    # Conversion rate based on actual confirmed bookings vs total leads (NOT clicks)
    conversion_rate = 0.0
    if total_leads > 0:
        conversion_rate = round((confirmed_bookings / total_leads) * 100, 1)

    cancellation_rate = 0.0
    if total_bookings > 0:
        cancellation_rate = round((cancelled_trips / total_bookings) * 100, 1)

    return Response({
        'todayLeads': today_leads,
        'totalLeads': total_leads,
        'newEnquiries': new_enquiries,
        'pendingBookings': pending_bookings,
        'activeTrips': active_trips,
        'completedTrips': completed_trips,
        'cancelledTrips': cancelled_trips,
        'totalBookings': total_bookings,
        'whatsappClicks': whatsapp_clicks,
        'conversionRate': conversion_rate,
        'cancellationRate': cancellation_rate,
        # backward compatibility keys
        'activeBookings': active_trips,
        'completedBookings': completed_trips,
    })

@api_view(['GET'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_leads_list(request):
    """
    List customer enquiries with search & status filters
    """
    queryset = Lead.objects.all().order_by('-created_at')

    status_filter = request.GET.get('status')
    if status_filter and status_filter != 'all':
        queryset = queryset.filter(status=status_filter)

    source_filter = request.GET.get('source')
    if source_filter and source_filter != 'all':
        queryset = queryset.filter(source=source_filter)

    search = request.GET.get('search')
    if search:
        search = search.strip()
        queryset = queryset.filter(
            Q(customer_name__icontains=search) |
            Q(customer_phone__icontains=search) |
            Q(pickup__icontains=search) |
            Q(drop__icontains=search) |
            Q(external_booking_ref__icontains=search)
        )

    leads_data = []
    for lead in queryset[:150]:
        booking_id = None
        if hasattr(lead, 'booking'):
            booking_id = lead.booking.booking_id

        leads_data.append({
            'id': lead.id,
            'bookingId': booking_id,
            'source': getattr(lead, 'source', 'website') or 'website',
            'externalBookingRef': getattr(lead, 'external_booking_ref', None),
            'customerName': lead.customer_name,
            'customerPhone': lead.customer_phone,
            'customerEmail': lead.customer_email,
            'pickup': lead.pickup,
            'drop': lead.drop,
            'tripType': lead.trip_type,
            'travelDate': str(lead.travel_date),
            'preferredTime': str(lead.preferred_time),
            'vehicleType': lead.vehicle_type,
            'distanceKm': round(float(lead.distance_km)),
            'estimatedFare': round(float(lead.estimated_fare)),
            'status': lead.status,
            'whatsappClicked': lead.whatsapp_clicked,
            'whatsappClickedAt': lead.whatsapp_clicked_at.isoformat() if lead.whatsapp_clicked_at else None,
            'requirements': lead.requirements,
            'createdAt': lead.created_at.isoformat(),
        })

    return Response({'leads': leads_data})

@api_view(['PATCH'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_lead_update(request, pk):
    """
    Update status of an enquiry (e.g. contacted, quotation_sent, converted, lost)
    """
    try:
        lead = Lead.objects.get(pk=pk)
    except Lead.DoesNotExist:
        return Response({'success': False, 'error': 'Lead not found'}, status=status.HTTP_404_NOT_FOUND)

    new_status = request.data.get('status')
    if new_status:
        lead.status = new_status
        lead.save()

    return Response({'success': True, 'leadId': lead.id, 'status': lead.status})

@api_view(['POST'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_lead_convert(request, pk):
    """
    Converts an enquiry into a confirmed booking atomically without duplicating customer details.
    """
    actor = f"admin:{request.user.username}"
    with transaction.atomic():
        try:
            lead = Lead.objects.select_for_update().get(pk=pk)
        except Lead.DoesNotExist:
            return Response({'success': False, 'error': 'Lead enquiry not found'}, status=status.HTTP_404_NOT_FOUND)

        lead.status = 'converted'
        lead.save(update_fields=['status'])

        booking = Booking.objects.select_for_update().filter(lead=lead).first()
        if not booking:
            booking_id = f"PTB-{lead.id + 1000}"
            try:
                base_fare, allowance = split_initial_fare_and_allowance(lead.estimated_fare, lead.vehicle_type)
            except PricingNotConfiguredError as e:
                return Response({'success': False, 'serverError': True, 'error': str(e)}, status=status.HTTP_503_SERVICE_UNAVAILABLE)
            booking = Booking.objects.create(
                booking_id=booking_id,
                lead=lead,
                status='confirmed',
                base_fare=base_fare,
                driver_allowance=allowance,
                actual_fare=base_fare + allowance,
                advance_paid=0.0,
                balance_amount=base_fare + allowance,
                status_history=[{
                    'status': 'confirmed',
                    'actor': actor,
                    'timestamp': timezone.now().isoformat(),
                    'note': 'Converted from enquiry to confirmed booking by Admin',
                }]
            )
        elif booking.status in ('completed', 'cancelled'):
            return Response({
                'success': True,
                'bookingId': booking.booking_id,
                'bookingDbId': booking.id,
                'leadId': lead.id,
                'message': f'Booking {booking.booking_id} is already {booking.status}.',
            })
        elif booking.status != 'confirmed':
            prev_st = booking.status
            booking.status = 'confirmed'
            history = booking.status_history or []
            history.append({
                'from': prev_st,
                'to': 'confirmed',
                'status': 'confirmed',
                'actor': actor,
                'timestamp': timezone.now().isoformat(),
                'note': 'Confirmed via Lead Conversion',
            })
            booking.status_history = history
            booking.save()

    emit_booking_notification('booking_confirmed', booking=booking, actor=actor)

    return Response({
        'success': True,
        'bookingId': booking.booking_id,
        'bookingDbId': booking.id,
        'leadId': lead.id,
        'message': f'Lead successfully converted to Booking {booking.booking_id}'
    })

@api_view(['GET'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_bookings_list(request):
    """
    List all confirmed bookings with dispatch details
    """
    queryset = Booking.objects.select_related('lead').all().order_by('-created_at')

    status_filter = request.GET.get('status')
    if status_filter and status_filter != 'all':
        queryset = queryset.filter(status=status_filter)

    source_filter = request.GET.get('source')
    if source_filter and source_filter != 'all':
        queryset = queryset.filter(lead__source=source_filter)

    travel_date = (request.GET.get('travelDate') or '').strip()
    if travel_date:
        queryset = queryset.filter(lead__travel_date=travel_date)

    start_date = (request.GET.get('startDate') or '').strip()
    if start_date:
        queryset = queryset.filter(lead__travel_date__gte=start_date)

    end_date = (request.GET.get('endDate') or '').strip()
    if end_date:
        queryset = queryset.filter(lead__travel_date__lte=end_date)

    search = (request.GET.get('search') or '').strip()
    if search:
        queryset = queryset.filter(
            Q(booking_id__icontains=search)
            | Q(lead__customer_name__icontains=search)
            | Q(lead__customer_phone__icontains=search)
            | Q(lead__pickup__icontains=search)
            | Q(lead__drop__icontains=search)
            | Q(driver_name__icontains=search)
            | Q(driver_phone__icontains=search)
            | Q(vehicle_number__icontains=search)
            | Q(lead__external_booking_ref__icontains=search)
        )

    bookings_data = []
    for b in queryset[:150]:
        billing = get_booking_billing_snapshot(b)
        bookings_data.append({
            'id': b.id,
            'bookingId': b.booking_id,
            'source': getattr(b.lead, 'source', 'website') or 'website',
            'externalBookingRef': getattr(b.lead, 'external_booking_ref', None),
            'partnerCommission': round_inr(getattr(b, 'partner_commission', 0) or 0),
            'status': b.status,
            'customerName': b.lead.customer_name,
            'customerPhone': b.lead.customer_phone,
            'customerEmail': b.lead.customer_email,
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
            'estimatedFare': round_inr(b.lead.estimated_fare),
            'driverName': b.driver_name,
            'driverPhone': b.driver_phone,
            'vehicleNumber': b.vehicle_number,
            **billing,
            'adminNotes': b.admin_notes,
            'startedAt': b.started_at.isoformat() if getattr(b, 'started_at', None) else None,
            'completedAt': b.completed_at.isoformat() if getattr(b, 'completed_at', None) else None,
            'cancellationReason': getattr(b, 'cancellation_reason', None),
            'cancellationRequested': getattr(b, 'cancellation_requested', False),
            'cancellationRequestReason': getattr(b, 'cancellation_request_reason', None),
            'customerRating': getattr(b, 'customer_rating', None),
            'customerFeedback': getattr(b, 'customer_feedback', None),
            'statusHistory': getattr(b, 'status_history', []) or [],
            'createdAt': b.created_at.isoformat(),
        })

    return Response({'bookings': bookings_data})

@api_view(['PATCH'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_booking_update(request, pk):
    """
    Update booking dispatch details atomically (assign driver, update status, record payments).
    Rejects edits to already-completed or cancelled bookings.
    """
    data = request.data
    force = data.get('force', False)
    target_driver_phone = data.get('driverPhone')
    target_driver_name = data.get('driverName')
    actor = f"admin:{request.user.username}"

    with transaction.atomic():
        try:
            booking = Booking.objects.select_for_update().select_related('lead').get(pk=pk)
        except Booking.DoesNotExist:
            return Response({'success': False, 'error': 'Booking not found'}, status=status.HTTP_404_NOT_FOUND)

        if booking.status in ('completed', 'cancelled'):
            return Response({
                'success': False,
                'error': f'Booking {booking.booking_id} is {booking.status} and locked. Closed trips cannot be modified.',
            }, status=status.HTTP_400_BAD_REQUEST)

        # Overlapping driver assignment check
        if not force and target_driver_phone and str(target_driver_phone).strip():
            travel_date = booking.lead.travel_date
            clean_target = ''.join(c for c in str(target_driver_phone) if c.isdigit())[-10:]
            if len(clean_target) == 10:
                active_same_day = Booking.objects.filter(
                    lead__travel_date=travel_date,
                    status__in=['driver_assigned', 'in_progress', 'confirmed']
                ).exclude(pk=booking.pk)

                for cb in active_same_day:
                    if cb.driver_phone:
                        clean_cb = ''.join(c for c in str(cb.driver_phone) if c.isdigit())[-10:]
                        if clean_cb == clean_target:
                            return Response({
                                'success': False,
                                'hasConflict': True,
                                'conflictType': 'driver',
                                'conflictBookingId': cb.booking_id,
                                'conflictMessage': f"Driver {target_driver_name or target_driver_phone} already has an active journey ({cb.booking_id} for {cb.lead.customer_name}) on {travel_date}. Do you want to proceed with overlapping assignment?",
                            }, status=status.HTTP_409_CONFLICT)

        prev_driver_phone = (booking.driver_phone or '').strip()
        prev_driver_name = (booking.driver_name or '').strip()

        # Status transition & audit history
        if 'status' in data:
            new_status = data['status']
            if new_status != booking.status:
                history = getattr(booking, 'status_history', []) or []
                history.append({
                    'from': booking.status,
                    'to': new_status,
                    'actor': actor,
                    'timestamp': timezone.now().isoformat(),
                    'note': data.get('cancellationReason') or data.get('adminNotes') or f"Status changed from {booking.status} to {new_status}",
                })
                booking.status_history = history
                booking.status = new_status
                if new_status == 'in_progress' and not booking.started_at:
                    booking.started_at = timezone.now()
                elif new_status == 'completed' and not booking.completed_at:
                    booking.completed_at = timezone.now()

        if 'cancellationReason' in data:
            booking.cancellation_reason = data['cancellationReason']

        if 'driverName' in data:
            booking.driver_name = data['driverName']
        if 'driverPhone' in data:
            booking.driver_phone = data['driverPhone']
            clean_drv_phone = ''.join(c for c in str(data['driverPhone'] or '') if c.isdigit())[-10:]
            if len(clean_drv_phone) == 10:
                matched_drv = Driver.objects.filter(phone__endswith=clean_drv_phone).first()
                if matched_drv:
                    booking.driver = matched_drv
            if prev_driver_phone and str(data['driverPhone'] or '').strip() != prev_driver_phone:
                history = getattr(booking, 'status_history', []) or []
                history.append({
                    'action': 'driver_reassigned',
                    'actor': actor,
                    'timestamp': timezone.now().isoformat(),
                    'note': f"Reassigned from {prev_driver_name or prev_driver_phone} to {booking.driver_name or booking.driver_phone}",
                })
                booking.status_history = history
        if 'vehicleNumber' in data:
            target_reg = str(data['vehicleNumber'] or '').strip().upper()
            if not force and target_reg:
                matched_vehicle = Vehicle.objects.filter(registration_number__iexact=target_reg).first()
                if matched_vehicle:
                    compliance = compute_vehicle_compliance(matched_vehicle)
                    if compliance['complianceStatus'] == 'expired':
                        expired_docs = ", ".join(
                            a['doc'] for a in compliance['alerts'] if a['severity'] == 'expired'
                        )
                        return Response({
                            'success': False,
                            'hasConflict': True,
                            'conflictType': 'vehicle_expired',
                            'conflictMessage': (
                                f"Vehicle {matched_vehicle.registration_number} ({matched_vehicle.model_name}) "
                                f"has EXPIRED compliance documents ({expired_docs}). Assign anyway?"
                            ),
                        }, status=status.HTTP_409_CONFLICT)
            booking.vehicle_number = target_reg if target_reg else data['vehicleNumber']

        if 'partnerCommission' in data and data['partnerCommission'] is not None:
            booking.partner_commission = round_inr(data['partnerCommission'])

        lead_changed = False
        if 'source' in data and data['source']:
            booking.lead.source = data['source']
            lead_changed = True
        if 'externalBookingRef' in data:
            booking.lead.external_booking_ref = data['externalBookingRef'] or None
            lead_changed = True
        if lead_changed:
            booking.lead.save()

        # Itemized trip billing update (baseFare + driverAllowance + tollCharges + otherCharges)
        has_itemized = any(
            k in data for k in ('baseFare', 'driverAllowance', 'tollCharges', 'otherCharges', 'otherChargesNote')
        )
        if has_itemized:
            apply_booking_billing_update(
                booking,
                base_fare=data.get('baseFare'),
                driver_allowance=data.get('driverAllowance'),
                toll_charges=data.get('tollCharges'),
                other_charges=data.get('otherCharges'),
                other_charges_note=data.get('otherChargesNote'),
                advance_paid=data.get('advancePaid'),
                override_balance=data.get('balanceAmount'),
            )
            
        else:
            if 'actualFare' in data and data['actualFare'] is not None:
                booking.actual_fare = round_inr(data['actualFare'])
            if 'advancePaid' in data and data['advancePaid'] is not None:
                booking.advance_paid = round_inr(data['advancePaid'])
            if 'balanceAmount' in data and data['balanceAmount'] is not None:
                booking.balance_amount = round_inr(data['balanceAmount'])

        if 'adminNotes' in data:
            booking.admin_notes = data['adminNotes']

        booking.save()

    emit_booking_notification(
        f"booking_{booking.status}",
        booking=booking,
        driver=booking.driver,
        actor=actor,
    )
    log_admin_activity(
        request,
        action='booking_updated',
        target_type='Booking',
        target_id=booking.booking_id,
        details=f"Updated dispatch status={booking.status}",
    )
    return Response({'success': True, 'bookingId': booking.booking_id})


@api_view(['POST'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_booking_correction(request, pk):
    """
    Authorised superuser post-close accounting correction with mandatory audit reason.
    Keeps standard PATCH locked on completed/cancelled bookings.
    """
    if not request.user.is_superuser:
        return Response(
            {'success': False, 'error': 'Only Superuser Admins may perform post-close accounting corrections.'},
            status=status.HTTP_403_FORBIDDEN,
        )

    data = request.data or {}
    reason = str(data.get('correctionReason') or '').strip()
    if len(reason) < 5:
        return Response(
            {'success': False, 'error': 'Please provide a clear correctionReason (min 5 characters).'},
            status=status.HTTP_400_BAD_REQUEST,
        )

    actor = f"superuser:{request.user.username}"
    with transaction.atomic():
        try:
            booking = Booking.objects.select_for_update().select_related('lead').get(pk=pk)
        except Booking.DoesNotExist:
            return Response({'success': False, 'error': 'Booking not found.'}, status=status.HTTP_404_NOT_FOUND)

        if booking.status not in ('completed', 'cancelled'):
            return Response(
                {'success': False, 'error': 'Booking is still open — use the regular Dispatch editor instead.'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        snap = apply_booking_billing_update(
            booking,
            base_fare=data.get('baseFare'),
            driver_allowance=data.get('driverAllowance'),
            toll_charges=data.get('tollCharges'),
            other_charges=data.get('otherCharges'),
            other_charges_note=data.get('otherChargesNote'),
            advance_paid=data.get('advancePaid'),
            override_balance=data.get('balanceAmount'),
        )
        history = getattr(booking, 'status_history', []) or []
        history.append({
            'action': 'authorised_correction',
            'status': booking.status,
            'actor': actor,
            'timestamp': timezone.now().isoformat(),
            'note': f"Accounting correction: {reason} (New Total ₹{snap['actualFare']}, Balance ₹{snap['balanceAmount']})",
        })
        booking.status_history = history
        booking.save()

    emit_booking_notification('booking_correction', booking=booking, actor=actor)
    log_admin_activity(
        request,
        action='booking_correction',
        target_type='Booking',
        target_id=booking.booking_id,
        details=f"Reason: {reason} | New Total: {snap['actualFare']}",
    )
    return Response({'success': True, 'bookingId': booking.booking_id, 'billing': snap})

@api_view(['GET', 'PUT'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_pricing_manage(request):
    """
    Get or update vehicle pricing rules live from the React Admin Dashboard
    """
    if request.method == 'GET':
        vehicles = VehiclePricing.objects.all().order_by('oneway_rate_per_km')
        data = []
        for v in vehicles:
            data.append({
                'code': v.vehicle_code,
                'name': v.display_name,
                'onewayRate': float(v.oneway_rate_per_km),
                'roundtripRate': float(v.roundtrip_rate_per_km),
                'minOnewayKm': v.min_oneway_km,
                'minRoundtripKm': v.min_roundtrip_km,
                'driverAllowance': float(v.driver_allowance_per_day),
                'over400Allowance': float(v.over_400km_driver_allowance),
                'defaultToll': float(v.default_toll),
                'defaultParking': float(v.default_parking),
                'defaultPermit': float(v.default_permit),
                'hillStationSurcharge': float(v.hill_station_surcharge),
                'waitingChargePerHour': float(v.waiting_charge_per_hour),
                'isActive': v.is_active,
            })
        return Response({'pricing': data})

    if request.method == 'PUT':
        updates = request.data.get('pricing', [])
        for item in updates:
            code = item.get('code')
            if not code:
                continue
            VehiclePricing.objects.filter(vehicle_code=code).update(
                oneway_rate_per_km=item.get('onewayRate', 14.0),
                roundtrip_rate_per_km=item.get('roundtripRate', 12.0),
                min_oneway_km=item.get('minOnewayKm', 130),
                min_roundtrip_km=item.get('minRoundtripKm', 250),
                driver_allowance_per_day=item.get('driverAllowance', 400.0),
                over_400km_driver_allowance=item.get('over400Allowance', 600.0),
                default_toll=item.get('defaultToll', 0.0),
                default_parking=item.get('defaultParking', 0.0),
                default_permit=item.get('defaultPermit', 0.0),
                hill_station_surcharge=item.get('hillStationSurcharge', 0.0),
                waiting_charge_per_hour=item.get('waitingChargePerHour', 0.0),
                is_active=item.get('isActive', True),
            )
        log_admin_activity(request, 'pricing_updated', 'VehiclePricing', '', f"Updated {len(updates)} tariff rules")
        return Response({'success': True, 'message': 'Vehicle pricing matrix updated successfully.'})

# ============================================================================
# DRIVER MANAGEMENT
# ============================================================================

@api_view(['GET', 'POST'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_drivers_manage(request):
    """
    List registered drivers or register a new driver
    """
    if request.method == 'GET':
        try:
            drivers = Driver.objects.all().order_by('-created_at')
            data = []
            for d in drivers:
                data.append({
                    'id': d.id,
                    'name': d.name,
                    'phone': d.phone,
                    'licenseNumber': d.license_number,
                    'licenseExpiry': str(d.license_expiry) if d.license_expiry else None,
                    'aadhaarNumber': mask_aadhaar(d.aadhaar_number),
                    'hasAadhaar': bool(d.aadhaar_number),
                    'kycAiConsent': bool(getattr(d, 'kyc_ai_consent', False)),
                    'backgroundGpsConsent': bool(getattr(d, 'background_gps_consent', False)),
                    'address': d.address,
                    'city': d.city,
                    'emergencyContact': d.emergency_contact,
                    'experienceYears': d.experience_years,
                    'vehicleCategory': d.vehicle_category,
                    'vehicleModel': d.vehicle_model,
                    'vehicleNumber': d.vehicle_number,
                    'rcNumber': d.rc_number,
                    'insuranceExpiry': str(d.insurance_expiry) if d.insurance_expiry else None,
                    'fitnessExpiry': str(d.fitness_expiry) if d.fitness_expiry else None,
                    'onboardingStep': d.onboarding_step,
                    'adminNotes': d.admin_review_notes,
                    'status': d.status,
                    'documentsApproved': d.documents_approved,
                    'rating': float(d.rating),
                    'totalTrips': d.total_trips,
                    'isOwnerDriver': bool(getattr(d, 'linked_user_id', None)),
                    'createdAt': d.created_at.isoformat(),
                    **compute_driver_compliance(d),
                    **serialize_driver_kyc_meta(d, include_files=False),
                })
            return Response({'drivers': data})
        except Exception:
            return Response(
                {'success': False, 'serverError': True, 'error': 'Unable to fetch drivers from database.'},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

    if request.method == 'POST':
        data = request.data
        name = (data.get('name') or '').strip()
        raw_phone = (data.get('phone') or '').strip()
        cleaned_p = clean_phone(raw_phone)
        if not name or not raw_phone:
            return Response({'success': False, 'error': 'Driver name and mobile number are required.'}, status=status.HTTP_400_BAD_REQUEST)
        if cleaned_p and Driver.objects.filter(phone__endswith=cleaned_p).exists():
            return Response({'success': False, 'error': 'A driver with this mobile number already exists.'}, status=status.HTTP_400_BAD_REQUEST)

        raw_pwd = (data.get('newPassword') or data.get('password') or '').strip()
        if raw_pwd and len(raw_pwd) < 6:
            return Response({'success': False, 'error': 'Driver password must be at least 6 characters.'}, status=status.HTTP_400_BAD_REQUEST)
        raw_pin = (data.get('recoveryPin') or '').strip()

        docs_approved = bool(data.get('documentsApproved', True))
        try:
            driver = Driver.objects.create(
                name=name,
                phone=cleaned_p or raw_phone,
                password_hash=make_password(raw_pwd) if raw_pwd else None,
                recovery_pin_hash=make_password(raw_pin) if len(raw_pin) >= 4 else None,
                session_token=secrets.token_hex(24),
                city=(data.get('city') or 'Pondicherry').strip(),
                address=(data.get('address') or '').strip() or None,
                emergency_contact=(data.get('emergencyContact') or '').strip() or None,
                experience_years=int(data.get('experienceYears') or 1),
                license_number=(data.get('licenseNumber') or '').strip().upper(),
                license_expiry=data.get('licenseExpiry') or None,
                aadhaar_number=encrypt_kyc_secret((data.get('aadhaarNumber') or '').strip()) or None,
                vehicle_category=data.get('vehicleCategory') or 'sedan',
                vehicle_model=(data.get('vehicleModel') or '').strip(),
                vehicle_number=(data.get('vehicleNumber') or '').strip().upper(),
                rc_number=(data.get('rcNumber') or '').strip().upper() or None,
                insurance_expiry=data.get('insuranceExpiry') or None,
                fitness_expiry=data.get('fitnessExpiry') or None,
                status=data.get('status', 'active'),
                documents_approved=docs_approved,
                onboarding_step=5 if docs_approved else 1,
            )
            log_admin_activity(request, 'driver_created', 'Driver', str(driver.id), f"Registered driver {driver.name}")
            return Response({'success': True, 'driver': {
                'id': driver.id,
                'name': driver.name,
                'phone': driver.phone,
                'status': driver.status,
            }})
        except Exception as e:
            return Response({'success': False, 'error': str(e)}, status=status.HTTP_400_BAD_REQUEST)

@api_view(['PATCH', 'DELETE'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_driver_detail(request, pk):
    """
    Update driver details, password/PIN, approval status, or delete driver
    """
    try:
        driver = Driver.objects.get(pk=pk)
    except Exception:
        return Response({'success': False, 'error': 'Driver not found'}, status=status.HTTP_404_NOT_FOUND)

    if request.method == 'DELETE':
        drv_name = driver.name
        driver.delete()
        log_admin_activity(request, 'driver_deleted', 'Driver', str(pk), f"Deleted driver {drv_name}")
        return Response({'success': True, 'message': 'Driver deleted successfully'})

    data = request.data
    new_pwd = (data.get('newPassword') or data.get('password') or '').strip()
    if new_pwd:
        if len(new_pwd) < 6:
            return Response({'success': False, 'error': 'New password must be at least 6 characters.'}, status=status.HTTP_400_BAD_REQUEST)
        driver.password_hash = make_password(new_pwd)
        driver.session_token = secrets.token_hex(24)

    new_pin = (data.get('recoveryPin') or '').strip()
    if new_pin:
        if len(new_pin) < 4:
            return Response({'success': False, 'error': 'Security PIN must be at least 4 digits.'}, status=status.HTTP_400_BAD_REQUEST)
        driver.recovery_pin_hash = make_password(new_pin)

    if 'status' in data:
        driver.status = data['status']
    if 'documentsApproved' in data:
        driver.documents_approved = bool(data['documentsApproved'])
        if driver.documents_approved and (driver.onboarding_step or 1) < 5:
            driver.onboarding_step = 5
    if 'adminReviewNotes' in data:
        driver.admin_review_notes = data['adminReviewNotes']
    if 'name' in data and (data['name'] or '').strip():
        driver.name = data['name'].strip()
    if 'phone' in data and (data['phone'] or '').strip():
        cleaned_p = clean_phone(data['phone'])
        target_p = cleaned_p or data['phone'].strip()
        if cleaned_p and Driver.objects.filter(phone__endswith=cleaned_p).exclude(pk=driver.pk).exists():
            return Response({'success': False, 'error': 'Another driver already uses this mobile number.'}, status=status.HTTP_400_BAD_REQUEST)
        driver.phone = target_p
    if 'city' in data:
        driver.city = (data['city'] or 'Pondicherry').strip()
    if 'address' in data:
        driver.address = (data['address'] or '').strip() or None
    if 'emergencyContact' in data:
        driver.emergency_contact = (data['emergencyContact'] or '').strip() or None
    if 'experienceYears' in data and data['experienceYears'] not in (None, ''):
        driver.experience_years = int(data['experienceYears'])
    if 'licenseNumber' in data:
        driver.license_number = (data['licenseNumber'] or '').strip().upper()
    if 'licenseExpiry' in data:
        driver.license_expiry = data['licenseExpiry'] or None
    if 'aadhaarNumber' in data:
        driver.aadhaar_number = (data['aadhaarNumber'] or '').strip() or None
    if 'vehicleCategory' in data and data['vehicleCategory']:
        driver.vehicle_category = data['vehicleCategory']
    if 'vehicleModel' in data:
        driver.vehicle_model = (data['vehicleModel'] or '').strip()
    if 'vehicleNumber' in data:
        driver.vehicle_number = (data['vehicleNumber'] or '').strip().upper()
    if 'rcNumber' in data:
        driver.rc_number = (data['rcNumber'] or '').strip().upper() or None
    if 'insuranceExpiry' in data:
        driver.insurance_expiry = data['insuranceExpiry'] or None
    if 'fitnessExpiry' in data:
        driver.fitness_expiry = data['fitnessExpiry'] or None

    driver.save()
    log_admin_activity(
        request,
        action='driver_updated',
        target_type='Driver',
        target_id=str(driver.id),
        details=f"Updated driver {driver.name} (pwUpdated={bool(new_pwd)})",
    )
    return Response({
        'success': True,
        'driverId': driver.id,
        'passwordUpdated': bool(new_pwd),
    })


@api_view(['POST'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_driver_ai_verify(request, pk):
    """
    Trigger NVIDIA NIM AI Vision verification across a driver's uploaded vehicle photos and KYC documents.
    """
    driver = Driver.objects.filter(pk=pk).first()
    if not driver:
        return Response({'success': False, 'error': 'Driver not found'}, status=status.HTTP_404_NOT_FOUND)

    result = verify_driver_vehicle_with_nvidia(driver)
    return Response({
        'success': result.get('success', False),
        'driverId': driver.id,
        'aiVerificationStatus': driver.ai_verification_status,
        'aiVerificationScore': driver.ai_verification_score,
        'aiVerificationReport': driver.ai_verification_report,
        'aiVerifiedAt': driver.ai_verified_at.isoformat() if driver.ai_verified_at else None,
        'error': result.get('report', {}).get('error') if not result.get('success') else None,
    })


# ============================================================================
# VEHICLE MANAGEMENT
# ============================================================================

@api_view(['GET', 'POST'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_vehicles_manage(request):
    """
    List fleet vehicles or add a new vehicle
    """
    if request.method == 'GET':
        try:
            vehicles = Vehicle.objects.select_related('assigned_driver').all().order_by('-created_at')
            data = []
            expired_count = 0
            expiring_soon_count = 0
            compliant_count = 0
            for v in vehicles:
                compliance = compute_vehicle_compliance(v)
                if compliance['complianceStatus'] == 'expired':
                    expired_count += 1
                elif compliance['complianceStatus'] == 'expiring_soon':
                    expiring_soon_count += 1
                elif compliance['complianceStatus'] == 'compliant':
                    compliant_count += 1
                data.append({
                    'id': v.id,
                    'category': v.category,
                    'modelName': v.model_name,
                    'registrationNumber': v.registration_number,
                    'assignedDriverId': v.assigned_driver.id if v.assigned_driver else None,
                    'assignedDriver': v.assigned_driver.name if v.assigned_driver else None,
                    'driverPhone': v.assigned_driver.phone if v.assigned_driver else None,
                    'insuranceExpiry': str(v.insurance_expiry) if v.insurance_expiry else None,
                    'fitnessExpiry': str(v.fitness_expiry) if v.fitness_expiry else None,
                    'rcExpiry': str(v.rc_expiry) if getattr(v, 'rc_expiry', None) else None,
                    'permitExpiry': str(v.permit_expiry) if getattr(v, 'permit_expiry', None) else None,
                    'pucExpiry': str(v.puc_expiry) if getattr(v, 'puc_expiry', None) else None,
                    **compliance,
                    'status': v.status,
                    'createdAt': v.created_at.isoformat(),
                })
            return Response({
                'vehicles': data,
                'expirySummary': {
                    'expiredCount': expired_count,
                    'expiringSoonCount': expiring_soon_count,
                    'compliantCount': compliant_count,
                    'totalCount': len(data),
                },
            })
        except Exception:
            return Response(
                {'success': False, 'serverError': True, 'error': 'Unable to fetch vehicles from database.'},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

    if request.method == 'POST':
        data = request.data
        try:
            driver_obj = None
            if data.get('assignedDriverId'):
                driver_obj = Driver.objects.filter(pk=data['assignedDriverId']).first()

            vehicle = Vehicle.objects.create(
                category=data.get('category', 'sedan'),
                model_name=data.get('modelName', '').strip(),
                registration_number=data.get('registrationNumber', '').strip().upper(),
                assigned_driver=driver_obj,
                insurance_expiry=data.get('insuranceExpiry') or None,
                fitness_expiry=data.get('fitnessExpiry') or None,
                rc_expiry=data.get('rcExpiry') or None,
                permit_expiry=data.get('permitExpiry') or None,
                puc_expiry=data.get('pucExpiry') or None,
                status=data.get('status', 'active'),
            )
            return Response({'success': True, 'vehicleId': vehicle.id})
        except Exception as e:
            return Response({'success': False, 'error': str(e)}, status=status.HTTP_400_BAD_REQUEST)

@api_view(['PATCH', 'DELETE'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_vehicle_detail(request, pk):
    """
    Update status, driver assignment, or delete vehicle
    """
    try:
        vehicle = Vehicle.objects.get(pk=pk)
    except Exception:
        return Response({'success': False, 'error': 'Vehicle not found'}, status=status.HTTP_404_NOT_FOUND)

    if request.method == 'DELETE':
        vehicle.delete()
        return Response({'success': True, 'message': 'Vehicle deleted successfully'})

    data = request.data
    if 'status' in data:
        vehicle.status = data['status']
    if 'category' in data:
        vehicle.category = data['category']
    if 'modelName' in data:
        vehicle.model_name = data['modelName']
    if 'registrationNumber' in data:
        vehicle.registration_number = data['registrationNumber'].upper()
    if 'insuranceExpiry' in data:
        vehicle.insurance_expiry = data['insuranceExpiry'] or None
    if 'fitnessExpiry' in data:
        vehicle.fitness_expiry = data['fitnessExpiry'] or None
    if 'rcExpiry' in data:
        vehicle.rc_expiry = data['rcExpiry'] or None
    if 'permitExpiry' in data:
        vehicle.permit_expiry = data['permitExpiry'] or None
    if 'pucExpiry' in data:
        vehicle.puc_expiry = data['pucExpiry'] or None
    if 'assignedDriverId' in data:
        vehicle.assigned_driver = Driver.objects.filter(pk=data['assignedDriverId']).first() if data['assignedDriverId'] else None

    vehicle.save()
    return Response({'success': True, 'vehicleId': vehicle.id})


# ============================================================================
# PARTNER & AGGREGATOR RIDE MANAGER (MMT / GOIBIBO / SAVAARI / B2B / CSV)
# ============================================================================

@api_view(['POST'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_bookings_parse_text(request):
    """Parse pasted MakeMyTrip / Goibibo / B2B SMS or WhatsApp dispatch text into structured booking fields."""
    raw_text = (request.data.get('text') or '').strip()
    if not raw_text:
        return Response({'success': False, 'error': 'Paste a partner message or booking SMS first.'}, status=status.HTTP_400_BAD_REQUEST)
    parsed = parse_partner_booking_text(raw_text)
    return Response({'success': True, 'parsed': parsed})


@api_view(['POST'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_bookings_import(request):
    """Create one or many Lead + Booking records from partner portals, manual dispatch, or CSV upload."""
    payload = request.data
    rides = payload.get('rides') if isinstance(payload.get('rides'), list) else [payload]
    if not rides:
        return Response({'success': False, 'error': 'No booking rows supplied.'}, status=status.HTTP_400_BAD_REQUEST)

    valid_sources = {code for code, _ in Lead.SOURCE_CHOICES}
    created = []
    errors = []

    for idx, item in enumerate(rides):
        if not isinstance(item, dict):
            continue
        pickup = str(item.get('pickup') or '').strip()
        drop = str(item.get('drop') or '').strip()
        if not pickup or not drop:
            errors.append({'row': idx + 1, 'error': 'Pickup and Drop locations are required.'})
            continue

        source = str(item.get('source') or 'b2b_agent').strip().lower()
        if source not in valid_sources:
            source = 'b2b_agent'

        trip_type = 'round' if str(item.get('tripType') or '').lower().startswith('round') else 'oneway'
        vehicle_type = str(item.get('vehicleType') or 'sedan').strip().lower()
        travel_date = item.get('travelDate') or str(timezone.localdate())
        preferred_time = str(item.get('preferredTime') or '06:00 AM').strip()

        base_fare_val = item.get('baseFare')
        allowance_val = item.get('driverAllowance')
        toll_val = round_inr(item.get('tollCharges') or 0)
        other_val = round_inr(item.get('otherCharges') or 0)
        total_val = round_inr(item.get('totalFare') or item.get('estimatedFare') or 0)

        if base_fare_val is None or str(base_fare_val).strip() == '':
            try:
                base_fare, allowance = split_initial_fare_and_allowance(
                    max(0, total_val - toll_val - other_val),
                    vehicle_type,
                    allowance_val if allowance_val not in (None, '') else None,
                )
            except PricingNotConfiguredError as e:
                errors.append({'row': idx + 1, 'error': str(e)})
                continue
        else:
            base_fare = round_inr(base_fare_val)
            allowance = round_inr(allowance_val if allowance_val not in (None, '') else 0)

        gross_total = base_fare + allowance + toll_val + other_val
        advance_paid = round_inr(item.get('advancePaid') or 0)
        partner_comm = round_inr(item.get('partnerCommission') or 0)

        lead = Lead.objects.create(
            trip_type=trip_type,
            pickup=pickup,
            drop=drop,
            travel_date=travel_date,
            preferred_time=preferred_time,
            vehicle_type=vehicle_type,
            customer_name=str(item.get('customerName') or 'Partner Guest').strip()[:120],
            customer_phone=str(item.get('customerPhone') or '0000000000').strip()[:20],
            customer_email=str(item.get('customerEmail') or '').strip() or None,
            requirements=str(item.get('requirements') or item.get('adminNotes') or '').strip() or None,
            distance_km=float(item.get('distanceKm') or 0),
            estimated_fare=gross_total,
            source=source,
            external_booking_ref=str(item.get('externalBookingRef') or '').strip() or None,
            status='converted',
        )

        driver_name = str(item.get('driverName') or '').strip() or None
        driver_phone = str(item.get('driverPhone') or '').strip() or None
        vehicle_number = str(item.get('vehicleNumber') or '').strip().upper() or None
        matched_driver = None
        if driver_phone:
            clean_drv = ''.join(c for c in driver_phone if c.isdigit())[-10:]
            if len(clean_drv) == 10:
                matched_driver = Driver.objects.filter(phone__endswith=clean_drv).first()

        initial_status = 'driver_assigned' if (driver_name or driver_phone) else 'confirmed'
        booking = Booking.objects.create(
            booking_id=f"PTB-{lead.id + 1000}",
            lead=lead,
            driver=matched_driver,
            driver_name=driver_name,
            driver_phone=driver_phone,
            vehicle_number=vehicle_number,
            status=initial_status,
            base_fare=base_fare,
            driver_allowance=allowance,
            toll_charges=toll_val,
            other_charges=other_val,
            other_charges_note=str(item.get('otherChargesNote') or '').strip() or None,
            actual_fare=gross_total,
            advance_paid=advance_paid,
            balance_amount=max(0, gross_total - advance_paid),
            partner_commission=partner_comm,
            admin_notes=str(item.get('adminNotes') or '').strip() or None,
            status_history=[{
                'status': initial_status,
                'timestamp': timezone.now().isoformat(),
                'note': f"Imported from {source}" + (f" (Ref: {lead.external_booking_ref})" if lead.external_booking_ref else ''),
            }],
        )
        created.append({
            'id': booking.id,
            'bookingId': booking.booking_id,
            'source': lead.source,
            'externalBookingRef': lead.external_booking_ref,
        })

    if not created and errors:
        return Response({'success': False, 'error': errors[0]['error'], 'errors': errors}, status=status.HTTP_400_BAD_REQUEST)

    return Response({
        'success': True,
        'importedCount': len(created),
        'bookings': created,
        'errors': errors,
    })


# ============================================================================
# REPORTS & ANALYTICS + DRIVER SETTLEMENT LEDGER + CSV EXPORT
# ============================================================================

def _parse_iso_date(val):
    if not val:
        return None
    try:
        return datetime.date.fromisoformat(str(val).strip())
    except ValueError:
        return None


def _build_filtered_reports_context(request):
    start_date = _parse_iso_date(request.GET.get('startDate'))
    end_date = _parse_iso_date(request.GET.get('endDate'))
    source_filter = (request.GET.get('source') or 'all').strip().lower()

    leads_qs = Lead.objects.all()
    bookings_qs = Booking.objects.select_related('lead', 'driver').all().order_by('-lead__travel_date', '-created_at')

    if start_date:
        leads_qs = leads_qs.filter(travel_date__gte=start_date)
        bookings_qs = bookings_qs.filter(lead__travel_date__gte=start_date)
    if end_date:
        leads_qs = leads_qs.filter(travel_date__lte=end_date)
        bookings_qs = bookings_qs.filter(lead__travel_date__lte=end_date)
    if source_filter and source_filter != 'all':
        leads_qs = leads_qs.filter(source=source_filter)
        bookings_qs = bookings_qs.filter(lead__source=source_filter)

    return leads_qs, bookings_qs, start_date, end_date, source_filter


@api_view(['GET'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_reports_data(request):
    """
    Aggregated reports for filtered bookings, completed trips, revenue, driver settlement ledger & source breakdown
    """
    leads_qs, bookings_qs, start_date, end_date, source_filter = _build_filtered_reports_context(request)

    total_leads = leads_qs.count()
    total_bookings = bookings_qs.count()
    completed_bookings = bookings_qs.filter(status='completed')
    cancelled_bookings = bookings_qs.filter(status='cancelled')

    active_bookings = list(bookings_qs.filter(status__in=['confirmed', 'driver_assigned', 'in_progress', 'completed']))

    total_base = 0
    total_allowance = 0
    total_toll = 0
    total_other = 0
    total_revenue = 0
    total_advance = 0
    total_balance = 0
    total_commission = 0

    source_summary_map = {}

    for b in active_bookings:
        snap = get_booking_billing_snapshot(b)
        comm = round_inr(getattr(b, 'partner_commission', 0) or 0)
        total_base += snap['baseFare']
        total_allowance += snap['driverAllowance']
        total_toll += snap['tollCharges']
        total_other += snap['otherCharges']
        total_revenue += snap['actualFare']
        total_advance += snap['advancePaid']
        total_balance += snap['balanceAmount']
        total_commission += comm

        src = getattr(b.lead, 'source', 'website') or 'website'
        if src not in source_summary_map:
            source_summary_map[src] = {'source': src, 'count': 0, 'revenue': 0}
        source_summary_map[src]['count'] += 1
        source_summary_map[src]['revenue'] += snap['actualFare']

    cancellation_rate = round((cancelled_bookings.count() / total_bookings) * 100, 1) if total_bookings > 0 else 0.0
    conversion_rate = round((len(active_bookings) / total_leads) * 100, 1) if total_leads > 0 else 0.0

    vehicle_counts = {
        'sedan': bookings_qs.filter(lead__vehicle_type__iexact='sedan').count(),
        'muv': bookings_qs.filter(lead__vehicle_type__in=['muv', 'ertiga', 'suv']).count(),
        'innova': bookings_qs.filter(lead__vehicle_type__iexact='innova').count(),
        'crysta': bookings_qs.filter(lead__vehicle_type__in=['crysta', 'luxury']).count(),
    }

    top_routes = []
    for r in leads_qs.values('pickup', 'drop').annotate(count=Count('id')).order_by('-count')[:5]:
        top_routes.append({
            'route': f"{r['pickup']} -> {r['drop']}",
            'count': r['count'],
        })

    # Driver Settlement Ledger (itemized Base + Bata + Toll + Other + Balance)
    driver_ledger = []
    driver_stats = []
    matched_booking_ids = set()
    try:
        drivers = Driver.objects.all().order_by('-total_trips', 'name')
        for d in drivers:
            clean_d_phone = ''.join(c for c in (d.phone or '') if c.isdigit())[-10:]
            d_bookings = [
                b for b in active_bookings
                if (b.driver_id == d.id) or (clean_d_phone and (b.driver_phone or '').endswith(clean_d_phone))
            ]
            for b in d_bookings:
                matched_booking_ids.add(b.id)

            d_base = 0
            d_allow = 0
            d_toll = 0
            d_other = 0
            d_rev = 0
            d_adv = 0
            d_bal = 0
            d_completed = 0
            for b in d_bookings:
                snap = get_booking_billing_snapshot(b)
                d_base += snap['baseFare']
                d_allow += snap['driverAllowance']
                d_toll += snap['tollCharges']
                d_other += snap['otherCharges']
                d_rev += snap['actualFare']
                d_adv += snap['advancePaid']
                d_bal += snap['balanceAmount']
                if b.status == 'completed':
                    d_completed += 1

            row = {
                'driverId': d.id,
                'name': d.name,
                'phone': d.phone,
                'status': d.status,
                'rating': float(d.rating),
                'trips': len(d_bookings),
                'completedTrips': d_completed,
                'utilizationRate': round((d_completed * 100.0) / len(d_bookings), 1) if d_bookings else 0.0,
                'baseFare': d_base,
                'driverAllowance': d_allow,
                'tollCharges': d_toll,
                'otherCharges': d_other,
                'driverExpenseTotal': d_allow + d_toll + d_other,
                'revenue': d_rev,
                'advancePaid': d_adv,
                'balanceAmount': d_bal,
            }
            driver_ledger.append(row)
            driver_stats.append(row)

        # Include any assigned driver names/phones on bookings that don't have a Driver row
        unmatched_by_key = {}
        for b in active_bookings:
            if b.id in matched_booking_ids:
                continue
            key_name = (b.driver_name or 'Unassigned').strip()
            key_phone = (b.driver_phone or '').strip()
            key = (key_name.lower(), key_phone)
            if key not in unmatched_by_key:
                unmatched_by_key[key] = {
                    'driverId': None,
                    'name': key_name,
                    'phone': key_phone or '-',
                    'status': 'external',
                    'rating': 5.0,
                    'trips': 0,
                    'completedTrips': 0,
                    'baseFare': 0,
                    'driverAllowance': 0,
                    'tollCharges': 0,
                    'otherCharges': 0,
                    'driverExpenseTotal': 0,
                    'revenue': 0,
                    'advancePaid': 0,
                    'balanceAmount': 0,
                }
            snap = get_booking_billing_snapshot(b)
            entry = unmatched_by_key[key]
            entry['trips'] += 1
            if b.status == 'completed':
                entry['completedTrips'] += 1
            entry['baseFare'] += snap['baseFare']
            entry['driverAllowance'] += snap['driverAllowance']
            entry['tollCharges'] += snap['tollCharges']
            entry['otherCharges'] += snap['otherCharges']
            entry['driverExpenseTotal'] += snap['driverAllowance'] + snap['tollCharges'] + snap['otherCharges']
            entry['revenue'] += snap['actualFare']
            entry['advancePaid'] += snap['advancePaid']
            entry['balanceAmount'] += snap['balanceAmount']
        driver_ledger.extend(unmatched_by_key.values())
    except Exception:
        pass

    driver_ledger.sort(key=lambda item: (item['trips'], item['revenue']), reverse=True)

    trends_map = {}
    for b in bookings_qs.exclude(status='cancelled'):
        dt_key = str(b.lead.travel_date)
        snap = get_booking_billing_snapshot(b)
        if dt_key not in trends_map:
            trends_map[dt_key] = {'date': dt_key, 'bookings': 0, 'trips': 0, 'completed': 0, 'revenue': 0}
        trends_map[dt_key]['bookings'] += 1
        trends_map[dt_key]['trips'] += 1
        if b.status == 'completed':
            trends_map[dt_key]['completed'] += 1
        if b.status in ('confirmed', 'driver_assigned', 'in_progress', 'completed'):
            trends_map[dt_key]['revenue'] += snap['actualFare']
    daily_trends = sorted(trends_map.values(), key=lambda item: item['date'])[-30:]

    return Response({
        'totalRevenue': total_revenue,
        'totalBookings': total_bookings,
        'completedTrips': completed_bookings.count(),
        'cancelledTrips': cancelled_bookings.count(),
        'cancellationRate': cancellation_rate,
        'conversionRate': conversion_rate,
        'totalLeads': total_leads,
        'vehicleDistribution': vehicle_counts,
        'topRoutes': top_routes,
        'driverStats': driver_stats,
        'driverLedger': driver_ledger,
        'dailyTrends': daily_trends,
        'financialTotals': {
            'baseFare': total_base,
            'driverAllowance': total_allowance,
            'tollCharges': total_toll,
            'otherCharges': total_other,
            'revenue': total_revenue,
            'advancePaid': total_advance,
            'balanceAmount': total_balance,
            'partnerCommission': total_commission,
        },
        'sourceBreakdown': sorted(source_summary_map.values(), key=lambda x: x['count'], reverse=True),
        'appliedFilters': {
            'startDate': str(start_date) if start_date else None,
            'endDate': str(end_date) if end_date else None,
            'source': source_filter,
        },
    })


@api_view(['GET'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_reports_export(request):
    """Export filtered Bookings Settlement or Driver Settlement Ledger as UTF-8 BOM CSV (with optional ?maskPii=1)."""
    report_type = (request.GET.get('type') or 'bookings').strip().lower()
    mask_pii = str(request.GET.get('maskPii') or '').lower() in ('1', 'true', 'yes')
    _, bookings_qs, start_date, end_date, source_filter = _build_filtered_reports_context(request)
    log_admin_activity(request, 'csv_export', 'Report', report_type, f"maskPii={mask_pii}")

    response = HttpResponse(content_type='text/csv; charset=utf-8')
    suffix = f"_{start_date or 'all'}_to_{end_date or 'all'}"
    filename = (
        f"pondy-driver-settlement{suffix}.csv"
        if report_type == 'drivers'
        else f"pondy-bookings-settlement{suffix}.csv"
    )
    response['Content-Disposition'] = f'attachment; filename="{filename}"'
    response.write('\ufeff')  # UTF-8 BOM for clean Excel opening with ₹ symbol

    writer = csv.writer(response)

    if report_type == 'drivers':
        writer.writerow([
            'Driver Name',
            'Phone',
            'Status',
            'Total Trips',
            'Completed Trips',
            'Base Fare (INR)',
            'Driver Allowance / Bata (INR)',
            'Toll Charges (INR)',
            'Other Charges (INR)',
            'Driver Expense Total (Bata+Toll+Other)',
            'Gross Trip Revenue (INR)',
            'Advance Collected (INR)',
            'Cash / UPI Balance Due (INR)',
        ])
        active_bookings = list(bookings_qs.filter(status__in=['confirmed', 'driver_assigned', 'in_progress', 'completed']))
        grouped = {}
        for b in active_bookings:
            name = (b.driver.name if b.driver else b.driver_name) or 'Unassigned'
            phone = (b.driver.phone if b.driver else b.driver_phone) or '-'
            drv_status = b.driver.status if b.driver else 'unlinked'
            key = (name.strip().lower(), phone.strip())
            if key not in grouped:
                grouped[key] = {
                    'name': name,
                    'phone': phone,
                    'status': drv_status,
                    'trips': 0,
                    'completed': 0,
                    'base': 0,
                    'allow': 0,
                    'toll': 0,
                    'other': 0,
                    'rev': 0,
                    'adv': 0,
                    'bal': 0,
                }
            snap = get_booking_billing_snapshot(b)
            g = grouped[key]
            g['trips'] += 1
            if b.status == 'completed':
                g['completed'] += 1
            g['base'] += snap['baseFare']
            g['allow'] += snap['driverAllowance']
            g['toll'] += snap['tollCharges']
            g['other'] += snap['otherCharges']
            g['rev'] += snap['actualFare']
            g['adv'] += snap['advancePaid']
            g['bal'] += snap['balanceAmount']

        for g in sorted(grouped.values(), key=lambda x: x['trips'], reverse=True):
            writer.writerow([
                g['name'],
                mask_phone_for_log(g['phone']) if mask_pii else g['phone'],
                g['status'],
                g['trips'],
                g['completed'],
                g['base'],
                g['allow'],
                g['toll'],
                g['other'],
                g['allow'] + g['toll'] + g['other'],
                g['rev'],
                g['adv'],
                g['bal'],
            ])
        return response

    # Default: itemized bookings settlement export
    writer.writerow([
        'Booking ID',
        'Source Platform',
        'Partner Ref ID',
        'Travel Date',
        'Pickup Time',
        'Status',
        'Customer Name',
        'Customer Phone',
        'Pickup',
        'Drop',
        'Trip Type',
        'Vehicle Category',
        'Cab Number',
        'Driver Name',
        'Driver Phone',
        'Base Fare (INR)',
        'Driver Allowance / Bata (INR)',
        'Toll Charges (INR)',
        'Other Charges (INR)',
        'Other Charges Note',
        'Gross Fare (INR)',
        'Advance Paid (INR)',
        'Balance Due (INR)',
        'Partner Commission (INR)',
    ])
    for b in bookings_qs:
        snap = get_booking_billing_snapshot(b)
        writer.writerow([
            b.booking_id,
            getattr(b.lead, 'source', 'website') or 'website',
            getattr(b.lead, 'external_booking_ref', '') or '',
            str(b.lead.travel_date),
            str(b.lead.preferred_time),
            b.status,
            b.lead.customer_name,
            mask_phone_for_log(b.lead.customer_phone) if mask_pii else b.lead.customer_phone,
            b.lead.pickup,
            b.lead.drop,
            b.lead.trip_type,
            b.lead.vehicle_type,
            b.vehicle_number or '',
            b.driver_name or (b.driver.name if b.driver else ''),
            mask_phone_for_log(b.driver_phone or (b.driver.phone if b.driver else '')) if mask_pii else (b.driver_phone or (b.driver.phone if b.driver else '')),
            snap['baseFare'],
            snap['driverAllowance'],
            snap['tollCharges'],
            snap['otherCharges'],
            snap['otherChargesNote'] or '',
            snap['actualFare'],
            snap['advancePaid'],
            snap['balanceAmount'],
            round_inr(getattr(b, 'partner_commission', 0) or 0),
        ])
    return response


@api_view(['GET', 'PATCH'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_settings_manage(request):
    """
    Get or update Admin settings, including NVIDIA NIM AI Vision API key and model.
    Never returns raw API key in GET response — only masked preview + configured flag.
    """
    setting, _ = SiteSetting.objects.get_or_create(pk=1)

    if request.method == 'GET':
        active_key, active_model, _ = get_nvidia_config()
        masked = ""
        if active_key:
            masked = f"{active_key[:8]}••••{active_key[-4:]}" if len(active_key) > 12 else "••••Configured"
        return Response({
            'success': True,
            'hasNvidiaApiKey': bool(active_key),
            'nvidiaApiKeyMasked': masked,
            'nvidiaVisionModel': active_model,
            'contactPhone': setting.contact_phone,
            'contactWhatsapp': setting.contact_whatsapp,
            'officeAddress': setting.office_address,
        })

    data = request.data
    if 'nvidiaApiKey' in data:
        new_key = (data.get('nvidiaApiKey') or '').strip()
        # Allow clearing if empty string explicitly sent with clear flag, or update when provided
        if new_key:
            setting.nvidia_api_key = new_key
        elif data.get('clearNvidiaApiKey'):
            setting.nvidia_api_key = ''

    if 'nvidiaVisionModel' in data and (data.get('nvidiaVisionModel') or '').strip():
        setting.nvidia_vision_model = data['nvidiaVisionModel'].strip()

    if 'contactPhone' in data and (data.get('contactPhone') or '').strip():
        setting.contact_phone = data['contactPhone'].strip()
    if 'contactWhatsapp' in data and (data.get('contactWhatsapp') or '').strip():
        setting.contact_whatsapp = data['contactWhatsapp'].strip()
    if 'officeAddress' in data and (data.get('officeAddress') or '').strip():
        setting.office_address = data['officeAddress'].strip()

    setting.save()
    log_admin_activity(request, 'settings_updated', 'SiteSetting', '1', f"Updated portal/AI settings model={setting.nvidia_vision_model}")

    active_key, active_model, _ = get_nvidia_config()
    masked = f"{active_key[:8]}••••{active_key[-4:]}" if active_key and len(active_key) > 12 else ("••••Configured" if active_key else "")

    return Response({
        'success': True,
        'message': 'Admin AI & site settings updated successfully.',
        'hasNvidiaApiKey': bool(active_key),
        'nvidiaApiKeyMasked': masked,
        'nvidiaVisionModel': active_model,
    })


@api_view(['GET'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_drivers_locations(request):
    """
    Live GPS locations for all registered drivers (plus active trip info) for Admin Live Fleet Map.
    """
    online_only = str(request.GET.get('onlineOnly') or '').lower() in ('1', 'true', 'yes')
    now = timezone.now()
    active_bookings = Booking.objects.select_related('lead').filter(
        status__in=['driver_assigned', 'in_progress']
    )
    active_by_driver_id = {}
    active_by_phone = {}
    for b in active_bookings:
        info = {
            'bookingId': b.booking_id,
            'status': b.status,
            'pickup': b.lead.pickup,
            'drop': b.lead.drop,
            'customerName': b.lead.customer_name,
        }
        if b.driver_id:
            active_by_driver_id[b.driver_id] = info
        if b.driver_phone:
            clean_p = ''.join(c for c in b.driver_phone if c.isdigit())[-10:]
            if clean_p:
                active_by_phone[clean_p] = info

    rows = []
    for d in Driver.objects.all().order_by('-last_location_at', 'name'):
        has_coords = d.last_latitude is not None and d.last_longitude is not None
        seconds_ago = int((now - d.last_location_at).total_seconds()) if d.last_location_at else None
        is_recent_online = bool(d.is_online and seconds_ago is not None and seconds_ago <= 120)
        if online_only and not is_recent_online:
            continue

        clean_drv_phone = ''.join(c for c in (d.phone or '') if c.isdigit())[-10:]
        active_trip = active_by_driver_id.get(d.id) or active_by_phone.get(clean_drv_phone)

        if is_recent_online and active_trip:
            live_state = 'on_trip'
        elif is_recent_online:
            live_state = 'online'
        elif has_coords and seconds_ago is not None and seconds_ago <= 600:
            live_state = 'idle'
        else:
            live_state = 'offline'

        rows.append({
            'id': d.id,
            'name': d.name,
            'phone': d.phone,
            'status': d.status,
            'vehicleModel': d.vehicle_model,
            'vehicleNumber': d.vehicle_number,
            'latitude': float(d.last_latitude) if has_coords else None,
            'longitude': float(d.last_longitude) if has_coords else None,
            'heading': float(d.last_heading or 0.0),
            'speedKmh': round(float(d.last_speed_kmh or 0.0), 1),
            'accuracyMeters': round(float(d.last_accuracy_meters), 1) if getattr(d, 'last_accuracy_meters', None) is not None else None,
            'isOnline': bool(d.is_online),
            'liveState': live_state,
            'isStale': bool(seconds_ago is None or seconds_ago > 300),
            'secondsAgo': seconds_ago,
            'lastLocationAt': d.last_location_at.isoformat() if d.last_location_at else None,
            'activeTrip': active_trip,
        })

    return Response({
        'success': True,
        'serverTime': now.isoformat(),
        'drivers': rows,
    })


@api_view(['POST'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_act_as_driver(request):
    """
    Create or retrieve an auto-approved Driver profile linked to this Admin user for Owner-Driver mode.
    """
    data = request.data or {}
    driver = getattr(request.user, 'driver_profile', None)

    if not driver:
        name = (data.get('name') or request.user.get_full_name() or request.user.username or 'Owner Driver').strip()
        raw_phone = (data.get('phone') or '').strip()
        cleaned_p = clean_phone(raw_phone)
        if len(cleaned_p) < 10:
            return Response(
                {'success': False, 'error': 'Please enter a 10-digit mobile number to activate Owner-Driver mode.'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        existing = Driver.objects.filter(phone__endswith=cleaned_p).first()
        if existing:
            driver = existing
            driver.linked_user = request.user
            driver.documents_approved = True
            driver.onboarding_step = 5
            if driver.status in ('pending', 'rejected'):
                driver.status = 'active'
            driver.save()
        else:
            driver = Driver.objects.create(
                name=name,
                phone=cleaned_p,
                linked_user=request.user,
                session_token=secrets.token_hex(24),
                license_number=(data.get('licenseNumber') or '').strip().upper(),
                vehicle_category=data.get('vehicleCategory') or 'sedan',
                vehicle_model=(data.get('vehicleModel') or 'Owner Cab').strip(),
                vehicle_number=(data.get('vehicleNumber') or '').strip().upper(),
                status='active',
                documents_approved=True,
                onboarding_step=5,
            )

    payload = _build_driver_auth_payload(driver)
    return Response({
        'success': True,
        'driverToken': payload['token'],
        'driver': payload['user'],
    })


@api_view(['GET'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_customers_manage(request):
    """List registered customers so Admin/Support can assist with password resets or account lookups."""
    search = (request.GET.get('search') or '').strip()
    qs = Customer.objects.all().order_by('-created_at')
    if search:
        qs = qs.filter(Q(name__icontains=search) | Q(phone__icontains=search) | Q(email__icontains=search))
    rows = [
        {
            'id': c.id,
            'name': c.name,
            'phone': c.phone,
            'email': c.email,
            'createdAt': c.created_at.isoformat(),
        }
        for c in qs[:100]
    ]
    return Response({'success': True, 'customers': rows})


@api_view(['POST'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_customer_reset_password(request, pk):
    """Allow Admin/Support to set a new password when a customer requests reset over phone/WhatsApp."""
    customer = Customer.objects.filter(pk=pk).first()
    if not customer:
        return Response({'success': False, 'error': 'Customer account not found.'}, status=status.HTTP_404_NOT_FOUND)
    new_pwd = (request.data.get('newPassword') or '').strip()
    if len(new_pwd) < 6:
        return Response({'success': False, 'error': 'Password must be at least 6 characters.'}, status=status.HTTP_400_BAD_REQUEST)
    customer.password_hash = make_password(new_pwd)
    customer.session_token = secrets.token_hex(24)
    customer.save(update_fields=['password_hash', 'session_token'])
    emit_booking_notification('customer_password_reset', actor=f"admin:{request.user.username}", extra={'customerId': customer.id})
    log_admin_activity(request, 'customer_password_reset', 'Customer', str(customer.id), f"Reset password for {customer.name}")
    return Response({'success': True, 'message': f'Password updated for {customer.name} ({customer.phone}).'})


@api_view(['GET'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_driver_kyc_documents(request, pk):
    """Audited on-demand KYC document fetch for Admin inspection (avoids bulk PII exposure)."""
    driver = Driver.objects.filter(pk=pk).first()
    if not driver:
        return Response({'success': False, 'error': 'Driver not found.'}, status=status.HTTP_404_NOT_FOUND)
    log_admin_activity(request, 'kyc_viewed', 'Driver', str(driver.id), f"Viewed KYC images for {driver.name}")
    return Response({
        'success': True,
        'driverId': driver.id,
        'aadhaarNumber': mask_aadhaar(driver.aadhaar_number),
        **serialize_driver_kyc_meta(driver, include_files=True),
    })


@api_view(['GET'])
@authentication_classes([TokenAuthentication, SessionAuthentication])
@permission_classes([IsAdminUser])
def admin_activity_logs(request):
    """Return recent admin audit trail logs."""
    rows = [
        {
            'id': log.id,
            'actor': log.actor_username,
            'action': log.action,
            'targetType': log.target_type,
            'targetId': log.target_id,
            'details': log.details,
            'ipAddress': log.ip_address,
            'createdAt': log.created_at.isoformat(),
        }
        for log in AdminActivityLog.objects.all()[:100]
    ]
    return Response({'success': True, 'logs': rows})


@api_view(['GET'])
@permission_classes([AllowAny])
def public_site_config(request):
    """Serve SiteSetting contact details strictly from PostgreSQL."""
    try:
        setting = SiteSetting.objects.first()
        if not setting:
            return Response(
                {'success': False, 'serverError': True, 'error': 'Site settings not configured in database.'},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        return Response({
            'success': True,
            'contactPhone': setting.contact_phone,
            'contactWhatsapp': setting.contact_whatsapp,
            'officeAddress': setting.office_address,
        })
    except Exception:
        return Response(
            {'success': False, 'serverError': True, 'error': 'Unable to fetch site configuration from database.'},
            status=status.HTTP_503_SERVICE_UNAVAILABLE,
        )


@api_view(['GET'])
@permission_classes([AllowAny])
def system_health_check(request):
    """Lightweight database & backend health endpoint for monitoring."""
    db_ok = True
    try:
        with connection.cursor() as cursor:
            cursor.execute("SELECT 1")
            cursor.fetchone()
    except Exception:
        db_ok = False
    http_status = status.HTTP_200_OK if db_ok else status.HTTP_503_SERVICE_UNAVAILABLE
    return Response({
        'status': 'ok' if db_ok else 'degraded',
        'database': 'connected' if db_ok else 'error',
        'serverTime': timezone.now().isoformat(),
    }, status=http_status)




