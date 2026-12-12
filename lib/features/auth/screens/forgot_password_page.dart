import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/ui/ui.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';

import 'package:dairy/core/utils/validators.dart';
import 'package:dairy/features/auth/screens/reset_password_page.dart';
import 'package:dairy/features/auth/widgets/auth_message.dart';
import 'package:dairy/ui/layout.dart';

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key, required this.api, this.initialEmail});
  final ApiService api;
  final String? initialEmail;

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final formKey = GlobalKey<FormState>();
  late final TextEditingController email;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    email = TextEditingController(text: widget.initialEmail ?? '');
  }

  @override
  void dispose() {
    email.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!formKey.currentState!.validate()) return;
    final targetEmail = email.text.trim();
    setState(() => busy = true);
    try {
      await widget.api.requestPasswordReset(targetEmail);
      if (!mounted) return;
      await openPage(
        () => ResetPasswordPage(api: widget.api, email: targetEmail),
      );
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
        child: Text(T.t('Forgot password')),
      ),
    ),
    body: Form(
      key: formKey,
      child: ListView(
        padding: pagePadding(context),
        children: [
          Text(
            T.t(
              'Enter your registered email address to receive a 6-digit password reset code.',
            ),
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: Colors.grey.shade800),
          ),
          const SizedBox(height: 20),
          TextFormField(
            textInputAction: TextInputAction.next,
            controller: email,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: T.t('Email address'),
              prefixIcon: const Icon(LucideIcons.mail, size: 18),
              hintText: 'name@example.com',
            ),
            validator: (value) {
              final v = value?.trim() ?? '';
              if (v.isEmpty) return T.t('Required');
              return isValidEmail(v)
                  ? null
                  : T.t('Enter a valid email address');
            },
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: busy ? null : submit,
            icon: busy
                ? const SizedBox.shrink()
                : const Icon(LucideIcons.send, size: 18),
            label: busy
                ? DairyMilkLoader.mini(color: Colors.white, size: 22)
                : Text(T.t('Send reset code')),
          ),
        ],
      ),
    ),
  );
}
