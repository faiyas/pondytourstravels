import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/admin_repository.dart';

class AdminFleetScreen extends ConsumerStatefulWidget {
  const AdminFleetScreen({super.key});

  @override
  ConsumerState<AdminFleetScreen> createState() => _AdminFleetScreenState();
}

class _AdminFleetScreenState extends ConsumerState<AdminFleetScreen> {
  int _subTab = 0; // 0 = Drivers KYC, 1 = Vehicles & Expiry, 2 = Pricing Matrix
  bool _loading = true;
  bool _savingPricing = false;
  List<Map<String, dynamic>> _drivers = [];
  List<Map<String, dynamic>> _vehicles = [];
  Map<String, dynamic> _expirySummary = {};
  List<Map<String, dynamic>> _pricing = [];

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      final repo = ref.read(adminRepositoryProvider);
      final drv = await repo.fetchDrivers();
      final vehData = await repo.fetchVehiclesData();
      final pricing = await repo.fetchPricing();
      if (mounted) {
        setState(() {
          _drivers = drv;
          final rawV = vehData['vehicles'];
          _vehicles = rawV is List
              ? rawV.map((e) => Map<String, dynamic>.from(e as Map)).toList()
              : [];
          _expirySummary = Map<String, dynamic>.from(vehData['expirySummary'] ?? {});
          _pricing = pricing;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Server error loading fleet & pricing data.'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  void _openDriverKycSheet(Map<String, dynamic> d) {
    final notesCtrl = TextEditingController(text: (d['adminReviewNotes'] ?? '').toString());
    Map<String, dynamic> kycFiles = Map<String, dynamic>.from(d['kycFiles'] ?? {});
    bool runningAi = false;
    bool docsInit = false;
    bool loadingDocs = kycFiles.isEmpty;
    final rawAlerts = d['alerts'];
    final alerts = rawAlerts is List
        ? rawAlerts.map((e) => Map<String, dynamic>.from(e as Map)).toList()
        : <Map<String, dynamic>>[];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (!docsInit) {
            docsInit = true;
            if (loadingDocs && d['id'] is int) {
              ref.read(adminRepositoryProvider).fetchDriverKycDocs(d['id'] as int).then((res) {
                if (!ctx.mounted) return;
                setModalState(() {
                  loadingDocs = false;
                  if (res['kycFiles'] is Map) {
                    kycFiles = Map<String, dynamic>.from(res['kycFiles'] as Map);
                  }
                });
              }).catchError((_) {
                if (ctx.mounted) setModalState(() => loadingDocs = false);
              });
            } else {
              loadingDocs = false;
            }
          }
          return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${d['name']} • ${d['vehicleNumber'] ?? 'No Cab'}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                Text(
                  'DL: ${d['licenseNumber'] ?? '-'} • AI: ${(d['aiVerificationStatus'] ?? 'not_run').toString().toUpperCase()}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                ),
                if (alerts.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: d['complianceStatus'] == 'expired'
                          ? const Color(0xFFFEE2E2)
                          : const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: alerts
                          .map((a) => Text(
                                '⚠ ${a['message'] ?? '${a['label']} (${a['expiry']})'}',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                              ))
                          .toList(),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                if (loadingDocs)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kycFiles.entries.where((e) => e.value != null).map((e) {
                    final raw = e.value.toString();
                    final commaIdx = raw.indexOf(',');
                    if (commaIdx == -1) return const SizedBox.shrink();
                    try {
                      final bytes = base64Decode(raw.substring(commaIdx + 1));
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.memory(
                              bytes,
                              width: 92,
                              height: 70,
                              cacheWidth: 280,
                              fit: BoxFit.cover,
                            ),
                          ),
                          Text(e.key, style: const TextStyle(fontSize: 9)),
                        ],
                      );
                    } catch (_) {
                      return const SizedBox.shrink();
                    }
                  }).toList(),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: runningAi
                      ? null
                      : () async {
                          setModalState(() => runningAi = true);
                          await ref.read(adminRepositoryProvider).runDriverAiVerify(d['id'] as int);
                          setModalState(() => runningAi = false);
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            _loadAll();
                          }
                        },
                  icon: const Icon(Icons.auto_awesome, size: 16),
                  label: Text(runningAi ? 'Running NVIDIA AI...' : 'Run NVIDIA AI Verify'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'Admin Review Notes'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: AppTheme.danger),
                        onPressed: () async {
                          await ref.read(adminRepositoryProvider).updateDriver(d['id'] as int, {
                            'documentsApproved': false,
                            'status': 'rejected',
                            'adminReviewNotes': notesCtrl.text.trim(),
                          });
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            _loadAll();
                          }
                        },
                        child: const Text('Reject'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: AppTheme.success),
                        onPressed: () async {
                          await ref.read(adminRepositoryProvider).updateDriver(d['id'] as int, {
                            'documentsApproved': true,
                            'status': 'active',
                            'adminReviewNotes': notesCtrl.text.trim(),
                          });
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            _loadAll();
                          }
                        },
                        child: const Text('Approve'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _openDriverCrudDialog(existing: d);
                        },
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit / Password'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: AppTheme.danger),
                        onPressed: () async {
                          final confirm = await showDialog<bool>(
                            context: ctx,
                            builder: (dCtx) => AlertDialog(
                              title: Text('Delete ${d['name']}?'),
                              content: const Text('This removes the driver permanently.'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
                                FilledButton(
                                  style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
                                  onPressed: () => Navigator.pop(dCtx, true),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );
                          if (confirm == true) {
                            await ref.read(adminRepositoryProvider).deleteDriver(d['id'] as int);
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              _loadAll();
                            }
                          }
                        },
                        icon: const Icon(Icons.delete_outline, size: 16),
                        label: const Text('Delete'),
                      ),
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

  Future<void> _openDriverCrudDialog({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: (existing?['name'] ?? '').toString());
    final phoneCtrl = TextEditingController(text: (existing?['phone'] ?? '').toString());
    final pwdCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    final dlCtrl = TextEditingController(text: (existing?['licenseNumber'] ?? '').toString());
    final modelCtrl = TextEditingController(text: (existing?['vehicleModel'] ?? '').toString());
    final regCtrl = TextEditingController(text: (existing?['vehicleNumber'] ?? '').toString());
    String status = (existing?['status'] ?? 'active').toString();
    bool docsApproved = existing?['documentsApproved'] ?? true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(isEdit ? 'Edit Driver & Password' : 'Register New Driver'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Driver Name *')),
                const SizedBox(height: 8),
                TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile Number *')),
                const SizedBox(height: 8),
                TextField(
                  controller: pwdCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: isEdit ? 'New Password (optional)' : 'Password (min 6 chars)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: pinCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '4-Digit Security PIN (optional)'),
                ),
                const SizedBox(height: 8),
                TextField(controller: dlCtrl, decoration: const InputDecoration(labelText: 'Driving License No')),
                const SizedBox(height: 8),
                TextField(controller: modelCtrl, decoration: const InputDecoration(labelText: 'Vehicle Model')),
                const SizedBox(height: 8),
                TextField(controller: regCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Vehicle Reg No')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: const InputDecoration(labelText: 'Account Status'),
                  items: const [
                    DropdownMenuItem(value: 'active', child: Text('Active')),
                    DropdownMenuItem(value: 'on_duty', child: Text('On Duty')),
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(value: 'suspended', child: Text('Suspended')),
                    DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                  ],
                  onChanged: (v) => setS(() => status = v ?? status),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: docsApproved,
                  title: const Text('Documents Approved', style: TextStyle(fontSize: 12)),
                  onChanged: (v) => setS(() => docsApproved = v ?? true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(isEdit ? 'Save Changes' : 'Register')),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final payload = {
      'name': nameCtrl.text.trim(),
      'phone': phoneCtrl.text.trim(),
      'licenseNumber': dlCtrl.text.trim().toUpperCase(),
      'vehicleModel': modelCtrl.text.trim(),
      'vehicleNumber': regCtrl.text.trim().toUpperCase(),
      'status': status,
      'documentsApproved': docsApproved,
      if (pwdCtrl.text.trim().isNotEmpty) 'newPassword': pwdCtrl.text.trim(),
      if (pinCtrl.text.trim().isNotEmpty) 'recoveryPin': pinCtrl.text.trim(),
    };

    final res = isEdit
        ? await ref.read(adminRepositoryProvider).updateDriver(existing['id'] as int, payload)
        : await ref.read(adminRepositoryProvider).createDriver(payload);
    if (!mounted) return;
    if (res['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isEdit ? 'Driver updated!' : 'Driver registered!'),
          backgroundColor: AppTheme.success,
        ),
      );
      _loadAll();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['error']?.toString() ?? 'Failed'),
          backgroundColor: AppTheme.danger,
        ),
      );
    }
  }

  Future<void> _openEditVehicleDialog([Map<String, dynamic>? v]) async {
    final isEdit = v != null;
    String category = (v?['category'] ?? 'sedan').toString();
    if (!['sedan', 'muv', 'innova', 'crysta'].contains(category)) {
      category = 'sedan';
    }
    String status = (v?['status'] ?? 'active').toString();
    if (!['active', 'maintenance', 'inactive'].contains(status)) {
      status = 'active';
    }
    int? driverId = v?['assignedDriverId'] is int
        ? v!['assignedDriverId'] as int
        : int.tryParse((v?['assignedDriverId'] ?? '').toString());
    if (driverId != null && !_drivers.any((d) => d['id'] == driverId)) {
      driverId = null;
    }

    final modelCtrl = TextEditingController(text: (v?['modelName'] ?? '').toString());
    final regCtrl = TextEditingController(text: (v?['registrationNumber'] ?? '').toString());
    final insCtrl = TextEditingController(text: (v?['insuranceExpiry'] ?? '').toString());
    final fcCtrl = TextEditingController(text: (v?['fitnessExpiry'] ?? '').toString());
    final rcCtrl = TextEditingController(text: (v?['rcExpiry'] ?? '').toString());
    final permitCtrl = TextEditingController(text: (v?['permitExpiry'] ?? '').toString());
    final pucCtrl = TextEditingController(text: (v?['pucExpiry'] ?? '').toString());

    final ok = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(isEdit ? 'Edit ${v['registrationNumber']}' : 'Add Fleet Vehicle'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Vehicle Category'),
                  items: const [
                    DropdownMenuItem(value: 'sedan', child: Text('Sedan')),
                    DropdownMenuItem(value: 'muv', child: Text('MUV / SUV')),
                    DropdownMenuItem(value: 'innova', child: Text('Innova 6+1')),
                    DropdownMenuItem(value: 'crysta', child: Text('Innova Crysta Luxury')),
                  ],
                  onChanged: (val) => setS(() => category = val ?? 'sedan'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: modelCtrl,
                  decoration: const InputDecoration(labelText: 'Model Name *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: regCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Registration Number *'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: const InputDecoration(labelText: 'Vehicle Status'),
                  items: const [
                    DropdownMenuItem(value: 'active', child: Text('Active')),
                    DropdownMenuItem(value: 'maintenance', child: Text('Maintenance')),
                    DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
                  ],
                  onChanged: (val) => setS(() => status = val ?? 'active'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int?>(
                  initialValue: driverId,
                  decoration: const InputDecoration(labelText: 'Assigned Driver'),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('Unassigned')),
                    ..._drivers.map((d) => DropdownMenuItem<int?>(
                          value: d['id'] as int,
                          child: Text(
                            '${d['name']} (${d['phone']})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        )),
                  ],
                  onChanged: (val) => setS(() => driverId = val),
                ),
                const SizedBox(height: 8),
                TextField(controller: insCtrl, decoration: const InputDecoration(labelText: 'Insurance Expiry (YYYY-MM-DD)')),
                const SizedBox(height: 8),
                TextField(controller: fcCtrl, decoration: const InputDecoration(labelText: 'Fitness (FC) Expiry (YYYY-MM-DD)')),
                const SizedBox(height: 8),
                TextField(controller: rcCtrl, decoration: const InputDecoration(labelText: 'RC Expiry (YYYY-MM-DD)')),
                const SizedBox(height: 8),
                TextField(controller: permitCtrl, decoration: const InputDecoration(labelText: 'Permit Expiry (YYYY-MM-DD)')),
                const SizedBox(height: 8),
                TextField(controller: pucCtrl, decoration: const InputDecoration(labelText: 'PUC Expiry (YYYY-MM-DD)')),
              ],
            ),
          ),
          actions: [
            if (isEdit)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'delete'),
                style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
                child: const Text('Delete'),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx, 'cancel'), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Save')),
          ],
        ),
      ),
    );

    final payload = {
      'category': category,
      'modelName': modelCtrl.text.trim(),
      'registrationNumber': regCtrl.text.trim().toUpperCase(),
      'status': status,
      'assignedDriverId': driverId,
      'insuranceExpiry': insCtrl.text.trim().isEmpty ? null : insCtrl.text.trim(),
      'fitnessExpiry': fcCtrl.text.trim().isEmpty ? null : fcCtrl.text.trim(),
      'rcExpiry': rcCtrl.text.trim().isEmpty ? null : rcCtrl.text.trim(),
      'permitExpiry': permitCtrl.text.trim().isEmpty ? null : permitCtrl.text.trim(),
      'pucExpiry': pucCtrl.text.trim().isEmpty ? null : pucCtrl.text.trim(),
    };
    modelCtrl.dispose();
    regCtrl.dispose();
    insCtrl.dispose();
    fcCtrl.dispose();
    rcCtrl.dispose();
    permitCtrl.dispose();
    pucCtrl.dispose();

    if (ok == 'delete' && isEdit) {
      await ref.read(adminRepositoryProvider).deleteVehicle(v['id'] as int);
      _loadAll();
    } else if (ok == 'save') {
      if (isEdit) {
        await ref.read(adminRepositoryProvider).updateVehicle(v['id'] as int, payload);
      } else {
        await ref.read(adminRepositoryProvider).createVehicle(payload);
      }
      _loadAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final expiredCount = _expirySummary['expiredCount'] ?? 0;
    final soonCount = _expirySummary['expiringSoonCount'] ?? 0;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Drivers')),
              ButtonSegment(value: 1, label: Text('Vehicles')),
              ButtonSegment(value: 2, label: Text('Pricing (₹)')),
            ],
            selected: {_subTab},
            onSelectionChanged: (s) => setState(() => _subTab = s.first),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadAll,
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _subTab == 0
                    ? ListView(
                        padding: const EdgeInsets.all(12),
                        children: [
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.icon(
                              onPressed: () => _openDriverCrudDialog(),
                              icon: const Icon(Icons.person_add_alt_1, size: 16),
                              label: const Text('Register Driver'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          ..._drivers.map((d) => Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                child: ListTile(
                                  title: Text(
                                    '${d['name']} (${d['vehicleNumber'] ?? 'No Cab'})',
                                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                                  ),
                                  subtitle: Text(
                                    '${d['phone']} • Trips: ${d['totalTrips'] ?? 0} • AI: ${d['aiVerificationStatus'] ?? 'not_run'}${d['complianceStatus'] != null && d['complianceStatus'] != 'ok' ? ' • ⚠ ${d['complianceStatus']}' : ''}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  trailing: StatusBadge(label: (d['status'] ?? 'pending').toString()),
                                  onTap: () => _openDriverKycSheet(d),
                                ),
                              )),
                        ],
                      )
                    : _subTab == 1
                        ? ListView(
                            padding: const EdgeInsets.all(12),
                            children: [
                              Align(
                                alignment: Alignment.centerRight,
                                child: FilledButton.icon(
                                  onPressed: () => _openEditVehicleDialog(),
                                  icon: const Icon(Icons.add_circle_outline, size: 16),
                                  label: const Text('Add Vehicle'),
                                ),
                              ),
                              const SizedBox(height: 8),
                              if ((expiredCount as num) > 0 || (soonCount as num) > 0)
                                Card(
                                  color: const Color(0xFFFEF2F2),
                                  margin: const EdgeInsets.only(bottom: 10),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      'Compliance Alert: $expiredCount expired, $soonCount expiring within 30 days.',
                                      style: const TextStyle(
                                        color: AppTheme.danger,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                              ..._vehicles.map((v) => Card(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    child: ListTile(
                                      title: Text(
                                        '${v['modelName']} (${v['registrationNumber']})',
                                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                                      ),
                                      subtitle: Text(
                                        '${v['complianceSummary'] ?? ''}\nIns: ${v['insuranceExpiry'] ?? '-'} • FC: ${v['fitnessExpiry'] ?? '-'} • RC: ${v['rcExpiry'] ?? '-'}',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      isThreeLine: true,
                                      trailing: StatusBadge(
                                        label: (v['complianceStatus'] ?? 'unknown').toString(),
                                      ),
                                      onTap: () => _openEditVehicleDialog(v),
                                    ),
                                  )),
                            ],
                          )
                        : ListView(
                            padding: const EdgeInsets.all(12),
                            children: [
                              ..._pricing.asMap().entries.map((entry) {
                                final idx = entry.key;
                                final p = entry.value;
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                (p['name'] ?? '').toString(),
                                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                                              ),
                                            ),
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Text('Active', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                                Switch(
                                                  value: p['isActive'] != false,
                                                  onChanged: (val) => setState(() => _pricing[idx]['isActive'] = val),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            _numField('One-Way ₹/km', p['onewayRate'], (v) => _pricing[idx]['onewayRate'] = v),
                                            const SizedBox(width: 8),
                                            _numField('Round ₹/km', p['roundtripRate'], (v) => _pricing[idx]['roundtripRate'] = v),
                                            const SizedBox(width: 8),
                                            _numField('Bata ₹', p['driverAllowance'], (v) => _pricing[idx]['driverAllowance'] = v),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            _numField('Min 1Way km', p['minOnewayKm'], (v) => _pricing[idx]['minOnewayKm'] = v.round()),
                                            const SizedBox(width: 8),
                                            _numField('Min Rnd km', p['minRoundtripKm'], (v) => _pricing[idx]['minRoundtripKm'] = v.round()),
                                            const SizedBox(width: 8),
                                            _numField('400km+ Bata', p['over400Allowance'], (v) => _pricing[idx]['over400Allowance'] = v),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            _numField('Default Toll', p['defaultToll'], (v) => _pricing[idx]['defaultToll'] = v),
                                            const SizedBox(width: 8),
                                            _numField('Parking ₹', p['defaultParking'], (v) => _pricing[idx]['defaultParking'] = v),
                                            const SizedBox(width: 8),
                                            _numField('Permit ₹', p['defaultPermit'], (v) => _pricing[idx]['defaultPermit'] = v),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            _numField('Hill ₹', p['hillStationSurcharge'], (v) => _pricing[idx]['hillStationSurcharge'] = v),
                                            const SizedBox(width: 8),
                                            _numField('Waiting ₹/hr', p['waitingChargePerHour'], (v) => _pricing[idx]['waitingChargePerHour'] = v),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                              FilledButton.icon(
                                onPressed: _savingPricing
                                    ? null
                                    : () async {
                                        setState(() => _savingPricing = true);
                                        final messenger = ScaffoldMessenger.of(context);
                                        final res = await ref.read(adminRepositoryProvider).savePricing(_pricing);
                                        if (!mounted) return;
                                        setState(() => _savingPricing = false);
                                        if (res['success'] == true) {
                                          messenger.showSnackBar(
                                            const SnackBar(
                                              content: Text('Pricing updated live!'),
                                              backgroundColor: AppTheme.success,
                                            ),
                                          );
                                        }
                                      },
                                icon: const Icon(Icons.save),
                                label: Text(_savingPricing ? 'Saving...' : 'Save Live Pricing Matrix'),
                              ),
                            ],
                          ),
          ),
        ),
      ],
    );
  }

  Widget _numField(String label, dynamic initialVal, void Function(double) onChanged) {
    return Expanded(
      child: TextFormField(
        initialValue: (initialVal ?? 0).toString(),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label, isDense: true),
        onChanged: (txt) => onChanged(double.tryParse(txt) ?? 0),
      ),
    );
  }
}
