import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import '../../../core/config/api_config.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/network/session_manager.dart';
import '../data/customer_repository.dart';

class BookRideScreen extends ConsumerStatefulWidget {
  final VoidCallback? onBooked;
  const BookRideScreen({super.key, this.onBooked});

  @override
  ConsumerState<BookRideScreen> createState() => _BookRideScreenState();
}

class _BookRideScreenState extends ConsumerState<BookRideScreen> {
  String _tripType = 'oneway';
  String _vehicleType = 'sedan';
  final _pickupCtrl = TextEditingController(text: 'Pondicherry');
  final _dropCtrl = TextEditingController();
  final _stopsCtrl = TextEditingController();
  final _dateCtrl = TextEditingController(
    text: DateTime.now().add(const Duration(days: 1)).toIso8601String().substring(0, 10),
  );
  final _timeCtrl = TextEditingController(text: '06:30 AM');
  final _distanceCtrl = TextEditingController(text: '160');
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  Map<String, dynamic> _pricing = {};
  bool _loadingRates = true;
  String? _ratesError;
  bool _fetchingGps = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final user = ref.read(sessionProvider).user;
    if (user != null) {
      _nameCtrl.text = (user['name'] ?? '').toString();
      _phoneCtrl.text = (user['phone'] ?? '').toString();
    }
    _loadRates();
  }

  @override
  void dispose() {
    _pickupCtrl.dispose();
    _dropCtrl.dispose();
    _stopsCtrl.dispose();
    _dateCtrl.dispose();
    _timeCtrl.dispose();
    _distanceCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRates() async {
    setState(() {
      _loadingRates = true;
      _ratesError = null;
    });
    try {
      final matrix = await ref.read(customerRepositoryProvider).fetchPricingMatrix();
      if (mounted) {
        if (matrix['serverError'] == true || matrix.isEmpty) {
          setState(() {
            _pricing = {};
            _ratesError = matrix['error']?.toString() ??
                'Live cab rates are unavailable. Please retry or contact Admin.';
          });
        } else {
          setState(() {
            _pricing = matrix;
            if (!matrix.containsKey(_vehicleType)) {
              _vehicleType = matrix.keys.first;
            }
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _pricing = {};
          _ratesError =
              'Unable to load cab rates from server. Please retry or contact Admin.';
        });
      }
    }
    if (mounted) setState(() => _loadingRates = false);
  }

  int _calculateEstimate() {
    final v = _pricing[_vehicleType];
    if (v is! Map) return 0;
    final minRaw = _tripType == 'round' ? v['min_roundtrip_km'] : v['min_oneway_km'];
    final rateRaw = _tripType == 'round' ? v['roundtrip_rate'] : v['oneway_rate'];
    final allowRaw = v['driver_allowance'];
    final over400Raw = v['over_400km_allowance'] ?? allowRaw;
    if (minRaw is! num || rateRaw is! num || allowRaw is! num) return 0;

    final kmInput = double.tryParse(_distanceCtrl.text) ?? 0;
    final minKm = minRaw.toDouble();
    final effectiveKm = kmInput < minKm ? minKm : kmInput;
    final rate = rateRaw.toDouble();
    final allowance = effectiveKm >= 400
        ? (over400Raw as num).toDouble()
        : allowRaw.toDouble();
    return roundInr((effectiveKm * rate) + allowance);
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _fetchingGps = true);
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please enable device GPS location services'),
              backgroundColor: AppTheme.danger,
            ),
          );
        }
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Location permission denied. Type your pickup address.'),
              backgroundColor: AppTheme.danger,
            ),
          );
        }
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      final res = await ref
          .read(customerRepositoryProvider)
          .reverseGeocode(pos.latitude, pos.longitude);
      final label = (res['address'] ?? '').toString().trim();
      if (mounted) {
        _pickupCtrl.text = label.isNotEmpty
            ? label
            : 'GPS (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})';
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pickup location updated from GPS!'),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Unable to fetch GPS address: $e'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _fetchingGps = false);
    }
  }

  Future<void> _submit() async {
    if (_pickupCtrl.text.trim().isEmpty ||
        _dropCtrl.text.trim().isEmpty ||
        _nameCtrl.text.trim().isEmpty ||
        _phoneCtrl.text.trim().length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter Pickup, Drop, Name and 10-digit Mobile Number'),
          backgroundColor: AppTheme.danger,
        ),
      );
      return;
    }
    setState(() => _submitting = true);
    final est = _calculateEstimate();
    try {
      final res = await ref.read(customerRepositoryProvider).createEnquiry({
        'tripType': _tripType,
        'pickup': _pickupCtrl.text.trim(),
        'drop': _dropCtrl.text.trim(),
        'optionalStops': _stopsCtrl.text.trim(),
        'travelDate': _dateCtrl.text.trim(),
        'preferredTime': _timeCtrl.text.trim(),
        'vehicleType': _vehicleType,
        'fullName': _nameCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'distance': double.tryParse(_distanceCtrl.text) ?? 150,
        'estimatedFare': est,
      });
      if (!mounted) return;
      if (res['success'] == true) {
        final code = res['bookingId']?.toString() ?? 'PTB';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Booking $code received!'),
            backgroundColor: AppTheme.success,
          ),
        );
        await launchWhatsAppMessage(
          ApiConfig.whatsappSupportNumber,
          'New Booking $code: ${_pickupCtrl.text} -> ${_dropCtrl.text} (${_vehicleType.toUpperCase()}) on ${_dateCtrl.text} ${_timeCtrl.text}. Est Fare: ${formatInr(est)}',
        );
        widget.onBooked?.call();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['error']?.toString() ?? 'Failed to submit booking'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: AppTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final est = _calculateEstimate();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'oneway', label: Text('One-Way Drop')),
              ButtonSegment(value: 'round', label: Text('Round Trip')),
            ],
            selected: {_tripType},
            onSelectionChanged: (s) => setState(() => _tripType = s.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pickupCtrl,
            decoration: InputDecoration(
              labelText: 'Pickup City / Address *',
              suffixIcon: IconButton(
                onPressed: _fetchingGps ? null : _useCurrentLocation,
                tooltip: 'Use Current GPS Location',
                icon: _fetchingGps
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location, color: AppTheme.primary),
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(controller: _dropCtrl, decoration: const InputDecoration(labelText: 'Drop City / Airport *')),
          const SizedBox(height: 10),
          TextField(controller: _stopsCtrl, decoration: const InputDecoration(labelText: 'Optional Stops / Sightseeing')),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: TextField(controller: _dateCtrl, decoration: const InputDecoration(labelText: 'Travel Date (YYYY-MM-DD)'))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: _timeCtrl, decoration: const InputDecoration(labelText: 'Pickup Time'))),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _distanceCtrl,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Approx Distance (km)'),
          ),
          const SizedBox(height: 14),
          const Text('Select Cab Category', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
          const SizedBox(height: 8),
          if (_loadingRates)
            const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
          else if (_ratesError != null || _pricing.isEmpty)
            Card(
              color: const Color(0xFFFEF2F2),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _ratesError ?? 'Live cab rates are unavailable from server.',
                      style: const TextStyle(color: AppTheme.danger, fontWeight: FontWeight.w800, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _loadRates,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Retry Live Rates'),
                    ),
                  ],
                ),
              ),
            )
          else
            ..._pricing.entries.map((e) {
              final v = Map<String, dynamic>.from(e.value as Map);
              final selected = e.key == _vehicleType;
              final rate = _tripType == 'round' ? v['roundtrip_rate'] : v['oneway_rate'];
              return Card(
                color: selected ? const Color(0xFFEFF6FF) : Colors.white,
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    Icons.local_taxi,
                    color: selected ? AppTheme.primary : const Color(0xFF64748B),
                  ),
                  title: Text(
                    (v['name'] ?? e.key).toString(),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                  subtitle: Text(
                    '₹$rate/km • Driver Bata ₹${roundInr(v['driver_allowance'])}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: selected
                      ? const Icon(Icons.check_circle, color: AppTheme.primary)
                      : null,
                  onTap: () => setState(() => _vehicleType = e.key),
                ),
              );
            }),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Your Name *'))),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Mobile Number *'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            color: const Color(0xFFF0FDF4),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Estimated Trip Fare:', style: TextStyle(fontWeight: FontWeight.w800)),
                      Text(
                        formatInr(est),
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppTheme.success),
                      ),
                    ],
                  ),
                  if (_pricing[_vehicleType] is Map) ...[
                    const SizedBox(height: 6),
                    Builder(builder: (_) {
                      final v = Map<String, dynamic>.from(_pricing[_vehicleType] as Map);
                      final minRaw = _tripType == 'round' ? v['min_roundtrip_km'] : v['min_oneway_km'];
                      final rateRaw = _tripType == 'round' ? v['roundtrip_rate'] : v['oneway_rate'];
                      final allowRaw = v['driver_allowance'];
                      final over400Raw = v['over_400km_allowance'] ?? allowRaw;
                      if (minRaw is! num || rateRaw is! num || allowRaw is! num) {
                        return const SizedBox.shrink();
                      }
                      final kmInput = double.tryParse(_distanceCtrl.text) ?? 0;
                      final minKm = minRaw.toDouble();
                      final effKm = kmInput < minKm ? minKm : kmInput;
                      final rate = rateRaw.toDouble();
                      final allow = effKm >= 400
                          ? (over400Raw as num).round()
                          : allowRaw.round();
                      return Text(
                        'Breakdown: ${effKm.round()} km × ₹${rate.round()}/km + Driver Bata ₹$allow (Toll/Permit extra if applicable)',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF334155), fontWeight: FontWeight.w600),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: (_submitting || _loadingRates || _pricing.isEmpty || est <= 0) ? null : _submit,
            icon: const Icon(Icons.check_circle_outline),
            label: Text(_submitting ? 'Confirming...' : 'Confirm Booking & Send WhatsApp'),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
          ),
          const SizedBox(height: 12),
          Card(
            color: const Color(0xFFF8FAFC),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '24/7 Booking & Support Desk',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              launchPhoneCall(ApiConfig.primarySupportPhone),
                          icon: const Icon(Icons.call, size: 15),
                          label: const Text('63740 70342',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              launchPhoneCall(ApiConfig.dispatchSupportPhone),
                          icon: const Icon(Icons.support_agent, size: 15),
                          label: const Text('90252 32453',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
