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
  bool _maskPii = false;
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
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to load reports from server.'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    }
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
    } else if (preset == 'week') {
      s = fmt(now.subtract(const Duration(days: 6)));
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

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (range == null) return;
    setState(() {
      _preset = 'custom';
      _startDate = range.start.toIso8601String().substring(0, 10);
      _endDate = range.end.toIso8601String().substring(0, 10);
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
    final sourcesRaw = _data['sourceBreakdown'];
    final sources = sourcesRaw is List
        ? sourcesRaw.map((e) => Map<String, dynamic>.from(e as Map)).toList()
        : <Map<String, dynamic>>[];
    final routesRaw = _data['topRoutes'];
    final routes = routesRaw is List
        ? routesRaw.map((e) => Map<String, dynamic>.from(e as Map)).toList()
        : <Map<String, dynamic>>[];
    final fleetDist = Map<String, dynamic>.from(_data['vehicleDistribution'] ?? {});
    final trendsRaw = _data['dailyTrends'];
    final dailyTrends = trendsRaw is List
        ? trendsRaw.map((e) => Map<String, dynamic>.from(e as Map)).toList()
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
                    ChoiceChip(label: const Text('This Week'), selected: _preset == 'week', onSelected: (_) => _applyPreset('week')),
                    ChoiceChip(label: const Text('This Month'), selected: _preset == 'month', onSelected: (_) => _applyPreset('month')),
                    ActionChip(
                      avatar: const Icon(Icons.date_range, size: 15),
                      label: Text(_preset == 'custom' ? '$_startDate..$_endDate' : 'Custom'),
                      onPressed: _pickCustomRange,
                    ),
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
                const SizedBox(height: 6),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _maskPii,
                  title: const Text(
                    'Mask Customer PII (Phone/Name) in CSV Exports',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  onChanged: (v) => setState(() => _maskPii = v ?? false),
                ),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => ref.read(adminRepositoryProvider).exportAndShareCsv(
                              type: 'bookings',
                              startDate: _startDate,
                              endDate: _endDate,
                              source: _source,
                              maskPii: _maskPii,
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
                              maskPii: _maskPii,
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
                              'Driver Expense Total: ${formatInr(d['driverExpenseTotal'])} • Balance Due: ${formatInr(d['balanceAmount'])} • Util: ${d['utilizationRate'] ?? 0}%',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                            ),
                          ],
                        ),
                      ),
                    )),
                if (sources.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const SectionHeader(title: 'Booking Source Breakdown'),
                  const SizedBox(height: 6),
                  ...sources.map((s) => Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          title: Text((s['source'] ?? '').toString().toUpperCase(),
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                          subtitle: Text('${s['count'] ?? 0} bookings', style: const TextStyle(fontSize: 11)),
                          trailing: Text(
                            formatInr(s['revenue']),
                            style: const TextStyle(fontWeight: FontWeight.w900, color: AppTheme.primary),
                          ),
                        ),
                      )),
                ],
                if (routes.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const SectionHeader(title: 'Top Route Demand'),
                  const SizedBox(height: 6),
                  ...routes.map((r) => Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          title: Text((r['route'] ?? '').toString(),
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                          trailing: Text('${r['count'] ?? 0} leads',
                              style: const TextStyle(fontWeight: FontWeight.w900, color: AppTheme.success)),
                        ),
                      )),
                ],
                if (fleetDist.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const SectionHeader(title: 'Fleet Category Demand'),
                  const SizedBox(height: 6),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: fleetDist.entries
                            .map((e) => Chip(
                                  label: Text('${e.key.toUpperCase()}: ${e.value}',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                                ))
                            .toList(),
                      ),
                    ),
                  ),
                ],
                if (dailyTrends.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const SectionHeader(title: 'Daily Booking & Revenue Trend'),
                  const SizedBox(height: 6),
                  ...dailyTrends.map((t) => Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          title: Text((t['date'] ?? '').toString(),
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                          subtitle: Text(
                            '${t['bookings'] ?? 0} bookings • ${t['completed'] ?? 0} completed',
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: Text(
                            formatInr(t['revenue']),
                            style: const TextStyle(fontWeight: FontWeight.w900, color: AppTheme.primary),
                          ),
                        ),
                      )),
                ],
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
