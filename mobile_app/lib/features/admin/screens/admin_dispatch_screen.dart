import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/app_theme.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/admin_repository.dart';

class AdminDispatchScreen extends ConsumerStatefulWidget {
  const AdminDispatchScreen({super.key});

  @override
  ConsumerState<AdminDispatchScreen> createState() => _AdminDispatchScreenState();
}

class _AdminDispatchScreenState extends ConsumerState<AdminDispatchScreen> {
  int _subTab = 0; // 0 = Bookings, 1 = Leads
  String _sourceFilter = 'all';
  final _searchCtrl = TextEditingController();
  bool _loading = true;
  List<Map<String, dynamic>> _bookings = [];
  List<Map<String, dynamic>> _leads = [];
  List<Map<String, dynamic>> _drivers = [];

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      final repo = ref.read(adminRepositoryProvider);
      final results = await Future.wait([
        repo.fetchBookings(source: _sourceFilter),
        repo.fetchLeads(source: _sourceFilter, search: _searchCtrl.text),
        repo.fetchDrivers(),
      ]);
      if (mounted) {
        setState(() {
          _bookings = results[0];
          _leads = results[1];
          _drivers = results[2];
        });
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _openPartnerImportSheet() async {
    final rawCtrl = TextEditingController();
    final pickupCtrl = TextEditingController();
    final dropCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final baseCtrl = TextEditingController(text: '2500');
    final bataCtrl = TextEditingController(text: '400');
    final tollCtrl = TextEditingController(text: '0');
    String source = 'makemytrip';
    String tripType = 'oneway';
    String vehicleType = 'sedan';
    bool parsing = false;
    bool saving = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Import / Add Partner Ride',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: rawCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Smart Paste MMT / Goibibo / B2B SMS',
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonalIcon(
                    onPressed: parsing
                        ? null
                        : () async {
                            setModalState(() => parsing = true);
                            final res = await ref
                                .read(adminRepositoryProvider)
                                .parsePartnerText(rawCtrl.text);
                            setModalState(() => parsing = false);
                            final p = res['parsed'];
                            if (res['success'] == true && p is Map) {
                              setModalState(() {
                                source = (p['source'] ?? source).toString();
                                refCtrl.text = (p['externalBookingRef'] ?? '').toString();
                                nameCtrl.text = (p['customerName'] ?? '').toString();
                                phoneCtrl.text = (p['customerPhone'] ?? '').toString();
                                pickupCtrl.text = (p['pickup'] ?? '').toString();
                                dropCtrl.text = (p['drop'] ?? '').toString();
                                tripType = (p['tripType'] ?? tripType).toString();
                                vehicleType = (p['vehicleType'] ?? vehicleType).toString();
                                baseCtrl.text = (p['baseFare'] ?? 0).toString();
                                bataCtrl.text = (p['driverAllowance'] ?? 0).toString();
                                tollCtrl.text = (p['tollCharges'] ?? 0).toString();
                              });
                            }
                          },
                    icon: const Icon(Icons.auto_awesome, size: 16),
                    label: Text(parsing ? 'Extracting...' : 'Extract Fields'),
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: source,
                  decoration: const InputDecoration(labelText: 'Source Platform'),
                  items: const [
                    DropdownMenuItem(value: 'makemytrip', child: Text('MakeMyTrip')),
                    DropdownMenuItem(value: 'goibibo', child: Text('Goibibo')),
                    DropdownMenuItem(value: 'savaari', child: Text('Savaari')),
                    DropdownMenuItem(value: 'cabbazar', child: Text('CabBazar')),
                    DropdownMenuItem(value: 'b2b_agent', child: Text('B2B Agent')),
                    DropdownMenuItem(value: 'phone_whatsapp', child: Text('Phone / WhatsApp')),
                  ],
                  onChanged: (v) => setModalState(() => source = v ?? 'makemytrip'),
                ),
                const SizedBox(height: 8),
                TextField(controller: refCtrl, decoration: const InputDecoration(labelText: 'Partner Ref ID')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Guest Name'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Guest Phone'))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: pickupCtrl, decoration: const InputDecoration(labelText: 'Pickup *'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: dropCtrl, decoration: const InputDecoration(labelText: 'Drop *'))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: baseCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Base (₹)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: bataCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Bata (₹)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: tollCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Toll (₹)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (pickupCtrl.text.trim().isEmpty || dropCtrl.text.trim().isEmpty) return;
                          setModalState(() => saving = true);
                          final res = await ref.read(adminRepositoryProvider).importPartnerBookings({
                            'source': source,
                            'externalBookingRef': refCtrl.text.trim(),
                            'customerName': nameCtrl.text.trim(),
                            'customerPhone': phoneCtrl.text.trim(),
                            'pickup': pickupCtrl.text.trim(),
                            'drop': dropCtrl.text.trim(),
                            'tripType': tripType,
                            'vehicleType': vehicleType,
                            'baseFare': int.tryParse(baseCtrl.text) ?? 0,
                            'driverAllowance': int.tryParse(bataCtrl.text) ?? 0,
                            'tollCharges': int.tryParse(tollCtrl.text) ?? 0,
                          });
                          setModalState(() => saving = false);
                          if (ctx.mounted && res['success'] == true) {
                            Navigator.pop(ctx);
                            _loadAll();
                          }
                        },
                  child: Text(saving ? 'Importing...' : 'Import & Dispatch Ride'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openBookingEditDialog(Map<String, dynamic> b) async {
    String status = (b['status'] ?? 'confirmed').toString();
    final driverNameCtrl = TextEditingController(text: (b['driverName'] ?? '').toString());
    final driverPhoneCtrl = TextEditingController(text: (b['driverPhone'] ?? '').toString());
    final cabCtrl = TextEditingController(text: (b['vehicleNumber'] ?? '').toString());
    final baseCtrl = TextEditingController(text: roundInr(b['baseFare']).toString());
    final bataCtrl = TextEditingController(text: roundInr(b['driverAllowance']).toString());
    final tollCtrl = TextEditingController(text: roundInr(b['tollCharges']).toString());
    final otherCtrl = TextEditingController(text: roundInr(b['otherCharges']).toString());
    final advCtrl = TextEditingController(text: roundInr(b['advancePaid']).toString());

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Dispatch ${b['bookingId']}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                if (_drivers.isNotEmpty)
                  DropdownButtonFormField<int>(
                    decoration: const InputDecoration(labelText: 'Quick Select Approved Driver'),
                    items: _drivers
                        .where((d) => d['documentsApproved'] == true)
                        .map((d) => DropdownMenuItem<int>(
                              value: d['id'] as int,
                              child: Text('${d['name']} (${d['vehicleNumber'] ?? 'No Cab'})'),
                            ))
                        .toList(),
                    onChanged: (id) {
                      final drv = _drivers.firstWhere((d) => d['id'] == id);
                      setModalState(() {
                        driverNameCtrl.text = (drv['name'] ?? '').toString();
                        driverPhoneCtrl.text = (drv['phone'] ?? '').toString();
                        cabCtrl.text = (drv['vehicleNumber'] ?? '').toString();
                        if (status == 'confirmed' || status == 'pending') {
                          status = 'driver_assigned';
                        }
                      });
                    },
                  ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: const InputDecoration(labelText: 'Trip Status'),
                  items: const [
                    DropdownMenuItem(value: 'confirmed', child: Text('Confirmed')),
                    DropdownMenuItem(value: 'driver_assigned', child: Text('Driver Assigned')),
                    DropdownMenuItem(value: 'in_progress', child: Text('In Progress')),
                    DropdownMenuItem(value: 'completed', child: Text('Completed')),
                    DropdownMenuItem(value: 'cancelled', child: Text('Cancelled')),
                  ],
                  onChanged: (v) => setModalState(() => status = v ?? status),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: driverNameCtrl, decoration: const InputDecoration(labelText: 'Driver Name'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: driverPhoneCtrl, decoration: const InputDecoration(labelText: 'Driver Phone'))),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(controller: cabCtrl, decoration: const InputDecoration(labelText: 'Cab Reg Number')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: baseCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Base (₹)'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: bataCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Bata (₹)'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: tollCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Toll (₹)'))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: otherCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Other (₹)'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: advCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Advance (₹)'))),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () async {
                    Future<Map<String, dynamic>> sendUpdate({bool force = false}) {
                      return ref.read(adminRepositoryProvider).updateBooking(b['id'] as int, {
                        'status': status,
                        'driverName': driverNameCtrl.text.trim(),
                        'driverPhone': driverPhoneCtrl.text.trim(),
                        'vehicleNumber': cabCtrl.text.trim().toUpperCase(),
                        'baseFare': int.tryParse(baseCtrl.text) ?? 0,
                        'driverAllowance': int.tryParse(bataCtrl.text) ?? 0,
                        'tollCharges': int.tryParse(tollCtrl.text) ?? 0,
                        'otherCharges': int.tryParse(otherCtrl.text) ?? 0,
                        'advancePaid': int.tryParse(advCtrl.text) ?? 0,
                        'force': force,
                      });
                    }

                    var res = await sendUpdate();
                    if (res['hasConflict'] == true && ctx.mounted) {
                      final override = await showDialog<bool>(
                        context: ctx,
                        builder: (dCtx) => AlertDialog(
                          title: const Text('Dispatch Warning'),
                          content: Text(res['conflictMessage']?.toString() ?? 'Conflict detected'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
                            FilledButton(onPressed: () => Navigator.pop(dCtx, true), child: const Text('Assign Anyway')),
                          ],
                        ),
                      );
                      if (override == true) {
                        res = await sendUpdate(force: true);
                      } else {
                        return;
                      }
                    }

                    if (ctx.mounted && res['success'] == true) {
                      Navigator.pop(ctx);
                      _loadAll();
                    }
                  },
                  child: const Text('Save Dispatch Voucher'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filteredBookings = _bookings.where((b) {
      if (q.isEmpty) return true;
      return '${b['bookingId']} ${b['customerName']} ${b['pickup']} ${b['drop']} ${b['driverName']} ${b['externalBookingRef']}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<int>(
                  segments: [
                    ButtonSegment(value: 0, label: Text('Bookings (${filteredBookings.length})')),
                    ButtonSegment(value: 1, label: Text('Leads (${_leads.length})')),
                  ],
                  selected: {_subTab},
                  onSelectionChanged: (s) => setState(() => _subTab = s.first),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: _openPartnerImportSheet,
                icon: const Icon(Icons.add_box_outlined, size: 16),
                label: const Text('Import'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _loadAll(),
                  decoration: const InputDecoration(
                    hintText: 'Search ID, guest, route, driver...',
                    prefixIcon: Icon(Icons.search, size: 18),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: _sourceFilter,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All')),
                  DropdownMenuItem(value: 'website', child: Text('Website')),
                  DropdownMenuItem(value: 'makemytrip', child: Text('MMT')),
                  DropdownMenuItem(value: 'goibibo', child: Text('Goibibo')),
                  DropdownMenuItem(value: 'savaari', child: Text('Savaari')),
                  DropdownMenuItem(value: 'b2b_agent', child: Text('B2B')),
                  DropdownMenuItem(value: 'phone_whatsapp', child: Text('Phone')),
                ],
                onChanged: (v) {
                  setState(() => _sourceFilter = v ?? 'all');
                  _loadAll();
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadAll,
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _subTab == 0
                    ? ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: filteredBookings.length,
                        itemBuilder: (ctx, i) {
                          final b = filteredBookings[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '${b['bookingId']} • ${(b['source'] ?? 'website').toString().toUpperCase()}',
                                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: AppTheme.primary),
                                      ),
                                      StatusBadge(label: (b['status'] ?? 'confirmed').toString()),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text('${b['pickup']} ➔ ${b['drop']}', style: const TextStyle(fontWeight: FontWeight.w900)),
                                  Text(
                                    '${b['customerName']} (${b['customerPhone']}) • ${b['travelDate']} ${b['preferredTime']}',
                                    style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Total ${formatInr(b['actualFare'])} (Base ${formatInr(b['baseFare'])} + Bata ${formatInr(b['driverAllowance'])}) • Balance ${formatInr(b['balanceAmount'])}',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                  ),
                                  if (b['driverName'] != null)
                                    Text(
                                      'Driver: ${b['driverName']} (${b['vehicleNumber'] ?? '-'})',
                                      style: const TextStyle(fontSize: 11, color: AppTheme.success, fontWeight: FontWeight.w700),
                                    ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: () => _openBookingEditDialog(b),
                                          child: const Text('Assign / Edit'),
                                        ),
                                      ),
                                      if (b['driverPhone'] != null &&
                                          b['driverPhone'].toString().isNotEmpty) ...[
                                        const SizedBox(width: 8),
                                        IconButton.filledTonal(
                                          onPressed: () => launchWhatsAppMessage(
                                            b['driverPhone']?.toString(),
                                            'Booking ${b['bookingId']}: ${b['pickup']} -> ${b['drop']} on ${b['travelDate']} ${b['preferredTime']}. Guest: ${b['customerName']} (${b['customerPhone']}). Balance: ${formatInr(b['balanceAmount'])}',
                                          ),
                                          icon: const Icon(Icons.share, size: 18),
                                          tooltip: 'Send Dispatch to Driver WA',
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: _leads.length,
                        itemBuilder: (ctx, i) {
                          final l = _leads[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              title: Text(
                                '${l['customerName']} • ${formatInr(l['estimatedFare'])}',
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                              ),
                              subtitle: Text(
                                '${l['pickup']} ➔ ${l['drop']}\n${l['travelDate']} • ${(l['source'] ?? 'website').toString().toUpperCase()}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              isThreeLine: true,
                              trailing: l['status'] != 'converted'
                                  ? FilledButton(
                                      onPressed: () async {
                                        await ref
                                            .read(adminRepositoryProvider)
                                            .convertLead(l['id'] as int);
                                        _loadAll();
                                      },
                                      child: const Text('Confirm'),
                                    )
                                  : StatusBadge(label: (l['status'] ?? '').toString()),
                            ),
                          );
                        },
                      ),
          ),
        ),
      ],
    );
  }
}
