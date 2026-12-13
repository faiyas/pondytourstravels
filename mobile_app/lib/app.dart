import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth/login_screen.dart';
import 'core/config/app_theme.dart';
import 'core/network/session_manager.dart';
import 'core/widgets/server_error_dialog.dart';
import 'core/widgets/splash_screen.dart';
import 'features/admin/screens/admin_shell.dart';
import 'features/customer/screens/customer_shell.dart';
import 'features/driver/screens/driver_shell.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

class PondyToursApp extends ConsumerStatefulWidget {
  const PondyToursApp({super.key});

  @override
  ConsumerState<PondyToursApp> createState() => _PondyToursAppState();
}

class _PondyToursAppState extends ConsumerState<PondyToursApp> {
  bool _dialogOpen = false;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);

    ref.listen<ServerErrorInfo?>(serverErrorProvider, (prev, next) {
      if (next == null || _dialogOpen) return;
      final navCtx = rootNavigatorKey.currentContext;
      if (navCtx == null) return;
      _dialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!navCtx.mounted) {
          _dialogOpen = false;
          return;
        }
        showServerErrorDialog(
          navCtx,
          next,
          onDismiss: () {
            _dialogOpen = false;
            ref.read(serverErrorProvider.notifier).clear();
          },
        );
      });
    });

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
      navigatorKey: rootNavigatorKey,
      title: 'Pondy Tours & Travels',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(),
      home: home,
    );
  }
}
