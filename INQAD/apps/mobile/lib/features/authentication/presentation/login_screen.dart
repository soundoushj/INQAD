import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/phone_validator.dart';
import '../auth_providers.dart';
import '../domain/auth_mode.dart';
import '../domain/auth_service.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    if (!_formKey.currentState!.validate()) return;
    final phone = PhoneValidator.normalizeDz(_phoneCtrl.text)!;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).requestOtp(phone);
      if (!mounted) return;
      context.push('/otp', extra: phone);
    } on AuthNotConfiguredException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not request the code. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authMode = ref.watch(authModeProvider);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: MediaQuery.sizeOf(context).height -
                  MediaQuery.paddingOf(context).vertical -
                  40,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 16),
                Text('Welcome',
                    style: theme.textTheme.headlineMedium?.copyWith(
                        color: AppColors.navy, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                const Text(
                  'Sign in with your phone number to set up your emergency '
                  'profile, share your location during crises, and reach '
                  'relief teams in one tap.',
                  style: TextStyle(color: AppColors.textMuted, height: 1.4),
                ),
                if (authMode != AuthMode.backend) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.infoBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    authMode == AuthMode.mock
                        ? 'DEVELOPMENT MODE: verification codes are not sent '
                            'by SMS.'
                        : 'SMS verification is not available in this build: '
                            'no SMS service is connected yet.',
                    style: const TextStyle(
                        color: AppColors.primary, fontWeight: FontWeight.w700),
                  ),
                ),
                ],
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Country code & phone number',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.navy)),
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Algeria only for now (fixed, not a dropdown).
                              Container(
                                height: 56,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 14),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  border: Border.all(color: AppColors.border),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Text('+213 DZ',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w600)),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextFormField(
                                  controller: _phoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  textInputAction: TextInputAction.done,
                                  maxLength: 10,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly
                                  ],
                                  validator: PhoneValidator.validateDz,
                                  onFieldSubmitted: (_) => _continue(),
                                  decoration: const InputDecoration(
                                      hintText: '555 014 892',
                                      counterText: ''),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Text(
                              'We will send a 6-digit SMS verification code.',
                              style: TextStyle(
                                  fontSize: 12, color: AppColors.textMuted)),
                          if (_error != null) ...[
                            const SizedBox(height: 8),
                            Text(_error!,
                                style: TextStyle(color: theme.colorScheme.error)),
                          ],
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: _loading ? null : _continue,
                            icon: _loading
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : const Icon(Icons.arrow_forward),
                            label: const Text('Continue'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                const Center(
                  child: Text(
                    'By continuing, you agree to our Privacy Policy '
                    'governing emergency data protection.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
