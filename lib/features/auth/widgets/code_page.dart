import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';


import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/ui/ui.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';

import 'package:dairy/ui/layout.dart';

class CodePage extends StatelessWidget {
  const CodePage({
    super.key,
    required this.title,
    required this.description,
    required this.controller,
    required this.buttonText,
    required this.busy,
    required this.onSubmit,
    required this.onResend,
    this.resendCountdown = 0,
  });
  final String title;
  final String description;
  final TextEditingController controller;
  final String buttonText;
  final bool busy;
  final VoidCallback onSubmit;
  final VoidCallback onResend;
  final int resendCountdown;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: AppHeaderTitle(icon: LucideIcons.shieldCheck, child: Text(title)),
    ),
    body: ListView(
      padding: pagePadding(context),
      children: [
        Text(
          description,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Colors.grey.shade700),
        ),
        const SizedBox(height: 20),
        TextField(
          textInputAction: TextInputAction.done,
          controller: controller,
          keyboardType: TextInputType.number,
          maxLength: 6,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            letterSpacing: 8,
          ),
          onChanged: (val) {
            if (val.trim().length == 6 && !busy) onSubmit();
          },
          decoration: InputDecoration(
            labelText: T.t('6-digit code'),
            hintText: '123456',
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: resendCountdown > 0 || busy ? null : onResend,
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
          onPressed: busy ? null : onSubmit,
          child: busy
              ? DairyMilkLoader.mini(color: Colors.white, size: 22)
              : Text(buttonText),
        ),
      ],
    ),
  );
}
