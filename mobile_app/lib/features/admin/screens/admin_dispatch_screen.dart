import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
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
  String _travelDateFilter = '';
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
        repo.fetchBookings(source: _sourceFilter, travelDate: _travelDateFilter),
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
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Server connection error loading dispatch data.'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  List<Map<String, dynamic>> _parseCsvRides(String rawCsv) {
    final lines = const LineSplitter()
        .convert(rawCsv)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) return [];
    final headers = lines.first
        .split(',')
        .map((h) => h.trim().replaceAll('"', '').toLowerCase())
        .toList();
    final rides = <Map<String, dynamic>>[];
    for (var i = 1; i < lines.length; i++) {
      final cols = lines[i].split(',').map((c) => c.trim().replaceAll('"', '')).toList();
      final rowMap = <String, String>{};
      for (var c = 0; c < headers.length && c < cols.length; c++) {
        rowMap[headers[c]] = cols[c];
      }
      final pickup = rowMap['pickup'] ?? rowMap['from'] ?? (cols.isNotEmpty ? cols[0] : '');
      final drop = rowMap['drop'] ?? rowMap['to'] ?? (cols.length > 1 ? cols[1] : '');
      if (pickup.isEmpty || drop.isEmpty) continue;
      rides.add({
        'source': rowMap['source'] ?? 'b2b_agent',
        'externalBookingRef': rowMap['externalbookingref'] ?? rowMap['ref'] ?? '',
        'customerName': rowMap['customername'] ?? rowMap['name'] ?? 'Partner Guest',
        'customerPhone': rowMap['customerphone'] ?? rowMap['phone'] ?? '',
        'pickup': pickup,
        'drop': drop,
        'travelDate': rowMap['traveldate'] ?? rowMap['date'] ?? '',
        'preferredTime': rowMap['preferredtime'] ?? rowMap['time'] ?? '06:00 AM',
        'vehicleType': rowMap['vehicletype'] ?? rowMap['vehicle'] ?? 'sedan',
        'tripType': rowMap['triptype'] ?? 'oneway',
        'baseFare': int.tryParse(rowMap['basefare'] ?? rowMap['fare'] ?? '') ?? 0,
        'driverAllowance': int.tryParse(rowMap['driverallowance'] ?? rowMap['bata'] ?? '') ?? 0,
        'tollCharges': int.tryParse(rowMap['tollcharges'] ?? rowMap['toll'] ?? '') ?? 0,
      });
    }
    return rides;
  }

  Future<void> _importCsvFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );
    final path = files.isNotEmpty ? files.first.path : null;
    if (path == null) return;
    final content = await File(path).readAsString();
    final rides = _parseCsvRides(content);
    if (!mounted) return;
    if (rides.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No valid CSV rows found. Required headers: pickup,drop,...'),
          backgroundColor: AppTheme.danger,
        ),
      );
      return;
    }
    final res = await ref.read(adminRepositoryProvider).importPartnerBookings({'rides': rides});
    if (!mounted) return;
    final count = res['importedCount'] ?? rides.length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Imported $count partner rides from CSV!'),
        backgroundColor: AppTheme.success,
      ),
    );
    _loadAll();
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
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Import / Add Partner Ride',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _importCsvFile();
                      },
                      icon: const Icon(Icons.upload_file, size: 16),
                      label: const Text('Batch CSV', style: TextStyle(fontSize: 12)),
                    ),
                  ],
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
    final otherNoteCtrl = TextEditingController(text: (b['otherChargesNote'] ?? '').toString());
    final advCtrl = TextEditingController(text: roundInr(b['advancePaid']).toString());
    final adminNotesCtrl = TextEditingController(text: (b['adminNotes'] ?? '').toString());
    final cancelReasonCtrl = TextEditingController(text: (b['cancellationReason'] ?? '').toString());

    final sortedDrivers = List<Map<String, dynamic>>.from(
      _drivers.where((d) => d['documentsApproved'] == true),
    )..sort((a, dB) {
        final aOwner = a['isOwnerDriver'] == true ? 0 : 1;
        final bOwner = dB['isOwnerDriver'] == true ? 0 : 1;
        return aOwner.compareTo(bOwner);
      });
    final historyRaw = b['statusHistory'];
    final historyList = historyRaw is List ? historyRaw : const [];
    final origStatus = (b['status'] ?? '').toString();
    final isLocked = origStatus == 'completed' || origStatus == 'cancelled';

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
              children: isLocked
                  ? [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Trip Summary • ${b['bookingId']}',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                          ),
                          StatusBadge(label: origStatus),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'This booking is closed and locked (read-only). Driver assignment and billing cannot be edited.',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text('${b['pickup']} ➔ ${b['drop']}', style: const TextStyle(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text(
                        'Customer: ${b['customerName']} (${b['customerPhone']})\nSchedule: ${b['travelDate']} ${b['preferredTime']}',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Driver: ${b['driverName'] ?? '-'} (${b['driverPhone'] ?? '-'})\nCab: ${b['vehicleNumber'] ?? '-'}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      const Divider(height: 18),
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        children: [
                          Text('Base: ${formatInr(b['baseFare'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          Text('Bata: ${formatInr(b['driverAllowance'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          Text('Toll: ${formatInr(b['tollCharges'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          Text('Other: ${formatInr(b['otherCharges'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          Text('Advance: ${formatInr(b['advancePaid'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          Text('Total: ${formatInr(b['actualFare'])}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: AppTheme.primary)),
                          Text('Balance: ${formatInr(b['balanceAmount'])}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: AppTheme.success)),
                        ],
                      ),
                      if ((b['otherChargesNote'] ?? '').toString().trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text('Other Note: ${b['otherChargesNote']}', style: const TextStyle(fontSize: 11)),
                      ],
                      if ((b['adminNotes'] ?? '').toString().trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text('Admin Notes: ${b['adminNotes']}', style: const TextStyle(fontSize: 11)),
                      ],
                      if ((b['cancellationReason'] ?? '').toString().trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text('Cancellation Reason: ${b['cancellationReason']}', style: const TextStyle(fontSize: 11, color: AppTheme.danger)),
                      ],
                      if (historyList.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: Text('Status History (${historyList.length})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                          children: historyList.take(8).map((h) {
                            final entry = h is Map ? h : {};
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text('${entry['status'] ?? ''} • ${entry['note'] ?? ''}', style: const TextStyle(fontSize: 11)),
                              subtitle: Text('${entry['timestamp'] ?? ''}', style: const TextStyle(fontSize: 10)),
                            );
                          }).toList(),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _openCorrectionDialog(b);
                              },
                              icon: const Icon(Icons.admin_panel_settings_outlined, size: 16),
                              label: const Text('Superuser Correction'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Close'),
                            ),
                          ),
                        ],
                      ),
                    ]
                  : [
                Text(
                  'Dispatch ${b['bookingId']}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                if (sortedDrivers.isNotEmpty)
                  DropdownButtonFormField<int>(
                    decoration: const InputDecoration(labelText: 'Quick Select Approved Driver'),
                    items: sortedDrivers
                        .map((d) => DropdownMenuItem<int>(
                              value: d['id'] as int,
                              child: Text(
                                d['isOwnerDriver'] == true
                                    ? 'Myself (Owner-Driver) • ${d['vehicleNumber'] ?? 'No Cab'}'
                                    : '${d['name']} (${d['vehicleNumber'] ?? 'No Cab'})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (id) {
                      final drv = sortedDrivers.firstWhere((d) => d['id'] == id);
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
                const SizedBox(height: 8),
                TextField(controller: otherNoteCtrl, decoration: const InputDecoration(labelText: 'Other Charges Note (Parking / Permit)')),
                const SizedBox(height: 8),
                TextField(controller: adminNotesCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Admin / Dispatch Notes')),
                if (status == 'cancelled') ...[
                  const SizedBox(height: 8),
                  TextField(controller: cancelReasonCtrl, decoration: const InputDecoration(labelText: 'Cancellation Reason')),
                ],
                if (historyList.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text('Status History (${historyList.length})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    children: historyList.take(8).map((h) {
                      final entry = h is Map ? h : {};
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${entry['status'] ?? ''} • ${entry['note'] ?? ''}', style: const TextStyle(fontSize: 11)),
                        subtitle: Text('${entry['timestamp'] ?? ''}', style: const TextStyle(fontSize: 10)),
                      );
                    }).toList(),
                  ),
                ],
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
                        'otherChargesNote': otherNoteCtrl.text.trim(),
                        'advancePaid': int.tryParse(advCtrl.text) ?? 0,
                        'adminNotes': adminNotesCtrl.text.trim(),
                        if (status == 'cancelled')
                          'cancellationReason': cancelReasonCtrl.text.trim(),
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

  Future<void> _openCorrectionDialog(Map<String, dynamic> b) async {
    final reasonCtrl = TextEditingController();
    final baseCtrl = TextEditingController(text: roundInr(b['baseFare']).toString());
    final bataCtrl = TextEditingController(text: roundInr(b['driverAllowance']).toString());
    final tollCtrl = TextEditingController(text: roundInr(b['tollCharges']).toString());
    final otherCtrl = TextEditingController(text: roundInr(b['otherCharges']).toString());
    final advCtrl = TextEditingController(text: roundInr(b['advancePaid']).toString());
    final notesCtrl = TextEditingController(text: (b['adminNotes'] ?? '').toString());
    bool saving = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(
            'Superuser Correction • ${b['bookingId']}',
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Correction Reason * (logged to audit)',
                  ),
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
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: tollCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Toll (₹)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: otherCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Other (₹)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: advCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Advance Paid (₹)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'Admin Notes'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (reasonCtrl.text.trim().isEmpty) return;
                      setDlg(() => saving = true);
                      try {
                        final res = await ref.read(adminRepositoryProvider).submitBookingCorrection(
                          b['id'] as int,
                          {
                            'baseFare': int.tryParse(baseCtrl.text) ?? 0,
                            'driverAllowance': int.tryParse(bataCtrl.text) ?? 0,
                            'tollCharges': int.tryParse(tollCtrl.text) ?? 0,
                            'otherCharges': int.tryParse(otherCtrl.text) ?? 0,
                            'advancePaid': int.tryParse(advCtrl.text) ?? 0,
                            'adminNotes': notesCtrl.text.trim(),
                            'correctionReason': reasonCtrl.text.trim(),
                          },
                        );
                        if (ctx.mounted && res['success'] == true) {
                          Navigator.pop(ctx);
                          _loadAll();
                        }
                      } finally {
                        if (ctx.mounted) setDlg(() => saving = false);
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Correction'),
            ),
          ],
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
              ActionChip(
                avatar: const Icon(Icons.event, size: 15),
                label: Text(
                  _travelDateFilter.isEmpty ? 'Date' : _travelDateFilter,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                onPressed: () async {
                  if (_travelDateFilter.isNotEmpty) {
                    setState(() => _travelDateFilter = '');
                    _loadAll();
                    return;
                  }
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: DateTime.now(),
                    firstDate: DateTime(2024),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (picked != null) {
                    setState(() => _travelDateFilter = picked.toIso8601String().substring(0, 10));
                    _loadAll();
                  }
                },
              ),
              const SizedBox(width: 6),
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
                                  Builder(builder: (_) {
                                    final st = (b['status'] ?? 'confirmed').toString();
                                    final isClosed = st == 'completed' || st == 'cancelled';
                                    return Row(
                                      children: [
                                        Expanded(
                                          child: OutlinedButton.icon(
                                            onPressed: () => _openBookingEditDialog(b),
                                            icon: Icon(
                                              isClosed
                                                  ? Icons.receipt_long_outlined
                                                  : Icons.edit_outlined,
                                              size: 16,
                                            ),
                                            label: Text(
                                              isClosed ? 'View Summary' : 'Assign / Edit',
                                            ),
                                          ),
                                        ),
                                        if ((b['customerPhone'] ?? '').toString().isNotEmpty) ...[
                                          const SizedBox(width: 6),
                                          IconButton.filledTonal(
                                            onPressed: () => launchWhatsAppMessage(
                                              b['customerPhone']?.toString(),
                                              isClosed
                                                  ? 'Trip Receipt (${b['bookingId']}): ${b['pickup']} -> ${b['drop']} on ${b['travelDate']}. Total: ${formatInr(b['actualFare'])}. Thank you for riding with Pondy Tours & Travels!'
                                                  : 'Booking Confirmed (${b['bookingId']}): ${b['pickup']} -> ${b['drop']} on ${b['travelDate']} ${b['preferredTime']}. Driver: ${b['driverName'] ?? 'Assigned soon'} (${b['driverPhone'] ?? '-'}), Cab: ${b['vehicleNumber'] ?? '-'}. Balance: ${formatInr(b['balanceAmount'])}',
                                            ),
                                            icon: const Icon(Icons.chat_outlined, size: 18),
                                            tooltip: isClosed
                                                ? 'Send Receipt to Customer WA'
                                                : 'Send Voucher to Customer WA',
                                          ),
                                        ],
                                        if (!isClosed &&
                                            b['driverPhone'] != null &&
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
                                    );
                                  }),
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
                          final leadStatus = (l['status'] ?? 'enquiry').toString();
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
                                      Expanded(
                                        child: Text(
                                          '${l['customerName']} • ${formatInr(l['estimatedFare'])}',
                                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                                        ),
                                      ),
                                      StatusBadge(label: leadStatus),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${l['pickup']} ➔ ${l['drop']} (${l['travelDate']}) • ${(l['source'] ?? 'website').toString().toUpperCase()}',
                                    style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      IconButton.filledTonal(
                                        onPressed: () => launchPhoneCall(l['customerPhone']?.toString()),
                                        icon: const Icon(Icons.call, size: 16),
                                      ),
                                      const SizedBox(width: 6),
                                      IconButton.filledTonal(
                                        onPressed: () => launchWhatsAppMessage(
                                          l['customerPhone']?.toString(),
                                          'Hello ${l['customerName']}, greeting from Pondy Tours & Travels regarding your cab enquiry ${l['pickup']} -> ${l['drop']} on ${l['travelDate']}.',
                                        ),
                                        icon: const Icon(Icons.chat, size: 16),
                                      ),
                                      const SizedBox(width: 8),
                                      if (leadStatus != 'converted')
                                        Expanded(
                                          child: DropdownButtonFormField<String>(
                                            initialValue: [
                                              'enquiry',
                                              'whatsapp_clicked',
                                              'contacted',
                                              'quotation_sent',
                                              'lost',
                                            ].contains(leadStatus)
                                                ? leadStatus
                                                : 'enquiry',
                                            isDense: true,
                                            decoration: const InputDecoration(
                                              isDense: true,
                                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                            ),
                                            items: const [
                                              DropdownMenuItem(value: 'enquiry', child: Text('Enquiry', style: TextStyle(fontSize: 11))),
                                              DropdownMenuItem(value: 'whatsapp_clicked', child: Text('WA Clicked', style: TextStyle(fontSize: 11))),
                                              DropdownMenuItem(value: 'contacted', child: Text('Contacted', style: TextStyle(fontSize: 11))),
                                              DropdownMenuItem(value: 'quotation_sent', child: Text('Quoted', style: TextStyle(fontSize: 11))),
                                              DropdownMenuItem(value: 'lost', child: Text('Lost', style: TextStyle(fontSize: 11))),
                                            ],
                                            onChanged: (v) async {
                                              if (v == null) return;
                                              await ref.read(adminRepositoryProvider).updateLeadStatus(l['id'] as int, v);
                                              _loadAll();
                                            },
                                          ),
                                        )
                                      else
                                        const Spacer(),
                                      if (leadStatus != 'converted') ...[
                                        const SizedBox(width: 8),
                                        FilledButton(
                                          onPressed: () async {
                                            await ref.read(adminRepositoryProvider).convertLead(l['id'] as int);
                                            _loadAll();
                                          },
                                          child: const Text('Confirm'),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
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
