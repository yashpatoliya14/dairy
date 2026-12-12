import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';

import 'package:dairy/app/app.dart';
import 'package:dairy/features/auth/widgets/auth_message.dart';

/// First screen of a new account: default liters per customer and price of 1 liter, saved to Settings.
class MilkDefaultsSetupPage extends StatefulWidget {
  const MilkDefaultsSetupPage({super.key, required this.api});
  final ApiService api;

  @override
  State<MilkDefaultsSetupPage> createState() => _MilkDefaultsSetupPageState();
}

class _MilkDefaultsSetupPageState extends State<MilkDefaultsSetupPage> {
  final formKey = GlobalKey<FormState>();
  final liters = TextEditingController();
  final price = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    liters.dispose();
    price.dispose();
    super.dispose();
  }

  static String? _positive(String? v) {
    final n = double.tryParse((v ?? '').trim());
    if (n == null) return T.t('Required');
    if (n <= 0) return T.t('Enter a number above 0');
    return null;
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await widget.api.updateSettings(
        defaultLiters: double.parse(liters.text.trim()),
        defaultPrice: double.parse(price.text.trim()),
      );
      await widget.api.savePendingSetup(null);
      await openDashboard(widget.api);
    } catch (error) {
      if (mounted) showAuthMessage(context, error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration field(String label, IconData icon, String suffix) =>
        InputDecoration(
          labelText: T.t(label),
          prefixIcon: Icon(icon, size: 18),
          suffixText: suffix,
          filled: true,
          fillColor: const Color(0xfff8fafc),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        );
    final number = [
      FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
    ];
    return Scaffold(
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
                      LucideIcons.milk,
                      size: 44,
                      color: Color(0xff15803d),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      T.t('Milk defaults'),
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
                        'Enter your default milk per customer (liters) and price for 1 liter. New customers get these values.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: liters,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textInputAction: TextInputAction.next,
                      inputFormatters: number,
                      decoration: field(
                        'Default milk per customer',
                        LucideIcons.milk,
                        'L',
                      ),
                      validator: _positive,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: price,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textInputAction: TextInputAction.done,
                      inputFormatters: number,
                      onFieldSubmitted: (_) => busy ? null : save(),
                      decoration: field(
                        'Price for 1 liter',
                        LucideIcons.indianRupee,
                        '₹',
                      ),
                      validator: _positive,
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
                          ? DairyMilkLoader.mini(color: Colors.white, size: 22)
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
            ),
          ),
        ),
      ),
    );
  }
}
