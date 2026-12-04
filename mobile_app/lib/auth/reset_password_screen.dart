import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/api_config.dart';
import '../core/config/app_theme.dart';
import '../core/network/session_manager.dart';
import 'auth_repository.dart';

class ResetPasswordScreen extends ConsumerStatefulWidget {
  final AppRole role;
  const ResetPasswordScreen({super.key, required this.role});

  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _phoneCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _currentPwdCtrl = TextEditingController();
  final _newPwdCtrl = TextEditingController();
  bool _usePin = true;
  bool _submitting = false;

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _pinCtrl.dispose();
    _currentPwdCtrl.dispose();
    _newPwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      final repo = ref.read(authRepositoryProvider);
      final res = widget.role == AppRole.driver
          ? await repo.resetDriverPassword(
              phone: _phoneCtrl.text,
              currentPassword: _usePin ? '' : _currentPwdCtrl.text,
              recoveryPin: _usePin ? _pinCtrl.text : '',
              newPassword: _newPwdCtrl.text,
            )
          : await repo.resetCustomerPassword(
              phone: _phoneCtrl.text,
              currentPassword: _usePin ? '' : _currentPwdCtrl.text,
              recoveryPin: _usePin ? _pinCtrl.text : '',
              newPassword: _newPwdCtrl.text,
            );
      if (!mounted) return;
      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message']?.toString() ?? 'Password reset successful!'),
            backgroundColor: AppTheme.success,
          ),
        );
        Navigator.of(context).pop();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['error']?.toString() ?? 'Reset failed'),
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
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.role == AppRole.driver ? 'Driver Password Reset' : 'Passenger Password Reset',
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Registered Mobile Number *'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Use 4-Digit PIN')),
                ButtonSegment(value: false, label: Text('Use Current Password')),
              ],
              selected: {_usePin},
              onSelectionChanged: (s) => setState(() => _usePin = s.first),
            ),
            const SizedBox(height: 12),
            if (_usePin)
              TextField(
                controller: _pinCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '4-Digit Security PIN *'),
              )
            else
              TextField(
                controller: _currentPwdCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Current Password *'),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _newPwdCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New Password (min 6 chars) *'),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
              child: Text(_submitting ? 'Updating...' : 'Reset Password'),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () => launchPhoneCall(ApiConfig.dispatchSupportPhone),
              icon: const Icon(Icons.support_agent),
              label: const Text('Call Dispatch Support (+91 90252 32453)'),
            ),
          ],
        ),
      ),
    );
  }
}
