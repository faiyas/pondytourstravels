import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/config/api_config.dart';
import '../../../core/network/api_client_provider.dart';

class AdminRepository {
  final Ref _ref;
  AdminRepository(this._ref);

  Dio get _dio => _ref.read(apiClientProvider).dio;

  Future<Map<String, dynamic>> fetchStats() async {
    final res = await _dio.get(ApiConfig.adminStats);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> fetchDriversLocations({bool onlineOnly = false}) async {
    final res = await _dio.get(
      ApiConfig.adminDriversLocations,
      queryParameters: onlineOnly ? {'onlineOnly': 'true'} : null,
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<List<Map<String, dynamic>>> fetchLeads({
    String status = 'all',
    String source = 'all',
    String search = '',
  }) async {
    final res = await _dio.get(
      ApiConfig.adminLeads,
      queryParameters: {
        'status': status,
        if (source != 'all') 'source': source,
        if (search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    final raw = res.data is Map ? res.data['leads'] : null;
    if (raw is! List) return [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> updateLeadStatus(int id, String status) async {
    final res = await _dio.patch(ApiConfig.adminLeadDetail(id), data: {'status': status});
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> convertLead(int id) async {
    final res = await _dio.post(ApiConfig.adminLeadConvert(id));
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<List<Map<String, dynamic>>> fetchBookings({
    String status = 'all',
    String source = 'all',
    String travelDate = '',
  }) async {
    final res = await _dio.get(
      ApiConfig.adminBookings,
      queryParameters: {
        'status': status,
        if (source != 'all') 'source': source,
        if (travelDate.isNotEmpty) 'travelDate': travelDate,
      },
    );
    final raw = res.data is Map ? res.data['bookings'] : null;
    if (raw is! List) return [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> updateBooking(int id, Map<String, dynamic> payload) async {
    final res = await _dio.patch(ApiConfig.adminBookingDetail(id), data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> submitBookingCorrection(int id, Map<String, dynamic> payload) async {
    final res = await _dio.post(ApiConfig.adminBookingCorrection(id), data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> parsePartnerText(String text) async {
    final res = await _dio.post(ApiConfig.adminBookingsParseText, data: {'text': text});
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> importPartnerBookings(Map<String, dynamic> payload) async {
    final res = await _dio.post(ApiConfig.adminBookingsImport, data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<List<Map<String, dynamic>>> fetchDrivers() async {
    final res = await _dio.get(ApiConfig.adminDrivers);
    final raw = res.data is Map ? res.data['drivers'] : null;
    if (raw is! List) return [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> createDriver(Map<String, dynamic> payload) async {
    final res = await _dio.post(ApiConfig.adminDrivers, data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> updateDriver(int id, Map<String, dynamic> payload) async {
    final res = await _dio.patch(ApiConfig.adminDriverDetail(id), data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> deleteDriver(int id) async {
    final res = await _dio.delete(ApiConfig.adminDriverDetail(id));
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> runDriverAiVerify(int id) async {
    final res = await _dio.post(ApiConfig.adminDriverAiVerify(id));
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> fetchDriverKycDocs(int id) async {
    final res = await _dio.get(ApiConfig.adminDriverKycDocs(id));
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> fetchVehiclesData() async {
    final res = await _dio.get(ApiConfig.adminVehicles);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> createVehicle(Map<String, dynamic> payload) async {
    final res = await _dio.post(ApiConfig.adminVehicles, data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> updateVehicle(int id, Map<String, dynamic> payload) async {
    final res = await _dio.patch(ApiConfig.adminVehicleDetail(id), data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<List<Map<String, dynamic>>> fetchPricing() async {
    final res = await _dio.get(ApiConfig.adminPricing);
    final raw = res.data is Map ? res.data['pricing'] : null;
    if (raw is! List) return [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> savePricing(List<Map<String, dynamic>> list) async {
    final res = await _dio.put(ApiConfig.adminPricing, data: {'pricing': list});
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> fetchReports({
    String startDate = '',
    String endDate = '',
    String source = 'all',
  }) async {
    final res = await _dio.get(
      ApiConfig.adminReports,
      queryParameters: {
        if (startDate.isNotEmpty) 'startDate': startDate,
        if (endDate.isNotEmpty) 'endDate': endDate,
        if (source != 'all') 'source': source,
      },
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<void> exportAndShareCsv({
    required String type,
    String startDate = '',
    String endDate = '',
    String source = 'all',
    bool maskPii = false,
  }) async {
    final res = await _dio.get<String>(
      ApiConfig.adminReportsExport,
      queryParameters: {
        'type': type,
        if (startDate.isNotEmpty) 'startDate': startDate,
        if (endDate.isNotEmpty) 'endDate': endDate,
        if (source != 'all') 'source': source,
        if (maskPii) 'maskPii': '1',
      },
      options: Options(responseType: ResponseType.plain),
    );
    final csvData = res.data ?? '';
    final dir = await getTemporaryDirectory();
    final fileName =
        type == 'drivers' ? 'pondy-driver-settlement.csv' : 'pondy-bookings-settlement.csv';
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(csvData);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: 'Pondy Tours Report ($type)',
      ),
    );
  }

  Future<Map<String, dynamic>> fetchSettings() async {
    final res = await _dio.get(ApiConfig.adminSettings);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> updateSettings(Map<String, dynamic> payload) async {
    final res = await _dio.patch(ApiConfig.adminSettings, data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> deleteVehicle(int id) async {
    final res = await _dio.delete(ApiConfig.adminVehicleDetail(id));
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> actAsDriver(Map<String, dynamic> payload) async {
    final res = await _dio.post(ApiConfig.adminActAsDriver, data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<List<Map<String, dynamic>>> fetchCustomers({String search = ''}) async {
    final res = await _dio.get(
      ApiConfig.adminCustomers,
      queryParameters: {
        if (search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    final raw = res.data is Map ? res.data['customers'] : null;
    if (raw is! List) return [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> fetchActivityLogs() async {
    final res = await _dio.get(ApiConfig.adminActivityLogs);
    final raw = res.data is Map ? res.data['logs'] : null;
    if (raw is! List) return [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> resetCustomerPassword(
    int id,
    String newPassword,
  ) async {
    final res = await _dio.post(
      ApiConfig.adminCustomerResetPassword(id),
      data: {'newPassword': newPassword},
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }
}

final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  return AdminRepository(ref);
});
