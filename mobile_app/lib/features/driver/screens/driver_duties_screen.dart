import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/driver_repository.dart';
import '../services/driver_location_service.dart';

class DriverDutiesScreen extends ConsumerStatefulWidget {
  const DriverDutiesScreen({super.key});

  @override
  ConsumerState<DriverDutiesScreen> createState() => _DriverDutiesScreenState();
}

class _DriverDutiesScreenState extends ConsumerState<DriverDutiesScreen> {
  bool _loading = true;
  String? _loadError;
  bool _isEligible = true;
  String? _message;
  List<Map<String, dynamic>> _duties = [];
  String _filter = 'active'; // 'active' | 'completed'

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final res = await ref.read(driverRepositoryProvider).fetchDuties();
      _isEligible = res['isEligible'] != false;
      _message = res['message']?.toString();
      final list = res['duties'];
      if (list is List) {
        _duties = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      } else {
        _duties = [];
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadError = 'Unable to load duties from server. Pull down to retry or contact Admin.');
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _openStartTripDialog(Map<String, dynamic> duty) async {
    final baseCtrl = TextEditingController(text: roundInr(duty['baseFare']).toString());
    final bataCtrl = TextEditingController(text: roundInr(duty['driverAllowance']).toString());

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Start ${duty['bookingId']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Confirm starting Base Fare and Driver Allowance (Bata) before starting trip.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: baseCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Base Fare (₹)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: bataCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Driver Allowance / Bata (₹)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Start Trip')),
        ],
      ),
    );

    if (ok != true) return;
    final res = await ref.read(driverRepositoryProvider).startTrip(
          bookingId: duty['id'] as int,
          baseFare: int.tryParse(baseCtrl.text) ?? 0,
          driverAllowance: int.tryParse(bataCtrl.text) ?? 0,
        );
    if (!mounted) return;
    if (res['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Trip started! Safe drive.'), backgroundColor: AppTheme.success),
      );
      _load();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res['error']?.toString() ?? 'Failed'), backgroundColor: AppTheme.danger),
      );
    }
  }

  Future<void> _openCloseTripDialog(Map<String, dynamic> duty) async {
    final tollCtrl = TextEditingController(text: roundInr(duty['tollCharges']).toString());
    final otherCtrl = TextEditingController(text: roundInr(duty['otherCharges']).toString());
    final noteCtrl = TextEditingController(text: (duty['otherChargesNote'] ?? '').toString());
    final basePlusBata = roundInr(duty['baseFare']) + roundInr(duty['driverAllowance']);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Close ${duty['bookingId']}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Base + Allowance: ${formatInr(basePlusBata)}',
                style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.primary),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: tollCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Toll Charges (₹)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: otherCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Other Charges (Parking / Permit / Hill) (₹)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Other Charges Note (e.g. Airport Parking)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Close & Finalize')),
        ],
      ),
    );

    if (ok != true) return;
    final res = await ref.read(driverRepositoryProvider).closeTrip(
          bookingId: duty['id'] as int,
          tollCharges: int.tryParse(tollCtrl.text) ?? 0,
          otherCharges: int.tryParse(otherCtrl.text) ?? 0,
          otherChargesNote: noteCtrl.text,
        );
    if (!mounted) return;
    if (res['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Trip completed & final settlement recorded!'), backgroundColor: AppTheme.success),
      );
      _load();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res['error']?.toString() ?? 'Failed'), backgroundColor: AppTheme.danger),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = ref.watch(driverLocationProvider);
    final completedTrips =
        _duties.where((d) => (d['status'] ?? '').toString() == 'completed').toList();
    final totalBase = completedTrips.fold<int>(
        0, (sum, d) => sum + roundInr(d['baseFare']));
    final totalBata = completedTrips.fold<int>(
        0, (sum, d) => sum + roundInr(d['driverAllowance']));
    final totalReimb = completedTrips.fold<int>(
        0, (sum, d) => sum + roundInr(d['tollCharges']) + roundInr(d['otherCharges']));
    final shown = _duties.where((d) {
      final s = (d['status'] ?? '').toString();
      if (_filter == 'all') return true;
      return _filter == 'completed' ? s == 'completed' : s != 'completed';
    }).toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Live GPS Location Card
          Card(
            color: loc.isTracking ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    loc.isTracking ? Icons.gps_fixed : Icons.gps_off,
                    color: loc.isTracking ? AppTheme.success : AppTheme.danger,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          loc.isTracking ? 'Live GPS Sharing ON' : 'Live GPS Sharing OFF',
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                        ),
                        Text(
                          loc.error ??
                              (loc.latitude != null
                                  ? 'Visible to Dispatch Admin (${loc.latitude!.toStringAsFixed(4)}, ${loc.longitude!.toStringAsFixed(4)})'
                                  : 'Location updates every 15s while app is open'),
                          style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: loc.isTracking,
                    onChanged: (_) => ref.read(driverLocationProvider.notifier).toggleOnline(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (!_isEligible && _message != null)
            Card(
              color: const Color(0xFFFFFBEB),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: AppTheme.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _message!,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Card(
            color: const Color(0xFFEFF6FF),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _summaryCell('Completed', '${completedTrips.length} Trips'),
                  _summaryCell('Base Fare', formatInr(totalBase)),
                  _summaryCell('Bata', formatInr(totalBata)),
                  _summaryCell('Toll + Other', formatInr(totalReimb)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'active', label: Text('Active')),
              ButtonSegment(value: 'completed', label: Text('Completed')),
              ButtonSegment(value: 'all', label: Text('All')),
            ],
            selected: {_filter},
            onSelectionChanged: (s) => setState(() => _filter = s.first),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_loadError != null)
            Card(
              color: const Color(0xFFFEF2F2),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(_loadError!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh, size: 16), label: const Text('Retry')),
                  ],
                ),
              ),
            )
          else if (shown.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Center(child: Text('No duties in this tab yet.')),
              ),
            )
          else
            ...shown.map((d) {
              final st = (d['status'] ?? '').toString();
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
                            (d['bookingId'] ?? '').toString(),
                            style: const TextStyle(fontWeight: FontWeight.w900, color: AppTheme.primary),
                          ),
                          StatusBadge(label: st),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${d['pickup']} ➔ ${d['drop']}',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${d['travelDate']} at ${d['preferredTime']} • ${d['vehicleType']?.toString().toUpperCase()}',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                      ),
                      if ((d['optionalStops'] ?? '').toString().trim().isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Stops: ${d['optionalStops']}',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                        ),
                      ],
                      if ((d['returnDate'] ?? '').toString().trim().isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Return: ${d['returnDate']} ${(d['returnTime'] ?? '').toString()}',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                        ),
                      ],
                      if ((d['passengerCount'] != null && (d['passengerCount'] as num) > 0) ||
                          (d['luggageInfo'] ?? '').toString().trim().isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Pax: ${d['passengerCount'] ?? '-'} • Luggage: ${(d['luggageInfo'] ?? '-').toString()}',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                        ),
                      ],
                      if ((d['adminNotes'] ?? '').toString().trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Dispatch Note: ${d['adminNotes']}',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF92400E)),
                          ),
                        ),
                      ],
                      const Divider(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (d['customerName'] ?? '').toString(),
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                              Text(
                                (d['customerPhone'] ?? '').toString(),
                                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              IconButton.filledTonal(
                                onPressed: () => launchPhoneCall(d['customerPhone']?.toString()),
                                icon: const Icon(Icons.phone, size: 18),
                              ),
                              const SizedBox(width: 6),
                              IconButton.filledTonal(
                                onPressed: () => launchWhatsAppMessage(
                                  d['customerPhone']?.toString(),
                                  'Hello ${d['customerName']}, I am your Pondy Tours driver for booking ${d['bookingId']}.',
                                ),
                                icon: const Icon(Icons.chat, size: 18),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            Text('Base: ${formatInr(d['baseFare'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                            Text('Bata: ${formatInr(d['driverAllowance'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                            Text('Toll: ${formatInr(d['tollCharges'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                            Text('Other: ${formatInr(d['otherCharges'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                            Text(
                              'Total: ${formatInr(d['actualFare'])}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: AppTheme.primary),
                            ),
                          ],
                        ),
                      ),
                      if (st == 'confirmed' || st == 'driver_assigned') ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => _openStartTripDialog(d),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Start Trip (Confirm Fare & Allowance)'),
                          ),
                        ),
                      ] else if (st == 'in_progress') ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: AppTheme.success),
                            onPressed: () => _openCloseTripDialog(d),
                            icon: const Icon(Icons.flag_rounded),
                            label: const Text('Close Trip (Add Toll & Other)'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _summaryCell(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
              fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
        ),
        Text(
          value,
          style: const TextStyle(
              fontSize: 12, fontWeight: FontWeight.w900, color: AppTheme.primary),
        ),
      ],
    );
  }
}
