import 'package:flutter/material.dart';

import 'dart:async';

import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/api/api_service.dart';

import 'package:dairy/features/auth/screens/milk_defaults_setup_page.dart';
import 'package:dairy/features/auth/widgets/code_page.dart';
import 'package:dairy/features/auth/widgets/auth_message.dart';
import 'package:dairy/ui/app_nav.dart';

class VerifyEmailPage extends StatefulWidget {
  const VerifyEmailPage({super.key, required this.api, required this.email});
  final ApiService api;
  final String email;

  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> {
  final code = TextEditingController();
  bool busy = false;
  int resendCountdown = 30;
  Timer? resendTimer;

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  void _startCountdown() {
    resendTimer?.cancel();
    if (mounted) setState(() => resendCountdown = 30);
    resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (resendCountdown <= 1) {
        timer.cancel();
        if (mounted) setState(() => resendCountdown = 0);
      } else {
        if (mounted) setState(() => resendCountdown--);
      }
    });
  }

  @override
  void dispose() {
    resendTimer?.cancel();
    code.dispose();
    super.dispose();
  }

  Future<void> verify() async {
    if (code.text.trim().length != 6) return;
    setState(() => busy = true);
    try {
      await widget.api.verifyEmail(widget.email, code.text.trim());
      // A just-verified email is a new account: ask its milk defaults first (resumed if the app closes).
      await widget.api.savePendingSetup({'step': 'defaults'});
      if (mounted) replaceAllPages(() => MilkDefaultsSetupPage(api: widget.api));
    } catch (error) {
      if (mounted) showAuthMessage(context, error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resend() async {
    if (resendCountdown > 0 || busy) return;
    setState(() => busy = true);
    try {
      await widget.api.resendVerification(widget.email);
      _startCountdown();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(T.t('Verification code sent')),
            backgroundColor: const Color(0xff2d7a55),
          ),
        );
      }
    } catch (error) {
      if (mounted) showAuthMessage(context, error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => CodePage(
    title: T.t('Verify your email'),
    description: '${T.t('Enter the 6-digit code sent to')} ${widget.email}',
    controller: code,
    buttonText: T.t('Verify email'),
    busy: busy,
    resendCountdown: resendCountdown,
    onSubmit: verify,
    onResend: resend,
  );
}
