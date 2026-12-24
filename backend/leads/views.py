from rest_framework import status
from rest_framework.decorators import api_view
from rest_framework.response import Response
from django.db import transaction
from django.utils import timezone
from datetime import datetime
from .models import Lead
from bookings.models import Booking, Customer
from bookings.driver_auth_api import clean_phone, get_authenticated_customer
from bookings.billing_utils import (
    PricingNotConfiguredError,
    compute_quoted_fare,
    split_initial_fare_and_allowance,
    round_inr,
)
from bookings.notifications_service import emit_booking_notification


def _normalize_time_value(raw_time, default='06:30:00'):
    txt = str(raw_time or '').strip()
    if not txt:
        return default
    for fmt in ('%H:%M:%S', '%H:%M', '%I:%M %p', '%I:%M%p', '%I %p'):
        try:
            return datetime.strptime(txt.upper(), fmt).strftime('%H:%M:%S')
        except ValueError:
            continue
    return default


@api_view(['POST'])
def create_lead(request):
    """
    Saves a new booking form enquiry from the website/mobile app into PostgreSQL.
    Validates & computes fare on the backend from VehiclePricing and stores an immutable pricing snapshot.
    """
    data = request.data
    try:
        dist_km = max(0.0, round(float(data.get('distance', 0) or 0), 1))
        trip_type = data.get('tripType', 'oneway')
        vehicle_type = data.get('vehicleType', 'sedan')
        quote = compute_quoted_fare(trip_type, vehicle_type, dist_km)

        if dist_km > 0:
            est_fare = quote['estimatedFare']
            base_fare = quote['baseFare']
            driver_allowance = quote['driverAllowance']
        else:
            est_fare = max(0, round_inr(data.get('estimatedFare', 0)))
            if est_fare <= 0:
                est_fare = quote['estimatedFare']
                base_fare = quote['baseFare']
                driver_allowance = quote['driverAllowance']
            else:
                base_fare, driver_allowance = split_initial_fare_and_allowance(est_fare, vehicle_type)

        raw_phone = data.get('phone', '').strip()
        phone_last10 = clean_phone(raw_phone)
        linked_customer = get_authenticated_customer(request)
        if not linked_customer and phone_last10:
            linked_customer = Customer.objects.filter(phone__endswith=phone_last10).first()

        with transaction.atomic():
            lead = Lead.objects.create(
                customer=linked_customer,
                trip_type=quote['tripType'],
                pickup=data.get('pickup', '').strip(),
                drop=data.get('drop', '').strip(),
                optional_stops=data.get('optionalStops', '').strip() or None,
                travel_date=data.get('travelDate'),
                preferred_time=_normalize_time_value(data.get('preferredTime')),
                return_date=data.get('returnDate') or None,
                return_time=_normalize_time_value(data.get('returnTime'), default=None) if data.get('returnTime') else None,
                vehicle_type=vehicle_type,
                passenger_count=max(1, int(data.get('passengerCount', 1) or 1)),
                luggage_info=data.get('luggageInfo', '').strip() or None,
                customer_name=data.get('fullName', '').strip(),
                customer_phone=data.get('phone', '').strip(),
                customer_email=data.get('email', '').strip() or None,
                requirements=data.get('requirements', '').strip() or None,
                distance_km=dist_km,
                estimated_fare=est_fare,
                ip_address=request.META.get('REMOTE_ADDR'),
                user_agent=request.META.get('HTTP_USER_AGENT'),
            )

            booking_id = f"PTB-{lead.id + 1000}"
            booking = Booking.objects.create(
                booking_id=booking_id,
                lead=lead,
                base_fare=base_fare,
                driver_allowance=driver_allowance,
                actual_fare=base_fare + driver_allowance,
                advance_paid=0,
                balance_amount=base_fare + driver_allowance,
                pricing_snapshot=quote['pricingSnapshot'],
                status_history=[{
                    'from': None,
                    'to': 'pending',
                    'actor': f"customer:{lead.customer_name}",
                    'timestamp': timezone.now().isoformat(),
                    'note': f"Enquiry created (Base ₹{base_fare} + Bata ₹{driver_allowance} = ₹{base_fare + driver_allowance})",
                }],
            )

        emit_booking_notification('booking_created', booking=booking, actor=f"customer:{lead.customer_name}")

        return Response({
            'success': True,
            'leadId': lead.id,
            'bookingId': booking_id,
            'estimatedFare': est_fare,
            'pricingSnapshot': quote['pricingSnapshot'],
            'message': 'Enquiry saved successfully in PostgreSQL.'
        }, status=status.HTTP_201_CREATED)
    except PricingNotConfiguredError as e:
        return Response({'success': False, 'serverError': True, 'error': str(e)}, status=status.HTTP_503_SERVICE_UNAVAILABLE)
    except Exception as e:
        return Response({'success': False, 'error': str(e)}, status=status.HTTP_400_BAD_REQUEST)

@api_view(['POST'])
def track_whatsapp_click(request, lead_id):
    """
    Records when the user actually taps the WhatsApp confirmation button.
    Differentiates between raw enquiries and actual WhatsApp interactions.
    """
    try:
        lead = Lead.objects.get(id=lead_id)
        lead.whatsapp_clicked = True
        lead.whatsapp_clicked_at = timezone.now()
        lead.status = 'whatsapp_clicked'
        lead.save()
        return Response({'success': True, 'message': 'WhatsApp click recorded.'})
    except Lead.DoesNotExist:
        return Response({'success': False, 'error': 'Lead not found'}, status=status.HTTP_404_NOT_FOUND)

