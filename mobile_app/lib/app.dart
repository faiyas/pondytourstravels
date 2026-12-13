import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth/login_screen.dart';
import 'core/config/app_theme.dart';
import 'core/network/session_manager.dart';
import 'core/widgets/splash_screen.dart';
import 'features/admin/screens/admin_shell.dart';
import 'features/customer/screens/customer_shell.dart';
import 'features/driver/screens/driver_shell.dart';

class PondyToursApp extends ConsumerWidget {
  const PondyToursApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);

    Widget home;
    if (!session.initialized) {
      home = const SplashScreen();
    } else if (!session.isAuthenticated) {
      home = const LoginScreen();
    } else if (session.role == AppRole.admin) {
      home = const AdminShell();
    } else if (session.role == AppRole.driver) {
      home = const DriverShell();
    } else {
      home = const CustomerShell();
    }

    return MaterialApp(
      title: 'Pondy Tours & Travels',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(),
      home: home,
    );
  }
}
