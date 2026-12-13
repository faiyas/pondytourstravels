import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppRole { customer, driver, admin }

class AuthSession {
  final bool initialized;
  final AppRole? role; // active role: customer | driver | admin
  final String? token; // active token matching `role`
  final Map<String, dynamic>? user;
  // Owner-Driver dual session backing
  final String? adminToken;
  final Map<String, dynamic>? adminUser;
  final String? linkedDriverToken;
  final Map<String, dynamic>? linkedDriverUser;

  const AuthSession({
    this.initialized = false,
    this.role,
    this.token,
    this.user,
    this.adminToken,
    this.adminUser,
    this.linkedDriverToken,
    this.linkedDriverUser,
  });

  bool get isAuthenticated => role != null && token != null && token!.isNotEmpty;
  bool get hasAdminBacking => adminToken != null && adminToken!.isNotEmpty;

  String get displayName {
    if (user == null) return 'Guest';
    return (user!['name'] ?? user!['username'] ?? 'User').toString();
  }
}

class SessionNotifier extends Notifier<AuthSession> {
  static const _kRoleKey = 'pondy_app_role';
  static const _kTokenKey = 'pondy_app_token';
  static const _kUserKey = 'pondy_app_user';
  static const _kAdminTokenKey = 'pondy_app_admin_token';
  static const _kAdminUserKey = 'pondy_app_admin_user';
  static const _kLinkedDriverTokenKey = 'pondy_app_linked_drv_token';
  static const _kLinkedDriverUserKey = 'pondy_app_linked_drv_user';

  @override
  AuthSession build() {
    _restoreSession();
    return const AuthSession(initialized: false);
  }

  Map<String, dynamic>? _decodeMap(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    await Future.delayed(const Duration(milliseconds: 900));
    final roleStr = prefs.getString(_kRoleKey);
    final token = prefs.getString(_kTokenKey);
    final userMap = _decodeMap(prefs.getString(_kUserKey));
    final adminToken = prefs.getString(_kAdminTokenKey);
    final adminUser = _decodeMap(prefs.getString(_kAdminUserKey));
    final linkedDrvToken = prefs.getString(_kLinkedDriverTokenKey);
    final linkedDrvUser = _decodeMap(prefs.getString(_kLinkedDriverUserKey));

    AppRole? role;
    for (final r in AppRole.values) {
      if (r.name == roleStr) {
        role = r;
        break;
      }
    }

    if (role == null || token == null || token.isEmpty) {
      state = const AuthSession(initialized: true);
      return;
    }

    state = AuthSession(
      initialized: true,
      role: role,
      token: token,
      user: userMap,
      adminToken: adminToken,
      adminUser: adminUser,
      linkedDriverToken: linkedDrvToken,
      linkedDriverUser: linkedDrvUser,
    );
  }

  Future<void> setSession({
    required AppRole role,
    required String token,
    required Map<String, dynamic> user,
    String? linkedDriverToken,
    Map<String, dynamic>? linkedDriverUser,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kRoleKey, role.name);
    await prefs.setString(_kTokenKey, token);
    await prefs.setString(_kUserKey, jsonEncode(user));

    String? admToken;
    Map<String, dynamic>? admUser;
    if (role == AppRole.admin) {
      admToken = token;
      admUser = user;
      await prefs.setString(_kAdminTokenKey, token);
      await prefs.setString(_kAdminUserKey, jsonEncode(user));
    } else {
      await prefs.remove(_kAdminTokenKey);
      await prefs.remove(_kAdminUserKey);
    }

    if (linkedDriverToken != null && linkedDriverToken.isNotEmpty) {
      await prefs.setString(_kLinkedDriverTokenKey, linkedDriverToken);
      if (linkedDriverUser != null) {
        await prefs.setString(_kLinkedDriverUserKey, jsonEncode(linkedDriverUser));
      }
    } else {
      await prefs.remove(_kLinkedDriverTokenKey);
      await prefs.remove(_kLinkedDriverUserKey);
    }

    state = AuthSession(
      initialized: true,
      role: role,
      token: token,
      user: user,
      adminToken: admToken,
      adminUser: admUser,
      linkedDriverToken: linkedDriverToken,
      linkedDriverUser: linkedDriverUser,
    );
  }

  Future<void> switchToDriverMode({
    required String driverToken,
    required Map<String, dynamic> driverUser,
  }) async {
    if (!state.hasAdminBacking && state.role != AppRole.admin) return;
    final prefs = await SharedPreferences.getInstance();
    final admToken = state.adminToken ?? state.token!;
    final admUser = state.adminUser ?? state.user!;

    await prefs.setString(_kAdminTokenKey, admToken);
    await prefs.setString(_kAdminUserKey, jsonEncode(admUser));
    await prefs.setString(_kLinkedDriverTokenKey, driverToken);
    await prefs.setString(_kLinkedDriverUserKey, jsonEncode(driverUser));
    await prefs.setString(_kRoleKey, AppRole.driver.name);
    await prefs.setString(_kTokenKey, driverToken);
    await prefs.setString(_kUserKey, jsonEncode(driverUser));

    state = AuthSession(
      initialized: true,
      role: AppRole.driver,
      token: driverToken,
      user: driverUser,
      adminToken: admToken,
      adminUser: admUser,
      linkedDriverToken: driverToken,
      linkedDriverUser: driverUser,
    );
  }

  Future<void> switchToAdminMode() async {
    if (!state.hasAdminBacking) return;
    final prefs = await SharedPreferences.getInstance();
    final admToken = state.adminToken!;
    final admUser = state.adminUser ?? {'username': 'Admin'};

    await prefs.setString(_kRoleKey, AppRole.admin.name);
    await prefs.setString(_kTokenKey, admToken);
    await prefs.setString(_kUserKey, jsonEncode(admUser));

    state = AuthSession(
      initialized: true,
      role: AppRole.admin,
      token: admToken,
      user: admUser,
      adminToken: admToken,
      adminUser: admUser,
      linkedDriverToken: state.linkedDriverToken,
      linkedDriverUser: state.linkedDriverUser,
    );
  }

  Future<void> updateUser(Map<String, dynamic> user) async {
    if (!state.isAuthenticated) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kUserKey, jsonEncode(user));
    state = AuthSession(
      initialized: true,
      role: state.role,
      token: state.token,
      user: user,
      adminToken: state.adminToken,
      adminUser: state.adminUser,
      linkedDriverToken: state.linkedDriverToken,
      linkedDriverUser: state.linkedDriverUser,
    );
  }

  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kRoleKey);
    await prefs.remove(_kTokenKey);
    await prefs.remove(_kUserKey);
    await prefs.remove(_kAdminTokenKey);
    await prefs.remove(_kAdminUserKey);
    await prefs.remove(_kLinkedDriverTokenKey);
    await prefs.remove(_kLinkedDriverUserKey);
    state = const AuthSession(initialized: true);
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, AuthSession>(
  SessionNotifier.new,
);
