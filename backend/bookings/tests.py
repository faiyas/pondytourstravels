from datetime import date, timedelta
from unittest.mock import patch
from django.contrib.auth import get_user_model
from django.test import TestCase
from rest_framework import status
from rest_framework.authtoken.models import Token
from rest_framework.test import APIClient

from bookings.models import AdminActivityLog, AppNotification, Booking, Customer, Driver, Vehicle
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

    def test_superuser_correction_audit_log_and_date_filter(self):
        staff_user = User.objects.create_user('staffonly', 's@pondy.in', 'Pass@1234', is_staff=True, is_superuser=False)
        staff_token = Token.objects.create(user=staff_user).key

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
            booking_id='PTB-7701',
            lead=lead,
            status='completed',
            base_fare=2000,
            driver_allowance=400,
            actual_fare=2400,
            balance_amount=2400,
        )

        # Non-superuser staff rejected on audited correction
        self.client.credentials(HTTP_AUTHORIZATION=f'Token {staff_token}')
        deny = self.client.post(
            f'/api/admin/bookings/{booking.id}/correction/',
            {'tollCharges': 150, 'correctionReason': 'Missed toll'},
            format='json',
        )
        self.assertEqual(deny.status_code, status.HTTP_403_FORBIDDEN)

        # Superuser allowed & creates audit log entry
        self.client.credentials(HTTP_AUTHORIZATION=f'Token {self.admin_token}')
        ok = self.client.post(
            f'/api/admin/bookings/{booking.id}/correction/',
            {'tollCharges': 150, 'correctionReason': 'Added missed Paranur toll'},
            format='json',
        )
        self.assertEqual(ok.status_code, status.HTTP_200_OK)
        booking.refresh_from_db()
        self.assertEqual(int(booking.actual_fare), 2550)
        self.assertTrue(AdminActivityLog.objects.filter(action='booking_correction', target_id=booking.booking_id).exists())

        # Travel date filter
        f_match = self.client.get('/api/admin/bookings/?travelDate=2026-12-20')
        self.assertEqual(len(f_match.data['bookings']), 1)
        f_empty = self.client.get('/api/admin/bookings/?travelDate=2026-12-29')
        self.assertEqual(len(f_empty.data['bookings']), 0)

        logs_res = self.client.get('/api/admin/activity-logs/')
        self.assertEqual(logs_res.status_code, status.HTTP_200_OK)
        self.assertGreaterEqual(len(logs_res.data['logs']), 1)

    def test_kyc_encryption_compliance_alerts_and_audited_doc_view(self):
        self.client.credentials(HTTP_AUTHORIZATION=f'Token {self.admin_token}')
        soon = (date.today() + timedelta(days=5)).isoformat()
        create_drv = self.client.post(
            '/api/admin/drivers/',
            {
                'name': 'Karthik',
                'phone': '9000022222',
                'aadhaarNumber': '123456789012',
                'licenseExpiry': '2020-01-01',
                'insuranceExpiry': soon,
                'documentsApproved': True,
            },
            format='json',
        )
        self.assertEqual(create_drv.status_code, status.HTTP_200_OK)
        drv = Driver.objects.get(phone__endswith='9000022222')
        self.assertTrue(drv.aadhaar_number.startswith('enc::'))

        # Driver submits encrypted KYC file
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {drv.session_token}')
        sub = self.client.post(
            '/api/driver/documents/submit/',
            {
                'licenseNumber': 'PY012026001',
                'aadhaarNumber': '123456789012',
                'kycFiles': {'licenseDocument': 'data:image/jpeg;base64,/9j/4AAQ'},
            },
            format='json',
        )
        self.assertEqual(sub.status_code, status.HTTP_200_OK)
        drv.refresh_from_db()
        self.assertTrue(drv.license_document.startswith('enc::'))

        # Bulk admin driver listing excludes blobs and flags expired DL
        self.client.credentials(HTTP_AUTHORIZATION=f'Token {self.admin_token}')
        list_res = self.client.get('/api/admin/drivers/')
        row = list_res.data['drivers'][0]
        self.assertIsNone(row['kycFiles']['licenseDocument'])
        self.assertEqual(row['complianceStatus'], 'expired')
        self.assertTrue(row['kycFilesStatus']['licenseDocument'])

        # Audited on-demand KYC document fetch decrypts and logs audit event
        kyc_res = self.client.get(f'/api/admin/drivers/{drv.id}/kyc-documents/')
        self.assertEqual(kyc_res.status_code, status.HTTP_200_OK)
        self.assertEqual(kyc_res.data['kycFiles']['licenseDocument'], 'data:image/jpeg;base64,/9j/4AAQ')
        self.assertTrue(AdminActivityLog.objects.filter(action='kyc_viewed', target_id=str(drv.id)).exists())

    def test_notifications_and_reports_trends_and_masked_csv(self):
        # Create customer + booking via enquiry
        self.client.post(
            '/api/customer/register/',
            {
                'name': 'Meena Guest',
                'phone': '9444455555',
                'password': 'Password123',
                'confirmPassword': 'Password123',
            },
            format='json',
        )
        enq = self.client.post(
            '/api/leads/enquiry/',
            {
                'tripType': 'oneway',
                'pickup': 'Pondy',
                'drop': 'Chennai',
                'travelDate': '2026-12-25',
                'preferredTime': '06:00 AM',
                'vehicleType': 'sedan',
                'distance': 150,
                'fullName': 'Meena Guest',
                'phone': '9444455555',
            },
            format='json',
        )
        self.assertEqual(enq.status_code, status.HTTP_201_CREATED)

        # Admin sees notification & can mark read
        self.client.credentials(HTTP_AUTHORIZATION=f'Token {self.admin_token}')
        notif_res = self.client.get('/api/notifications/')
        self.assertEqual(notif_res.status_code, status.HTTP_200_OK)
        self.assertGreaterEqual(notif_res.data['unreadCount'], 1)

        mark_res = self.client.post('/api/notifications/mark-read/', {}, format='json')
        self.assertEqual(mark_res.status_code, status.HTTP_200_OK)
        self.assertEqual(AppNotification.objects.filter(recipient_role='admin', is_read=False).count(), 0)

        # Reports return dailyTrends + utilizationRate
        rep = self.client.get('/api/admin/reports/')
        self.assertEqual(rep.status_code, status.HTTP_200_OK)
        self.assertIn('dailyTrends', rep.data)
        self.assertGreaterEqual(len(rep.data['dailyTrends']), 1)

        # Masked CSV export redacts phone digits & full name
        csv_res = self.client.get('/api/admin/reports/export/?type=bookings&maskPii=1')
        self.assertEqual(csv_res.status_code, status.HTTP_200_OK)
        body = csv_res.content.decode('utf-8')
        self.assertIn('******5555', body)
        self.assertNotIn('9444455555', body)

    def test_customer_phone_change_preserves_booking_history_and_notifications(self):
        reg = self.client.post(
            '/api/customer/register/',
            {
                'name': 'Arjun',
                'phone': '9555566666',
                'password': 'Password123',
                'confirmPassword': 'Password123',
            },
            format='json',
        )
        self.assertEqual(reg.status_code, status.HTTP_201_CREATED)
        token = reg.data['token']

        # Create booking with original phone
        enq = self.client.post(
            '/api/leads/enquiry/',
            {
                'tripType': 'oneway',
                'pickup': 'Pondy',
                'drop': 'Madurai',
                'travelDate': '2026-12-28',
                'preferredTime': '07:00 AM',
                'vehicleType': 'sedan',
                'distance': 220,
                'fullName': 'Arjun',
                'phone': '9555566666',
            },
            format='json',
        )
        self.assertEqual(enq.status_code, status.HTTP_201_CREATED)
        bid = enq.data['bookingId']

        # Customer updates phone number in profile
        self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {token}')
        upd = self.client.patch(
            '/api/customer/profile/',
            {'phone': '9777788888'},
            format='json',
        )
        self.assertEqual(upd.status_code, status.HTTP_200_OK)

        # Past booking remains visible under Customer account via Lead.customer FK
        trips_res = self.client.get('/api/customer/bookings/')
        self.assertEqual(trips_res.status_code, status.HTTP_200_OK)
        self.assertEqual(len(trips_res.data['trips']), 1)
        self.assertEqual(trips_res.data['trips'][0]['bookingId'], bid)
