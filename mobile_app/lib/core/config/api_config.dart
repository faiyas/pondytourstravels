class ApiConfig {
  static const String baseUrl = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://8001-agq5qlr2uletnjyzudtddvxrdq.instabox.tech',
  );

  // Dual Support Numbers (Primary + Alternate 24/7 Dispatch Desk)
  static const String primarySupportPhone = '+91 63740 70342';
  static const String dispatchSupportPhone = '+91 90252 32453';
  static const String whatsappSupportNumber = '916374070342';
  static const String dispatchWhatsappNumber = '919025232453';

  // Public Client & Location
  static const String pricingMatrix = '/api/pricing/';
  static const String createLead = '/api/leads/enquiry/';
  static String whatsappClick(int leadId) => '/api/leads/$leadId/whatsapp-click/';
  static const String reverseGeocode = '/api/location/reverse/';
  static const String locationSearch = '/api/location/search/';
  static const String locationRouteDistance = '/api/location/route-distance/';

  // Unified Single Login & Central Notifications
  static const String unifiedLogin = '/api/auth/unified-login/';
  static const String notifications = '/api/notifications/';
  static const String notificationsMarkRead = '/api/notifications/mark-read/';

  // Customer Auth, Profile & Portal
  static const String customerRegister = '/api/customer/register/';
  static const String customerLogin = '/api/customer/login/';
  static const String customerResetPassword = '/api/customer/reset-password/';
  static const String customerProfile = '/api/customer/profile/';
  static const String customerBookings = '/api/customer/bookings/';
  static String customerCancelBooking(int id) => '/api/customer/bookings/$id/cancel/';
  static String customerSubmitFeedback(int id) => '/api/customer/bookings/$id/feedback/';
  static String customerTrackDriver(int id) => '/api/customer/bookings/$id/track/';

  // Driver Auth, KYC, Duties & Live Location
  static const String driverRegister = '/api/driver/register/';
  static const String driverLogin = '/api/driver/login/';
  static const String driverResetPassword = '/api/driver/reset-password/';
  static const String driverProfile = '/api/driver/profile/';
  static const String driverProfileUpdate = '/api/driver/profile/update/';
  static const String driverDocumentsSubmit = '/api/driver/documents/submit/';
  static const String driverDuties = '/api/driver/duties/';
  static String driverDutyStatus(int id) => '/api/driver/duties/$id/status/';
  static const String driverLocation = '/api/driver/location/';

  // Admin Portal + Owner-Driver Mode + Customer Support Reset
  static const String adminLogin = '/api/auth/login/';
  static const String adminActAsDriver = '/api/admin/act-as-driver/';
  static const String adminCustomers = '/api/admin/customers/';
  static String adminCustomerResetPassword(int id) => '/api/admin/customers/$id/reset-password/';
  static const String adminStats = '/api/admin/stats/';
  static const String adminLeads = '/api/admin/leads/';
  static String adminLeadDetail(int id) => '/api/admin/leads/$id/';
  static String adminLeadConvert(int id) => '/api/admin/leads/$id/convert/';
  static const String adminBookings = '/api/admin/bookings/';
  static String adminBookingDetail(int id) => '/api/admin/bookings/$id/';
  static String adminBookingCorrection(int id) => '/api/admin/bookings/$id/correction/';
  static const String adminBookingsParseText = '/api/admin/bookings/parse-text/';
  static const String adminBookingsImport = '/api/admin/bookings/import/';
  static const String adminPricing = '/api/admin/pricing/';
  static const String adminDrivers = '/api/admin/drivers/';
  static const String adminDriversLocations = '/api/admin/drivers/locations/';
  static String adminDriverDetail(int id) => '/api/admin/drivers/$id/';
  static String adminDriverKycDocs(int id) => '/api/admin/drivers/$id/kyc-documents/';
  static String adminDriverAiVerify(int id) => '/api/admin/drivers/$id/ai-verify/';
  static const String adminVehicles = '/api/admin/vehicles/';
  static String adminVehicleDetail(int id) => '/api/admin/vehicles/$id/';
  static const String adminReports = '/api/admin/reports/';
  static const String adminReportsExport = '/api/admin/reports/export/';
  static const String adminSettings = '/api/admin/settings/';
  static const String adminActivityLogs = '/api/admin/activity-logs/';
}
