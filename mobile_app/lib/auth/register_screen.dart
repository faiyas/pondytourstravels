import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/app_theme.dart';
import '../core/network/session_manager.dart';
import 'auth_repository.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  final AppRole initialRole;
  const RegisterScreen({super.key, required this.initialRole});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _dlCtrl = TextEditingController();
  final _vehicleModelCtrl = TextEditingController();
  final _vehicleNumCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    _pinCtrl.dispose();
    _dlCtrl.dispose();
    _vehicleModelCtrl.dispose();
    _vehicleNumCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      final repo = ref.read(authRepositoryProvider);
      final isDriver = widget.initialRole == AppRole.driver;
      final res = isDriver
          ? await repo.registerDriver(
              name: _nameCtrl.text,
              phone: _phoneCtrl.text,
              password: _passwordCtrl.text,
              confirmPassword: _confirmCtrl.text,
              recoveryPin: _pinCtrl.text,
              licenseNumber: _dlCtrl.text,
              vehicleModel: _vehicleModelCtrl.text,
              vehicleNumber: _vehicleNumCtrl.text,
            )
          : await repo.registerCustomer(
              name: _nameCtrl.text,
              phone: _phoneCtrl.text,
              password: _passwordCtrl.text,
              confirmPassword: _confirmCtrl.text,
              recoveryPin: _pinCtrl.text,
            );

      if (!mounted) return;
      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Account registered!'), backgroundColor: AppTheme.success),
        );
        Navigator.of(context).popUntil((route) => route.isFirst);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['error']?.toString() ?? 'Registration failed'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Network error: $e'), backgroundColor: AppTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDriver = widget.initialRole == AppRole.driver;
    return Scaffold(
      appBar: AppBar(
        title: Text(isDriver ? 'Driver Registration' : 'Passenger Registration'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Full Name *'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: '10-Digit Mobile Number *'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password (min 6 chars) *'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirmCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Confirm Password *'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pinCtrl,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(
                labelText: '4-Digit Security Recovery PIN (for password reset)',
                counterText: '',
              ),
            ),
            if (isDriver) ...[
              const SizedBox(height: 14),
              const Text(
                'Optional Vehicle & License Details (Can also complete in KYC)',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _dlCtrl,
                decoration: const InputDecoration(labelText: 'Driving License Number'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _vehicleModelCtrl,
                decoration: const InputDecoration(labelText: 'Vehicle Model (e.g. Dzire / Ertiga)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _vehicleNumCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Vehicle Reg Number (PY-01-XX-0000)'),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(_submitting ? 'Creating Account...' : 'Create Account'),
            ),
          ],
        ),
      ),
    );
  }
}
