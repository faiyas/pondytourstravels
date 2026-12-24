import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/api_config.dart';
import '../config/app_theme.dart';
import '../network/api_client_provider.dart';

class NotificationsBellButton extends ConsumerStatefulWidget {
  const NotificationsBellButton({super.key});

  @override
  ConsumerState<NotificationsBellButton> createState() =>
      _NotificationsBellButtonState();
}

class _NotificationsBellButtonState
    extends ConsumerState<NotificationsBellButton> with WidgetsBindingObserver {
  List<Map<String, dynamic>> _items = [];
  int _unreadCount = 0;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _startPolling();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      _refresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _startPolling();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final res =
          await ref.read(apiClientProvider).dio.get(ApiConfig.notifications);
      if (!mounted || res.data is! Map) return;
      final data = Map<String, dynamic>.from(res.data as Map);
      final raw = data['notifications'];
      final list = raw is List
          ? raw.map((e) => Map<String, dynamic>.from(e as Map)).toList()
          : <Map<String, dynamic>>[];
      setState(() {
        _items = list;
        _unreadCount = (data['unreadCount'] as num?)?.toInt() ??
            list.where((n) => n['isRead'] != true).length;
      });
    } catch (_) {
      // Silent background poll failure
    }
  }

  Future<void> _markAllRead() async {
    try {
      await ref
          .read(apiClientProvider)
          .dio
          .post(ApiConfig.notificationsMarkRead, data: {});
      await _refresh();
    } catch (_) {}
  }

  void _openSheet() {
    _refresh();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Notifications ($_unreadCount unread)',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (_unreadCount > 0)
                      TextButton(
                        onPressed: () async {
                          await _markAllRead();
                          setSheetState(() {});
                        },
                        child: const Text('Mark all read'),
                      ),
                  ],
                ),
                const Divider(),
                if (_items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      'No notifications yet.',
                      style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 360),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final n = _items[i];
                        final unread = n['isRead'] != true;
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
                          leading: Icon(
                            unread
                                ? Icons.mark_chat_unread_rounded
                                : Icons.notifications_none_rounded,
                            color: unread ? AppTheme.primary : const Color(0xFF94A3B8),
                          ),
                          title: Text(
                            (n['title'] ?? '').toString(),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: unread ? FontWeight.w900 : FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            (n['message'] ?? '').toString(),
                            style: const TextStyle(fontSize: 11),
                          ),
                        );
                      },
                    ),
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
    return IconButton(
      onPressed: _openSheet,
      tooltip: 'Notifications',
      icon: Badge.count(
        count: _unreadCount,
        isLabelVisible: _unreadCount > 0,
        child: const Icon(Icons.notifications_outlined),
      ),
    );
  }
}
