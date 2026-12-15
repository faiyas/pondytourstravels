from django.contrib import admin
from django.urls import path
from leads.views import create_lead, track_whatsapp_click
from pricing.views import get_pricing_matrix
from analytics.views import track_event
from config.admin_api import (
    admin_login,
    admin_stats,
    admin_leads_list,
    admin_lead_update,
    admin_lead_convert,
    admin_bookings_list,
    admin_booking_update,
    admin_booking_correction,
    admin_bookings_parse_text,
    admin_bookings_import,
    admin_pricing_manage,
    admin_drivers_manage,
    admin_driver_detail,
    admin_driver_kyc_documents,
    admin_driver_ai_verify,
    admin_drivers_locations,
    admin_act_as_driver,
    admin_customers_manage,
    admin_customer_reset_password,
    admin_vehicles_manage,
    admin_vehicle_detail,
    admin_reports_data,
    admin_reports_export,
    admin_settings_manage,
    admin_activity_logs,
    public_site_config,
    system_health_check,
)

from bookings.driver_auth_api import (
    unified_login,
    reverse_geocode_location,
    location_search_places,
    location_route_distance,
    driver_register,
    driver_login,
    driver_reset_password,
    driver_profile_get,
    driver_profile_update,
    driver_documents_submit,
    driver_duties_list,
    driver_duty_update_status,
    driver_location_update,
    customer_register,
    customer_login,
    customer_reset_password,
    customer_profile_manage,
    customer_bookings_list,
    customer_cancel_booking,
    customer_submit_feedback,
    customer_track_driver,
    app_notifications_list,
    app_notifications_mark_read,
)

admin.site.site_header = "Pondy Tours & Travels Admin"
admin.site.site_title = "Pondy Tours Dispatch"
admin.site.index_title = "Lead & Booking Management"

urlpatterns = [
    path('admin/', admin.site.urls),
    
    # Public Client API Endpoints
    path('api/health/', system_health_check, name='system_health_check'),
    path('api/config/public/', public_site_config, name='public_site_config'),
    path('api/notifications/', app_notifications_list, name='app_notifications_list'),
    path('api/notifications/mark-read/', app_notifications_mark_read, name='app_notifications_mark_read'),
    path('api/leads/enquiry/', create_lead, name='create_lead'),
    path('api/leads/<int:lead_id>/whatsapp-click/', track_whatsapp_click, name='track_whatsapp_click'),
    path('api/pricing/', get_pricing_matrix, name='pricing_matrix'),
    path('api/analytics/track/', track_event, name='track_event'),
    path('api/location/reverse/', reverse_geocode_location, name='reverse_geocode_location'),
    path('api/location/search/', location_search_places, name='location_search_places'),
    path('api/location/route-distance/', location_route_distance, name='location_route_distance'),

    # Unified Single Login + Admin Endpoints
    path('api/auth/unified-login/', unified_login, name='unified_login'),
    path('api/auth/login/', admin_login, name='admin_login'),
    path('api/admin/act-as-driver/', admin_act_as_driver, name='admin_act_as_driver'),
    path('api/admin/customers/', admin_customers_manage, name='admin_customers_manage'),
    path('api/admin/customers/<int:pk>/reset-password/', admin_customer_reset_password, name='admin_customer_reset_password'),
    path('api/admin/stats/', admin_stats, name='admin_stats'),
    path('api/admin/leads/', admin_leads_list, name='admin_leads_list'),
    path('api/admin/leads/<int:pk>/', admin_lead_update, name='admin_lead_update'),
    path('api/admin/leads/<int:pk>/convert/', admin_lead_convert, name='admin_lead_convert'),
    path('api/admin/bookings/', admin_bookings_list, name='admin_bookings_list'),
    path('api/admin/bookings/parse-text/', admin_bookings_parse_text, name='admin_bookings_parse_text'),
    path('api/admin/bookings/import/', admin_bookings_import, name='admin_bookings_import'),
    path('api/admin/bookings/<int:pk>/', admin_booking_update, name='admin_booking_update'),
    path('api/admin/bookings/<int:pk>/correction/', admin_booking_correction, name='admin_booking_correction'),
    path('api/admin/pricing/', admin_pricing_manage, name='admin_pricing_manage'),
    path('api/admin/drivers/', admin_drivers_manage, name='admin_drivers_manage'),
    path('api/admin/drivers/locations/', admin_drivers_locations, name='admin_drivers_locations'),
    path('api/admin/drivers/<int:pk>/', admin_driver_detail, name='admin_driver_detail'),
    path('api/admin/drivers/<int:pk>/kyc-documents/', admin_driver_kyc_documents, name='admin_driver_kyc_documents'),
    path('api/admin/drivers/<int:pk>/ai-verify/', admin_driver_ai_verify, name='admin_driver_ai_verify'),
    path('api/admin/vehicles/', admin_vehicles_manage, name='admin_vehicles_manage'),
    path('api/admin/vehicles/<int:pk>/', admin_vehicle_detail, name='admin_vehicle_detail'),
    path('api/admin/reports/', admin_reports_data, name='admin_reports_data'),
    path('api/admin/reports/export/', admin_reports_export, name='admin_reports_export'),
    path('api/admin/settings/', admin_settings_manage, name='admin_settings_manage'),
    path('api/admin/activity-logs/', admin_activity_logs, name='admin_activity_logs'),

    # Driver Portal Endpoints (Mobile + Password - No Email)
    path('api/driver/register/', driver_register, name='driver_register'),
    path('api/driver/login/', driver_login, name='driver_login'),
    path('api/driver/reset-password/', driver_reset_password, name='driver_reset_password'),
    path('api/driver/profile/', driver_profile_get, name='driver_profile_get'),
    path('api/driver/profile/update/', driver_profile_update, name='driver_profile_update'),
    path('api/driver/documents/submit/', driver_documents_submit, name='driver_documents_submit'),
    path('api/driver/duties/', driver_duties_list, name='driver_duties_list'),
    path('api/driver/duties/<int:pk>/status/', driver_duty_update_status, name='driver_duty_update_status'),
    path('api/driver/location/', driver_location_update, name='driver_location_update'),

    # Customer Authentication & Portal (Mobile + Password - No Email)
    path('api/customer/register/', customer_register, name='customer_register'),
    path('api/customer/login/', customer_login, name='customer_login'),
    path('api/customer/reset-password/', customer_reset_password, name='customer_reset_password'),
    path('api/customer/profile/', customer_profile_manage, name='customer_profile_manage'),
    path('api/customer/bookings/', customer_bookings_list, name='customer_bookings_list'),
    path('api/customer/bookings/<int:pk>/cancel/', customer_cancel_booking, name='customer_cancel_booking'),
    path('api/customer/bookings/<int:pk>/feedback/', customer_submit_feedback, name='customer_submit_feedback'),
    path('api/customer/bookings/<int:pk>/track/', customer_track_driver, name='customer_track_driver'),
]

