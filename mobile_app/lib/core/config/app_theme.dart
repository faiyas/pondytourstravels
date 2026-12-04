import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

class AppTheme {
  static const Color primary = Color(0xFF1D4ED8);
  static const Color accent = Color(0xFFF59E0B);
  static const Color success = Color(0xFF16A34A);
  static const Color danger = Color(0xFFDC2626);
  static const Color surfaceBg = Color(0xFFF8FAFC);

  static ThemeData lightTheme() {
    final base = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: Brightness.light,
      primary: primary,
      secondary: accent,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: base,
      scaffoldBackgroundColor: surfaceBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: Color(0xFF0F172A),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: primary, width: 1.6),
        ),
      ),
    );
  }
}

final NumberFormat _inrFormat = NumberFormat.decimalPattern('en_IN');

int roundInr(dynamic val) {
  if (val == null) return 0;
  if (val is int) return val;
  if (val is double) return val.round();
  final parsed = double.tryParse(val.toString());
  return parsed?.round() ?? 0;
}

String formatInr(dynamic val) {
  return '₹${_inrFormat.format(roundInr(val))}';
}

String cleanPhoneForWhatsApp(String? phone) {
  if (phone == null || phone.isEmpty) return '';
  var digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length == 11 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  if (digits.length == 10) {
    digits = '91$digits';
  }
  return digits;
}

Future<void> launchPhoneCall(String? phone) async {
  if (phone == null || phone.trim().isEmpty) return;
  final uri = Uri(scheme: 'tel', path: phone.trim());
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

Future<void> launchWhatsAppMessage(String? phone, String message) async {
  final cleaned = cleanPhoneForWhatsApp(phone);
  if (cleaned.isEmpty) return;
  final uri = Uri.parse(
    'https://wa.me/$cleaned?text=${Uri.encodeComponent(message)}',
  );
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

Color statusColor(String status) {
  switch (status.toLowerCase()) {
    case 'completed':
    case 'active':
    case 'compliant':
      return AppTheme.success;
    case 'in_progress':
    case 'on_duty':
    case 'on_trip':
      return AppTheme.primary;
    case 'driver_assigned':
      return const Color(0xFF0284C7);
    case 'cancelled':
    case 'rejected':
    case 'expired':
      return AppTheme.danger;
    default:
      return AppTheme.accent;
  }
}
