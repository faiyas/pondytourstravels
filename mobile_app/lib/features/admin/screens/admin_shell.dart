import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/network/session_manager.dart';
import '../../../core/widgets/notifications_button.dart';
import '../../../core/widgets/splash_screen.dart';
import '../data/admin_repository.dart';
import 'admin_dispatch_screen.dart';
import 'admin_fleet_screen.dart';
import 'admin_live_map_screen.dart';
import 'admin_reports_screen.dart';
import 'admin_settings_screen.dart';

class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({super.key});

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> {
  int _tab = 0;
  bool _switchingDriver = false;

  Future<void> _activateOwnerDriver() async {
    final session = ref.read(sessionProvider);
    if ((session.linkedDriverToken ?? '').isNotEmpty &&
        session.linkedDriverUser != null) {
      await ref.read(sessionProvider.notifier).switchToDriverMode(
            driverToken: session.linkedDriverToken!,
            driverUser: session.linkedDriverUser!,
          );
      return;
    }

    final nameCtrl = TextEditingController(
      text: session.displayName.isNotEmpty ? '${session.displayName} (Owner)' : '',
    );
    final phoneCtrl = TextEditingController();
    final modelCtrl = TextEditingController();
    final numberCtrl = TextEditingController();
    final dlCtrl = TextEditingController();
    String category = 'sedan';

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text(
            'Enable Owner-Driver Mode',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'One-time setup to link an approved Owner-Driver profile so you can assign trips to yourself and drive with live GPS.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Driver Display Name *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Mobile Number *'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Cab Category'),
                  items: const [
                    DropdownMenuItem(value: 'sedan', child: Text('Sedan (Dzire / Etios)')),
                    DropdownMenuItem(value: 'muv', child: Text('MUV / SUV (Ertiga)')),
                    DropdownMenuItem(value: 'innova', child: Text('Innova 6+1')),
                    DropdownMenuItem(value: 'crysta', child: Text('Innova Crysta Luxury')),
                  ],
                  onChanged: (v) => setLocal(() => category = v ?? 'sedan'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: modelCtrl,
                  decoration: const InputDecoration(labelText: 'Cab Model'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: numberCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Cab Reg Number (optional)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: dlCtrl,
                  decoration: const InputDecoration(labelText: 'Driving License No (optional)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Start Drive Mode'),
            ),
          ],
        ),
      ),
    );

    final payload = {
      'name': nameCtrl.text.trim(),
      'phone': phoneCtrl.text.trim(),
      'vehicleCategory': category,
      'vehicleModel': modelCtrl.text.trim(),
      'vehicleNumber': numberCtrl.text.trim().toUpperCase(),
      'licenseNumber': dlCtrl.text.trim().toUpperCase(),
    };
    nameCtrl.dispose();
    phoneCtrl.dispose();
    modelCtrl.dispose();
    numberCtrl.dispose();
    dlCtrl.dispose();

    if (confirm != true || !mounted) return;
    setState(() => _switchingDriver = true);
    try {
      final res = await ref.read(adminRepositoryProvider).actAsDriver(payload);
      if (!mounted) return;
      if (res['success'] == true &&
          res['driverToken'] != null &&
          res['driver'] is Map) {
        await ref.read(sessionProvider.notifier).switchToDriverMode(
              driverToken: res['driverToken'].toString(),
              driverUser: Map<String, dynamic>.from(res['driver'] as Map),
            );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['error']?.toString() ?? 'Could not enable Drive Mode'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    } catch (e) {
      var msg = 'Drive Mode setup failed: $e';
      if (e is DioException && e.response?.data is Map) {
        final err = (e.response!.data as Map)['error'];
        if (err != null) msg = err.toString();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: AppTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _switchingDriver = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);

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
                    'Pondy Tours Admin',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Logged in as ${session.displayName}',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: FilledButton.tonalIcon(
              onPressed: _switchingDriver ? null : _activateOwnerDriver,
              icon: _switchingDriver
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.directions_car, size: 16),
              label: const Text('Drive Mode', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
          const NotificationsBellButton(),
          IconButton(
            onPressed: () => ref.read(sessionProvider.notifier).clearSession(),
            icon: const Icon(Icons.logout_rounded),
            tooltip: 'Logout',
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: const [
          AdminLiveMapScreen(),
          AdminDispatchScreen(),
          AdminFleetScreen(),
          AdminReportsScreen(),
          AdminSettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (idx) => setState(() => _tab = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map),
            label: 'Live Map',
          ),
          NavigationDestination(
            icon: Icon(Icons.local_taxi_outlined),
            selectedIcon: Icon(Icons.local_taxi),
            label: 'Dispatch',
          ),
          NavigationDestination(
            icon: Icon(Icons.directions_car_outlined),
            selectedIcon: Icon(Icons.directions_car),
            label: 'Fleet',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: 'Reports',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
