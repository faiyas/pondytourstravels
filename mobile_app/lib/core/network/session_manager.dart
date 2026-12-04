import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppRole { customer, driver, admin }

class AuthSession {
  final AppRole? role;
  final String? token;
  final Map<String, dynamic>? user;

  const AuthSession({this.role, this.token, this.user});

  bool get isAuthenticated => role != null && token != null && token!.isNotEmpty;

  String get displayName {
    if (user == null) return 'Guest';
    return (user!['name'] ?? user!['username'] ?? 'User').toString();
  }
}

class SessionNotifier extends Notifier<AuthSession> {
  static const _kRoleKey = 'pondy_app_role';
  static const _kTokenKey = 'pondy_app_token';
  static const _kUserKey = 'pondy_app_user';

  @override
  AuthSession build() {
    _restoreSession();
    return const AuthSession();
  }

  Future<void> _restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final roleStr = prefs.getString(_kRoleKey);
    final token = prefs.getString(_kTokenKey);
    final userJson = prefs.getString(_kUserKey);
    if (roleStr == null || token == null || token.isEmpty) return;

    AppRole? role;
    for (final r in AppRole.values) {
      if (r.name == roleStr) {
        role = r;
        break;
      }
    }
    if (role == null) return;

    Map<String, dynamic>? userMap;
    if (userJson != null && userJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(userJson);
        if (decoded is Map<String, dynamic>) {
          userMap = decoded;
        }
      } catch (_) {}
    }

    state = AuthSession(role: role, token: token, user: userMap);
  }

  Future<void> setSession({
    required AppRole role,
    required String token,
    required Map<String, dynamic> user,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kRoleKey, role.name);
    await prefs.setString(_kTokenKey, token);
    await prefs.setString(_kUserKey, jsonEncode(user));
    state = AuthSession(role: role, token: token, user: user);
  }

  Future<void> updateUser(Map<String, dynamic> user) async {
    if (!state.isAuthenticated) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kUserKey, jsonEncode(user));
    state = AuthSession(role: state.role, token: state.token, user: user);
  }

  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kRoleKey);
    await prefs.remove(_kTokenKey);
    await prefs.remove(_kUserKey);
    state = const AuthSession();
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, AuthSession>(
  SessionNotifier.new,
);
