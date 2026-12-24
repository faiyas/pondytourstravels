import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/network/session_manager.dart';
import '../../../core/widgets/notifications_button.dart';
import '../../../core/widgets/splash_screen.dart';
import '../services/driver_location_service.dart';
import 'driver_duties_screen.dart';
import 'driver_kyc_screen.dart';

class DriverShell extends ConsumerStatefulWidget {
  const DriverShell({super.key});

  @override
  ConsumerState<DriverShell> createState() => _DriverShellState();
}

class _DriverShellState extends ConsumerState<DriverShell> with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      final notifier = ref.read(driverLocationProvider.notifier);
      notifier.syncBackgroundConsent();
      notifier.startTracking();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final notifier = ref.read(driverLocationProvider.notifier);
    if (state == AppLifecycleState.resumed) {
      notifier.startTracking();
    } else if (state == AppLifecycleState.paused) {
      notifier.handleAppPaused();
    } else if (state == AppLifecycleState.detached) {
      notifier.pauseTracking(markOffline: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _returnToAdmin() async {
    await ref.read(driverLocationProvider.notifier).pauseTracking(markOffline: true);
    await ref.read(sessionProvider.notifier).switchToAdminMode();
  }

  Future<void> _logout() async {
    await ref.read(driverLocationProvider.notifier).pauseTracking(markOffline: true);
    await ref.read(sessionProvider.notifier).clearSession();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final loc = ref.watch(driverLocationProvider);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Row(
          children: [
            const BrandLogo(size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Pondy RideCircle Driver',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Hi, ${session.displayName} • ${loc.isTracking ? "GPS Live" : "GPS Offline"}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: loc.isTracking ? AppTheme.success : AppTheme.danger,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (session.hasAdminBacking)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: FilledButton.tonalIcon(
                onPressed: _returnToAdmin,
                icon: const Icon(Icons.admin_panel_settings, size: 16),
                label: const Text('Admin', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
          const NotificationsBellButton(),
          IconButton(
            onPressed: _logout,
            icon: const Icon(Icons.logout_rounded),
            tooltip: 'Logout',
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          const DriverDutiesScreen(),
          DriverKycScreen(onSubmitted: () => setState(() => _tab = 0)),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (idx) => setState(() => _tab = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.route_outlined),
            selectedIcon: Icon(Icons.route),
            label: 'Duties & Billing',
          ),
          NavigationDestination(
            icon: Icon(Icons.verified_user_outlined),
            selectedIcon: Icon(Icons.verified_user),
            label: 'KYC & Vehicle',
          ),
        ],
      ),
    );
  }
}
