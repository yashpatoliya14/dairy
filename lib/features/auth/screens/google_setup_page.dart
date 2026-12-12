import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';

import 'package:dairy/core/utils/validators.dart';
import 'package:dairy/app/app.dart';
import 'package:dairy/features/auth/screens/milk_defaults_setup_page.dart';
import 'package:dairy/features/auth/widgets/auth_message.dart';
import 'package:dairy/ui/app_nav.dart';

/// After Google sign-in: name (prefilled from Google), dairy name and mobile, until the account has a mobile.
/// With [setupToken] (a new Google email) the account is created only when this page is submitted.
class GoogleSetupPage extends StatefulWidget {
  const GoogleSetupPage({
    super.key,
    required this.api,
    this.setupToken,
    this.firstName = '',
    this.lastName = '',
  });
  final ApiService api;
  final String? setupToken;
  final String firstName, lastName;

  @override
  State<GoogleSetupPage> createState() => _GoogleSetupPageState();
}

class _GoogleSetupPageState extends State<GoogleSetupPage> {
  final formKey = GlobalKey<FormState>();
  late final firstName = TextEditingController(text: widget.firstName);
  late final lastName = TextEditingController(text: widget.lastName);
  final dairyName = TextEditingController();
  final phone = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    firstName.dispose();
    lastName.dispose();
    dairyName.dispose();
    phone.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final token = widget.setupToken;
      if (token != null) {
        await widget.api.completeGoogleSignup(
          setupToken: token,
          firstName: firstName.text.trim(),
          lastName: lastName.text.trim(),
          dairyName: dairyName.text.trim(),
          phoneNumber: phone.text.trim(),
        );
        await widget.api.savePendingSetup({'step': 'defaults'});
        replaceAllPages(() => MilkDefaultsSetupPage(api: widget.api));
      } else {
        await widget.api.updateProfile(
          firstName: firstName.text.trim(),
          lastName: lastName.text.trim(),
          dairyName: dairyName.text.trim(),
          phoneNumber: phone.text.trim(),
        );
        await widget.api.savePendingSetup(null);
        await openDashboard(widget.api);
      }
    } catch (error) {
      if (mounted) showAuthMessage(context, error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  InputDecoration _field(
    String label,
    IconData icon, {
    String? hint,
    String? prefix,
  }) => InputDecoration(
    labelText: T.t(label),
    hintText: hint,
    prefixIcon: Icon(icon, size: 18),
    prefixText: prefix,
    prefixStyle: const TextStyle(
      fontWeight: FontWeight.w600,
      color: Color(0xff111827),
    ),
    filled: true,
    fillColor: const Color(0xfff8fafc),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xffcbd5e1)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xff166534), width: 2),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfff8fafc),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    LucideIcons.store,
                    size: 44,
                    color: Color(0xff15803d),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    T.t('Set up your dairy'),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xff0f172a),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    T.t(
                      'Add your dairy name and mobile number to get started.',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xffe2e8f0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: firstName,
                                textInputAction: TextInputAction.next,
                                textCapitalization: TextCapitalization.words,
                                decoration: _field(
                                  'First name',
                                  LucideIcons.user,
                                ),
                                validator: requiredField,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: lastName,
                                textInputAction: TextInputAction.next,
                                textCapitalization: TextCapitalization.words,
                                decoration: _field(
                                  'Last name',
                                  LucideIcons.user,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: dairyName,
                          textInputAction: TextInputAction.next,
                          textCapitalization: TextCapitalization.words,
                          decoration: _field('Dairy name', LucideIcons.store),
                          validator: requiredField,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: phone,
                          keyboardType: TextInputType.phone,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => busy ? null : save(),
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(10),
                          ],
                          decoration: _field(
                            'Mobile number',
                            LucideIcons.phone,
                            hint: '9876543210',
                            prefix: '+91 ',
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return T.t('Required');
                            }
                            if (v.trim().length != 10) {
                              return T.t(
                                'Enter a valid 10-digit mobile number',
                              );
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 18),
                        FilledButton(
                          onPressed: busy ? null : save,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xff166534),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: busy
                              ? DairyMilkLoader.mini(
                                  color: Colors.white,
                                  size: 22,
                                )
                              : Text(
                                  T.t('Continue'),
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
