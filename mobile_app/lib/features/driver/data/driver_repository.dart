import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/api_config.dart';
import '../../../core/network/api_client_provider.dart';

class DriverRepository {
  final Ref _ref;
  DriverRepository(this._ref);

  Future<Map<String, dynamic>> fetchProfile() async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.get(ApiConfig.driverProfile);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> updateProfile(Map<String, dynamic> payload) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.patch(ApiConfig.driverProfileUpdate, data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> submitDocuments(Map<String, dynamic> payload) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(ApiConfig.driverDocumentsSubmit, data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> fetchDuties() async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.get(ApiConfig.driverDuties);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> startTrip({
    required int bookingId,
    required int baseFare,
    required int driverAllowance,
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.driverDutyStatus(bookingId),
      data: {
        'status': 'in_progress',
        'baseFare': baseFare,
        'driverAllowance': driverAllowance,
      },
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> closeTrip({
    required int bookingId,
    required int tollCharges,
    required int otherCharges,
    required String otherChargesNote,
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.driverDutyStatus(bookingId),
      data: {
        'status': 'completed',
        'tollCharges': tollCharges,
        'otherCharges': otherCharges,
        'otherChargesNote': otherChargesNote.trim(),
      },
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> sendLocationPing({
    double? latitude,
    double? longitude,
    double? heading,
    double? speedKmh,
    double? accuracyMeters,
    required bool isOnline,
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.driverLocation,
      data: {
        'latitude': ?latitude,
        'longitude': ?longitude,
        'heading': ?heading,
        'speedKmh': ?speedKmh,
        'accuracyMeters': ?accuracyMeters,
        'isOnline': isOnline,
      },
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }
}

final driverRepositoryProvider = Provider<DriverRepository>((ref) {
  return DriverRepository(ref);
});
