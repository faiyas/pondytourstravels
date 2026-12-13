import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import '../data/driver_repository.dart';

class DriverLocationState {
  final bool isTracking;
  final double? latitude;
  final double? longitude;
  final double? accuracyMeters;
  final DateTime? lastPingAt;
  final String? error;

  const DriverLocationState({
    this.isTracking = false,
    this.latitude,
    this.longitude,
    this.accuracyMeters,
    this.lastPingAt,
    this.error,
  });

  DriverLocationState copyWith({
    bool? isTracking,
    double? latitude,
    double? longitude,
    double? accuracyMeters,
    DateTime? lastPingAt,
    String? error,
  }) {
    return DriverLocationState(
      isTracking: isTracking ?? this.isTracking,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      accuracyMeters: accuracyMeters ?? this.accuracyMeters,
      lastPingAt: lastPingAt ?? this.lastPingAt,
      error: error,
    );
  }
}

class DriverLocationNotifier extends Notifier<DriverLocationState> {
  Timer? _timer;
  bool _manualPaused = false;

  @override
  DriverLocationState build() {
    ref.onDispose(() {
      _timer?.cancel();
    });
    return const DriverLocationState();
  }

  Future<void> startTracking() async {
    if (_manualPaused) return;
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      state = state.copyWith(isTracking: false, error: 'Turn on device GPS to share live location.');
      return;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      state = state.copyWith(
        isTracking: false,
        error: 'Location permission required so dispatch admin can see your cab.',
      );
      return;
    }

    state = state.copyWith(isTracking: true, error: null);
    await _sendSinglePing();

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      _sendSinglePing();
    });
  }

  Future<void> _sendSinglePing() async {
    if (_manualPaused) return;
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      await ref.read(driverRepositoryProvider).sendLocationPing(
        latitude: pos.latitude,
        longitude: pos.longitude,
        heading: pos.heading,
        speedKmh: (pos.speed * 3.6).clamp(0, 200),
        accuracyMeters: pos.accuracy,
        isOnline: true,
      );
      state = state.copyWith(
        isTracking: true,
        latitude: pos.latitude,
        longitude: pos.longitude,
        accuracyMeters: pos.accuracy,
        lastPingAt: DateTime.now(),
        error: pos.accuracy > 150 ? 'Low GPS signal (±${pos.accuracy.round()}m)' : null,
      );
    } catch (e) {
      state = state.copyWith(error: 'Retrying GPS ping (network/GPS unavailable)');
    }
  }

  Future<void> pauseTracking({bool markOffline = true, bool manual = false}) async {
    if (manual) _manualPaused = true;
    _timer?.cancel();
    _timer = null;
    state = state.copyWith(isTracking: false, error: null);
    if (markOffline) {
      try {
        await ref.read(driverRepositoryProvider).sendLocationPing(isOnline: false);
      } catch (_) {}
    }
  }

  Future<void> toggleOnline() async {
    if (state.isTracking) {
      await pauseTracking(markOffline: true, manual: true);
    } else {
      _manualPaused = false;
      await startTracking();
    }
  }
}

final driverLocationProvider =
    NotifierProvider<DriverLocationNotifier, DriverLocationState>(
  DriverLocationNotifier.new,
);
