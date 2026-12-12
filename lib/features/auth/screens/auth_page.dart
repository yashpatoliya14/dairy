import 'package:flutter/foundation.dart'
    show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/ui/ui.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';
import 'package:dairy/features/settings/widgets/support_bottom_sheet.dart';

import 'package:dairy/core/utils/validators.dart';
import 'package:dairy/app/app.dart';
import 'package:dairy/features/auth/screens/google_setup_page.dart';
import 'package:dairy/features/auth/screens/verify_email_page.dart';
import 'package:dairy/features/auth/screens/forgot_password_page.dart';

/// Web OAuth client ID from Google Cloud; Google signs the ID token for it and the server checks it.
const googleWebClientId =
    '194931445554-lk6nnuelqbb8jtgapq8so9a4vdtjd5g3.apps.googleusercontent.com';

class AuthPage extends ConsumerStatefulWidget {
  const AuthPage({super.key, required this.api, this.initialEmail});
  final ApiService api;
  final String? initialEmail;
  @override
  ConsumerState<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends ConsumerState<AuthPage> {
  bool signup = false, busy = false;
  // Google has its own spinner, on its own button (the Log in button keeps its label).
  bool googleBusy = false;
  bool get working => busy || googleBusy;
  bool obscurePassword = true;
  final formKey = GlobalKey<FormState>();
  final firstName = TextEditingController();
  final lastName = TextEditingController();
  final phone = TextEditingController();
  late final TextEditingController email;
  final password = TextEditingController();
  final dairyName = TextEditingController();

  @override
  void initState() {
    super.initState();
    email = TextEditingController(text: widget.initialEmail ?? '');
    if (widget.initialEmail == null || widget.initialEmail!.trim().isEmpty) {
      widget.api.getLastAccountEmail().then((saved) {
        if (saved != null &&
            saved.isNotEmpty &&
            mounted &&
            email.text.trim().isEmpty) {
          setState(() => email.text = saved);
        }
      });
    }
    // The app was closed on the Google setup page: open it again (Back still returns here).
    final pending = widget.api.pendingSetup;
    if (pending?['step'] == 'google') {
      final exp = ApiService.extractJwtExpiry('${pending!['setupToken']}');
      if (exp != null && DateTime.now().isBefore(exp)) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _openGoogleSetup(pending));
      } else {
        widget.api.savePendingSetup(null); // expired: sign in with Google again
      }
    }
  }

  /// Name, dairy name and mobile after Google sign-in. With a setup token (new email) nothing is
  /// saved yet, so Back returns here; an older half-made account is signed in, so it replaces all.
  void _openGoogleSetup(Map<String, dynamic> step) {
    final setupToken = step['setupToken'] as String?;
    final page = GoogleSetupPage(
      api: widget.api,
      setupToken: setupToken,
      firstName: '${step['firstName'] ?? ''}',
      lastName: '${step['lastName'] ?? ''}',
    );
    if (setupToken != null) {
      openPage(() => page);
    } else {
      replaceAllPages(() => page);
    }
  }

  Future<void> submit() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      if (signup) {
        final targetEmail = email.text.trim();
        await widget.api.signup(
          firstName.text.trim(),
          lastName.text.trim(),
          targetEmail,
          password.text,
          dairyName.text.trim(),
          phoneNumber: phone.text.trim(),
        );
        await widget.api.saveLastAccountEmail(targetEmail);
        if (!mounted) return;
        setState(() => busy = false);
        await openPage(
          () => VerifyEmailPage(api: widget.api, email: targetEmail),
        );
        return;
      } else {
        final res = await widget.api.login(email.text.trim(), password.text);
        await widget.api.saveLastAccountEmail(email.text.trim());
        await _openDashboard();
        _welcomeBackIfRestored(res);
        return;
      }
    } catch (error) {
      final errStr = error.toString();
      if (errStr.contains('verify your email') ||
          errStr.contains('Email not verified')) {
        final targetEmail = email.text.trim();
        if (targetEmail.isNotEmpty) {
          openPage(() => VerifyEmailPage(api: widget.api, email: targetEmail));
          return;
        }
      }
      if (mounted) _showMessage(errStr);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _openDashboard() async {
    if (mounted) await openDashboard(widget.api);
  }

  /// Google account picker, then the server signs in or creates the account (no email code needed).
  Future<void> continueWithGoogle() async {
    setState(() => googleBusy = true);
    try {
      final google = GoogleSignIn.instance;
      await google.initialize(serverClientId: googleWebClientId);
      await google.signOut(); // always show the account picker, so another account can be chosen
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw Exception(T.t('Google sign-in failed. Please try again.'));
      }
      final res = await widget.api.googleLogin(idToken);
      final signedInEmail = (res['user'] as Map?)?['email'];
      await widget.api.saveLastAccountEmail(
        '${signedInEmail ?? account.email}',
      );
      if (res['needsSetup'] == true) {
        final user = (res['user'] as Map?) ?? const {};
        final setupToken = res['setupToken'] as String?;
        // Remembered, so closing the app on the setup page reopens it there.
        final step = {
          'step': setupToken != null ? 'google' : 'profile',
          'setupToken': ?setupToken,
          'firstName': '${user['firstName'] ?? ''}',
          'lastName': '${user['lastName'] ?? ''}',
        };
        await widget.api.savePendingSetup(step);
        _openGoogleSetup(step);
      } else {
        await _openDashboard();
        _welcomeBackIfRestored(res);
      }
    } on GoogleSignInException catch (e) {
      if (e.code != GoogleSignInExceptionCode.canceled && mounted) {
        _showMessage(T.t('Google sign-in failed. Please try again.'));
      }
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => googleBusy = false);
    }
  }

  /// Signing in to an account deleted in the app restores it: say so once.
  void _welcomeBackIfRestored(Map<String, dynamic> res) {
    if (res['restored'] == true) {
      showSnack(T.t('Welcome back'), T.t('Your account is active again.'));
    }
  }

  void _showMessage(String message) => showSnack(
    T.t('Unable to continue'),
    message,
    margin: const EdgeInsets.all(16),
  );

  @override
  Widget build(BuildContext context) {
    final currentLanguage = ref.watch(languageProvider);

    return Scaffold(
      backgroundColor: const Color(0xfff8fafc),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                children: [
                  // Top Row: Language Quick Switcher
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      PopupMenuButton<String>(
                          onSelected: (code) => ref
                              .read(languageProvider.notifier)
                              .setLanguage(code),
                          tooltip: T.t('Language & localization'),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: const Color(0xffe2e8f0),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.globe,
                                  size: 14,
                                  color: Color(0xff166534),
                                ),
                                const SizedBox(width: 6),
                                Builder(builder: (context) {
                                  final current = currentLanguage;
                                  final label = current == 'gu'
                                      ? 'ગુજરાતી'
                                      : current == 'hi'
                                      ? 'हिन्दी'
                                      : 'English';
                                  return Text(
                                    label,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xff166534),
                                    ),
                                  );
                                }),
                                const SizedBox(width: 4),
                                const Icon(
                                  LucideIcons.chevronDown,
                                  size: 12,
                                  color: Color(0xff166534),
                                ),
                              ],
                            ),
                          ),
                          itemBuilder: (ctx) => [
                            const PopupMenuItem(
                              value: 'en',
                              child: Text('English'),
                            ),
                            const PopupMenuItem(
                              value: 'gu',
                              child: Text('ગુજરાતી (Gujarati)'),
                            ),
                            const PopupMenuItem(
                              value: 'hi',
                              child: Text('हिन्दी (Hindi)'),
                            ),
                          ],
                        ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // Brand Hero Header
                  const AppLogo(size: 76),

                  const SizedBox(height: 14),

                  Text(
                    'Dairy Desk',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xff0f172a),
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    T.t(
                      signup
                          ? 'Create your dairy account'
                          : 'Welcome back to your dairy desk',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey.shade600,
                      fontWeight: FontWeight.w500,
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Modern Form Container Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xffe2e8f0)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Form(
                      key: formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SegmentedButton<bool>(
                            style: ButtonStyle(
                              backgroundColor:
                                  WidgetStateProperty.resolveWith<Color>((
                                    states,
                                  ) {
                                    if (states.contains(WidgetState.selected)) {
                                      return Colors.white;
                                    }
                                    return const Color(0xfff1f5f9);
                                  }),
                              foregroundColor:
                                  WidgetStateProperty.resolveWith<Color>((
                                    states,
                                  ) {
                                    if (states.contains(WidgetState.selected)) {
                                      return const Color(0xff166534);
                                    }
                                    return const Color(0xff64748b);
                                  }),
                              elevation:
                                  WidgetStateProperty.resolveWith<double>((
                                    states,
                                  ) {
                                    if (states.contains(WidgetState.selected)) {
                                      return 1.5;
                                    }
                                    return 0;
                                  }),
                              side: const WidgetStatePropertyAll(
                                BorderSide(color: Color(0xffe2e8f0)),
                              ),
                              shape: WidgetStatePropertyAll(
                                RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                            showSelectedIcon: false,
                            segments: [
                              ButtonSegment(
                                value: false,
                                label: Text(
                                  T.t('Log in'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text(
                                  T.t('Create account'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                            selected: {signup},
                            onSelectionChanged: working
                                ? null
                                : (selection) =>
                                      setState(() => signup = selection.first),
                          ),

                          const SizedBox(height: 20),

                          if (signup) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    textInputAction: TextInputAction.next,
                                    controller: firstName,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    decoration: InputDecoration(
                                      labelText: T.t('First name'),
                                      prefixIcon: const Icon(
                                        LucideIcons.user,
                                        size: 18,
                                      ),
                                      filled: true,
                                      fillColor: const Color(0xfff8fafc),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: const BorderSide(
                                          color: Color(0xffcbd5e1),
                                        ),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: const BorderSide(
                                          color: Color(0xff166534),
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                    validator: requiredField,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextFormField(
                                    textInputAction: TextInputAction.next,
                                    controller: lastName,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    decoration: InputDecoration(
                                      labelText: T.t('Last name'),
                                      prefixIcon: const Icon(
                                        LucideIcons.user,
                                        size: 18,
                                      ),
                                      filled: true,
                                      fillColor: const Color(0xfff8fafc),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: const BorderSide(
                                          color: Color(0xffcbd5e1),
                                        ),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: const BorderSide(
                                          color: Color(0xff166534),
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                    validator: requiredField,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              textInputAction: TextInputAction.next,
                              controller: dairyName,
                              textCapitalization: TextCapitalization.words,
                              decoration: InputDecoration(
                                labelText: T.t('Dairy name'),
                                prefixIcon: const Icon(
                                  LucideIcons.store,
                                  size: 18,
                                ),
                                filled: true,
                                fillColor: const Color(0xfff8fafc),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: Color(0xffcbd5e1),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: Color(0xff166534),
                                    width: 2,
                                  ),
                                ),
                              ),
                              validator: requiredField,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              textInputAction: TextInputAction.next,
                              controller: phone,
                              keyboardType: TextInputType.phone,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(10),
                              ],
                              decoration: InputDecoration(
                                labelText: T.t('Mobile number'),
                                hintText: '9876543210',
                                prefixIcon: const Icon(
                                  LucideIcons.phone,
                                  size: 18,
                                ),
                                prefixText: '+91 ',
                                prefixStyle: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xff111827),
                                ),
                                filled: true,
                                fillColor: const Color(0xfff8fafc),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: Color(0xffcbd5e1),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: Color(0xff166534),
                                    width: 2,
                                  ),
                                ),
                              ),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) {
                                  return T.t('Required');
                                }
                                final digits = v.replaceAll(RegExp(r'\D'), '');
                                if (digits.length != 10) {
                                  return T.t(
                                    'Enter a valid 10-digit mobile number',
                                  );
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 14),
                          ],

                          // Email or Mobile Field
                          TextFormField(
                            textInputAction: TextInputAction.next,
                            controller: email,
                            keyboardType: signup
                                ? TextInputType.emailAddress
                                : TextInputType.text,
                            decoration: InputDecoration(
                              labelText: signup
                                  ? T.t('Email address')
                                  : T.t('Email address or mobile number'),
                              prefixIcon: Icon(
                                signup
                                    ? LucideIcons.mail
                                    : LucideIcons.userCheck,
                                size: 18,
                              ),
                              filled: true,
                              fillColor: const Color(0xfff8fafc),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                  color: Color(0xffcbd5e1),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                  color: Color(0xff166534),
                                  width: 2,
                                ),
                              ),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return T.t('Required');
                              }
                              final val = v.trim();
                              if (signup) {
                                return isValidEmail(val)
                                    ? null
                                    : T.t('Enter a valid email');
                              }
                              if (val.contains('@')) {
                                return isValidEmail(val)
                                    ? null
                                    : T.t('Enter a valid email');
                              }
                              final digits = val.replaceAll(RegExp(r'\D'), '');
                              if (digits.length >= 10 && digits.length <= 15) {
                                return null;
                              }
                              return T.t(
                                'Enter a valid email or 10-digit mobile number',
                              );
                            },
                          ),

                          const SizedBox(height: 14),

                          // Password Field
                          TextFormField(
                            textInputAction: TextInputAction.done,
                            controller: password,
                            obscureText: obscurePassword,
                            decoration: InputDecoration(
                              labelText: T.t('Password'),
                              prefixIcon: const Icon(
                                LucideIcons.lock,
                                size: 18,
                              ),
                              filled: true,
                              fillColor: const Color(0xfff8fafc),
                              helperText: signup
                                  ? T.t(
                                      'Minimum 6 characters, 1 number, 1 special character',
                                    )
                                  : null,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                  color: Color(0xffcbd5e1),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                  color: Color(0xff166534),
                                  width: 2,
                                ),
                              ),
                              suffixIcon: IconButton(
                                tooltip: obscurePassword
                                    ? T.t('Show password')
                                    : T.t('Hide password'),
                                icon: Icon(
                                  obscurePassword
                                      ? LucideIcons.eye
                                      : LucideIcons.eyeOff,
                                  size: 18,
                                ),
                                onPressed: () => setState(
                                  () => obscurePassword = !obscurePassword,
                                ),
                              ),
                            ),
                            validator: (v) =>
                                signup ? strongPasswordError(v) : requiredField(v),
                          ),

                          if (!signup) ...[
                            const SizedBox(height: 4),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xff166534),
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: working
                                    ? null
                                    : () => openPage(
                                        () => ForgotPasswordPage(
                                          api: widget.api,
                                          initialEmail: email.text.trim(),
                                        ),
                                      ),
                                icon: const Icon(
                                  LucideIcons.keyRound,
                                  size: 13,
                                ),
                                label: Text(
                                  T.t('Forgot password?'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                          ],

                          const SizedBox(height: 16),

                          // Submit Button
                          FilledButton(
                            onPressed: working ? null : submit,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xff166534),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 2,
                            ),
                            child: busy
                                ? DairyMilkLoader.mini(
                                    color: Colors.white,
                                    size: 22,
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        signup
                                            ? LucideIcons.userPlus
                                            : LucideIcons.logIn,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        T.t(
                                          signup ? 'Create account' : 'Log in',
                                        ),
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),

                          if (!kIsWeb) ...[
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                const Expanded(child: Divider()),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  child: Text(
                                    T.t('or'),
                                    style: const TextStyle(color: Colors.grey),
                                  ),
                                ),
                                const Expanded(child: Divider()),
                              ],
                            ),
                            const SizedBox(height: 14),
                            // Google's own button style: white, grey outline, the four-colour G.
                            OutlinedButton(
                              onPressed: working ? null : continueWithGoogle,
                              style: OutlinedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: const Color(0xff1f1f1f),
                                disabledForegroundColor: const Color(0xff1f1f1f),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 13,
                                  horizontal: 16,
                                ),
                                side: const BorderSide(
                                  color: Color(0xff747775),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: googleBusy
                                        ? const CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            color: Color(0xff4285f4),
                                          )
                                        : SvgPicture.asset('assets/google_g.svg'),
                                  ),
                                  const SizedBox(width: 12),
                                  Flexible(
                                    child: Text(
                                      T.t(googleBusy ? 'Signing in...' : 'Continue with Google'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Need Help? Contact Support Button
                  InkWell(
                    onTap: () => SupportHelper.showSupportSheet(context),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.headphones,
                            size: 14,
                            color: Color(0xff166534),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              T.t('Need help? Contact Support'),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xff166534),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
