from unittest.mock import patch
from django.contrib.auth import get_user_model
from django.test import TestCase
from rest_framework import status
from rest_framework.authtoken.models import Token
from rest_framework.test import APIClient

from bookings.models import Booking, Customer, Driver, Vehicle
from leads.models import Lead
from pricing.models import VehiclePricing
from website_cms.models import SiteSetting


User = get_user_model()


class PondyHardeningAndWorkflowTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.admin_user = User.objects.create_superuser('Sarabudeen', 'admin@pondy.in', 'Sarabudeen@2026')
        self.admin_token = Token.objects.create(user=self.admin_user).key
        self.non_staff_user = User.objects.create_user('plainuser', 'u@pondy.in', 'Pass@1234')
        self.non_staff_token = Token.objects.create(user=self.non_staff_user).key

        VehiclePricing.objects.create(
            vehicle_code='sedan',
            display_name='Sedan (Dzire)',
            oneway_rate_per_km=15.0,
            roundtrip_rate_per_km=12.0,
            min_oneway_km=130,
            min_roundtrip_km=250,
            driver_allowance_per_day=400.0,
            over_400km_driver_allowance=600.0,
        )

    def test_health_endpoint(self):
        res = self.client.get('/api/health/')
        self.assertEqual(res.status_code, status.HTTP_200_OK)
        self.assertEqual(res.data['status'], 'ok')

    def test_admin_endpoints_reject_non_staff_users(self):
        self.client.credentials(HTTP_AUTHORIZATION=f'Token {self.non_staff_token}')
        res = self.client.get('/api/admin/bookings/')
        self.assertEqual(res.status_code, status.HTTP_403_FORBIDDEN)

        self.client.credentials(HTTP_AUTHORIZATION=f'Token {self.admin_token}')
        res_ok = self.client.get('/api/admin/bookings/')
        self.assertEqual(res_ok.status_code, status.HTTP_200_OK)

    def test_server_computes_fare_and_saves_immutable_snapshot(self):
        # Client attempts to tamper estimatedFare to ₹10 for 200 km one-way
        res = self.client.post(
            '/api/leads/enquiry/',
            {
                'tripType': 'oneway',
                'pickup': 'Pondicherry',
                'drop': 'Chennai Airport',
                'travelDate': '2026-12-25',
                'preferredTime': '06:00:00',
                'vehicleType': 'sedan',
                'distance': 200,
                'estimatedFare': 10,
                'fullName': 'Test Guest',
                'phone': '9876543210',
            },
            format='json',
        )
        self.assertEqual(res.status_code, status.HTTP_201_CREATED)
        # Canonical fare: 200 * 15 + 400 = 3400
        self.assertEqual(res.data['estimatedFare'], 3400)
        booking = Booking.objects.get(booking_id=res.data['bookingId'])
        self.assertEqual(int(booking.actual_fare), 3400)
        self.assertEqual(booking.pricing_snapshot['onewayRatePerKm'], 15.0)

        # Updating pricing later must NOT mutate historical booking
        VehiclePricing.objects.filter(vehicle_code='sedan').update(oneway_rate_per_km=25.0)
        booking.refresh_from_db()
        self.assertEqual(int(booking.actual_fare), 3400)
        self.assertEqual(booking.pricing_snapshot['onewayRatePerKm'], 15.0)

    def test_completed_booking_is_locked_from_admin_edit(self):
        lead = Lead.objects.create(
            trip_type='oneway',
            pickup='Pondy',
            drop='Chennai',
            travel_date='2026-12-20',
            preferred_time='08:00:00',
            vehicle_type='sedan',
            customer_name='Ravi',
            customer_phone='9876500001',
            estimated_fare=2400,
        )
        booking = Booking.objects.create(
            booking_id='PTB-9991',
            lead=lead,
            status='completed',
            base_fare=2000,
            driver_allowance=400,
            actual_fare=2400,
            balance_amount=2400,
        )
        self.client.credentials(HTTP_AUTHORIZATION=f'Token {self.admin_token}')
        res = self.client.patch(
            f'/api/admin/bookings/{booking.id}/',
            {'driverName': 'Should Fail', 'driverPhone': '9999999999'},
            format='json',
        )
        self.assertEqual(res.status_code, status.HTTP_400_BAD_REQUEST)
        booking.refresh_from_db()
        self.assertIsNone(booking.driver_name)

    def test_driver_atomic_trip_start_close_and_gps_accuracy(self):
        self.client.credentials(HTTP_AUTHORIZATION=f'Token {self.admin_token}')
        create_drv = self.client.post(
            '/api/admin/drivers/',
            {
                'name': 'Arun Driver',
                'phone': '9000011111',
                'aadhaarNumber': '123456789012',
                'vehicleModel': 'Dzire',
                'vehicleNumber': 'PY01AA1111',
                'documentsApproved': True,
            },
            format='json',
        )
        self.assertEqual(create_drv.status_code, status.HTTP_200_OK)
        drv = Driver.objects.get(phone__endswith='9000011111')

        # Admin driver list masks Aadhaar
        list_drv = self.client.get('/api/admin/drivers/')
        masked = list_drv.data['drivers'][0]['aadhaarNumber']
        self.assertEqual(masked, 'XXXX-XXXX-9012')

        lead = Lead.objects.create(
            trip_type='oneway',
            pickup='Pondy',
            drop='Trichy',
            travel_date='2026-12-22',
            preferred_time='09:00:00',
            vehicle_type='sedan',
            customer_name='Sita',
            customer_phone='9888877777',
            estimated_fare=2500,
        )
        booking = Booking.objects.create(
            booking_id='PTB-9992',
            lead=lead,
            driver=drv,
            driver_name=drv.name,
            driver_phone=drv.phone,
            status='driver_assigned',
            base_fare=2100,
            driver_allowance=400,
            actual_fare=2500,
            balance_amount=2500,
        )

        # Driver GPS ping saves accuracyMeters
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {drv.session_token}')
        gps_res = self.client.post(
            '/api/driver/location/',
            {'latitude': 11.9416, 'longitude': 79.8083, 'accuracyMeters': 12.5, 'speedKmh': 34.2},
            format='json',
        )
        self.assertEqual(gps_res.status_code, status.HTTP_200_OK)
        self.assertEqual(gps_res.data['accuracyMeters'], 12.5)

        # Start trip
        start1 = self.client.post(
            f'/api/driver/duties/{booking.id}/status/',
            {'status': 'in_progress', 'baseFare': 2100, 'driverAllowance': 400},
            format='json',
        )
        self.assertEqual(start1.status_code, status.HTTP_200_OK)

        # Duplicate trip start rejected
        start2 = self.client.post(
            f'/api/driver/duties/{booking.id}/status/',
            {'status': 'in_progress', 'baseFare': 2100, 'driverAllowance': 400},
            format='json',
        )
        self.assertEqual(start2.status_code, status.HTTP_400_BAD_REQUEST)

        # Close trip with Toll + Other
        close1 = self.client.post(
            f'/api/driver/duties/{booking.id}/status/',
            {'status': 'completed', 'tollCharges': 220, 'otherCharges': 80, 'otherChargesNote': 'Parking'},
            format='json',
        )
        self.assertEqual(close1.status_code, status.HTTP_200_OK)
        self.assertEqual(close1.data['billing']['actualFare'], 2800)

        # Duplicate trip close rejected
        close2 = self.client.post(
            f'/api/driver/duties/{booking.id}/status/',
            {'status': 'completed', 'tollCharges': 500, 'otherCharges': 0},
            format='json',
        )
        self.assertEqual(close2.status_code, status.HTTP_400_BAD_REQUEST)

    def test_customer_profile_and_delete_and_unified_login(self):
        reg = self.client.post(
            '/api/customer/register/',
            {
                'name': 'Priya',
                'phone': '9123456789',
                'email': 'priya@example.com',
                'password': 'Password123',
                'confirmPassword': 'Password123',
            },
            format='json',
        )
        self.assertEqual(reg.status_code, status.HTTP_201_CREATED)
        token = reg.data['token']

        # Unified login routes customer
        login = self.client.post(
            '/api/auth/unified-login/',
            {'identifier': '9123456789', 'password': 'Password123'},
            format='json',
        )
        self.assertEqual(login.status_code, status.HTTP_200_OK)
        self.assertEqual(login.data['role'], 'customer')

        # Profile update
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {token}')
        upd = self.client.patch(
            '/api/customer/profile/',
            {'name': 'Priya Updated', 'email': 'new@example.com'},
            format='json',
        )
        self.assertEqual(upd.status_code, status.HTTP_200_OK)
        self.assertEqual(upd.data['customer']['name'], 'Priya Updated')

        # Delete account
        dele = self.client.delete(
            '/api/customer/profile/',
            {'password': 'Password123', 'confirm': True},
            format='json',
        )
        self.assertEqual(dele.status_code, status.HTTP_200_OK)
        self.assertFalse(Customer.objects.filter(phone__endswith='9123456789').exists())

    def test_no_hardcoded_pricing_or_dummy_fleet_fallbacks(self):
        # 1. Remove DB pricing -> /api/pricing/ & /api/leads/enquiry/ must return 503, not hardcoded rates
        VehiclePricing.objects.all().delete()
        p_res = self.client.get('/api/pricing/')
        self.assertEqual(p_res.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertTrue(p_res.data['serverError'])

        l_res = self.client.post(
            '/api/leads/enquiry/',
            {
                'tripType': 'oneway',
                'pickup': 'Pondy',
                'drop': 'Chennai',
                'travelDate': '2026-12-25',
                'preferredTime': '06:30 AM',
                'vehicleType': 'sedan',
                'distance': 150,
                'fullName': 'Test',
                'phone': '9876543210',
            },
            format='json',
        )
        self.assertEqual(l_res.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)

        # 2. Empty Driver/Vehicle tables return genuine [] (never dummy records)
        self.client.credentials(HTTP_AUTHORIZATION=f'Token {self.admin_token}')
        d_res = self.client.get('/api/admin/drivers/')
        self.assertEqual(d_res.status_code, status.HTTP_200_OK)
        self.assertEqual(d_res.data['drivers'], [])
        v_res = self.client.get('/api/admin/vehicles/')
        self.assertEqual(v_res.status_code, status.HTTP_200_OK)
        self.assertEqual(v_res.data['vehicles'], [])

        # 3. Public config reads strictly from SiteSetting DB
        self.client.credentials()
        self.assertEqual(self.client.get('/api/config/public/').status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        SiteSetting.objects.create(contact_phone='+91 90252 32453', contact_whatsapp='916374070342')
        cfg = self.client.get('/api/config/public/')
        self.assertEqual(cfg.status_code, status.HTTP_200_OK)
        self.assertEqual(cfg.data['contactPhone'], '+91 90252 32453')

    @patch('bookings.driver_auth_api._fetch_external_json')
    def test_location_search_and_route_distance(self, mock_fetch):
        mock_fetch.return_value = [
            {
                'name': 'Chennai',
                'lat': '13.0827',
                'lon': '80.2707',
                'address': {'city': 'Chennai', 'state': 'Tamil Nadu'},
            }
        ]
        s_res = self.client.get('/api/location/search/?q=chennai')
        self.assertEqual(s_res.status_code, status.HTTP_200_OK)
        self.assertEqual(len(s_res.data['suggestions']), 1)
        self.assertIn('Chennai', s_res.data['suggestions'][0]['label'])

        mock_fetch.return_value = {
            'routes': [{'distance': 164500, 'duration': 11400}],
        }
        d_res = self.client.get(
            '/api/location/route-distance/?pickupLat=11.9416&pickupLon=79.8083&dropLat=13.0827&dropLon=80.2707'
        )
        self.assertEqual(d_res.status_code, status.HTTP_200_OK)
        self.assertEqual(d_res.data['onewayDistanceKm'], 164.5)
        self.assertEqual(d_res.data['durationMinutes'], 190)
