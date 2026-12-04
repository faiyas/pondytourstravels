import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/customer_repository.dart';

class MyBookingsScreen extends ConsumerStatefulWidget {
  const MyBookingsScreen({super.key});

  @override
  ConsumerState<MyBookingsScreen> createState() => _MyBookingsScreenState();
}

class _MyBookingsScreenState extends ConsumerState<MyBookingsScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _trips = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await ref.read(customerRepositoryProvider).fetchMyBookings();
      if (mounted) setState(() => _trips = list);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _trackDriverDialog(Map<String, dynamic> trip) async {
    final track = await ref.read(customerRepositoryProvider).trackDriver(trip['id'] as int);
    if (!mounted) return;
    if (track['canTrack'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Driver live GPS will appear here once driver opens the app on duty.'),
        ),
      );
      return;
    }

    final point = LatLng(
      (track['latitude'] as num).toDouble(),
      (track['longitude'] as num).toDouble(),
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Live Cab • ${track['vehicleNumber'] ?? ''}'),
        content: SizedBox(
          width: 300,
          height: 260,
          child: FlutterMap(
            options: MapOptions(initialCenter: point, initialZoom: 14),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.pondy.tours',
              ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: point,
                    width: 48,
                    height: 48,
                    child: const Icon(Icons.local_taxi, color: AppTheme.primary, size: 32),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _cancelTripDialog(Map<String, dynamic> trip) async {
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancel ${trip['bookingId']}?'),
        content: TextField(
          controller: reasonCtrl,
          decoration: const InputDecoration(labelText: 'Cancellation Reason'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep Ride')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit Request')),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(customerRepositoryProvider).cancelBooking(trip['id'] as int, reasonCtrl.text);
      _load();
    }
  }

  Future<void> _feedbackDialog(Map<String, dynamic> trip) async {
    int rating = 5;
    final msgCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Rate ${trip['bookingId']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (i) {
                  final star = i + 1;
                  return IconButton(
                    onPressed: () => setS(() => rating = star),
                    icon: Icon(
                      star <= rating ? Icons.star : Icons.star_border,
                      color: AppTheme.accent,
                    ),
                  );
                }),
              ),
              TextField(controller: msgCtrl, decoration: const InputDecoration(labelText: 'Feedback (optional)')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit')),
          ],
        ),
      ),
    );
    if (ok == true) {
      await ref.read(customerRepositoryProvider).submitFeedback(trip['id'] as int, rating, msgCtrl.text);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _trips.isEmpty
              ? ListView(
                  children: const [
                    SizedBox(height: 120),
                    Center(child: Text('No trips yet. Tap "Book Cab" to get an instant fare!')),
                  ],
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(14),
                  itemCount: _trips.length,
                  itemBuilder: (ctx, i) {
                    final t = _trips[i];
                    final st = (t['status'] ?? '').toString();
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  (t['bookingId'] ?? '').toString(),
                                  style: const TextStyle(fontWeight: FontWeight.w900, color: AppTheme.primary),
                                ),
                                StatusBadge(label: st),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('${t['pickup']} ➔ ${t['drop']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                            Text('${t['travelDate']} at ${t['preferredTime']} • ${t['vehicleType']?.toString().toUpperCase()}',
                                style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                            const SizedBox(height: 8),
                            Text(
                              'Fare: ${formatInr(t['actualFare'])} (Base ${formatInr(t['baseFare'])} + Bata ${formatInr(t['driverAllowance'])} + Toll ${formatInr(t['tollCharges'])} + Other ${formatInr(t['otherCharges'])})',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                            if (t['driverName'] != null) ...[
                              const Divider(height: 18),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Cab: ${t['driverName']} • ${t['vehicleNumber'] ?? ''}',
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                                  ),
                                  IconButton.filledTonal(
                                    onPressed: () => launchPhoneCall(t['driverPhone']?.toString()),
                                    icon: const Icon(Icons.phone, size: 18),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (st == 'driver_assigned' || st == 'in_progress')
                                  FilledButton.icon(
                                    onPressed: () => _trackDriverDialog(t),
                                    icon: const Icon(Icons.location_on_outlined, size: 16),
                                    label: const Text('Track Live Cab'),
                                  ),
                                if (st != 'completed' && st != 'cancelled' && t['cancellationRequested'] != true)
                                  OutlinedButton(
                                    onPressed: () => _cancelTripDialog(t),
                                    child: const Text('Cancel'),
                                  ),
                                if (st == 'completed' && t['customerRating'] == null)
                                  FilledButton.tonalIcon(
                                    onPressed: () => _feedbackDialog(t),
                                    icon: const Icon(Icons.star_outline, size: 16),
                                    label: const Text('Rate Driver'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
