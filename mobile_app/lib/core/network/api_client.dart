import 'package:dio/dio.dart';
import '../config/api_config.dart';
import 'session_manager.dart';

class ApiClient {
  final Dio dio;
  final AuthSession Function() getSession;

  ApiClient({required this.getSession})
      : dio = Dio(
          BaseOptions(
            baseUrl: ApiConfig.baseUrl,
            connectTimeout: const Duration(seconds: 20),
            receiveTimeout: const Duration(seconds: 30),
            headers: {'Content-Type': 'application/json'},
            validateStatus: (status) => status != null && status < 500,
          ),
        ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final session = getSession();
          if (session.isAuthenticated) {
            final token = session.token!;
            if (session.role == AppRole.admin) {
              options.headers['Authorization'] = 'Token $token';
            } else if (session.role == AppRole.driver) {
              options.headers['Authorization'] = 'Bearer $token';
              options.headers['Driver-Token'] = token;
            } else if (session.role == AppRole.customer) {
              options.headers['Authorization'] = 'Bearer $token';
              options.headers['Customer-Token'] = token;
            }
          }
          handler.next(options);
        },
      ),
    );
  }
}
