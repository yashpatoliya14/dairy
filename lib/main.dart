import 'package:flutter/foundation.dart'
    show kIsWeb, kReleaseMode, defaultTargetPlatform, TargetPlatform;
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'dart:async';

import 'controllers/app_controller.dart';
import 'controllers/dashboard_controller.dart';
import 'services/app_language.dart';
import 'services/customer_search.dart';
import 'services/whatsapp_app.dart';
import 'services/app_update_service.dart';
import 'services/api_service.dart';
import 'services/resume_refresh.dart';
import 'services/notification_service.dart';
import 'ui/ui.dart';
import 'views/app_update_screen.dart';
import 'views/bulk_add_customers_screen.dart';
import 'widgets/dairy_milk_loader.dart';
import 'widgets/balance_overview_card.dart';
import 'widgets/dashboard_screen.dart';
import 'widgets/milk_entry_dialog.dart';
import 'widgets/monthly_entries_screen.dart';
import 'widgets/paged_list_view.dart';
import 'widgets/plan_widgets.dart';
import 'widgets/send_whatsapp_bill_sheet.dart';
import 'widgets/reminder_settings_sheet.dart';
import 'widgets/payment_qr_tile.dart';
import 'widgets/support_bottom_sheet.dart';
import 'widgets/voice_entry_sheet.dart';
import 'widgets/whatsapp_messaging_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Portrait on phones only. Tablets and foldables may rotate and resize (Play: large-screen support;
  // Android 16 ignores orientation locks there anyway).
  final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
  final shortestSide = view == null
      ? 0.0
      : (view.physicalSize / view.devicePixelRatio).shortestSide;
  if (shortestSide < 600) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }
  // Draw behind the status and navigation bars (Android 15 default); screens pad with SafeArea.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  try {
    await NotificationService.instance.initialize();
    await NotificationService.instance.requestPermissions();
  } catch (e) {
    debugPrint('NotificationService init error: $e');
  }
  // Release builds draw a widget that failed to build as an empty grey box ("blank screen").
  // Show what failed instead, so the user can go back and send us a screenshot.
  if (kReleaseMode) {
    ErrorWidget.builder = (details) => Material(
      color: Colors.white,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(LucideIcons.circleAlert, color: Colors.red, size: 40),
              const SizedBox(height: 12),
              Text(
                T.t(
                  'Something went wrong on this screen. Go back and try again.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                details.exceptionAsString(),
                textAlign: TextAlign.center,
                maxLines: 6,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }
  runApp(const DairyApp());
}

/// Web OAuth client ID from Google Cloud; Google signs the ID token for it and the server checks it.
const googleWebClientId =
    '194931445554-lk6nnuelqbb8jtgapq8so9a4vdtjd5g3.apps.googleusercontent.com';

bool _isValidEmail(String email) {
  final trimmed = email.trim().toLowerCase();
  final regex = RegExp(
    r'^[a-zA-Z0-9.!#$%&’*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)+$',
  );
  if (!regex.hasMatch(trimmed)) return false;

  final parts = trimmed.split('@');
  if (parts.length != 2) return false;
  final local = parts[0];
  final domain = parts[1];

  if (local.isEmpty || local.length > 64) return false;
  if (domain.isEmpty || domain.length > 255) return false;
  if (local.contains('..') || domain.contains('..')) return false;

  final domainLabels = domain.split('.');
  if (domainLabels.length < 2) return false;
  final tld = domainLabels.last;
  if (tld.length < 2 || !RegExp(r'^[a-zA-Z]+$').hasMatch(tld)) return false;

  // Reject typos where numbers precede domain provider, like "426gmail.com"
  for (final label in domainLabels) {
    if (RegExp(r'^\d+[a-zA-Z]+$').hasMatch(label)) {
      return false;
    }
  }

  return true;
}

TextTheme _buildTextTheme(String language) {
  if (language == 'gu') {
    return GoogleFonts.notoSansGujaratiTextTheme().copyWith(
      displayLarge: GoogleFonts.notoSansGujarati(
        fontSize: 57,
        fontWeight: FontWeight.w700,
      ),
      displayMedium: GoogleFonts.notoSansGujarati(
        fontSize: 45,
        fontWeight: FontWeight.w700,
      ),
      displaySmall: GoogleFonts.notoSansGujarati(
        fontSize: 36,
        fontWeight: FontWeight.w700,
      ),
      headlineMedium: GoogleFonts.notoSansGujarati(
        fontSize: 28,
        fontWeight: FontWeight.w700,
      ),
      headlineSmall: GoogleFonts.notoSansGujarati(
        fontSize: 24,
        fontWeight: FontWeight.w700,
      ),
    );
  } else if (language == 'hi') {
    return GoogleFonts.notoSansDevanagariTextTheme().copyWith(
      displayLarge: GoogleFonts.notoSansDevanagari(
        fontSize: 57,
        fontWeight: FontWeight.w700,
      ),
      displayMedium: GoogleFonts.notoSansDevanagari(
        fontSize: 45,
        fontWeight: FontWeight.w700,
      ),
      displaySmall: GoogleFonts.notoSansDevanagari(
        fontSize: 36,
        fontWeight: FontWeight.w700,
      ),
      headlineMedium: GoogleFonts.notoSansDevanagari(
        fontSize: 28,
        fontWeight: FontWeight.w700,
      ),
      headlineSmall: GoogleFonts.notoSansDevanagari(
        fontSize: 24,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  return GoogleFonts.dmSansTextTheme().copyWith(
    displayLarge: GoogleFonts.manrope(
      fontSize: 57,
      fontWeight: FontWeight.w700,
    ),
    displayMedium: GoogleFonts.manrope(
      fontSize: 45,
      fontWeight: FontWeight.w700,
    ),
    displaySmall: GoogleFonts.manrope(
      fontSize: 36,
      fontWeight: FontWeight.w700,
    ),
    headlineMedium: GoogleFonts.manrope(
      fontSize: 28,
      fontWeight: FontWeight.w700,
    ),
    headlineSmall: GoogleFonts.manrope(
      fontSize: 24,
      fontWeight: FontWeight.w700,
    ),
  );
}

/// The app theme, shared with widget tests so they lay out like the real app
/// (e.g. FilledButton's full-width minimum size).
ThemeData appTheme(String currentLang) => ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: AppColors.brand,
    primary: AppColors.brandDark,
  ),
  scaffoldBackgroundColor: AppColors.page,
  textTheme: _buildTextTheme(currentLang),
  appBarTheme: const AppBarTheme(
    centerTitle: false,
    elevation: 0,
    backgroundColor: Color(0xff1b4d36),
    foregroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    iconTheme: IconThemeData(color: Colors.white),
    actionsIconTheme: IconThemeData(color: Colors.white),
    titleTextStyle: TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.bold,
      color: Colors.white,
    ),
    // No statusBarColor: setting it calls Window.setStatusBarColor, deprecated in Android 15
    // (edge-to-edge bars are transparent anyway). Only the icon colours are set.
    systemOverlayStyle: SystemUiOverlayStyle(
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ),
  ),
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: const Color(0xff1b4d36),
    surfaceTintColor: Colors.transparent,
    elevation: 8,
    indicatorColor: const Color(0xff2d7a55),
    labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    iconTheme: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return const IconThemeData(color: Colors.white, size: 22);
      }
      return const IconThemeData(color: Color(0xffc2e7cf), size: 22);
    }),
    labelTextStyle: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        );
      }
      return const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: Color(0xffc2e7cf),
      );
    }),
  ),
  cardTheme: const CardThemeData(
    color: AppColors.surface,
    elevation: 0,
    margin: EdgeInsets.symmetric(vertical: 5),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppRadius.lg)),
      side: BorderSide(color: AppColors.line),
    ),
  ),
  // Buttons, dialogs, sheets and snackbars all take their look from lib/ui/tokens.dart, so the
  // Material widgets not yet moved to AppButton / AppDialog still match them.
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: AppColors.brand,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(52),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
    ),
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      backgroundColor: AppColors.brand,
      foregroundColor: Colors.white,
      elevation: 0,
      minimumSize: const Size(64, 48),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: AppColors.brand,
      minimumSize: const Size(64, 48),
      side: const BorderSide(color: AppColors.brand, width: 1.2),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: AppColors.brand,
      minimumSize: const Size(48, 44),
      textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
    ),
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: AppColors.surface,
    surfaceTintColor: Colors.transparent,
    showDragHandle: false,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
  ),
  snackBarTheme: SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    backgroundColor: AppColors.ink,
    contentTextStyle: const TextStyle(
      color: Colors.white,
      fontSize: 14,
      fontWeight: FontWeight.w500,
    ),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.sm),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xff2d7a55)),
    ),
  ),
  dialogTheme: DialogThemeData(
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.xl),
    ),
    elevation: 8,
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    titleTextStyle: const TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.bold,
      color: AppColors.ink,
    ),
  ),
  useMaterial3: true,
);

class DairyApp extends StatelessWidget {
  const DairyApp({super.key});

  static final api = ApiService();

  @override
  Widget build(BuildContext context) {
    final appController = Get.put(
      AppController(api, authPageBuilder: (api) => AuthPage(api: api)),
      permanent: true,
    );
    final languageController = Get.put(
      AppLanguageController(),
      permanent: true,
    );
    return Obx(() {
      final currentLang = languageController.language.value;
      return GetMaterialApp(
        title: 'Dairy Desk',
        debugShowCheckedModeBanner: false,
        theme: appTheme(currentLang),
        defaultTransition: Transition.cupertino,
        // Text scale capped at 1.3x, the size test/responsive_test.dart verifies on a 320dp phone.
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: DairyMilkOverlay(child: child ?? const SizedBox.shrink()),
        ),
        getPages: [
          GetPage(
            name: '/auth',
            page: () => AuthPage(api: api),
          ),
          GetPage(
            name: '/dashboard',
            page: () => Dashboard(api: api),
          ),
        ],
        home: Obx(() {
          // Only blank for the instant it takes to read the stored session.
          if (!appController.ready.value) return const Scaffold();
          final latest = appController.updateService.latestInfo.value;
          if (appController.updateService.hasUpdate.value && latest != null) {
            return AppUpdateScreen(
              info: latest,
              updateService: appController.updateService,
            );
          }
          return appController.api.hasSession
              ? Dashboard(api: api)
              : AuthPage(api: api);
        }),
      );
    });
  }
}

class AuthPage extends StatefulWidget {
  const AuthPage({super.key, required this.api, this.initialEmail});
  final ApiService api;
  final String? initialEmail;
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  bool signup = false, busy = false;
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
        await widget.api.login(email.text.trim(), password.text);
        await widget.api.saveLastAccountEmail(email.text.trim());
      }
      await _openDashboard();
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
    setState(() => busy = true);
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
        final page = GoogleSetupPage(
          api: widget.api,
          setupToken: setupToken,
          firstName: '${user['firstName'] ?? ''}',
          lastName: '${user['lastName'] ?? ''}',
        );
        // New account: nothing is saved yet, so back returns here. An older half-made one is signed in.
        if (setupToken != null) {
          openPage(() => page);
        } else {
          Get.offAll(() => page);
        }
      } else {
        await _openDashboard();
      }
    } on GoogleSignInException catch (e) {
      if (e.code != GoogleSignInExceptionCode.canceled && mounted) {
        _showMessage(T.t('Google sign-in failed. Please try again.'));
      }
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _showMessage(String message) => Get.snackbar(
    T.t('Unable to continue'),
    message,
    snackPosition: SnackPosition.BOTTOM,
    margin: const EdgeInsets.all(16),
  );

  @override
  Widget build(BuildContext context) {
    final langController = Get.isRegistered<AppLanguageController>()
        ? Get.find<AppLanguageController>()
        : null;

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
                      if (langController != null)
                        PopupMenuButton<String>(
                          onSelected: (code) =>
                              langController.setLanguage(code),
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
                                Obx(() {
                                  final current = langController.language.value;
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
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xffecfdf5), Color(0xffd1fae5)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: const Color(0xffa7f3d0),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xff059669)
                              .withValues(alpha: 0.15),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Icon(
                        LucideIcons.milk,
                        size: 38,
                        color: Color(0xff15803d),
                      ),
                    ),
                  ),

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
                            onSelectionChanged: busy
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
                                    validator: _required,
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
                                    validator: _required,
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
                              validator: _required,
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
                                return _isValidEmail(val)
                                    ? null
                                    : T.t('Enter a valid email');
                              }
                              if (val.contains('@')) {
                                return _isValidEmail(val)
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
                                signup ? _strongPasswordError(v) : _required(v),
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
                                onPressed: busy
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
                            onPressed: busy ? null : submit,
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
                            OutlinedButton.icon(
                              onPressed: busy ? null : continueWithGoogle,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xff1f2937),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 13,
                                ),
                                side: const BorderSide(
                                  color: Color(0xffd1d5db),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Text(
                                'G',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xff4285f4),
                                ),
                              ),
                              label: Text(
                                T.t('Continue with Google'),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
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
                          Text(
                            T.t('Need help? Contact Support'),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xff166534),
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

/// Loads the dashboard data (up to 8 s), then replaces every screen with the dashboard.
Future<void> openDashboard(ApiService api) async {
  final dashCtrl = Get.isRegistered<DashboardController>()
      ? Get.find<DashboardController>()
      : Get.put(DashboardController(api));
  await dashCtrl.load().timeout(
    const Duration(seconds: 8),
    onTimeout: () => null,
  );
  Get.offAll(() => Dashboard(api: api));
}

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
        Get.offAll(() => MilkDefaultsSetupPage(api: widget.api));
      } else {
        await widget.api.updateProfile(
          firstName: firstName.text.trim(),
          lastName: lastName.text.trim(),
          dairyName: dairyName.text.trim(),
          phoneNumber: phone.text.trim(),
        );
        await openDashboard(widget.api);
      }
    } catch (error) {
      if (mounted) _showAuthMessage(context, error);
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
                                validator: _required,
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
                          validator: _required,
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
      await openDashboard(widget.api);
    } catch (error) {
      if (mounted) _showAuthMessage(context, error);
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
      // A just-verified email is a new account: ask its milk defaults first.
      if (mounted) Get.offAll(() => MilkDefaultsSetupPage(api: widget.api));
    } catch (error) {
      if (mounted) _showAuthMessage(context, error);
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
      if (mounted) _showAuthMessage(context, error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _CodePage(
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
      if (mounted) _showAuthMessage(context, error);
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
        padding: _pagePadding(context),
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
              return _isValidEmail(v)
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
      if (mounted) _showAuthMessage(context, error);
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
      if (mounted) _showAuthMessage(context, error);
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
        padding: _pagePadding(context),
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
            validator: _strongPasswordError,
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

class _CodePage extends StatelessWidget {
  const _CodePage({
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
      padding: _pagePadding(context),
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

void _showAuthMessage(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
}

// Bottom bar tabs indexed by page id; AppController.navOrder holds the user's order.
const _navTabIcons = [
  LucideIcons.layoutDashboard,
  LucideIcons.users,
  LucideIcons.messageCircle,
  LucideIcons.settings,
];
const _navTabLabels = ['Home', 'Customers', 'Messages', 'Settings'];

/// Round mic in the middle of the bottom bar: opens voice milk entry.
class _VoiceNavButton extends StatelessWidget {
  const _VoiceNavButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Semantics(
        button: true,
        label: T.t('Voice entry'),
        child: Material(
          color: Colors.white,
          shape: const CircleBorder(),
          elevation: 3,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: const SizedBox(
              width: 52,
              height: 52,
              child: Icon(
                LucideIcons.mic,
                color: AppColors.brandDark,
                size: 26,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key, required this.api});
  final ApiService api;

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  // Page id of the open tab; null opens the first tab of the user's bottom bar order.
  int? _currentTab;

  /// Back in the app after a while: reload the visible tab (the dashboard itself reloads in AppController).
  void _onAppResumed() {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final order = Get.isRegistered<AppController>()
        ? Get.find<AppController>().navOrder.toList()
        : const [0, 1, 2, 3];
    switch (_currentTab ?? order.first) {
      case 1:
        controller.loadCustomers();
      case 2:
        _messagesKey.currentState
            ?.reload(); // quiet: the list stays while it reloads
      case 3:
        controller.loadSettings();
    }
  }

  @override
  void dispose() {
    ResumeRefresh.ticks.removeListener(_onAppResumed);
    ApiService.dataChanged.removeListener(_onDataChanged);
    _dataChangedDebounce?.cancel();
    super.dispose();
  }

  Timer? _dataChangedDebounce;

  /// Something was added, edited, deleted or paid: reload every panel quietly (several saves in a row reload once).
  void _onDataChanged() {
    _dataChangedDebounce?.cancel();
    _dataChangedDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      final path = ApiService.lastChangedPath;
      controller.loadCustomers();
      controller.loadTodaySummary();
      if (path.startsWith('/settings') || path.startsWith('/api/')) {
        controller.loadSettings();
      }
      _messagesKey.currentState?.reload();
    });
  }

  late final DashboardController controller;
  final GlobalKey<WhatsAppMessagingScreenState> _messagesKey =
      GlobalKey<WhatsAppMessagingScreenState>();

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(widget.api));
    ResumeRefresh.ticks.addListener(_onAppResumed);
    ApiService.dataChanged.addListener(_onDataChanged);

    if (Get.isRegistered<AppController>()) {
      final appCtrl = Get.find<AppController>();
      final latest = appCtrl.updateService.latestInfo.value;
      if (appCtrl.updateService.hasUpdate.value && latest != null) {
        appCtrl.updateService.navigateToUpdateScreen(latest);
        return;
      }
    }

    NotificationService.instance.initialize(
      onNotificationTap: (payload) {
        if (!mounted) return;
        if (payload == 'whatsapp_messages') {
          setState(() => _currentTab = 2);
          _messagesKey.currentState?.reload();
        } else if (payload == 'check_ledger') {
          setState(() => _currentTab = 0);
        } else if (payload == 'morning_delivery' ||
            payload == 'evening_delivery') {
          setState(() => _currentTab = 1);
        }
      },
    );
  }

  Future<void> _openAddCustomer(
    BuildContext context,
    DashboardController controller,
  ) async {
    // Fire background settings load without blocking UI navigation
    controller.loadSettings().catchError((_) {});
    final added = await openPage<bool>(
      () => CreateCustomerPage(
        api: widget.api,
        defaultLiters: controller.defaultLiters.value,
        defaultPrice: controller.defaultPrice.value,
      ),
    );
    if (added == true) {
      await controller.loadCustomers();
      await controller.loadTodaySummary();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (Get.isRegistered<AppController>()) {
        final appCtrl = Get.find<AppController>();
        final updateInfo = appCtrl.updateService.latestInfo.value;
        if (appCtrl.updateService.hasUpdate.value && updateInfo != null) {
          return AppUpdateScreen(
            info: updateInfo,
            updateService: appCtrl.updateService,
          );
        }
      }
      final List<int> order = Get.isRegistered<AppController>()
          ? Get.find<AppController>().navOrder.toList()
          : const [0, 1, 2, 3];
      final currentTab = _currentTab ?? order.first;
      // Bottom bar slots: the tabs with the voice entry mic (null) in the middle.
      final List<int?> slots = [...order.take(2), null, ...order.skip(2)];
      // Back on any main tab asks before leaving the app. Sheets, dialogs and inner screens are
      // routes above this one, so Back closes them first as usual.
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final exit = await showAppConfirm(
            context,
            title: T.t('Exit Dairy Desk?'),
            message: T.t(
              'Your entries are saved. You can open the app again any time.',
            ),
            icon: LucideIcons.logOut,
            cancelLabel: T.t('Stay'),
            confirmLabel: T.t('Exit'),
          );
          if (exit) await SystemNavigator.pop();
        },
        child: Scaffold(
          body: IndexedStack(
            index: currentTab,
            children: [
              DashboardScreen(
                api: widget.api,
                controller: controller,
                onNavigateTab: (tabIndex) {
                  if (tabIndex == 2) {
                    _messagesKey.currentState?.reload();
                  }
                  setState(() => _currentTab = tabIndex);
                },
                onOpenAddCustomer: () => _openAddCustomer(context, controller),
                onOpenBulkAdd: () => openPage(
                  () => BulkAddCustomersScreen(
                    api: widget.api,
                    initialDefaultLiters: controller.defaultLiters.value,
                    initialDefaultPrice: controller.defaultPrice.value,
                    existingCustomers: controller.customers.toList(),
                    onSuccess: () async {
                      await controller.loadCustomers();
                      await controller.loadTodaySummary();
                    },
                  ),
                ),
              ),
              _buildCustomersView(context, controller),
              WhatsAppMessagingScreen(key: _messagesKey, api: widget.api),
              SettingsPage(
                api: widget.api,
                defaultLiters: controller.defaultLiters.value,
                defaultPrice: controller.defaultPrice.value,
              ),
            ],
          ),
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
              color: Color(0xff1b4d36),
              boxShadow: [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 10,
                  offset: Offset(0, -3),
                ),
              ],
            ),
            child: NavigationBar(
              backgroundColor: const Color(0xff1b4d36),
              selectedIndex: slots.indexOf(currentTab),
              onDestinationSelected: (index) {
                final page = slots[index];
                if (page == null) return; // the mic handles its own tap
                if (page == 2) {
                  _messagesKey.currentState?.reload();
                } else if (page == 0) {
                  controller.loadTodaySummary(); // pick up messages sent from other tabs
                }
                setState(() => _currentTab = page);
              },
              destinations: [
                for (final page in slots)
                  if (page == null)
                    _VoiceNavButton(
                      onTap: () => showVoiceEntrySheet(context, controller),
                    )
                  else
                    NavigationDestination(
                      icon: Icon(_navTabIcons[page]),
                      label: T.t(_navTabLabels[page]),
                    ),
              ],
            ),
          ),
        ),
      );
    });
  }

  Widget _buildCustomersView(
    BuildContext context,
    DashboardController controller,
  ) {
    return Obx(() {
      final query = controller.searchQuery.value;
      final visible = controller.customers
          .where((customer) => matchesCustomerSearch(customer, query))
          .toList();

      visible.sort((a, b) {
        final rawNumA =
            '${a['uniqueNumber'] ?? a['customerNumber'] ?? a['number'] ?? ''}'
                .trim();
        final rawNumB =
            '${b['uniqueNumber'] ?? b['customerNumber'] ?? b['number'] ?? ''}'
                .trim();
        final numA =
            int.tryParse(rawNumA.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999999;
        final numB =
            int.tryParse(rawNumB.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999999;
        if (numA != numB) return numA.compareTo(numB);
        return '${a['name']}'.compareTo('${b['name']}');
      });

      return Scaffold(
        backgroundColor: const Color(0xfff1f5f9),
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: const Color(0xff1b4d36),
          title: AppHeaderTitle(
            icon: LucideIcons.users,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  controller.dairyName.value.isEmpty
                      ? T.t('Dairy Desk')
                      : controller.dairyName.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.spaceGrotesk(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.2,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          // In the header, not floating over the list, and never disabled by a background refresh.
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                onPressed: () => _openAddCustomer(context, controller),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xff1b4d36),
                  minimumSize: const Size(48, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(LucideIcons.userPlus, size: 18),
                // Small phones: the short label keeps the screen title readable.
                label: Text(
                  T.t(
                    MediaQuery.sizeOf(context).width < 360
                        ? 'Add'
                        : 'Add customer',
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: controller.load,
          child: PagedListView<Map<String, dynamic>>(
            items: visible,
            itemBuilder: (context, customer) => _CustomerTile(
              customer: customer,
              api: widget.api,
              onChanged: () async {
                await controller.loadCustomers();
                await controller.loadTodaySummary();
              },
            ),
            padding: EdgeInsets.fromLTRB(
              _pagePadding(context).horizontal / 2,
              10,
              _pagePadding(context).horizontal / 2,
              100,
            ),
            header: [
              Container(
                height: 44,
                margin: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  textInputAction: TextInputAction.search,
                  onChanged: controller.setSearch,
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 0,
                    ),
                    hintText: T.t('Search by name or customer number'),
                    hintStyle: const TextStyle(fontSize: 13),
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                    suffixIcon: controller.searchQuery.value.isNotEmpty
                        ? IconButton(
                            tooltip: T.t('Clear search'),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            icon: const Icon(LucideIcons.x, size: 14),
                            onPressed: () => controller.setSearch(''),
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xffe2e8f0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xffe2e8f0)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xff2d7a55)),
                    ),
                    fillColor: Colors.white,
                    filled: true,
                  ),
                ),
              ),
              // shortcut: Bulk Add banner moved to Dashboard Quick Actions
              if (controller.loading.value && controller.customers.isEmpty)
                Center(
                  child: Padding(
                    padding: EdgeInsets.all(30),
                    child: DairyMilkLoader(
                      size: 48,
                      message: 'Loading customers...',
                    ),
                  ),
                )
              else if (controller.error.isNotEmpty &&
                  controller.customers.isEmpty)
                _ErrorState(
                  message: controller.error.value,
                  onRetry: controller.load,
                )
              else if (visible.isEmpty)
                _EmptyState(hasSearch: query.isNotEmpty),
            ],
          ),
        ),
      );
    });
  }
}

String formatDisplayPhoneNumber(String? raw) {
  if (raw == null) return '';
  final cleaned = raw.replaceAll(RegExp(r'[^\d+]'), '').trim();
  if (cleaned.isEmpty || cleaned == 'null') return '';
  String digits = cleaned.replaceAll(RegExp(r'[^\d]'), '');
  if (digits.length == 12 && digits.startsWith('91')) {
    digits = digits.substring(2);
  } else if (digits.length == 11 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  if (digits.length == 10) {
    return '+91 $digits';
  }
  return cleaned.startsWith('+') ? cleaned : '+91 $cleaned';
}

/// 2 -> "2", 2.5 -> "2.5", 2.25 -> "2.25".
String _formatLiters(double v) => v
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'\.?0+$'), '');

class _CustomerTile extends StatelessWidget {
  const _CustomerTile({
    required this.customer,
    required this.api,
    required this.onChanged,
  });
  final Map<String, dynamic> customer;
  final ApiService api;
  final Future<void> Function() onChanged;

  Future<void> _addMilk(BuildContext context) async {
    final customerId = '${customer['id'] ?? customer['cid'] ?? ''}'.trim();
    if (customerId.isEmpty || customerId == 'null') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(T.t('Cannot save entry: customer ID is missing.')),
        ),
      );
      return;
    }
    final hasToday =
        customer['hasTodayEntry'] == true && customer['todayLiters'] != null;
    final defaultPrice = _asDouble(
      customer['defaultPrice'] ?? customer['price'],
    );
    // Same dialog as the daily collection screen; the customer page records today's milk
    await showMilkEntryDialog(
      context,
      controller: Get.find<DashboardController>(),
      date: DateTime.now(),
      customerId: customerId,
      name: '${customer['name'] ?? customer['fullName'] ?? 'Customer'}'.trim(),
      number: '${customer['uniqueNumber'] ?? ''}',
      defaultLiters: _asDouble(
        customer['defaultLiters'] ?? customer['liters'],
        fallback: 1,
      ),
      defaultPrice: hasToday
          ? _asDouble(customer['todayPrice'], fallback: defaultPrice)
          : defaultPrice,
      existingEntry: hasToday
          ? {
              'liters': _asDouble(customer['todayLiters']),
              'price': _asDouble(
                customer['todayPrice'],
                fallback: defaultPrice,
              ),
              'total': _asDouble(customer['todayTotal']),
            }
          : null,
      phoneNumber: '${customer['phoneNumber'] ?? ''}',
    );
    await onChanged();
  }

  Future<void> _edit(BuildContext context) async {
    final updated = await openPage<bool>(
      () => EditCustomerPage(api: api, customer: customer),
    );
    if (updated == true) await onChanged();
  }

  Future<void> _openBillAndEntries() async {
    final updated = await openPage<bool>(
      () => MonthlyEntriesScreen(api: api, customer: customer),
    );
    if (updated == true) await onChanged();
  }

  Future<void> _deleteCustomer(BuildContext context) async {
    final customerId = '${customer['id'] ?? customer['cid'] ?? ''}'.trim();
    if (customerId.isEmpty) return;
    final name = '${customer['name'] ?? customer['fullName'] ?? 'Customer'}'
        .trim();
    final number =
        '${customer['uniqueNumber'] ?? customer['customerNumber'] ?? ''}'
            .trim();

    final confirm = await showAppConfirm(
      context,
      title: T.t('Delete Customer'),
      message:
          '${T.t('Are you sure you want to delete customer')} $number ($name)?\n\n'
          '${T.t('All milk entries and payment history for this customer will be removed.')}\n\n'
          '${T.t('Note: Customer numbers for other customers (e.g. 1, 2, 3, 5) will remain unchanged.')}',
      icon: LucideIcons.trash2,
      danger: true,
      cancelLabel: T.t('Cancel'),
      confirmLabel: T.t('Delete'),
    );

    if (confirm == true) {
      try {
        await api.deleteCustomer(customerId);
        await onChanged();
        Get.snackbar(
          T.t('Customer Deleted'),
          '$name ($number) ${T.t('has been removed')}',
          backgroundColor: const Color(0xff1e293b),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(12),
        );
      } catch (e) {
        Get.snackbar(
          T.t('Error'),
          '${T.t('Failed to delete customer')}: $e',
          backgroundColor: const Color(0xffdc2626),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(12),
        );
      }
    }
  }

  Future<void> _openDetails() async {
    final updated = await openPage<bool>(
      () => CustomerDetailsPage(api: api, customer: customer),
    );
    if (updated == true) await onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final name =
        '${customer['name'] ?? customer['fullName'] ?? 'Unnamed customer'}'
            .trim();
    final number =
        '${customer['uniqueNumber'] ?? customer['customerNumber'] ?? customer['number'] ?? ''}'
            .trim();
    final phone =
        '${customer['phoneNumber'] ?? customer['mobileNumber'] ?? customer['phone'] ?? ''}'
            .trim();
    final channel = '${customer['notificationChannel'] ?? 'whatsapp'}'
        .toLowerCase();
    final isWhatsApp = channel == 'whatsapp';
    final hasToday =
        customer['hasTodayEntry'] == true && customer['todayLiters'] != null;
    final todayLiters = _asDouble(customer['todayLiters']);

    final double netDue =
        double.tryParse('${customer['netBalanceDue'] ?? 0}') ?? 0.0;
    final double netAdv =
        double.tryParse('${customer['netAdvance'] ?? 0}') ?? 0.0;

    Widget buildBalanceTag() {
      if (netDue > 0) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: const Color(0xfffef2f2),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xfffecaca), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                LucideIcons.circleAlert,
                size: 11,
                color: Color(0xffdc2626),
              ),
              const SizedBox(width: 3.5),
              Text(
                '${T.t("Due")}: ₹${netDue.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xffdc2626),
                ),
              ),
            ],
          ),
        );
      } else if (netAdv > 0) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: const Color(0xfff0fdf4),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xffbbf7d0), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                LucideIcons.checkCircle2,
                size: 11,
                color: Color(0xff16a34a),
              ),
              const SizedBox(width: 3.5),
              Text(
                '${T.t("Advance")}: ₹${netAdv.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xff16a34a),
                ),
              ),
            ],
          ),
        );
      } else {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: const Color(0xfff8fafc),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xffe2e8f0), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.check, size: 11, color: Color(0xff059669)),
              const SizedBox(width: 3.5),
              Text(
                T.t('Settled'),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Color(0xff059669),
                ),
              ),
            ],
          ),
        );
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffe2e8f0), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xff1e293b).withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          // Distributors are in a hurry: anywhere on the row records today's milk. Details has its own button.
          onTap: () => _addMilk(context),
          child: Padding(
            // Less bottom padding: the footer buttons' padded touch area adds the rest.
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Row: Avatar + Customer Details (Name & Phone) + 3-Dot Menu
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Avatar with sequential number & optional WhatsApp badge
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xffdcefe3), Color(0xffc2e7cf)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            number,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Color(0xff2d7a55),
                            ),
                          ),
                        ),
                        if (isWhatsApp)
                          Positioned(
                            right: -3,
                            bottom: -3,
                            child: Container(
                              padding: const EdgeInsets.all(2.5),
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: const BoxDecoration(
                                  color: Color(0xff25D366),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  LucideIcons.messageCircle,
                                  size: 10,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 10),

                    // Customer info: Name and Phone with generous width
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Color(0xff111827),
                              letterSpacing: -0.2,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (phone.isNotEmpty && phone != 'null') ...[
                            const SizedBox(height: 2),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.phone,
                                  size: 11,
                                  color: Colors.grey.shade500,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    formatDisplayPhoneNumber(phone),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Colors.grey.shade600,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),

                    // Three-dot popup menu
                    PopupMenuButton<String>(
                      tooltip: T.t('More options'),
                      icon: Icon(
                        LucideIcons.moreVertical,
                        size: 20,
                        color: Colors.grey.shade600,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 170),
                      onSelected: (value) {
                        if (value == 'bill_entries' ||
                            value == 'milk_card' ||
                            value == 'monthly') {
                          _openBillAndEntries();
                        }
                        if (value == 'whatsapp') {
                          SendWhatsAppBillSheet.show(
                            context,
                            api: api,
                            customer: customer,
                          );
                        }
                        if (value == 'edit') _edit(context);
                        if (value == 'details') _openDetails();
                        if (value == 'delete') _deleteCustomer(context);
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: 'bill_entries',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              LucideIcons.receiptText,
                              color: Color(0xff2d7a55),
                              size: 18,
                            ),
                            title: Text(
                              T.t('Bill & Entries'),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'whatsapp',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              LucideIcons.messageCircle,
                              color: Color(0xff25D366),
                              size: 18,
                            ),
                            title: Text(
                              T.t('WhatsApp Message'),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'edit',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.edit_outlined, size: 18),
                            title: Text(
                              T.t('Edit customer'),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'details',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.person_outline, size: 18),
                            title: Text(
                              T.t('View customer details'),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'delete',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              LucideIcons.trash2,
                              color: Color(0xffdc2626),
                              size: 18,
                            ),
                            title: Text(
                              T.t('Delete customer'),
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xffdc2626),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 10),
                const Divider(
                  height: 1,
                  thickness: 1,
                  color: Color(0xfff1f5f9),
                ),

                // Footer: balance on the left, compact actions on the right (own line when narrow).
                // Buttons look 34 dp tall but keep a 48 dp touch area (tapTargetSize.padded).
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    buildBalanceTag(),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Small phones: icon only (with its name as tooltip), so the Entry button keeps its room.
                        if (MediaQuery.sizeOf(context).width < 360)
                          IconButton(
                            onPressed: _openDetails,
                            tooltip: T.t('Details'),
                            style: IconButton.styleFrom(
                              foregroundColor: const Color(0xff475569),
                              minimumSize: const Size(34, 34),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.padded,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            icon: const Icon(LucideIcons.user, size: 16),
                          )
                        else
                          TextButton.icon(
                            onPressed: _openDetails,
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xff475569),
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              tapTargetSize: MaterialTapTargetSize.padded,
                              visualDensity: VisualDensity.standard,
                              textStyle: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            icon: const Icon(LucideIcons.user, size: 15),
                            label: Text(T.t('Details')),
                          ),
                        const SizedBox(width: 4),
                        // Today's milk: a quiet "✓ 2.5 L" once saved, otherwise the primary Entry action.
                        FilledButton.icon(
                          onPressed: () => _addMilk(context),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            tapTargetSize: MaterialTapTargetSize.padded,
                            visualDensity: VisualDensity.standard,
                            elevation: 0,
                            backgroundColor: hasToday
                                ? const Color(0xffe8f3ec)
                                : const Color(0xff2d7a55),
                            foregroundColor: hasToday
                                ? const Color(0xff1b4d36)
                                : Colors.white,
                            textStyle: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.1,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          icon: Icon(
                            hasToday ? LucideIcons.check : LucideIcons.plus,
                            size: 15,
                          ),
                          label: Text(
                            hasToday ? '${_formatLiters(todayLiters)} L' : T.t('Entry'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CustomerDetailsPage extends StatefulWidget {
  const CustomerDetailsPage({
    super.key,
    required this.api,
    required this.customer,
  });
  final ApiService api;
  final Map<String, dynamic> customer;

  @override
  State<CustomerDetailsPage> createState() => _CustomerDetailsPageState();
}

class _CustomerDetailsPageState extends State<CustomerDetailsPage>
    with ResumeRefreshMixin {
  late Map<String, dynamic> _customer;

  @override
  void onAppResumed() {
    _refreshCustomerDetails();
    _loadBalanceSummary();
  }

  Map<String, dynamic>? _billSummary;
  bool _summaryLoaded = false;

  @override
  void initState() {
    super.initState();
    _customer = Map<String, dynamic>.from(widget.customer);
    _loadBalanceSummary();
  }

  Future<void> _refreshCustomerDetails() async {
    final customerId = '${_customer['id'] ?? _customer['cid'] ?? ''}'.trim();
    if (customerId.isNotEmpty) {
      try {
        final list = await widget.api.getCustomers();
        for (final c in list) {
          if ('${c['id'] ?? c['cid']}'.trim() == customerId) {
            if (mounted) {
              setState(() => _customer = Map<String, dynamic>.from(c));
            }
            break;
          }
        }
      } catch (_) {}
    }
    await _loadBalanceSummary();
  }

  Future<void> _loadBalanceSummary() async {
    final customerId = '${_customer['id'] ?? _customer['cid'] ?? ''}'.trim();
    if (customerId.isEmpty) return;
    try {
      final now = DateTime.now();
      final summary = await widget.api.getCustomerBillSummary(
        customerId: customerId,
        year: now.year,
        month: now.month,
      );
      if (mounted && summary.isNotEmpty) {
        setState(() {
          _billSummary = summary;
          _summaryLoaded = true;
        });
      } else if (mounted) {
        setState(() => _summaryLoaded = true);
      }
    } catch (_) {
      if (mounted) setState(() => _summaryLoaded = true);
    }
  }

  Future<void> _editCustomer() async {
    final updated = await openPage<bool>(
      () => EditCustomerPage(api: widget.api, customer: _customer),
    );
    if (updated == true && mounted) {
      closePage(true);
    }
  }

  Future<void> _deleteCustomer() async {
    final customerId = '${_customer['id'] ?? _customer['cid'] ?? ''}'.trim();
    if (customerId.isEmpty) return;
    final name = '${_customer['name'] ?? _customer['fullName'] ?? 'Customer'}'
        .trim();
    final number =
        '${_customer['uniqueNumber'] ?? _customer['customerNumber'] ?? ''}'
            .trim();

    final confirm = await showAppConfirm(
      context,
      title: T.t('Delete Customer'),
      message:
          '${T.t('Are you sure you want to delete customer')} $number ($name)?\n\n'
          '${T.t('All milk entries and payment history for this customer will be removed.')}\n\n'
          '${T.t('Note: Customer numbers for other customers (e.g. 1, 2, 3, 5) will remain unchanged.')}',
      icon: LucideIcons.trash2,
      danger: true,
      cancelLabel: T.t('Cancel'),
      confirmLabel: T.t('Delete'),
    );

    if (confirm == true) {
      try {
        await widget.api.deleteCustomer(customerId);
        closePage(true);
        Get.snackbar(
          T.t('Customer Deleted'),
          '$name ($number) ${T.t('has been removed')}',
          backgroundColor: const Color(0xff1e293b),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(12),
        );
      } catch (e) {
        Get.snackbar(
          T.t('Error'),
          '${T.t('Failed to delete customer')}: $e',
          backgroundColor: const Color(0xffdc2626),
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(12),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final customer = _customer;
    final name = '${customer['name'] ?? customer['fullName'] ?? 'Customer'}';
    final number =
        '${customer['uniqueNumber'] ?? customer['customerNumber'] ?? '—'}';
    final liters = _asDouble(customer['liters']);
    final price = _asDouble(customer['price']);
    final phone = '${customer['phoneNumber'] ?? ''}'.trim();
    final hasPhone =
        phone.isNotEmpty && phone != 'null' && phone != 'Not provided';

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: const Color(0xfff1f5f9),
      appBar: AppBar(
        title: AppHeaderTitle(
          icon: LucideIcons.user,
          child: Text(
            T.t('Customer details'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
        backgroundColor: const Color(0xff1b4d36),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            tooltip: T.t('Delete customer'),
            onPressed: _deleteCustomer,
            icon: const Icon(LucideIcons.trash2, color: Color(0xfff87171)),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshCustomerDetails,
        color: const Color(0xff1b4d36),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(
            horizontal: _pagePadding(context).horizontal / 2,
            vertical: 12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // FIRST TILE: COMPACT CUSTOMER PROFILE & CONTACT
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: isDark
                        ? Colors.grey.shade800
                        : const Color(0xffE2E8F0),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: const Color(0xffdcefe3),
                        child: Text(
                          number == '—' ? '1' : number,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Color(0xff2d7a55),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              name,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                InkWell(
                                  onTap: hasPhone
                                      ? () => launchUrl(Uri.parse('tel:$phone'))
                                      : null,
                                  borderRadius: BorderRadius.circular(4),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.phone_outlined,
                                        size: 13.5,
                                        color: hasPhone
                                            ? const Color(0xff2d7a55)
                                            : Colors.grey.shade500,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        hasPhone
                                            ? formatDisplayPhoneNumber(phone)
                                            : T.t('Not provided'),
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: hasPhone
                                              ? (isDark
                                                    ? Colors.grey.shade300
                                                    : const Color(0xff334155))
                                              : Colors.grey.shade500,
                                          decoration: hasPhone
                                              ? TextDecoration.underline
                                              : TextDecoration.none,
                                          decorationColor: const Color(
                                            0xff2d7a55,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xfff0fdf4),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: const Color(0xffbbf7d0),
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.messageCircle,
                                        size: 11.5,
                                        color: Color(0xff16a34a),
                                      ),
                                      SizedBox(width: 3.5),
                                      Text(
                                        'WhatsApp',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xff15803d),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.edit_outlined,
                          size: 20,
                          color: Color(0xff2d7a55),
                        ),
                        tooltip: T.t('Edit customer'),
                        onPressed: _editCustomer,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // SECOND TILE: COMPACT & PROFESSIONAL MILK DEFAULTS
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: isDark
                        ? Colors.grey.shade800
                        : const Color(0xffE2E8F0),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            LucideIcons.milk,
                            size: 16,
                            color: Color(0xff2d7a55),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            T.t('Milk defaults'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.grey.shade300
                                  : const Color(0xff334155),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.grey.shade900
                                    : const Color(0xfff8fafc),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.grey.shade800
                                      : const Color(0xffe2e8f0),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    T.t('Daily liters'),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.grey.shade600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${liters.toStringAsFixed(2)} L',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.grey.shade900
                                    : const Color(0xfff8fafc),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.grey.shade800
                                      : const Color(0xffe2e8f0),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    T.t('Price per liter'),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.grey.shade600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '₹${price.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // THIRD TILE: BILL & ENTRIES
              Card(
                color: const Color(0xfff0fdf4),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: Color(0xff86efac)),
                ),
                child: ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  leading: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xff2d7a55),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      LucideIcons.receiptText,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    T.t('Bill & Entries'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xff166534),
                      fontSize: 13.5,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.arrow_forward_ios,
                    size: 13,
                    color: Color(0xff166534),
                  ),
                  onTap: () => openPage(
                    () => MonthlyEntriesScreen(
                      api: widget.api,
                      customer: _customer,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // QUICK ACTION: SEND WHATSAPP BILL
              Card(
                color: const Color(0xfff0fdf4),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: Color(0xffbbf7d0)),
                ),
                child: ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  leading: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xff25D366),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      LucideIcons.messageCircle,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    T.t('WhatsApp Message'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xff166534),
                      fontSize: 13.5,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.arrow_forward_ios,
                    size: 13,
                    color: Color(0xff166534),
                  ),
                  onTap: () => SendWhatsAppBillSheet.show(
                    context,
                    api: widget.api,
                    customer: _customer,
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // BALANCE OVERVIEW (last): carried in, this month bill, paid, resulting due/advance
              if (!_summaryLoaded && _billSummary == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: DairyMilkLoader(
                      size: 32,
                      message: 'Loading balance...',
                    ),
                  ),
                )
              else
                BalanceOverviewCard.fromSummary(
                  _billSummary ?? customer,
                  year: DateTime.now().year,
                  month: DateTime.now().month,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.iconBg = const Color(0xfff0fdf4),
    this.iconColor = const Color(0xff2d7a55),
  });
  final IconData icon;
  final String label;
  final String value;
  final Color iconBg;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Color(0xff1f2937),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

double _asDouble(dynamic value, {double fallback = 0}) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? fallback;
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.hasSearch});
  final bool hasSearch;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 60),
    child: Column(
      children: [
        Icon(
          hasSearch ? LucideIcons.searchX : LucideIcons.users,
          size: 48,
          color: Colors.grey.shade400,
        ),
        const SizedBox(height: 12),
        Text(
          hasSearch ? T.t('No customers found') : T.t('No customers yet'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          hasSearch
              ? T.t('Try another name or number')
              : T.t('Add your first customer to get started'),
        ),
      ],
    ),
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 50),
    child: Column(
      children: [
        const Icon(Icons.cloud_off_outlined, size: 52, color: Colors.grey),
        const SizedBox(height: 12),
        Text(
          T.t('Could not load customers'),
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Text(
          T.t('Check your connection and try again.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade700),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: onRetry,
          icon: const Icon(LucideIcons.refreshCw),
          label: Text(T.t('Try again')),
        ),
      ],
    ),
  );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.api,
    required this.defaultLiters,
    required this.defaultPrice,
  });
  final ApiService api;
  final double defaultLiters;
  final double defaultPrice;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late String language;
  String _reminderSubtitle = 'Daily at 02:00 PM & 10:00 PM';

  @override
  void initState() {
    super.initState();
    language = Get.find<AppLanguageController>().language.value;
    _refreshReminderSummary();
    if (Get.isRegistered<DashboardController>()) {
      Get.find<DashboardController>().loadSettings().catchError((_) {});
    }
  }

  Future<void> _refreshReminderSummary() async {
    final slots = await NotificationService.instance.getSavedSlots();
    final active = slots.where((s) => s.isEnabled).toList();
    if (mounted) {
      setState(() {
        if (active.isEmpty) {
          _reminderSubtitle = T.t('Reminders Disabled');
        } else {
          final times = active.map((s) => s.formattedTime).join(', ');
          _reminderSubtitle =
              '${active.length} ${T.t("reminders active")} • $times';
        }
      });
    }
  }

  Future<void> _confirmLogout() async {
    final shouldLogout = await showAppConfirm(
      context,
      title: T.t('Log out?'),
      message: T.t('Are you sure you want to log out?'),
      icon: LucideIcons.logOut,
      danger: true,
      cancelLabel: T.t('Cancel'),
      confirmLabel: T.t('Log out'),
    );
    if (shouldLogout != true) return;

    await widget.api.logout();
    await DashboardController.clearCache();
    Get.delete<DashboardController>();
    Get.offAll(() => AuthPage(api: widget.api));
  }

  void _showNavOrderSheet() {
    final appCtrl = Get.find<AppController>();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => SafeArea(
        child: Obx(() {
          final order = appCtrl.navOrder.toList();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  T.t('Bottom bar order'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ReorderableListView(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) {
                  order.insert(to, order.removeAt(from));
                  appCtrl.setNavOrder(order);
                },
                children: [
                  for (var i = 0; i < order.length; i++)
                    ListTile(
                      key: ValueKey(order[i]),
                      leading: Icon(
                        _navTabIcons[order[i]],
                        color: const Color(0xff2d7a55),
                      ),
                      title: Text(T.t(_navTabLabels[order[i]])),
                      trailing: ReorderableDragStartListener(
                        index: i,
                        child: const Icon(Icons.drag_handle),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          );
        }),
      ),
    );
  }

  Future<void> _checkForUpdates(BuildContext context) async {
    if (!Get.isRegistered<AppController>()) return;
    final appCtrl = Get.find<AppController>();
    Get.snackbar(
      T.t('App Updates'),
      T.t('Checking for latest version...'),
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 2),
      margin: const EdgeInsets.all(16),
    );
    // Web always loads the newest deployed build, so there is nothing to check.
    final info = kIsWeb
        ? null
        : await appCtrl.updateService.checkForUpdate(silent: false);
    if (kIsWeb || (info != null && !info.isUpdateAvailable)) {
      Get.snackbar(
        T.t('Up to Date'),
        '${T.t("You are using the latest version")} (v${AppUpdateService.currentVersion})',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: const Color(0xff1b4d36),
        colorText: Colors.white,
        margin: const EdgeInsets.all(16),
      );
    } else if (info != null) {
      appCtrl.updateService.navigateToUpdateScreen(info);
    } else {
      Get.snackbar(
        T.t('App Updates'),
        T.t('Unable to reach update server. Please check internet.'),
        snackPosition: SnackPosition.BOTTOM,
        margin: const EdgeInsets.all(16),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfff1f5f9),
    appBar: AppBar(
      backgroundColor: const Color(0xff1b4d36),
      foregroundColor: Colors.white,
      elevation: 0,
      title: AppHeaderTitle(
        icon: LucideIcons.settings,
        child: Text(
          T.t('Settings'),
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: [
        // 1. Dairy Configuration
        _SettingsSectionTitle(
          title: T.t('Dairy configuration'),
          icon: LucideIcons.milk,
        ),
        Obx(() {
          final dashCtrl = Get.isRegistered<DashboardController>()
              ? Get.find<DashboardController>()
              : null;
          final currentLiters =
              dashCtrl?.defaultLiters.value ?? widget.defaultLiters;
          final currentPrice =
              dashCtrl?.defaultPrice.value ?? widget.defaultPrice;
          return Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xffe2e8f0)),
            ),
            color: Colors.white,
            child: Column(
              children: [
                _SettingsListTile(
                  icon: LucideIcons.milk,
                  iconBg: const Color(0xffe8f5e9),
                  iconColor: const Color(0xff2d7a55),
                  title: T.t('Default milk & price'),
                  subtitle:
                      '${_formatNumber(currentLiters)} L • ₹${_formatNumber(currentPrice)} / L',
                  onTap: () async {
                    await openPage<bool>(
                      () => DefaultMilkPricePage(
                        api: widget.api,
                        defaultLiters: currentLiters,
                        defaultPrice: currentPrice,
                      ),
                    );
                    if (dashCtrl != null) {
                      await dashCtrl.loadSettings();
                    }
                  },
                ),
                if (dashCtrl != null) ...[
                  const Divider(height: 1, indent: 14, endIndent: 14),
                  SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    secondary: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xfffef3c7),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        LucideIcons.shoppingBag,
                        color: Color(0xffb45309),
                        size: 18,
                      ),
                    ),
                    title: Text(
                      T.t('Other items purchase'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Color(0xff1f2937),
                      ),
                    ),
                    activeThumbColor: const Color(0xff2d7a55),
                    value: dashCtrl.otherItemsEnabled.value,
                    onChanged: (enabled) async {
                      final ok = await dashCtrl.setOtherItemsEnabled(enabled);
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(T.t('Could not save setting.')),
                          ),
                        );
                      }
                    },
                  ),
                ],
              ],
            ),
          );
        }),
        const SizedBox(height: 18),

        _SettingsSectionTitle(
          title: T.t('Plan details'),
          icon: LucideIcons.creditCard,
        ),
        if (Get.isRegistered<DashboardController>())
          PlanDetailsCard(controller: Get.find<DashboardController>()),
        const SizedBox(height: 18),

        _SettingsSectionTitle(
          title: T.t('Payment QR'),
          icon: LucideIcons.qrCode,
        ),
        const PaymentQrTile(),
        const SizedBox(height: 18),

        // 2. Language & Localization
        _SettingsSectionTitle(
          title: T.t('Language & localization'),
          icon: LucideIcons.languages,
        ),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xffe2e8f0)),
          ),
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: const Color(0xffe0f2fe),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        LucideIcons.globe,
                        color: Color(0xff0284c7),
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      T.t('Language'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Color(0xff1f2937),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _buildLanguageChip(
                      code: 'en',
                      label: 'English',
                      subLabel: 'English',
                    ),
                    const SizedBox(width: 8),
                    _buildLanguageChip(
                      code: 'gu',
                      label: 'ગુજરાતી',
                      subLabel: 'Gujarati',
                    ),
                    const SizedBox(width: 8),
                    _buildLanguageChip(
                      code: 'hi',
                      label: 'हिन्दी',
                      subLabel: 'Hindi',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),

        // 3. Account & Security
        _SettingsSectionTitle(
          title: T.t('Account & security'),
          icon: LucideIcons.shieldCheck,
        ),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xffe2e8f0)),
          ),
          color: Colors.white,
          child: Column(
            children: [
              _SettingsListTile(
                icon: LucideIcons.user,
                iconBg: const Color(0xffede9fe),
                iconColor: const Color(0xff7c3aed),
                title: T.t('View profile'),
                onTap: () => openPage(() => ProfilePage(api: widget.api)),
              ),
              const Divider(
                height: 1,
                indent: 54,
                endIndent: 14,
                color: Color(0xfff1f5f9),
              ),
              _SettingsListTile(
                icon: LucideIcons.keyRound,
                iconBg: const Color(0xfffef3c7),
                iconColor: const Color(0xffd97706),
                title: T.t('Change password'),
                onTap: () =>
                    openPage(() => ChangePasswordPage(api: widget.api)),
              ),
              const Divider(
                height: 1,
                indent: 54,
                endIndent: 14,
                color: Color(0xfff1f5f9),
              ),
              _SettingsListTile(
                icon: LucideIcons.messageCircle,
                iconBg: const Color(0xffdcfce7),
                iconColor: const Color(0xff16a34a),
                title: T.t('WhatsApp app'),
                subtitle: T.t(
                  'WhatsApp or WhatsApp Business, for Open in WhatsApp',
                ),
                onTap: () async {
                  final apps = await installedWhatsApps();
                  if (!context.mounted) return;
                  if (apps.length < 2) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          apps.isEmpty
                              ? T.t('WhatsApp is not installed on this phone.')
                              : '${T.t('Only this app is installed')}: ${whatsAppNames[apps.first]}',
                        ),
                      ),
                    );
                    return;
                  }
                  await chooseWhatsApp(context, apps);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 4. Help & Support
        _SettingsSectionTitle(
          title: T.t('Help & support'),
          icon: LucideIcons.lifeBuoy,
        ),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xffe2e8f0)),
          ),
          color: Colors.white,
          child: Column(
            children: [
              _SettingsListTile(
                icon: LucideIcons.headphones,
                iconBg: const Color(0xffccfbf1),
                iconColor: const Color(0xff0f766e),
                title: T.t('Contact support'),
                onTap: () => SupportHelper.showSupportSheet(context),
              ),
              if (AppUpdateService.otaEnabled) ...[
                const Divider(
                  height: 1,
                  indent: 54,
                  endIndent: 14,
                  color: Color(0xfff1f5f9),
                ),
                _SettingsListTile(
                  icon: LucideIcons.downloadCloud,
                  iconBg: const Color(0xffe0f2fe),
                  iconColor: const Color(0xff0284c7),
                  title: T.t('Check for updates'),
                  subtitle:
                      'v${AppUpdateService.currentVersion} • ${T.t("Tap to check")}',
                  onTap: () => _checkForUpdates(context),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),

        // Daily Reminder & AI Settings
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xffe2e8f0)),
          ),
          color: Colors.white,
          child: Column(
            children: [
              _SettingsListTile(
                icon: LucideIcons.bellRing,
                iconBg: const Color(0xffdcfce7),
                iconColor: const Color(0xff16a34a),
                title: T.t('Daily Reminders'),
                subtitle: _reminderSubtitle,
                onTap: () async {
                  await ReminderSettingsSheet.show(
                    context,
                    onSaved: _refreshReminderSummary,
                  );
                },
              ),
              if (Get.isRegistered<AppController>()) ...[
                const Divider(
                  height: 1,
                  indent: 54,
                  endIndent: 14,
                  color: Color(0xfff1f5f9),
                ),
                _SettingsListTile(
                  icon: LucideIcons.arrowUpDown,
                  iconBg: const Color(0xffe0e7ff),
                  iconColor: const Color(0xff4f46e5),
                  title: T.t('Bottom bar order'),
                  onTap: _showNavOrderSheet,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),

        // 5. Log Out Action
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xfffee2e2)),
          ),
          color: Colors.white,
          child: _SettingsListTile(
            icon: LucideIcons.logOut,
            iconBg: const Color(0xfffee2e2),
            iconColor: const Color(0xffdc2626),
            title: T.t('Log out'),
            titleColor: const Color(0xffdc2626),
            onTap: _confirmLogout,
          ),
        ),
        const SizedBox(height: 28),

        // App Footer & Dynamic Version Info
        Center(
          child: InkWell(
            onLongPress: () {
              // Allows owner to preview and test the update screen lockout
              if (Get.isRegistered<AppController>()) {
                final appCtrl = Get.find<AppController>();
                appCtrl.updateService.navigateToUpdateScreen(
                  AppVersionInfo(
                    latestVersion: '1.0.2',
                    buildNumber: 3,
                    minSupportedVersion: '1.0.2',
                    forceUpdate: true,
                    title: 'New Version Available! 🚀',
                    releaseNotes: '• Dynamic version tracking in Settings\n• Full-screen update lockout preview\n• Direct OTA update installation',
                    downloadUrl: '/app/download-latest',
                    apkSize: '59.7 MB',
                    publishedAt: DateTime.now().toIso8601String(),
                    isUpdateAvailable: true,
                    mustForceUpdate: true,
                  ),
                );
              }
            },
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  Text(
                    'Dairy Desk • v${AppUpdateService.currentVersion} (Build ${AppUpdateService.currentBuildNumber})',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Smart Dairy Management Solution',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade400),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildLanguageChip({
    required String code,
    required String label,
    required String subLabel,
  }) {
    final isSelected = language == code;
    return Expanded(
      child: InkWell(
        onTap: () async {
          setState(() => language = code);
          await Get.find<AppLanguageController>().setLanguage(code);
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xff1b4d36)
                : const Color(0xfff8fafc),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected
                  ? const Color(0xff1b4d36)
                  : const Color(0xffe2e8f0),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: isSelected ? Colors.white : const Color(0xff1f2937),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subLabel,
                style: TextStyle(
                  fontSize: 10,
                  color: isSelected
                      ? const Color(0xffc2e7cf)
                      : Colors.grey.shade500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DefaultMilkPricePage extends StatefulWidget {
  const DefaultMilkPricePage({
    super.key,
    required this.api,
    required this.defaultLiters,
    required this.defaultPrice,
  });
  final ApiService api;
  final double defaultLiters;
  final double defaultPrice;

  @override
  State<DefaultMilkPricePage> createState() => _DefaultMilkPricePageState();
}

class _DefaultMilkPricePageState extends State<DefaultMilkPricePage> {
  final formKey = GlobalKey<FormState>();
  late final TextEditingController liters;
  late final TextEditingController price;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    liters = TextEditingController(text: _formatNumber(widget.defaultLiters));
    price = TextEditingController(text: _formatNumber(widget.defaultPrice));
  }

  @override
  void dispose() {
    liters.dispose();
    price.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final updatedLiters = double.parse(liters.text.trim());
      final updatedPrice = double.parse(price.text.trim());
      await widget.api.updateSettings(
        defaultLiters: updatedLiters,
        defaultPrice: updatedPrice,
      );
      if (Get.isRegistered<DashboardController>()) {
        final dashCtrl = Get.find<DashboardController>();
        dashCtrl.defaultLiters.value = updatedLiters;
        dashCtrl.defaultPrice.value = updatedPrice;
        dashCtrl.loadSettings().catchError((_) {});
      }
      if (mounted) closePage(true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfff1f5f9),
    appBar: AppBar(
      backgroundColor: const Color(0xff1b4d36),
      foregroundColor: Colors.white,
      elevation: 0,
      title: AppHeaderTitle(
        icon: LucideIcons.milk,
        child: Text(
          T.t('Default milk & price'),
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
    ),
    body: Form(
      key: formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xffe2e8f0)),
            ),
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xffe8f5e9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          LucideIcons.milk,
                          color: Color(0xff2d7a55),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              T.t('Default milk & price'),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Color(0xff1f2937),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              T.t(
                                'These values are filled automatically when you add a customer. '
                                'You can change them for any individual customer.',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    textInputAction: TextInputAction.next,
                    controller: liters,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: T.t('Default liters'),
                      prefixIcon: const Icon(LucideIcons.milk, size: 18),
                    ),
                    validator: _number,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    textInputAction: TextInputAction.done,
                    controller: price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: T.t('Default price per liter'),
                      prefixIcon: const Icon(LucideIcons.indianRupee, size: 18),
                    ),
                    validator: _number,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: busy ? null : save,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: busy
                          ? DairyMilkLoader.mini(color: Colors.white, size: 22)
                          : Text(T.t('Save defaults')),
                    ),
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

class _SettingsListTile extends StatelessWidget {
  const _SettingsListTile({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.titleColor,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: titleColor ?? const Color(0xff1f2937),
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade500,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: Colors.grey.shade400),
          ],
        ),
      ),
    );
  }
}

class _SettingsSectionTitle extends StatelessWidget {
  const _SettingsSectionTitle({required this.title, this.icon});
  final String title;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 6),
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: const Color(0xff1b4d36)),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            title.toUpperCase(),
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: Color(0xff475569),
            ),
          ),
        ),
      ],
    ),
  );
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.api});
  final ApiService api;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late Future<Map<String, dynamic>> _profileFuture;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  void _loadProfile() {
    setState(() {
      _profileFuture = widget.api.getProfile();
    });
  }

  Future<void> _openEditProfileDialog(Map<String, dynamic> profile) async {
    final firstNameCtrl = TextEditingController(
      text: '${profile['firstName'] ?? ''}'.trim(),
    );
    final lastNameCtrl = TextEditingController(
      text: '${profile['lastName'] ?? ''}'.trim(),
    );
    final dairyNameCtrl = TextEditingController(
      text: '${profile['dairyName'] ?? ''}'.trim(),
    );
    final phoneCtrl = TextEditingController(
      text: '${profile['phoneNumber'] ?? profile['phone'] ?? ''}'.trim(),
    );
    final editFormKey = GlobalKey<FormState>();
    bool saving = false;

    final updated = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (bottomSheetContext) => StatefulBuilder(
        builder: (context, setModalState) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Form(
            key: editFormKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        T.t('Edit Profile'),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Color(0xff1b4d36),
                        ),
                      ),
                      IconButton(
                        tooltip: T.t('Close'),
                        icon: const Icon(LucideIcons.x, size: 20),
                        onPressed: () =>
                            Navigator.pop(bottomSheetContext, false),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          textInputAction: TextInputAction.next,
                          controller: firstNameCtrl,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: T.t('First name'),
                            prefixIcon: const Icon(LucideIcons.user, size: 18),
                          ),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? T.t('Required')
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          textInputAction: TextInputAction.next,
                          controller: lastNameCtrl,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: T.t('Last name'),
                          ),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? T.t('Required')
                              : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    textInputAction: TextInputAction.next,
                    controller: dairyNameCtrl,
                    decoration: InputDecoration(
                      labelText: T.t('Dairy name'),
                      prefixIcon: const Icon(LucideIcons.store, size: 18),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? T.t('Required') : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    textInputAction: TextInputAction.done,
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: T.t('Mobile number'),
                      prefixIcon: const Icon(LucideIcons.phone, size: 18),
                      hintText: '9876543210',
                    ),
                    validator: (v) {
                      final val = v?.trim() ?? '';
                      if (val.isEmpty) return null;
                      final digits = val.replaceAll(RegExp(r'\D'), '');
                      if (digits.length < 10 || digits.length > 15) {
                        return T.t('Enter a valid 10-15 digit mobile number');
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 22),
                  FilledButton(
                    onPressed: saving
                        ? null
                        : () async {
                            if (!editFormKey.currentState!.validate()) return;
                            setModalState(() => saving = true);
                            try {
                              await widget.api.updateProfile(
                                firstName: firstNameCtrl.text.trim(),
                                lastName: lastNameCtrl.text.trim(),
                                dairyName: dairyNameCtrl.text.trim(),
                                phoneNumber: phoneCtrl.text.trim(),
                              );
                              if (Get.isRegistered<DashboardController>()) {
                                final dashCtrl =
                                    Get.find<DashboardController>();
                                dashCtrl.dairyName.value = dairyNameCtrl.text
                                    .trim();
                                dashCtrl.ownerName.value =
                                    '${firstNameCtrl.text.trim()} ${lastNameCtrl.text.trim()}'
                                        .trim();
                              }
                              if (bottomSheetContext.mounted) {
                                Navigator.pop(bottomSheetContext, true);
                              }
                            } catch (error) {
                              setModalState(() => saving = false);
                              Get.snackbar(
                                T.t('Update Failed'),
                                error.toString(),
                                snackPosition: SnackPosition.BOTTOM,
                                margin: const EdgeInsets.all(16),
                              );
                            }
                          },
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: saving
                          ? DairyMilkLoader.mini(color: Colors.white, size: 22)
                          : Text(T.t('Save Changes')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (updated == true) {
      _loadProfile();
      Get.snackbar(
        T.t('Profile Updated'),
        T.t('Your profile details have been saved successfully.'),
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: const Color(0xff1b4d36),
        colorText: Colors.white,
        margin: const EdgeInsets.all(16),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfff1f5f9),
    appBar: AppBar(
      title: AppHeaderTitle(
        icon: LucideIcons.store,
        child: Text(T.t('Distributor Profile')),
      ),
      actions: [
        IconButton(
          tooltip: T.t('Refresh'),
          icon: const Icon(LucideIcons.refreshCw, size: 18),
          onPressed: _loadProfile,
        ),
      ],
    ),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _profileFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: DairyMilkLoader(size: 48, message: 'Loading profile...'),
          );
        }

        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.alertCircle,
                    color: Colors.red,
                    size: 48,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    T.t('Unable to load profile data'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    snapshot.error.toString(),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _loadProfile,
                    icon: const Icon(LucideIcons.refreshCw, size: 16),
                    label: Text(T.t('Try again')),
                  ),
                ],
              ),
            ),
          );
        }

        final profile = snapshot.data ?? {};
        final email = '${profile['email'] ?? ''}'.trim();
        final phone = '${profile['phoneNumber'] ?? profile['phone'] ?? ''}'
            .trim();
        final dairyName = '${profile['dairyName'] ?? 'Dairy Desk'}'.trim();
        final fullName =
            '${profile['name'] ?? '${profile['firstName'] ?? ''} ${profile['lastName'] ?? ''}'}'
                .trim();

        // Access dashboard controller observables if registered
        DashboardController? dashCtrl;
        if (Get.isRegistered<DashboardController>()) {
          dashCtrl = Get.find<DashboardController>();
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            // 1. Hero Profile Card with Edit Button
            Card(
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: const BorderSide(color: Color(0xffe2e8f0)),
              ),
              child: Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xff1b4d36), Color(0xff2d7a55)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: Column(
                      children: [
                        Stack(
                          alignment: Alignment.bottomRight,
                          children: [
                            CircleAvatar(
                              radius: 40,
                              backgroundColor: Colors.white,
                              child: Text(
                                _profileInitial(profile),
                                style: const TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xff1b4d36),
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: Color(0xff22c55e),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                LucideIcons.check,
                                color: Colors.white,
                                size: 14,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          fullName.isEmpty ? T.t('Dairy Owner') : fullName,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                LucideIcons.store,
                                color: Color(0xffdcefe3),
                                size: 14,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                dairyName,
                                style: const TextStyle(
                                  color: Color(0xffdcefe3),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: () => _openEditProfileDialog(profile),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xffe8f5e9),
                              foregroundColor: const Color(0xff1b4d36),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(LucideIcons.pencil, size: 16),
                            label: Text(T.t('Edit Profile Details')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // 2. Dairy Business Operations Overview
            _SettingsSectionTitle(
              title: T.t('Dairy Business Operations'),
              icon: LucideIcons.barChart3,
            ),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xffe2e8f0)),
              ),
              color: Colors.white,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _buildMetricTile(
                            label: T.t('Default Delivery'),
                            value:
                                '${dashCtrl?.defaultLiters.value.toStringAsFixed(1) ?? '1.0'} L',
                            icon: LucideIcons.milk,
                            color: const Color(0xff0284c7),
                            bg: const Color(0xffe0f2fe),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildMetricTile(
                            label: T.t('Default Price'),
                            value:
                                '₹${dashCtrl?.defaultPrice.value.toStringAsFixed(1) ?? '60.0'}',
                            icon: LucideIcons.indianRupee,
                            color: const Color(0xff16a34a),
                            bg: const Color(0xffdcfce7),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _buildMetricTile(
                            label: T.t('Active Customers'),
                            value:
                                '${dashCtrl?.customers.length ?? 0} ${T.t("Members")}',
                            icon: LucideIcons.users,
                            color: const Color(0xff7c3aed),
                            bg: const Color(0xffede9fe),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),

            // 3. Contact & Account Details
            _SettingsSectionTitle(
              title: T.t('Personal & Contact Info'),
              icon: LucideIcons.circleUser,
            ),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xffe2e8f0)),
              ),
              color: Colors.white,
              child: Column(
                children: [
                  _DetailRow(
                    icon: LucideIcons.user,
                    iconBg: const Color(0xffe0f2fe),
                    iconColor: const Color(0xff0284c7),
                    label: T.t('Full Name'),
                    value: fullName.isEmpty ? '—' : fullName,
                  ),
                  const Divider(
                    height: 1,
                    indent: 54,
                    endIndent: 16,
                    color: Color(0xfff1f5f9),
                  ),
                  _DetailRow(
                    icon: LucideIcons.mail,
                    iconBg: const Color(0xfffef3c7),
                    iconColor: const Color(0xffd97706),
                    label: T.t('Email Address'),
                    value: email.isEmpty ? '—' : email,
                  ),
                  const Divider(
                    height: 1,
                    indent: 54,
                    endIndent: 16,
                    color: Color(0xfff1f5f9),
                  ),
                  _DetailRow(
                    icon: LucideIcons.phone,
                    iconBg: const Color(0xffdcfce7),
                    iconColor: const Color(0xff16a34a),
                    label: T.t('Mobile Number'),
                    value: phone.isEmpty
                        ? T.t('Not provided')
                        : formatDisplayPhoneNumber(phone),
                  ),
                  const Divider(
                    height: 1,
                    indent: 54,
                    endIndent: 16,
                    color: Color(0xfff1f5f9),
                  ),
                  _DetailRow(
                    icon: LucideIcons.store,
                    iconBg: const Color(0xffede9fe),
                    iconColor: const Color(0xff7c3aed),
                    label: T.t('Registered Dairy'),
                    value: dairyName,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // 4. System & Account Status
            _SettingsSectionTitle(
              title: T.t('Security & App Status'),
              icon: LucideIcons.shieldCheck,
            ),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xffe2e8f0)),
              ),
              color: Colors.white,
              child: Column(
                children: [
                  _SettingsListTile(
                    icon: LucideIcons.keyRound,
                    iconBg: const Color(0xfffef3c7),
                    iconColor: const Color(0xffd97706),
                    title: T.t('Change password'),
                    subtitle: T.t('Update your login credentials'),
                    onTap: () =>
                        openPage(() => ChangePasswordPage(api: widget.api)),
                  ),
                  const Divider(
                    height: 1,
                    indent: 54,
                    endIndent: 16,
                    color: Color(0xfff1f5f9),
                  ),
                  _DetailRow(
                    icon: LucideIcons.checkCheck,
                    iconBg: const Color(0xffdcfce7),
                    iconColor: const Color(0xff15803d),
                    label: T.t('Account Role'),
                    value: 'Distributor (Administrator)',
                  ),
                  const Divider(
                    height: 1,
                    indent: 54,
                    endIndent: 16,
                    color: Color(0xfff1f5f9),
                  ),
                  _DetailRow(
                    icon: LucideIcons.sparkles,
                    iconBg: const Color(0xffccfbf1),
                    iconColor: const Color(0xff0f766e),
                    label: T.t('Application Version'),
                    value:
                        'v${AppUpdateService.currentVersion} (Build ${AppUpdateService.currentBuildNumber})',
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _buildMetricTile({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
    required Color bg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xfff8fafc),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.grey.shade600,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xff1f2937),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _profileInitial(Map<String, dynamic> profile) {
  final value = '${profile['name'] ?? profile['email'] ?? ''}'.trim();
  return value.isEmpty ? '?' : value.substring(0, 1).toUpperCase();
}

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key, required this.api});
  final ApiService api;

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final formKey = GlobalKey<FormState>();
  final current = TextEditingController();
  final next = TextEditingController();
  final confirm = TextEditingController();
  bool hideCurrent = true;
  bool hideNext = true;
  bool hideConfirm = true;
  bool busy = false;

  @override
  void dispose() {
    current.dispose();
    next.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await widget.api.changePassword(
        currentPassword: current.text,
        newPassword: next.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(T.t('Password changed successfully'))),
      );
      closePage();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfff1f5f9),
    appBar: AppBar(
      backgroundColor: const Color(0xff1b4d36),
      foregroundColor: Colors.white,
      elevation: 0,
      title: AppHeaderTitle(
        icon: LucideIcons.lock,
        child: Text(
          T.t('Change password'),
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
    ),
    body: Form(
      key: formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xffe2e8f0)),
            ),
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xfffef3c7),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          LucideIcons.keyRound,
                          color: Color(0xffd97706),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              T.t('Change password'),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Color(0xff1f2937),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              T.t(
                                'Minimum 6 characters, 1 number, 1 special character',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    textInputAction: TextInputAction.next,
                    controller: current,
                    obscureText: hideCurrent,
                    decoration: InputDecoration(
                      labelText: T.t('Current password'),
                      prefixIcon: const Icon(LucideIcons.lock, size: 18),
                      suffixIcon: IconButton(
                        tooltip: T.t('Show password'),
                        icon: Icon(
                          hideCurrent ? LucideIcons.eyeOff : LucideIcons.eye,
                          size: 18,
                        ),
                        onPressed: () =>
                            setState(() => hideCurrent = !hideCurrent),
                      ),
                    ),
                    validator: (value) =>
                        value == null || value.isEmpty ? T.t('Required') : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    textInputAction: TextInputAction.next,
                    controller: next,
                    obscureText: hideNext,
                    decoration: InputDecoration(
                      labelText: T.t('New password'),
                      prefixIcon: const Icon(LucideIcons.lock, size: 18),
                      suffixIcon: IconButton(
                        tooltip: T.t('Show password'),
                        icon: Icon(
                          hideNext ? LucideIcons.eyeOff : LucideIcons.eye,
                          size: 18,
                        ),
                        onPressed: () => setState(() => hideNext = !hideNext),
                      ),
                    ),
                    validator: _strongPasswordError,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    textInputAction: TextInputAction.done,
                    controller: confirm,
                    obscureText: hideConfirm,
                    decoration: InputDecoration(
                      labelText: T.t('Confirm new password'),
                      prefixIcon: const Icon(LucideIcons.lock, size: 18),
                      suffixIcon: IconButton(
                        tooltip: T.t('Show password'),
                        icon: Icon(
                          hideConfirm ? LucideIcons.eyeOff : LucideIcons.eye,
                          size: 18,
                        ),
                        onPressed: () =>
                            setState(() => hideConfirm = !hideConfirm),
                      ),
                    ),
                    validator: (value) => value == next.text
                        ? null
                        : T.t('Passwords do not match'),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: busy ? null : save,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: busy
                          ? DairyMilkLoader.mini(color: Colors.white, size: 20)
                          : Text(T.t('Change password')),
                    ),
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

/// Add customer, or edit one when [customer] is given — one shared form.
class CreateCustomerPage extends StatefulWidget {
  const CreateCustomerPage({
    super.key,
    required this.api,
    required this.defaultLiters,
    required this.defaultPrice,
    this.customer,
  });
  final ApiService api;
  final double defaultLiters;
  final double defaultPrice;
  final Map<String, dynamic>? customer;
  @override
  State<CreateCustomerPage> createState() => _CreateCustomerPageState();
}

class _CreateCustomerPageState extends State<CreateCustomerPage> {
  final formKey = GlobalKey<FormState>();
  late final TextEditingController name;
  late final TextEditingController liters;
  late final TextEditingController price;
  late final TextEditingController phone;
  String selectedCountryCode = '+91';
  String channel = 'whatsapp';
  bool busy = false;
  final nameFocus = FocusNode();
  // (name, number) pairs from the phone book; null until loaded or if access is denied.
  List<(String, String)>? _contacts;
  bool _contactsRequested = false;

  bool get isEdit => widget.customer != null;

  /// Asks for contacts access the first time the name field is focused,
  /// so typing a name can suggest matching phone-book entries.
  Future<void> _loadContacts() async {
    if (_contactsRequested || isEdit || kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    _contactsRequested = true;
    try {
      final status = await FlutterContacts.permissions.request(
        PermissionType.read,
      );
      if (status != PermissionStatus.granted &&
          status != PermissionStatus.limited) {
        return;
      }
      final all = await FlutterContacts.getAll(
        properties: {ContactProperty.phone},
      );
      final seen = <String>{};
      final list = <(String, String)>[
        for (final c in all)
          for (final p in c.phones)
            if ((c.displayName ?? '').trim().isNotEmpty &&
                seen.add(
                  '${c.displayName}|${p.number.replaceAll(RegExp(r'\D'), '')}',
                ))
              (c.displayName!.trim(), p.number),
      ];
      if (mounted) setState(() => _contacts = list);
    } catch (_) {
      // Contacts are only a typing shortcut; the form works without them.
    }
  }

  Iterable<(String, String)> _matchContacts(String text) {
    final q = text.trim().toLowerCase();
    if (q.length < 2 || _contacts == null) return const [];
    final qDigits = q.replaceAll(RegExp(r'\D'), '');
    return _contacts!
        .where(
          (c) =>
              c.$1.toLowerCase().contains(q) ||
              (qDigits.length >= 3 &&
                  c.$2.replaceAll(RegExp(r'\D'), '').contains(qDigits)),
        )
        .take(20);
  }

  void _fillFromContact((String, String) contact) {
    final parsed = contactPhoneToForm(contact.$2);
    setState(() {
      selectedCountryCode = parsed.$1;
      phone.text = parsed.$2;
    });
  }

  @override
  void initState() {
    super.initState();
    final c = widget.customer;
    name = TextEditingController(text: c == null ? '' : '${c['name'] ?? ''}');
    liters = TextEditingController(text: _formatNumber(widget.defaultLiters));
    price = TextEditingController(text: _formatNumber(widget.defaultPrice));
    nameFocus.addListener(() {
      if (nameFocus.hasFocus) _loadContacts();
    });
    final parsed = parseCustomerPhone(
      c == null ? '' : '${c['phoneNumber'] ?? ''}',
    );
    selectedCountryCode = parsed.$1;
    phone = TextEditingController(
      text: parsed.$1 == '+91' ? toIndianMobile(parsed.$2) : parsed.$2,
    );
  }

  @override
  void dispose() {
    name.dispose();
    nameFocus.dispose();
    liters.dispose();
    price.dispose();
    phone.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final values = <String, dynamic>{
        'name': name.text.trim(),
        'liters': double.parse(liters.text.trim()),
        'price': double.parse(price.text.trim()),
        'notificationChannel': channel,
      };
      final phoneValue = phone.text.trim();
      if (phoneValue.isNotEmpty) {
        values['phoneNumber'] = buildCustomerPhoneNumber(
          phoneValue,
          selectedCountryCode,
        );
      } else if (isEdit) {
        values['phoneNumber'] = ''; // cleared: the customer has no mobile now
      }
      if (isEdit) {
        await widget.api.updateCustomer('${widget.customer!['id']}', values);
      } else {
        await widget.api.createCustomer(values);
      }
      if (mounted) closePage(true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  static const _brand = Color(0xff2d7a55);
  static const _brandDark = Color(0xff1b4d36);

  InputDecoration _field(String label, {IconData? icon, String? suffix}) =>
      InputDecoration(
        labelText: label,
        prefixIcon: icon == null ? null : Icon(icon, size: 20, color: _brand),
        suffixText: suffix,
        filled: true,
        fillColor: const Color(0xfff8fafc),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xffe2e8f0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xffe2e8f0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _brand, width: 1.6),
        ),
      );

  Widget _section(String title, IconData icon, List<Widget> children) =>
      Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xffe3ebe6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: _brand),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xff1f2937),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfff1f5f9),
    appBar: AppBar(
      backgroundColor: _brandDark,
      foregroundColor: Colors.white,
      elevation: 0,
      title: AppHeaderTitle(
        icon: LucideIcons.userPlus,
        child: Text(
          T.t(isEdit ? 'Edit customer' : 'Add customer'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: AppButton(
          label: T.t(isEdit ? 'Save changes' : 'Save customer'),
          icon: Icons.check_rounded,
          loading: busy,
          onPressed: save,
        ),
      ),
    ),
    body: Form(
      key: formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          _section(T.t('Contact'), Icons.badge_outlined, [
            // Typing a name suggests phone contacts; picking one fills name + phone.
            RawAutocomplete<(String, String)>(
              textEditingController: name,
              focusNode: nameFocus,
              optionsBuilder: (value) => _matchContacts(value.text),
              displayStringForOption: (c) => c.$1,
              onSelected: _fillFromContact,
              fieldViewBuilder: (context, controller, focusNode, _) =>
                  TextFormField(
                    controller: controller,
                    focusNode: focusNode,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: _field(
                      T.t('Full name'),
                      icon: Icons.person_outline,
                    ),
                    validator: _required,
                  ),
              optionsViewBuilder: (context, onSelected, options) => Align(
                alignment: Alignment.topLeft,
                child: Material(
                  elevation: 4,
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: 260,
                      maxWidth: MediaQuery.sizeOf(context).width - 64,
                    ),
                    child: ListView(
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      children: [
                        for (final c in options)
                          ListTile(
                            dense: true,
                            leading: const CircleAvatar(
                              radius: 16,
                              backgroundColor: Color(0xffe6f2ec),
                              child: Icon(
                                Icons.person,
                                size: 18,
                                color: _brand,
                              ),
                            ),
                            title: Text(
                              c.$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(c.$2),
                            onTap: () => onSelected(c),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              textInputAction: TextInputAction.next,
              controller: phone,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                if (selectedCountryCode == '+91')
                  IndianMobileInputFormatter()
                else ...[
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(
                    selectedCountryCode.isEmpty ? 10 : 15,
                  ),
                ],
              ],
              decoration: _field(T.t('Customer phone number')).copyWith(
                hintText: selectedCountryCode.isNotEmpty
                    ? (selectedCountryCode == '+91'
                          ? '98765 43210'
                          : 'Phone number')
                    : '+91 98765 43210',
                helperText:
                    selectedCountryCode == '+91' || selectedCountryCode.isEmpty
                    ? T.t('10-digit mobile number (optional)')
                    : T.t(
                        '10-digit number or country-wise format (e.g. +91 98765 43210)',
                      ),
                helperMaxLines: 2,
                prefixIcon: Padding(
                  padding: const EdgeInsets.only(left: 10, right: 4),
                  child: PopupMenuButton<String>(
                    tooltip: T.t('Select Country'),
                    initialValue: selectedCountryCode,
                    onSelected: (code) {
                      setState(() {
                        selectedCountryCode = code;
                      });
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          kPopularCountries
                              .firstWhere(
                                (c) => c.code == selectedCountryCode,
                                orElse: () =>
                                    const CountryDialCode('', '', '🌐'),
                              )
                              .flag,
                          style: const TextStyle(fontSize: 16),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          selectedCountryCode.isNotEmpty
                              ? selectedCountryCode
                              : '🌐',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down, size: 18),
                        Container(
                          height: 20,
                          width: 1,
                          color: const Color(0xffcbd5e1),
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                      ],
                    ),
                    itemBuilder: (context) => kPopularCountries
                        .map(
                          (c) => PopupMenuItem<String>(
                            value: c.code,
                            child: Row(
                              children: [
                                Text(
                                  c.flag,
                                  style: const TextStyle(fontSize: 18),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${c.name} ${c.code.isNotEmpty ? "(${c.code})" : ""}',
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
              // Optional: some customers have no mobile; their bill is shown in person.
              validator: (val) => _validateCustomerPhone(
                val,
                selectedCountryCode,
                required: false,
              ),
            ),
          ]),
          const SizedBox(height: 14),
          _section(T.t('Daily milk'), Icons.water_drop_outlined, [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: liters,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    decoration: _field(T.t('Liters'), suffix: 'L'),
                    validator: _number,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    textInputAction: TextInputAction.next,
                    controller: price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: _field(T.t('Price per liter'), suffix: '₹/L'),
                    validator: _number,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // Live preview so the distributor can sanity-check before saving
            ListenableBuilder(
              listenable: Listenable.merge([liters, price]),
              builder: (context, _) {
                final l = double.tryParse(liters.text.trim()) ?? 0;
                final p = double.tryParse(price.text.trim()) ?? 0;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xffdcefe3),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Text(
                        T.t('Daily amount'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: _brandDark,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '₹ ${(l * p).toStringAsFixed(2)}',
                        style: GoogleFonts.spaceGrotesk(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: _brandDark,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ]),
        ],
      ),
    ),
  );
}

/// Edit uses the same form as Add, prefilled from [customer].
class EditCustomerPage extends StatelessWidget {
  const EditCustomerPage({
    super.key,
    required this.api,
    required this.customer,
  });
  final ApiService api;
  final Map<String, dynamic> customer;

  @override
  Widget build(BuildContext context) => CreateCustomerPage(
    api: api,
    customer: customer,
    defaultLiters: _asDouble(customer['liters']),
    defaultPrice: _asDouble(customer['price']),
  );
}

String? _required(String? value) =>
    value == null || value.trim().isEmpty ? 'Required' : null;

EdgeInsets _pagePadding(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final horizontal = width >= 600 ? 32.0 : (width < 360 ? 12.0 : 16.0);
  return EdgeInsets.symmetric(horizontal: horizontal, vertical: 16);
}

String? _strongPasswordError(String? value) {
  if (value == null || value.length < 6) {
    return T.t('Use at least 6 characters');
  }
  if (!RegExp(r'\d').hasMatch(value)) {
    return T.t('Include at least 1 number');
  }
  if (!RegExp(r'[^A-Za-z0-9]').hasMatch(value)) {
    return T.t('Include at least 1 special character');
  }
  return null;
}

String _formatNumber(double value) =>
    value == value.truncateToDouble() ? value.toStringAsFixed(0) : '$value';

String? _number(String? value) {
  if (value == null || value.trim().isEmpty) return T.t('Required');
  final number = double.tryParse(value.trim());
  if (number == null || !number.isFinite) return T.t('Enter a valid number');
  return number < 0 ? 'Cannot be negative' : null;
}

class CountryDialCode {
  final String name;
  final String code;
  final String flag;

  const CountryDialCode(this.name, this.code, this.flag);
}

const List<CountryDialCode> kPopularCountries = [
  CountryDialCode('India', '+91', '🇮🇳'),
  CountryDialCode('United States', '+1', '🇺🇸'),
  CountryDialCode('United Kingdom', '+44', '🇬🇧'),
  CountryDialCode('Canada', '+1', '🇨🇦'),
  CountryDialCode('Australia', '+61', '🇦🇺'),
  CountryDialCode('UAE', '+971', '🇦🇪'),
  CountryDialCode('Saudi Arabia', '+966', '🇸🇦'),
  CountryDialCode('New Zealand', '+64', '🇳🇿'),
  CountryDialCode('Singapore', '+65', '🇸🇬'),
  CountryDialCode('Germany', '+49', '🇩🇪'),
  CountryDialCode('France', '+33', '🇫🇷'),
  CountryDialCode('Kenya', '+254', '🇰🇪'),
  CountryDialCode('South Africa', '+27', '🇿🇦'),
  CountryDialCode('Nepal', '+977', '🇳🇵'),
  CountryDialCode('Bangladesh', '+880', '🇧🇩'),
  CountryDialCode('Pakistan', '+92', '🇵🇰'),
  CountryDialCode('Direct (No code)', '', '🌐'),
];

/// Validates whether a phone input strictly follows:
/// 1. Exactly 10 digits (national 10-digit format for any country), OR
/// 2. Country-wise international format (10-15 digits total, E.164 compliant).
///
/// Strictly rejects inputs < 10 digits (such as 7 digits), > 15 digits, or invalid characters.
bool isValidCustomerPhoneNumber(String? value) {
  if (value == null) return false;
  final clean = value.trim();
  if (clean.isEmpty) return false;

  // Only allow digits, optional leading '+', and formatting characters (spaces, hyphens, parentheses)
  if (!RegExp(r'^\+?[0-9\s\-()]+$').hasMatch(clean)) return false;

  final digits = clean.replaceAll(RegExp(r'\D'), '');

  // Must have between 10 and 15 digits (ITU-T E.164 recommendation)
  if (digits.length < 10 || digits.length > 15) return false;

  // Specific check for India (+91 or starts with 91 followed by digits)
  if (clean.startsWith('+91') ||
      (clean.startsWith('91') && digits.length >= 12)) {
    final after91 = digits.startsWith('91') ? digits.substring(2) : digits;
    if (after91.length != 10) return false;
    return RegExp(r'^[6-9]\d{9}$').hasMatch(after91);
  }

  // Reject Indian numbers entered with 11 digits starting with 6-9
  if (!clean.startsWith('+') &&
      digits.length == 11 &&
      RegExp(r'^[6-9]').hasMatch(digits)) {
    return false;
  }

  // Case 1: If starts with '+', country code cannot start with '0'
  if (clean.startsWith('+')) {
    final withoutPlus = clean.substring(1).replaceAll(RegExp(r'\D'), '');
    return withoutPlus.length >= 10 && !withoutPlus.startsWith('0');
  }

  // Case 2: Exactly 10 digits (works for any country's 10-digit numbers, not restricted to India)
  if (digits.length == 10) {
    return true;
  }

  // Case 3: 11-15 digits without '+'
  return !digits.startsWith('0');
}

/// Reduces any way an Indian mobile is written ("+91 98765 43210", "919876543210",
/// "098765 43210", "98765-43210") to its 10 national digits.
/// Only strips once there are more than 10 digits, so typing "+91..." key by key
/// also ends correct: the 91 drops off as the 11th digit arrives.
String toIndianMobile(String input) {
  var digits = input.replaceAll(RegExp(r'\D'), '');
  if (digits.length > 10 && digits.startsWith('91')) {
    digits = digits.substring(2);
  } else if (digits.length > 10 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  return digits.length > 10 ? digits.substring(0, 10) : digits;
}

/// Applies [toIndianMobile] while typing/pasting into a +91 phone field.
class IndianMobileInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = toIndianMobile(newValue.text);
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}

String buildCustomerPhoneNumber(String rawPhone, String countryCode) {
  final clean = rawPhone.trim();
  if (clean.isEmpty) return '';

  if (clean.startsWith('+')) {
    final digits = clean.substring(1).replaceAll(RegExp(r'\D'), '');
    return '+$digits';
  }

  if (countryCode == '+91') return '+91${toIndianMobile(clean)}';

  final digits = clean.replaceAll(RegExp(r'\D'), '');
  if (countryCode.isNotEmpty) {
    final prefixDigits = countryCode.replaceAll(RegExp(r'\D'), '');
    if (prefixDigits.isNotEmpty &&
        digits.startsWith(prefixDigits) &&
        digits.length > 10) {
      return '+$digits';
    }
    return '$countryCode$digits';
  }

  return digits;
}

(String, String) parseCustomerPhone(String storedPhone) {
  final clean = storedPhone.trim();
  if (clean.isEmpty) return ('+91', '');

  if (clean.startsWith('+')) {
    for (final c in kPopularCountries) {
      if (c.code.isNotEmpty && clean.startsWith(c.code)) {
        return (c.code, clean.substring(c.code.length).trim());
      }
    }
    return ('', clean);
  }

  if (clean.length == 10) {
    return ('+91', clean);
  }
  if (clean.length == 12 && clean.startsWith('91')) {
    return ('+91', clean.substring(2));
  }

  return ('', clean);
}

/// Splits a phone-book number ("+91 98765-43210", "098765 43210") into the
/// add-customer form's (country code, number field) values.
(String, String) contactPhoneToForm(String number) {
  final raw = number.replaceAll(RegExp(r'[^\d+]'), '');
  var parsed = parseCustomerPhone(raw);
  // Numbers saved without a country code are local Indian numbers.
  if (parsed.$1.isEmpty && !raw.startsWith('+')) parsed = ('+91', raw);
  return (
    parsed.$1,
    parsed.$1 == '+91' ? toIndianMobile(parsed.$2) : parsed.$2,
  );
}

String? _validateCustomerPhone(
  String? value,
  String countryCode, {
  bool required = true,
}) {
  if (value == null || value.trim().isEmpty) {
    return required ? T.t('Required') : null;
  }

  final clean = value.trim();
  final digits = countryCode == '+91'
      ? toIndianMobile(clean)
      : clean.replaceAll(RegExp(r'\D'), '');

  // For India (+91 or default 10-digit mobile number)
  if (countryCode == '+91' ||
      countryCode == '91' ||
      (countryCode.isEmpty && !clean.startsWith('+'))) {
    if (digits.length != 10) {
      return T.t('Enter a valid 10-digit mobile number');
    }
    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(digits)) {
      return T.t('Indian mobile numbers must start with 6, 7, 8, or 9');
    }
    return null;
  }

  final fullNumber = buildCustomerPhoneNumber(value, countryCode);
  if (!isValidCustomerPhoneNumber(fullNumber)) {
    return T.t('Enter a valid 10-digit number or country format');
  }
  return null;
}
