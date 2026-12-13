import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/api_config.dart';
import '../config/app_theme.dart';

class ServerErrorInfo {
  final String statusLabel;
  final String message;
  final DateTime timestamp;

  ServerErrorInfo({
    required this.statusLabel,
    required this.message,
    required this.timestamp,
  });
}

class ServerErrorNotifier extends Notifier<ServerErrorInfo?> {
  DateTime? _lastReported;

  @override
  ServerErrorInfo? build() => null;

  void report({required String statusLabel, required String message}) {
    final now = DateTime.now();
    if (_lastReported != null &&
        now.difference(_lastReported!).inSeconds < 4) {
      return;
    }
    _lastReported = now;
    state = ServerErrorInfo(
      statusLabel: statusLabel,
      message: message,
      timestamp: now,
    );
  }

  void clear() {
    state = null;
  }
}

final serverErrorProvider =
    NotifierProvider<ServerErrorNotifier, ServerErrorInfo?>(
  ServerErrorNotifier.new,
);

Future<void> showServerErrorDialog(
  BuildContext context,
  ServerErrorInfo info, {
  required VoidCallback onDismiss,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: const [
          Icon(Icons.cloud_off_rounded, color: AppTheme.danger),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Server Connection Issue',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Status: ${info.statusLabel}',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppTheme.danger,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            info.message,
            style: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () => launchPhoneCall(ApiConfig.primarySupportPhone),
            icon: const Icon(Icons.call, size: 16),
            label: const Text('Call Admin: 63740 70342'),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: () => launchPhoneCall(ApiConfig.dispatchSupportPhone),
            icon: const Icon(Icons.support_agent, size: 16),
            label: const Text('Dispatch Support: 90252 32453'),
          ),
          const SizedBox(height: 6),
          FilledButton.icon(
            onPressed: () => launchWhatsAppMessage(
              ApiConfig.whatsappSupportNumber,
              'Hello Admin, the mobile app is showing a server connection issue (${info.statusLabel}).',
            ),
            icon: const Icon(Icons.chat, size: 16),
            label: const Text('WhatsApp Admin Support'),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.success),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Dismiss'),
        ),
      ],
    ),
  ).whenComplete(onDismiss);
}
