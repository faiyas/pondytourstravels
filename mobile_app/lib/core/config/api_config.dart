class ApiConfig {
  static const String baseUrl = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://8001-agq5qlr2uletnjyzudtddvxrdq.instabox.tech',
  );

  static const String dispatchSupportPhone = '+91 90252 32453';
  static const String whatsappSupportNumber = '916374070342';

  // Public Client
  static const String pricingMatrix = '/api/pricing/';
  static const String createLead = '/api/leads/enquiry/';
  static String whatsappClick(int leadId) => '/api/leads/$leadId/whatsapp-click/';

  // Customer Auth & Portal
  static const String customerRegister = '/api/customer/register/';
  static const String customerLogin = '/api/customer/login/';
  static const String customerResetPassword = '/api/customer/reset-password/';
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

  // Admin Portal
  static const String adminLogin = '/api/auth/login/';
  static const String adminStats = '/api/admin/stats/';
  static const String adminLeads = '/api/admin/leads/';
  static String adminLeadDetail(int id) => '/api/admin/leads/$id/';
  static String adminLeadConvert(int id) => '/api/admin/leads/$id/convert/';
  static const String adminBookings = '/api/admin/bookings/';
  static String adminBookingDetail(int id) => '/api/admin/bookings/$id/';
  static const String adminBookingsParseText = '/api/admin/bookings/parse-text/';
  static const String adminBookingsImport = '/api/admin/bookings/import/';
  static const String adminPricing = '/api/admin/pricing/';
  static const String adminDrivers = '/api/admin/drivers/';
  static const String adminDriversLocations = '/api/admin/drivers/locations/';
  static String adminDriverDetail(int id) => '/api/admin/drivers/$id/';
  static String adminDriverAiVerify(int id) => '/api/admin/drivers/$id/ai-verify/';
  static const String adminVehicles = '/api/admin/vehicles/';
  static String adminVehicleDetail(int id) => '/api/admin/vehicles/$id/';
  static const String adminReports = '/api/admin/reports/';
  static const String adminReportsExport = '/api/admin/reports/export/';
  static const String adminSettings = '/api/admin/settings/';
}
