import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'api_client.dart';
import 'session_manager.dart';

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(getSession: () => ref.read(sessionProvider));
});
