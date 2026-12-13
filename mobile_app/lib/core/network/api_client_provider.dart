import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../widgets/server_error_dialog.dart';
import 'api_client.dart';
import 'session_manager.dart';

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    getSession: () => ref.read(sessionProvider),
    onServerError: (statusLabel, message) {
      ref
          .read(serverErrorProvider.notifier)
          .report(statusLabel: statusLabel, message: message);
    },
  );
});
