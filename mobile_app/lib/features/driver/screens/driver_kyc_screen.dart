import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/driver_repository.dart';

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
  String _category = 'sedan';
  bool _loading = true;
  bool _submitting = false;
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
        _category = (d['vehicleCategory'] ?? 'sedan').toString();
        _status = (d['status'] ?? 'pending').toString();
        _aiStatus = (d['aiVerificationStatus'] ?? 'not_run').toString();
        _reviewNotes = d['adminReviewNotes']?.toString();
        final files = d['kycFiles'];
        if (files is Map) {
          for (final k in _kycFiles.keys) {
            _kycFiles[k] = files[k]?.toString();
          }
        }
      }
    } catch (_) {}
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
          const SizedBox(height: 12),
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
