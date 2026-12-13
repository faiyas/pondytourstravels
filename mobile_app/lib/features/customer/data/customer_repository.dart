import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/api_config.dart';
import '../../../core/network/api_client_provider.dart';

class CustomerRepository {
  final Ref _ref;
  CustomerRepository(this._ref);

  Dio get _dio => _ref.read(apiClientProvider).dio;

  Future<Map<String, dynamic>> fetchPricingMatrix() async {
    final res = await _dio.get(ApiConfig.pricingMatrix);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> createEnquiry(Map<String, dynamic> payload) async {
    final res = await _dio.post(ApiConfig.createLead, data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<List<Map<String, dynamic>>> fetchMyBookings() async {
    final res = await _dio.get(ApiConfig.customerBookings);
    final raw = res.data is Map ? res.data['trips'] : null;
    if (raw is! List) return [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> cancelBooking(int id, String reason) async {
    final res = await _dio.post(
      ApiConfig.customerCancelBooking(id),
      data: {'reason': reason.trim()},
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> submitFeedback(
    int id,
    int rating,
    String feedback,
  ) async {
    final res = await _dio.post(
      ApiConfig.customerSubmitFeedback(id),
      data: {'rating': rating, 'feedback': feedback.trim()},
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> trackDriver(int id) async {
    final res = await _dio.get(ApiConfig.customerTrackDriver(id));
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> reverseGeocode(double lat, double lon) async {
    final res = await _dio.get(
      ApiConfig.reverseGeocode,
      queryParameters: {'lat': lat, 'lon': lon},
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<List<Map<String, dynamic>>> searchLocations(String query) async {
    final res = await _dio.get(
      ApiConfig.locationSearch,
      queryParameters: {'q': query.trim()},
    );
    final raw = res.data is Map ? res.data['suggestions'] : null;
    if (raw is! List) return [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> calculateRouteDistance({
    double? pickupLat,
    double? pickupLon,
    double? dropLat,
    double? dropLon,
    String? pickupText,
    String? dropText,
  }) async {
    final res = await _dio.get(
      ApiConfig.locationRouteDistance,
      queryParameters: {
        if (pickupLat != null && pickupLon != null) ...{
          'pickupLat': pickupLat,
          'pickupLon': pickupLon,
        } else if (pickupText != null && pickupText.trim().isNotEmpty)
          'pickup': pickupText.trim(),
        if (dropLat != null && dropLon != null) ...{
          'dropLat': dropLat,
          'dropLon': dropLon,
        } else if (dropText != null && dropText.trim().isNotEmpty)
          'drop': dropText.trim(),
      },
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> fetchProfile() async {
    final res = await _dio.get(ApiConfig.customerProfile);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> updateProfile(Map<String, dynamic> payload) async {
    final res = await _dio.patch(ApiConfig.customerProfile, data: payload);
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> deleteAccount({
    required String password,
    bool confirm = true,
  }) async {
    final res = await _dio.delete(
      ApiConfig.customerProfile,
      data: {'password': password, 'confirm': confirm},
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }
}

final customerRepositoryProvider = Provider<CustomerRepository>((ref) {
  return CustomerRepository(ref);
});
