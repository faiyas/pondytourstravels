import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/admin_repository.dart';

class AdminReportsScreen extends ConsumerStatefulWidget {
  const AdminReportsScreen({super.key});

  @override
  ConsumerState<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends ConsumerState<AdminReportsScreen> {
  bool _loading = true;
  String _preset = 'all';
  String _startDate = '';
  String _endDate = '';
  String _source = 'all';
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ref.read(adminRepositoryProvider).fetchReports(
            startDate: _startDate,
            endDate: _endDate,
            source: _source,
          );
      if (mounted) setState(() => _data = res);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  void _applyPreset(String preset) {
    final now = DateTime.now();
    String fmt(DateTime d) => d.toIso8601String().substring(0, 10);
    String s = '';
    String e = '';
    if (preset == 'today') {
      s = fmt(now);
      e = fmt(now);
    } else if (preset == 'month') {
      s = '${now.year}-${now.month.toString().padLeft(2, '0')}-01';
      e = fmt(now);
    }
    setState(() {
      _preset = preset;
      _startDate = s;
      _endDate = e;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final totals = Map<String, dynamic>.from(_data['financialTotals'] ?? {});
    final ledgerRaw = _data['driverLedger'];
    final ledger = ledgerRaw is List
        ? ledgerRaw.map((e) => Map<String, dynamic>.from(e as Map)).toList()
        : <Map<String, dynamic>>[];

    return RefreshIndicator(
      onRefresh: _load,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(label: const Text('All Time'), selected: _preset == 'all', onSelected: (_) => _applyPreset('all')),
                    ChoiceChip(label: const Text('Today'), selected: _preset == 'today', onSelected: (_) => _applyPreset('today')),
                    ChoiceChip(label: const Text('This Month'), selected: _preset == 'month', onSelected: (_) => _applyPreset('month')),
                    DropdownButton<String>(
                      value: _source,
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('All Sources')),
                        DropdownMenuItem(value: 'website', child: Text('Website')),
                        DropdownMenuItem(value: 'makemytrip', child: Text('MakeMyTrip')),
                        DropdownMenuItem(value: 'goibibo', child: Text('Goibibo')),
                        DropdownMenuItem(value: 'savaari', child: Text('Savaari')),
                        DropdownMenuItem(value: 'b2b_agent', child: Text('B2B')),
                      ],
                      onChanged: (v) {
                        setState(() => _source = v ?? 'all');
                        _load();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => ref.read(adminRepositoryProvider).exportAndShareCsv(
                              type: 'bookings',
                              startDate: _startDate,
                              endDate: _endDate,
                              source: _source,
                            ),
                        icon: const Icon(Icons.download, size: 16),
                        label: const Text('Bookings CSV'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => ref.read(adminRepositoryProvider).exportAndShareCsv(
                              type: 'drivers',
                              startDate: _startDate,
                              endDate: _endDate,
                              source: _source,
                            ),
                        icon: const Icon(Icons.account_balance_wallet_outlined, size: 16),
                        label: const Text('Driver CSV'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.8,
                  children: [
                    _kpi('Gross Revenue', formatInr(_data['totalRevenue']), AppTheme.primary),
                    _kpi('Completed Trips', '${_data['completedTrips'] ?? 0} / ${_data['totalBookings'] ?? 0}', AppTheme.success),
                    _kpi('Bata + Toll + Other', formatInr(roundInr(totals['driverAllowance']) + roundInr(totals['tollCharges']) + roundInr(totals['otherCharges'])), const Color(0xFF4F46E5)),
                    _kpi('Balance Due', formatInr(totals['balanceAmount']), AppTheme.accent),
                  ],
                ),
                const SizedBox(height: 16),
                const SectionHeader(title: 'Driver Settlement Ledger'),
                const SizedBox(height: 8),
                ...ledger.map((d) => Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${d['name']} (${d['trips'] ?? 0} trips)',
                                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                                ),
                                Text(
                                  formatInr(d['revenue']),
                                  style: const TextStyle(fontWeight: FontWeight.w900, color: AppTheme.primary),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Base ${formatInr(d['baseFare'])} • Bata ${formatInr(d['driverAllowance'])} • Toll ${formatInr(d['tollCharges'])} • Other ${formatInr(d['otherCharges'])}',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                            ),
                            Text(
                              'Driver Expense Total: ${formatInr(d['driverExpenseTotal'])} • Balance Due: ${formatInr(d['balanceAmount'])}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                            ),
                          ],
                        ),
                      ),
                    )),
              ],
            ),
    );
  }

  Widget _kpi(String title, String value, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF64748B))),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color)),
          ],
        ),
      ),
    );
  }
}
