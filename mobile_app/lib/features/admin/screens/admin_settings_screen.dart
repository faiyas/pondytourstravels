import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/api_config.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/admin_repository.dart';

class AdminSettingsScreen extends ConsumerStatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  ConsumerState<AdminSettingsScreen> createState() =>
      _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends ConsumerState<AdminSettingsScreen> {
  final _apiKeyCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _waCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _custSearchCtrl = TextEditingController();

  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _activityLogs = [];
  bool _loading = true;
  bool _savingSettings = false;
  bool _loadingCustomers = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    _phoneCtrl.dispose();
    _waCtrl.dispose();
    _addressCtrl.dispose();
    _custSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      final repo = ref.read(adminRepositoryProvider);
      final results = await Future.wait([
        repo.fetchStats(),
        repo.fetchSettings(),
        repo.fetchCustomers(),
        repo.fetchActivityLogs(),
      ]);
      if (!mounted) return;
      final stats = results[0] as Map<String, dynamic>;
      final settingsRes = results[1] as Map<String, dynamic>;
      final customers = results[2] as List<Map<String, dynamic>>;
      final logs = results[3] as List<Map<String, dynamic>>;

      final s = settingsRes['settings'] is Map
          ? Map<String, dynamic>.from(settingsRes['settings'] as Map)
          : settingsRes;

      _stats = stats;
      _customers = customers;
      _activityLogs = logs;
      _apiKeyCtrl.text = (s['nvidiaApiKey'] ?? '').toString();
      _modelCtrl.text = (s['nvidiaVisionModel'] ?? '').toString();
      _phoneCtrl.text = (s['contactPhone'] ?? '').toString();
      _waCtrl.text = (s['contactWhatsapp'] ?? '').toString();
      _addressCtrl.text = (s['officeAddress'] ?? '').toString();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to load settings & customer list from server.'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _searchCustomers() async {
    setState(() => _loadingCustomers = true);
    try {
      final rows = await ref
          .read(adminRepositoryProvider)
          .fetchCustomers(search: _custSearchCtrl.text);
      if (mounted) setState(() => _customers = rows);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Customer search failed — check server connection.'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    }
    if (mounted) setState(() => _loadingCustomers = false);
  }

  Future<void> _saveSettings() async {
    setState(() => _savingSettings = true);
    try {
      await ref.read(adminRepositoryProvider).updateSettings({
        'nvidiaApiKey': _apiKeyCtrl.text.trim(),
        'nvidiaVisionModel': _modelCtrl.text.trim(),
        'contactPhone': _phoneCtrl.text.trim(),
        'contactWhatsapp': _waCtrl.text.trim(),
        'officeAddress': _addressCtrl.text.trim(),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('AI & Portal settings saved!'),
          backgroundColor: AppTheme.success,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save: $e'), backgroundColor: AppTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _savingSettings = false);
    }
  }

  Future<void> _resetCustomerPasswordDialog(Map<String, dynamic> cust) async {
    final pwCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Reset Password • ${cust['name']}',
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Mobile: ${cust['phone']}',
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: pwCtrl,
              decoration: const InputDecoration(
                labelText: 'New Temporary Password (min 4 chars)',
                prefixIcon: Icon(Icons.lock_reset),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Update Password'),
          ),
        ],
      ),
    );
    final newPw = pwCtrl.text.trim();
    pwCtrl.dispose();
    if (confirm != true || !mounted) return;
    if (newPw.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password must be at least 4 characters'),
          backgroundColor: AppTheme.danger,
        ),
      );
      return;
    }

    try {
      final res = await ref
          .read(adminRepositoryProvider)
          .resetCustomerPassword(cust['id'] as int, newPw);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['message']?.toString() ?? 'Password updated!'),
          backgroundColor: AppTheme.success,
        ),
      );
    } catch (e) {
      var msg = 'Reset failed: $e';
      if (e is DioException && e.response?.data is Map) {
        final err = (e.response!.data as Map)['error'];
        if (err != null) msg = err.toString();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: AppTheme.danger),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const SectionHeader(title: 'Live Operations Overview'),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.15,
            children: [
              _statTile(
                "Today's Leads",
                '${_stats['todayLeads'] ?? 0}',
                'Total: ${_stats['totalLeads'] ?? 0}',
                AppTheme.primary,
              ),
              _statTile(
                'Pending Dispatch',
                '${_stats['pendingBookings'] ?? 0}',
                'Needs driver / confirm',
                AppTheme.accent,
              ),
              _statTile(
                'Active Trips',
                '${_stats['activeTrips'] ?? 0}',
                'Confirmed & Live',
                const Color(0xFF0284C7),
              ),
              _statTile(
                'Completed Trips',
                '${_stats['completedTrips'] ?? 0}',
                'Conv: ${_stats['conversionRate'] ?? 0}%',
                AppTheme.success,
              ),
            ],
          ),
          const SizedBox(height: 16),
          const SectionHeader(title: 'Customer Accounts & Support Reset'),
          const SizedBox(height: 6),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Customers contact ${ApiConfig.primarySupportPhone} or ${ApiConfig.dispatchSupportPhone} when requesting a password reset.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _custSearchCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Search name, mobile or email',
                            isDense: true,
                          ),
                          onSubmitted: (_) => _searchCustomers(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _loadingCustomers ? null : _searchCustomers,
                        child: Text(_loadingCustomers ? '...' : 'Search'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_customers.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No registered customers found matching search.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                    )
                  else
                    ..._customers.take(25).map((c) => Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      (c['name'] ?? '').toString(),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800, fontSize: 13),
                                    ),
                                    Text(
                                      '${c['phone']}${(c['email'] ?? '').toString().isNotEmpty ? ' • ${c['email']}' : ''}',
                                      style: const TextStyle(
                                          fontSize: 11, color: Color(0xFF475569)),
                                    ),
                                  ],
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _resetCustomerPasswordDialog(c),
                                icon: const Icon(Icons.lock_reset, size: 16),
                                label: const Text('Reset PW',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                        )),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const SectionHeader(title: 'AI KYC & Portal Contact Settings'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _apiKeyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'NVIDIA Free AI API Key (nvapi-...)',
                      prefixIcon: Icon(Icons.vpn_key_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _modelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'NVIDIA Vision Model ID',
                      prefixIcon: Icon(Icons.auto_awesome_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _phoneCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Primary Portal Support Phone',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _waCtrl,
                    decoration: const InputDecoration(
                      labelText: 'WhatsApp Support Digits (91...)',
                      prefixIcon: Icon(Icons.chat_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _addressCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Office Address',
                      prefixIcon: Icon(Icons.location_on_outlined),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _savingSettings ? null : _saveSettings,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(_savingSettings ? 'Saving...' : 'Save AI & Portal Settings'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const SectionHeader(title: 'Admin Activity Audit Log'),
          const SizedBox(height: 8),
          if (_activityLogs.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'No recent admin audit events recorded yet.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ),
            )
          else
            ..._activityLogs.take(25).map((log) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.verified_user_outlined, color: AppTheme.primary),
                    title: Text(
                      (log['action'] ?? '').toString(),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      '${log['actor'] ?? 'Admin'} • ${log['details'] ?? ''}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                )),
        ],
      ),
    );
  }

  Widget _statTile(String title, String value, String sub, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            Text(
              sub,
              style: const TextStyle(fontSize: 10, color: Color(0xFF475569)),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
