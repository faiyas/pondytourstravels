import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/api_config.dart';
import '../core/config/app_theme.dart';
import '../core/network/session_manager.dart';
import 'auth_repository.dart';

class ResetPasswordScreen extends ConsumerStatefulWidget {
  final AppRole? initialRole;
  const ResetPasswordScreen({super.key, this.initialRole});

  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  late AppRole _accountType = widget.initialRole == AppRole.driver ? AppRole.driver : AppRole.customer;
  final _phoneCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _currentPwdCtrl = TextEditingController();
  final _newPwdCtrl = TextEditingController();
  final _confirmPwdCtrl = TextEditingController();
  bool _usePin = true;
  bool _submitting = false;

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _pinCtrl.dispose();
    _currentPwdCtrl.dispose();
    _newPwdCtrl.dispose();
    _confirmPwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_newPwdCtrl.text != _confirmPwdCtrl.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Passwords do not match'), backgroundColor: AppTheme.danger),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      final repo = ref.read(authRepositoryProvider);
      final res = _accountType == AppRole.driver
          ? await repo.resetDriverPassword(
              phone: _phoneCtrl.text,
              currentPassword: _usePin ? '' : _currentPwdCtrl.text,
              recoveryPin: _usePin ? _pinCtrl.text : '',
              newPassword: _newPwdCtrl.text,
              confirmPassword: _confirmPwdCtrl.text,
            )
          : await repo.resetCustomerPassword(
              phone: _phoneCtrl.text,
              currentPassword: _usePin ? '' : _currentPwdCtrl.text,
              recoveryPin: _usePin ? _pinCtrl.text : '',
              newPassword: _newPwdCtrl.text,
              confirmPassword: _confirmPwdCtrl.text,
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
      appBar: AppBar(title: const Text('Reset Password')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<AppRole>(
              segments: const [
                ButtonSegment(value: AppRole.customer, label: Text('Customer Account')),
                ButtonSegment(value: AppRole.driver, label: Text('Driver Account')),
              ],
              selected: {_accountType},
              onSelectionChanged: (s) => setState(() => _accountType = s.first),
            ),
            const SizedBox(height: 12),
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
            const SizedBox(height: 12),
            TextField(
              controller: _confirmPwdCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Confirm New Password *'),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
              child: Text(_submitting ? 'Updating...' : 'Reset Password'),
            ),
            const SizedBox(height: 18),
            Card(
              color: const Color(0xFFF0FDF4),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Forgot your PIN? Ask Support to Reset Password',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Call or message our 24/7 support desk to verify your mobile and reset your password immediately:',
                      style: TextStyle(fontSize: 11, color: Color(0xFF475569)),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => launchPhoneCall(ApiConfig.primarySupportPhone),
                            icon: const Icon(Icons.phone, size: 15),
                            label: const Text('+91 63740 70342', style: TextStyle(fontSize: 11)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => launchPhoneCall(ApiConfig.dispatchSupportPhone),
                            icon: const Icon(Icons.support_agent, size: 15),
                            label: const Text('+91 90252 32453', style: TextStyle(fontSize: 11)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: () => launchWhatsAppMessage(
                        ApiConfig.dispatchWhatsappNumber,
                        'Hello Pondy Tours Support, please help reset the password for mobile: ${_phoneCtrl.text.trim()}',
                      ),
                      icon: const Icon(Icons.chat, size: 16),
                      label: const Text('Ask Support on WhatsApp to Reset'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
