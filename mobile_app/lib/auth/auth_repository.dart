import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/api_config.dart';
import '../core/network/api_client_provider.dart';
import '../core/network/session_manager.dart';

class AuthRepository {
  final Ref _ref;
  AuthRepository(this._ref);

  Future<Map<String, dynamic>> unifiedLogin({
    required String identifier,
    required String password,
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.unifiedLogin,
      data: {'identifier': identifier.trim(), 'password': password},
    );
    final data = Map<String, dynamic>.from(res.data is Map ? res.data : {});
    if (res.statusCode == 200 &&
        data['success'] == true &&
        data['requiresRoleChoice'] != true) {
      await applyRoleChoice(data);
    }
    return data;
  }

  Future<void> applyRoleChoice(Map<String, dynamic> choice) async {
    final roleStr = (choice['role'] ?? 'customer').toString();
    final role = roleStr == 'admin'
        ? AppRole.admin
        : roleStr == 'driver'
            ? AppRole.driver
            : AppRole.customer;
    await _ref.read(sessionProvider.notifier).setSession(
      role: role,
      token: choice['token'].toString(),
      user: Map<String, dynamic>.from(choice['user'] ?? {}),
      linkedDriverToken: choice['linkedDriverToken']?.toString(),
      linkedDriverUser: choice['linkedDriver'] is Map
          ? Map<String, dynamic>.from(choice['linkedDriver'] as Map)
          : null,
    );
  }

  Future<Map<String, dynamic>> registerCustomer({
    required String name,
    required String phone,
    String email = '',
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
        if (email.trim().isNotEmpty) 'email': email.trim(),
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
    required String confirmPassword,
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.customerResetPassword,
      data: {
        'phone': phone.trim(),
        'currentPassword': currentPassword,
        'recoveryPin': recoveryPin.trim(),
        'newPassword': newPassword,
        'confirmPassword': confirmPassword,
      },
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }

  Future<Map<String, dynamic>> resetDriverPassword({
    required String phone,
    String currentPassword = '',
    String recoveryPin = '',
    required String newPassword,
    required String confirmPassword,
  }) async {
    final dio = _ref.read(apiClientProvider).dio;
    final res = await dio.post(
      ApiConfig.driverResetPassword,
      data: {
        'phone': phone.trim(),
        'currentPassword': currentPassword,
        'recoveryPin': recoveryPin.trim(),
        'newPassword': newPassword,
        'confirmPassword': confirmPassword,
      },
    );
    return Map<String, dynamic>.from(res.data is Map ? res.data : {});
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref);
});
