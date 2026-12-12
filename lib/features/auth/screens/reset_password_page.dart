import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/ui/ui.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';

import 'package:dairy/features/auth/screens/auth_page.dart';
import 'package:dairy/core/utils/validators.dart';
import 'package:dairy/features/auth/widgets/auth_message.dart';
import 'package:dairy/ui/layout.dart';

class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({super.key, required this.api, required this.email});
  final ApiService api;
  final String email;

  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final formKey = GlobalKey<FormState>();
  final code = TextEditingController();
  final password = TextEditingController();
  final confirmation = TextEditingController();
  bool busy = false;
  bool obscurePassword = true;
  bool obscureConfirm = true;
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
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> reset() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await widget.api.resetPassword(
        widget.email,
        code.text.trim(),
        password.text,
      );
      if (mounted) {
        Get.offAll(() => AuthPage(api: widget.api, initialEmail: widget.email));
        Get.snackbar(
          T.t('Success'),
          T.t('Password reset successfully'),
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: const Color(0xff2d7a55),
          colorText: Colors.white,
          margin: const EdgeInsets.all(16),
        );
      }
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
      await widget.api.requestPasswordReset(widget.email);
      _startCountdown();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(T.t('Reset code sent')),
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: AppHeaderTitle(
        icon: LucideIcons.keyRound,
        child: Text(T.t('Reset password')),
      ),
    ),
    body: Form(
      key: formKey,
      child: ListView(
        padding: pagePadding(context),
        children: [
          Text(
            '${T.t('Enter the 6-digit code sent to')} ${widget.email}',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: Colors.grey.shade700),
          ),
          const SizedBox(height: 16),
          TextFormField(
            textInputAction: TextInputAction.done,
            controller: code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              letterSpacing: 8,
            ),
            decoration: InputDecoration(
              labelText: T.t('6-digit reset code'),
              hintText: '123456',
            ),
            validator: (value) => value?.trim().length == 6
                ? null
                : T.t('Enter the 6-digit reset code'),
          ),
          const SizedBox(height: 14),
          TextFormField(
            textInputAction: TextInputAction.next,
            controller: password,
            obscureText: obscurePassword,
            decoration: InputDecoration(
              labelText: T.t('New password'),
              helperText: T.t(
                'Minimum 6 characters, 1 number, 1 special character',
              ),
              suffixIcon: IconButton(
                tooltip: T.t('Show password'),
                icon: Icon(
                  obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                ),
                onPressed: () =>
                    setState(() => obscurePassword = !obscurePassword),
              ),
            ),
            validator: strongPasswordError,
          ),
          const SizedBox(height: 14),
          TextFormField(
            textInputAction: TextInputAction.done,
            controller: confirmation,
            obscureText: obscureConfirm,
            decoration: InputDecoration(
              labelText: T.t('Confirm new password'),
              suffixIcon: IconButton(
                tooltip: T.t('Show password'),
                icon: Icon(
                  obscureConfirm ? LucideIcons.eye : LucideIcons.eyeOff,
                ),
                onPressed: () =>
                    setState(() => obscureConfirm = !obscureConfirm),
              ),
            ),
            validator: (value) =>
                value == password.text ? null : T.t('Passwords do not match'),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: resendCountdown > 0 || busy ? null : resend,
              icon: const Icon(LucideIcons.refreshCw, size: 14),
              label: Text(
                resendCountdown > 0
                    ? '${T.t('Resend code')} (${resendCountdown}s)'
                    : T.t('Resend code'),
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: busy ? null : reset,
            child: busy
                ? DairyMilkLoader.mini(color: Colors.white, size: 22)
                : Text(T.t('Reset password')),
          ),
        ],
      ),
    ),
  );
}
