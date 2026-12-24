import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/driver_repository.dart';
import '../services/driver_location_service.dart';

class DriverKycScreen extends ConsumerStatefulWidget {
  final VoidCallback? onSubmitted;
  const DriverKycScreen({super.key, this.onSubmitted});

  @override
  ConsumerState<DriverKycScreen> createState() => _DriverKycScreenState();
}

class _DriverKycScreenState extends ConsumerState<DriverKycScreen> {
  final _dlCtrl = TextEditingController();
  final _aadhaarCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _regCtrl = TextEditingController();
  final _rcCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _emergencyCtrl = TextEditingController();
  final _expCtrl = TextEditingController();
  final _dlExpiryCtrl = TextEditingController();
  final _insExpiryCtrl = TextEditingController();
  final _fitExpiryCtrl = TextEditingController();
  String _category = 'sedan';
  bool _loading = true;
  bool _submitting = false;
  bool _savingProfile = false;
  bool _kycAiConsent = true;
  bool _backgroundGpsConsent = false;
  String _complianceStatus = 'ok';
  List<Map<String, dynamic>> _alerts = [];
  String _status = 'pending';
  String _aiStatus = 'not_run';
  String? _reviewNotes;

  final Map<String, String?> _kycFiles = {
    'vehicleFrontPhoto': null,
    'vehicleInteriorPhoto': null,
    'rcDocument': null,
    'insuranceDocument': null,
    'licenseDocument': null,
  };

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _dlCtrl.dispose();
    _aadhaarCtrl.dispose();
    _modelCtrl.dispose();
    _regCtrl.dispose();
    _rcCtrl.dispose();
    _cityCtrl.dispose();
    _addressCtrl.dispose();
    _emergencyCtrl.dispose();
    _expCtrl.dispose();
    _dlExpiryCtrl.dispose();
    _insExpiryCtrl.dispose();
    _fitExpiryCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() => _loading = true);
    try {
      final res = await ref.read(driverRepositoryProvider).fetchProfile();
      final d = res['driver'];
      if (d is Map<String, dynamic>) {
        _dlCtrl.text = (d['licenseNumber'] ?? '').toString();
        _aadhaarCtrl.text = (d['aadhaarNumber'] ?? '').toString();
        _modelCtrl.text = (d['vehicleModel'] ?? '').toString();
        _regCtrl.text = (d['vehicleNumber'] ?? '').toString();
        _rcCtrl.text = (d['rcNumber'] ?? '').toString();
        _cityCtrl.text = (d['city'] ?? '').toString();
        _addressCtrl.text = (d['address'] ?? '').toString();
        _emergencyCtrl.text = (d['emergencyContact'] ?? '').toString();
        _expCtrl.text = (d['experienceYears'] ?? '').toString();
        _dlExpiryCtrl.text = (d['licenseExpiry'] ?? '').toString();
        _insExpiryCtrl.text = (d['insuranceExpiry'] ?? '').toString();
        _fitExpiryCtrl.text = (d['fitnessExpiry'] ?? '').toString();
        _category = (d['vehicleCategory'] ?? 'sedan').toString();
        _status = (d['status'] ?? 'pending').toString();
        _aiStatus = (d['aiVerificationStatus'] ?? 'not_run').toString();
        _reviewNotes = d['adminReviewNotes']?.toString();
        if (d['kycAiConsent'] is bool) _kycAiConsent = d['kycAiConsent'] as bool;
        if (d['backgroundGpsConsent'] is bool) {
          _backgroundGpsConsent = d['backgroundGpsConsent'] as bool;
        }
        _complianceStatus = (d['complianceStatus'] ?? 'ok').toString();
        final rawAlerts = d['alerts'];
        if (rawAlerts is List) {
          _alerts = rawAlerts.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        } else {
          _alerts = [];
        }
        final files = d['kycFiles'];
        if (files is Map) {
          for (final k in _kycFiles.keys) {
            _kycFiles[k] = files[k]?.toString();
          }
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to load KYC profile from server.'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickAndCompress(String key) async {
    final picker = ImagePicker();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('Take Photo with Camera'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Choose from Gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    final picked = await picker.pickImage(source: source, imageQuality: 85);
    if (picked == null) return;

    final compressedBytes = await FlutterImageCompress.compressWithFile(
      picked.path,
      minWidth: 1024,
      minHeight: 1024,
      quality: 70,
      format: CompressFormat.jpeg,
    );
    if (compressedBytes == null) return;

    final b64 = 'data:image/jpeg;base64,${base64Encode(compressedBytes)}';
    setState(() => _kycFiles[key] = b64);
  }

  Future<void> _saveProfileOnly() async {
    setState(() => _savingProfile = true);
    try {
      final res = await ref.read(driverRepositoryProvider).updateProfile({
        'city': _cityCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'emergencyContact': _emergencyCtrl.text.trim(),
        'experienceYears': int.tryParse(_expCtrl.text.trim()) ?? 0,
        if (_dlExpiryCtrl.text.trim().isNotEmpty)
          'licenseExpiry': _dlExpiryCtrl.text.trim(),
        if (_insExpiryCtrl.text.trim().isNotEmpty)
          'insuranceExpiry': _insExpiryCtrl.text.trim(),
        if (_fitExpiryCtrl.text.trim().isNotEmpty)
          'fitnessExpiry': _fitExpiryCtrl.text.trim(),
        'backgroundGpsConsent': _backgroundGpsConsent,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['success'] == true
              ? 'Driver contact & expiry details updated!'
              : (res['error']?.toString() ?? 'Update failed')),
          backgroundColor:
              res['success'] == true ? AppTheme.success : AppTheme.danger,
        ),
      );
      if (res['success'] == true) await _loadProfile();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: AppTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      final res = await ref.read(driverRepositoryProvider).submitDocuments({
        'licenseNumber': _dlCtrl.text.trim(),
        'aadhaarNumber': _aadhaarCtrl.text.trim(),
        'vehicleCategory': _category,
        'vehicleModel': _modelCtrl.text.trim(),
        'vehicleNumber': _regCtrl.text.trim().toUpperCase(),
        'rcNumber': _rcCtrl.text.trim().toUpperCase(),
        'city': _cityCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'emergencyContact': _emergencyCtrl.text.trim(),
        'experienceYears': int.tryParse(_expCtrl.text.trim()) ?? 0,
        if (_dlExpiryCtrl.text.trim().isNotEmpty)
          'licenseExpiry': _dlExpiryCtrl.text.trim(),
        if (_insExpiryCtrl.text.trim().isNotEmpty)
          'insuranceExpiry': _insExpiryCtrl.text.trim(),
        if (_fitExpiryCtrl.text.trim().isNotEmpty)
          'fitnessExpiry': _fitExpiryCtrl.text.trim(),
        'kycAiConsent': _kycAiConsent,
        'backgroundGpsConsent': _backgroundGpsConsent,
        'kycFiles': _kycFiles,
      });
      if (!mounted) return;
      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message']?.toString() ?? 'Submitted for review!'),
            backgroundColor: AppTheme.success,
          ),
        );
        await _loadProfile();
        widget.onSubmitted?.call();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['error']?.toString() ?? 'Submission failed'),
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
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_alerts.isNotEmpty) ...[
            Card(
              color: _complianceStatus == 'expired'
                  ? const Color(0xFFFEE2E2)
                  : const Color(0xFFFEF3C7),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _complianceStatus == 'expired'
                          ? 'Document Expired — Renewal Required'
                          : 'Document Expiry Reminder',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: _complianceStatus == 'expired'
                            ? AppTheme.danger
                            : const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 4),
                    ..._alerts.map(
                      (a) => Text(
                        '• ${a['message'] ?? '${a['label']} (${a['expiry']})'}',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Verification Status', style: TextStyle(fontWeight: FontWeight.w900)),
                      StatusBadge(label: _status),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('AI Pre-Check: ${_aiStatus.toUpperCase()}', style: const TextStyle(fontSize: 12)),
                  if (_reviewNotes != null && _reviewNotes!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Admin Note: $_reviewNotes',
                      style: const TextStyle(fontSize: 12, color: AppTheme.danger, fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: const InputDecoration(labelText: 'Vehicle Category'),
            items: const [
              DropdownMenuItem(value: 'sedan', child: Text('Sedan (Dzire / Etios)')),
              DropdownMenuItem(value: 'muv', child: Text('MUV / SUV (Ertiga)')),
              DropdownMenuItem(value: 'innova', child: Text('Innova 6+1')),
              DropdownMenuItem(value: 'crysta', child: Text('Innova Crysta Luxury')),
            ],
            onChanged: (v) => setState(() => _category = v ?? 'sedan'),
          ),
          const SizedBox(height: 10),
          TextField(controller: _modelCtrl, decoration: const InputDecoration(labelText: 'Vehicle Model')),
          const SizedBox(height: 10),
          TextField(
            controller: _regCtrl,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Vehicle Reg Number (PY-01-XX-1234)'),
          ),
          const SizedBox(height: 10),
          TextField(controller: _dlCtrl, decoration: const InputDecoration(labelText: 'Driving License No')),
          const SizedBox(height: 10),
          TextField(controller: _rcCtrl, decoration: const InputDecoration(labelText: 'RC Number')),
          const SizedBox(height: 10),
          TextField(controller: _aadhaarCtrl, decoration: const InputDecoration(labelText: 'Aadhaar Number (Last 4 / Full)')),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: TextField(controller: _cityCtrl, decoration: const InputDecoration(labelText: 'Home City'))),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _expCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Experience (Yrs)'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(controller: _emergencyCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Emergency Contact Phone')),
          const SizedBox(height: 10),
          TextField(controller: _addressCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Full Residential Address')),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: TextField(controller: _dlExpiryCtrl, decoration: const InputDecoration(labelText: 'DL Expiry (YYYY-MM-DD)'))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: _insExpiryCtrl, decoration: const InputDecoration(labelText: 'Ins Expiry (YYYY-MM-DD)'))),
            ],
          ),
          const SizedBox(height: 10),
          TextField(controller: _fitExpiryCtrl, decoration: const InputDecoration(labelText: 'FC / Fitness Expiry (YYYY-MM-DD)')),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _savingProfile ? null : _saveProfileOnly,
            icon: const Icon(Icons.save_outlined),
            label: Text(_savingProfile ? 'Saving Profile...' : 'Save Profile Only (Keeps Approval)'),
          ),
          const SizedBox(height: 16),
          const SectionHeader(title: 'KYC & Cab Photos (Auto-Compressed)'),
          const SizedBox(height: 8),
          ...[
            ('vehicleFrontPhoto', 'Cab Front Photo (with Number Plate)'),
            ('vehicleInteriorPhoto', 'Cab Interior Photo'),
            ('licenseDocument', 'Driving License Photo'),
            ('rcDocument', 'RC Book / Smartcard Photo'),
            ('insuranceDocument', 'Insurance Policy Photo'),
          ].map((entry) {
            final key = entry.$1;
            final label = entry.$2;
            final hasFile = (_kycFiles[key] ?? '').isNotEmpty;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(
                  hasFile ? Icons.check_circle : Icons.upload_file,
                  color: hasFile ? AppTheme.success : AppTheme.primary,
                ),
                title: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                subtitle: Text(hasFile ? 'Uploaded (compressed)' : 'Tap to capture / upload'),
                trailing: const Icon(Icons.camera_alt_outlined),
                onTap: () => _pickAndCompress(key),
              ),
            );
          }),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _backgroundGpsConsent,
            title: const Text(
              'Allow Live Trip GPS Sharing',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
            subtitle: const Text(
              'Disclosure: GPS is sent only while this app is active on duty so Admin & customers can track your assigned cab.',
              style: TextStyle(fontSize: 11),
            ),
            onChanged: (v) async {
              setState(() => _backgroundGpsConsent = v);
              ref.read(driverLocationProvider.notifier).setBackgroundAllowed(v);
              try {
                await ref
                    .read(driverRepositoryProvider)
                    .updateProfile({'backgroundGpsConsent': v});
              } catch (_) {}
            },
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _kycAiConsent,
            title: const Text(
              'I consent to automated KYC & vehicle document verification (NVIDIA Vision AI) and Admin review. Aadhaar numbers are masked after storage.',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
            onChanged: (v) => setState(() => _kycAiConsent = v ?? true),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _submitting ? null : _submit,
            icon: const Icon(Icons.verified_user_outlined),
            label: Text(_submitting ? 'Submitting KYC...' : 'Submit KYC for Admin Approval'),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
          ),
        ],
      ),
    );
  }
}
