import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/app_theme.dart';
import '../core/network/session_manager.dart';
import '../features/customer/screens/book_ride_screen.dart';
import 'auth_repository.dart';
import 'register_screen.dart';
import 'reset_password_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  AppRole _selectedRole = AppRole.customer;
  final _identifierCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _obscure = true;
  bool _submitting = false;

  @override
  void dispose() {
    _identifierCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final id = _identifierCtrl.text.trim();
    final pwd = _passwordCtrl.text;
    if (id.isEmpty || pwd.isEmpty) {
      _showMsg('Please fill in all fields', isError: true);
      return;
    }
    setState(() => _submitting = true);
    try {
      final repo = ref.read(authRepositoryProvider);
      Map<String, dynamic> res;
      if (_selectedRole == AppRole.admin) {
        res = await repo.loginAdmin(username: id, password: pwd);
      } else if (_selectedRole == AppRole.driver) {
        res = await repo.loginDriver(phone: id, password: pwd);
      } else {
        res = await repo.loginCustomer(phone: id, password: pwd);
      }
      if (!mounted) return;
      if (res['success'] == true) {
        _showMsg('Welcome back!');
      } else {
        _showMsg(res['error']?.toString() ?? 'Invalid credentials', isError: true);
      }
    } catch (e) {
      if (mounted) _showMsg('Network error: $e', isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showMsg(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppTheme.danger : AppTheme.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = _selectedRole == AppRole.admin;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF1D4ED8), Color(0xFF0F172A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Row(
                      children: [
                        Icon(Icons.local_taxi_rounded, color: AppTheme.accent, size: 28),
                        SizedBox(width: 10),
                        Text(
                          'PONDY TOURS & TRAVELS',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Unified App for Passengers, RideCircle Drivers & Dispatch Admin',
                      style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              // Role Switcher
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    _roleTab(AppRole.customer, 'Passenger', Icons.person_outline),
                    _roleTab(AppRole.driver, 'Driver', Icons.directions_car_outlined),
                    _roleTab(AppRole.admin, 'Admin', Icons.admin_panel_settings_outlined),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        isAdmin
                            ? 'Admin Dispatch Login'
                            : _selectedRole == AppRole.driver
                                ? 'Driver Partner Login'
                                : 'Customer Portal Login',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isAdmin
                            ? 'Manage live fleet GPS, dispatch, pricing & payouts'
                            : _selectedRole == AppRole.driver
                                ? 'Manage duties, start/close trip fares & live location'
                                : 'Track bookings, driver details, and past trips',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _identifierCtrl,
                        keyboardType: isAdmin ? TextInputType.text : TextInputType.phone,
                        decoration: InputDecoration(
                          labelText: isAdmin ? 'Admin Username' : '10-Digit Mobile Number',
                          prefixIcon: Icon(isAdmin ? Icons.person : Icons.phone_android),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _passwordCtrl,
                        obscureText: _obscure,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: _submitting ? null : _submit,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(
                          _submitting ? 'Signing in...' : 'Sign In',
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                        ),
                      ),
                      if (!isAdmin) ...[
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => RegisterScreen(initialRole: _selectedRole),
                                  ),
                                );
                              },
                              child: Text(
                                _selectedRole == AppRole.driver
                                    ? 'New Driver? Register'
                                    : 'New Account? Register',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ResetPasswordScreen(role: _selectedRole),
                                  ),
                                );
                              },
                              child: const Text(
                                'Reset Password',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_selectedRole == AppRole.customer) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: const Text('Instant Outstation Quote')),
                          body: const BookRideScreen(),
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.bolt),
                  label: const Text('Book Outstation Cab Without Login'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _roleTab(AppRole role, String label, IconData icon) {
    final active = _selectedRole == role;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedRole = role),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: active
                ? [const BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: active ? AppTheme.primary : const Color(0xFF475569)),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: active ? AppTheme.primary : const Color(0xFF475569),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
