import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/api_config.dart';
import '../core/network/api_client_provider.dart';
import '../core/network/session_manager.dart';

class AuthRepository {
  final Ref _ref;
  AuthRepository(this._ref);

  Future<Map<String, dynamic>> loginCustomer({
    required String phone,
    required String password,
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.customerLogin,
      data: {'phone': phone.trim(), 'password': password},
    );
    final data = Map<String, dynamic>.from(res.data is Map ? res.data : {});
    if (res.statusCode == 200 && data['success'] == true) {
      await _ref.read(sessionProvider.notifier).setSession(
        role: AppRole.customer,
        token: data['token'].toString(),
        user: Map<String, dynamic>.from(data['customer'] ?? {}),
      );
    }
    return data;
  }

  Future<Map<String, dynamic>> registerCustomer({
    required String name,
    required String phone,
    required String password,
    required String confirmPassword,
    String recoveryPin = '',
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.customerRegister,
      data: {
        'name': name.trim(),
        'phone': phone.trim(),
        'password': password,
        'confirmPassword': confirmPassword,
        'recoveryPin': recoveryPin.trim(),
      },
    );
    final data = Map<String, dynamic>.from(res.data is Map ? res.data : {});
    if (res.statusCode != null &&
        res.statusCode! >= 200 &&
        res.statusCode! < 300 &&
        data['success'] == true) {
      await _ref.read(sessionProvider.notifier).setSession(
        role: AppRole.customer,
        token: data['token'].toString(),
        user: Map<String, dynamic>.from(data['customer'] ?? {}),
      );
    }
    return data;
  }

  Future<Map<String, dynamic>> resetCustomerPassword({
    required String phone,
    String currentPassword = '',
    String recoveryPin = '',
    required String newPassword,
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.customerResetPassword,
      data: {
        'phone': phone.trim(),
        'currentPassword': currentPassword,
        'recoveryPin': recoveryPin.trim(),
        'newPassword': newPassword,
      },
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> loginDriver({
    required String phone,
    required String password,
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.driverLogin,
      data: {'phone': phone.trim(), 'password': password},
    );
    final data = Map<String, dynamic>.from(res.data is Map ? res.data : {});
    if (res.statusCode == 200 && data['success'] == true) {
      await _ref.read(sessionProvider.notifier).setSession(
        role: AppRole.driver,
        token: data['token'].toString(),
        user: Map<String, dynamic>.from(data['driver'] ?? {}),
      );
    }
    return data;
  }

  Future<Map<String, dynamic>> registerDriver({
    required String name,
    required String phone,
    required String password,
    required String confirmPassword,
    String recoveryPin = '',
    String licenseNumber = '',
    String vehicleModel = '',
    String vehicleNumber = '',
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.driverRegister,
      data: {
        'name': name.trim(),
        'phone': phone.trim(),
        'password': password,
        'confirmPassword': confirmPassword,
        'recoveryPin': recoveryPin.trim(),
        'licenseNumber': licenseNumber.trim(),
        'vehicleModel': vehicleModel.trim(),
        'vehicleNumber': vehicleNumber.trim().toUpperCase(),
      },
    );
    final data = Map<String, dynamic>.from(res.data is Map ? res.data : {});
    if (res.statusCode != null &&
        res.statusCode! >= 200 &&
        res.statusCode! < 300 &&
        data['success'] == true) {
      await _ref.read(sessionProvider.notifier).setSession(
        role: AppRole.driver,
        token: data['token'].toString(),
        user: Map<String, dynamic>.from(data['driver'] ?? {}),
      );
    }
    return data;
  }

  Future<Map<String, dynamic>> resetDriverPassword({
    required String phone,
    String currentPassword = '',
    String recoveryPin = '',
    required String newPassword,
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.driverResetPassword,
      data: {
        'phone': phone.trim(),
        'currentPassword': currentPassword,
        'recoveryPin': recoveryPin.trim(),
        'newPassword': newPassword,
      },
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> loginAdmin({
    required String username,
    required String password,
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.adminLogin,
      data: {'username': username.trim(), 'password': password},
    );
    final data = Map<String, dynamic>.from(res.data is Map ? res.data : {});
    if (res.statusCode == 200 && data['success'] == true) {
      await _ref.read(sessionProvider.notifier).setSession(
        role: AppRole.admin,
        token: data['token'].toString(),
        user: Map<String, dynamic>.from(data['user'] ?? {'username': username}),
      );
    }
    return data;
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref);
});
