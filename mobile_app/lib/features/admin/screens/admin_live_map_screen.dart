import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/admin_repository.dart';

class AdminLiveMapScreen extends ConsumerStatefulWidget {
  const AdminLiveMapScreen({super.key});

  @override
  ConsumerState<AdminLiveMapScreen> createState() => _AdminLiveMapScreenState();
}

class _AdminLiveMapScreenState extends ConsumerState<AdminLiveMapScreen> with WidgetsBindingObserver {
  final MapController _mapCtrl = MapController();
  Timer? _pollTimer;
  bool _loading = true;
  bool _onlineOnly = false;
  List<Map<String, dynamic>> _drivers = [];

  static const _defaultPondyCenter = LatLng(11.9416, 79.8083);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadLocations();
    _startPolling();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) => _loadLocations(silent: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadLocations(silent: true);
      _startPolling();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadLocations({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final res = await ref
          .read(adminRepositoryProvider)
          .fetchDriversLocations(onlineOnly: _onlineOnly);
      final raw = res['drivers'];
      if (mounted && raw is List) {
        setState(() {
          _drivers = raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        });
      }
    } catch (_) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to refresh live cab map from server.'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Color _pinColor(String state) {
    switch (state) {
      case 'on_trip':
        return AppTheme.primary;
      case 'online':
        return AppTheme.success;
      case 'idle':
        return AppTheme.accent;
      default:
        return const Color(0xFF64748B);
    }
  }

  String _formatAgo(dynamic secondsAgo) {
    if (secondsAgo == null) return 'No GPS yet';
    final s = int.tryParse(secondsAgo.toString()) ?? 0;
    if (s < 60) return '${s}s ago';
    if (s < 3600) return '${(s / 60).floor()}m ago';
    return '${(s / 3600).floor()}h ago';
  }

  void _showDriverSheet(Map<String, dynamic> d) {
    final trip = d['activeTrip'] as Map<String, dynamic>?;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (d['name'] ?? '').toString(),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      '${d['vehicleModel'] ?? 'Cab'} • ${d['vehicleNumber'] ?? '-'}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                    ),
                  ],
                ),
                StatusBadge(
                  label: (d['liveState'] ?? 'offline').toString(),
                  color: _pinColor((d['liveState'] ?? '').toString()),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Last GPS Update: ${_formatAgo(d['secondsAgo'])} • Speed: ${d['speedKmh'] ?? 0} km/h'
              '${d['accuracyMeters'] != null ? ' • Accuracy ±${d['accuracyMeters']}m' : ''}'
              '${d['isStale'] == true ? ' (Stale)' : ''}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            if (trip != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Active Trip: ${trip['bookingId']} (${trip['status']})',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: AppTheme.primary),
                    ),
                    Text(
                      '${trip['pickup']} ➔ ${trip['drop']}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                    ),
                    Text(
                      'Guest: ${trip['customerName']}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => launchPhoneCall(d['phone']?.toString()),
                    icon: const Icon(Icons.phone),
                    label: const Text('Call Driver'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => launchWhatsAppMessage(
                      d['phone']?.toString(),
                      'Hi ${d['name']}, Dispatch update from Pondy Tours:',
                    ),
                    icon: const Icon(Icons.chat),
                    label: const Text('WhatsApp'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mappedDrivers = _drivers
        .where((d) => d['latitude'] != null && d['longitude'] != null)
        .toList();

    final onlineCount = _drivers.where((d) => d['liveState'] == 'online').length;
    final onTripCount = _drivers.where((d) => d['liveState'] == 'on_trip').length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              _statChip('Online Free: $onlineCount', AppTheme.success),
              const SizedBox(width: 8),
              _statChip('On Trip: $onTripCount', AppTheme.primary),
              const Spacer(),
              FilterChip(
                label: const Text('Online Only', style: TextStyle(fontSize: 11)),
                selected: _onlineOnly,
                onSelected: (v) {
                  setState(() => _onlineOnly = v);
                  _loadLocations();
                },
              ),
              IconButton(
                onPressed: _loadLocations,
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh Live GPS',
              ),
            ],
          ),
        ),
        Expanded(
          flex: 3,
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapCtrl,
                options: const MapOptions(
                  initialCenter: _defaultPondyCenter,
                  initialZoom: 11.5,
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.pondy.tours',
                  ),
                  MarkerLayer(
                    markers: mappedDrivers.map((d) {
                      final lat = (d['latitude'] as num).toDouble();
                      final lng = (d['longitude'] as num).toDouble();
                      final st = (d['liveState'] ?? 'offline').toString();
                      final color = _pinColor(st);
                      return Marker(
                        point: LatLng(lat, lng),
                        width: 110,
                        height: 54,
                        child: GestureDetector(
                          onTap: () => _showDriverSheet(d),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: color, width: 1.5),
                                  boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
                                ),
                                child: Text(
                                  (d['name'] ?? '').toString().split(' ').first,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                    color: color,
                                  ),
                                ),
                              ),
                              Icon(Icons.local_taxi_rounded, color: color, size: 26),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
              if (_loading)
                const Positioned(
                  top: 12,
                  right: 12,
                  child: Card(
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          flex: 2,
          child: ListView.builder(
            padding: const EdgeInsets.all(10),
            itemCount: _drivers.length,
            itemBuilder: (ctx, i) {
              final d = _drivers[i];
              final st = (d['liveState'] ?? 'offline').toString();
              final hasCoords = d['latitude'] != null && d['longitude'] != null;
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    backgroundColor: _pinColor(st).withValues(alpha: 0.15),
                    child: Icon(Icons.directions_car, color: _pinColor(st), size: 18),
                  ),
                  title: Text(
                    '${d['name']} (${d['vehicleNumber'] ?? 'No Cab'})',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                  subtitle: Text(
                    hasCoords
                        ? 'GPS: ${_formatAgo(d['secondsAgo'])}'
                        : 'Has not opened driver app GPS yet',
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: StatusBadge(label: st, color: _pinColor(st)),
                  onTap: () {
                    if (hasCoords) {
                      _mapCtrl.move(
                        LatLng((d['latitude'] as num).toDouble(), (d['longitude'] as num).toDouble()),
                        14,
                      );
                    }
                    _showDriverSheet(d);
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _statChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: color),
      ),
    );
  }
}
