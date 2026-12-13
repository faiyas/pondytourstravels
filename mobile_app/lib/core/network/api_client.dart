import 'package:dio/dio.dart';
import '../config/api_config.dart';
import 'session_manager.dart';

class ApiClient {
  final Dio dio;
  final AuthSession Function() getSession;
  final void Function(String statusLabel, String message)? onServerError;

  ApiClient({required this.getSession, this.onServerError})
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
        onError: (err, handler) {
          final path = err.requestOptions.path;
          final isSilentBackgroundPing = path.contains('/driver/location/');
          if (!isSilentBackgroundPing && onServerError != null) {
            final code = err.response?.statusCode;
            final isServerOrNetwork = (code != null && code >= 500) ||
                err.type == DioExceptionType.connectionTimeout ||
                err.type == DioExceptionType.sendTimeout ||
                err.type == DioExceptionType.receiveTimeout ||
                err.type == DioExceptionType.connectionError;
            if (isServerOrNetwork) {
              String msg =
                  'Unable to reach Pondy Tours Server. Please try again or contact Admin.';
              final body = err.response?.data;
              if (body is Map && body['error'] != null) {
                msg = body['error'].toString();
              }
              onServerError!(
                code != null ? 'HTTP $code' : 'OFFLINE / TIMEOUT',
                msg,
              );
            }
          }
          handler.next(err);
        },
      ),
    );
  }
}
