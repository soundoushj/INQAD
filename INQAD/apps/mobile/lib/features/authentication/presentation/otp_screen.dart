import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../profile/profile_providers.dart';
import '../../registration/registration_providers.dart';
import '../auth_providers.dart';
import '../data/mock_auth_service.dart';
import '../domain/auth_service.dart';
import '../domain/post_auth_route.dart';

class OtpScreen extends ConsumerStatefulWidget {
  const OtpScreen({super.key, required this.phone});
  final String phone; // E.164, e.g. +213555014892

  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends ConsumerState<OtpScreen> {
  final _codeCtrl = TextEditingController();
  Timer? _timer;
  int _secondsLeft = AppConstants.otpResendSeconds;
  bool _verifying = false;
  bool _resending = false;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _startCooldown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _secondsLeft = AppConstants.otpResendSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_secondsLeft <= 1) {
        t.cancel();
      }
      if (mounted) setState(() => _secondsLeft--);
    });
  }

  Future<void> _verify() async {
    setState(() {
      _verifying = true;
      _error = null;
      _info = null;
    });
    try {
      final result = await ref
          .read(authServiceProvider)
          .verifyOtp(widget.phone, _codeCtrl.text);
      if (!mounted) return;
      switch (result) {
        case OtpVerifyResult.success:
          await _completeSignIn();
        case OtpVerifyResult.invalidCode:
          setState(() => _error = 'Incorrect code. Please try again.');
        case OtpVerifyResult.expired:
          setState(() => _error = 'This code has expired. Request a new one.');
        case OtpVerifyResult.failure:
          setState(() => _error = 'Verification failed. Please try again.');
      }
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Verification failed. Please try again.');
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  /// Code accepted -> open a session, then route. The session is only
  /// created if this device's saved profile (if any) belongs to this phone.
  Future<void> _completeSignIn() async {
    try {
      final saved = await ref.read(profileRepositoryProvider).savedPhone();
      final target = routeAfterAuthentication(
          verifiedPhone: widget.phone, savedPhone: saved);
      if (target == null) {
        if (mounted) {
          setState(() => _error = 'This device is already registered with a '
              'different phone number. Sign in with that number, or clear '
              'the app data to register a new account.');
        }
        return;
      }
      final session =
          await ref.read(authServiceProvider).createSession(widget.phone);
      await ref.read(sessionManagerProvider).start(session);
      if (!mounted) return;
      ref.read(registrationDraftProvider.notifier).setPhone(widget.phone);
      context.go(target);
    } on AuthNotConfiguredException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not finish signing in. Please try again.');
      }
    }
  }

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _error = null;
      _info = null;
    });
    try {
      await ref.read(authServiceProvider).requestOtp(widget.phone);
      if (!mounted) return;
      _startCooldown();
      setState(() => _info = 'A new code was requested.');
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not resend the code.');
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isMock = ref.watch(authServiceProvider).isMock;
    final ready = _codeCtrl.text.length == AppConstants.otpLength;
    final canResend = _secondsLeft <= 0 && !_resending && !_verifying;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.background,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Verify your number',
                  style: theme.textTheme.headlineMedium?.copyWith(
                      color: AppColors.navy, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text('Enter the ${AppConstants.otpLength}-digit code for '
                  '${widget.phone}.',
                  style: const TextStyle(color: AppColors.textMuted)),
              if (isMock) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.infoBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Text(
                    'MOCK MODE: no SMS is sent. Use code '
                    '${MockAuthService.validCode} to continue.',
                    style: TextStyle(color: AppColors.primary),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      TextField(
                        controller: _codeCtrl,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        maxLength: AppConstants.otpLength,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        style: const TextStyle(
                            fontSize: 28, letterSpacing: 10, fontWeight: FontWeight.w700),
                        onChanged: (_) => setState(() => _error = null),
                        decoration: const InputDecoration(
                            hintText: '------', counterText: ''),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Text(_error!,
                            style: TextStyle(color: theme.colorScheme.error)),
                      ],
                      if (_info != null) ...[
                        const SizedBox(height: 8),
                        Text(_info!,
                            style: const TextStyle(color: AppColors.success)),
                      ],
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: (ready && !_verifying) ? _verify : null,
                        child: _verifying
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Verify'),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: canResend ? _resend : null,
                        child: Text(_secondsLeft > 0
                            ? 'Resend code in ${_secondsLeft}s'
                            : 'Resend code'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
