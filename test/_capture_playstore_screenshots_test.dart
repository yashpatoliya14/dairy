import 'dart:io';
import 'dart:ui' as ui;

import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
import 'package:dairy/app/providers.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/plans/screens/plans_screen.dart';
import 'package:dairy/features/entries/screens/daily_collection_screen.dart';
import 'package:dairy/features/dashboard/screens/dashboard_screen.dart';
import 'package:dairy/features/entries/screens/monthly_entries_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_theme.dart';
import 'test_scope.dart';

class _ShotApi extends ApiService {
  _ShotApi() : super(baseUrl: 'http://localhost:3000');

  @override
  bool get hasSession => true;

  @override
  Future<Map<String, dynamic>> getProfile() async => {
    'dairyName': 'Gokul Milk Dairy',
    'name': 'Haresh Sambad',
    'phoneNumber': '+91 98250 11223',
  };

  @override
  Future<Map<String, dynamic>> getSettings() async => {
    'defaultLiters': 2.0,
    'defaultPrice': 62.0,
  };

  @override
  Future<List<Map<String, dynamic>>> getCustomers() async => [
    {
      'id': 'c1',
      'cid': 'c1',
      'name': 'Rameshbhai Patel',
      'uniqueNumber': '1',
      'defaultLiters': 2.5,
      'defaultPrice': 64.0,
      'phoneNumber': '9825122441',
    },
    {
      'id': 'c2',
      'cid': 'c2',
      'name': 'Sureshbhai Shah',
      'uniqueNumber': '2',
      'defaultLiters': 2.0,
      'defaultPrice': 64.0,
      'phoneNumber': '9879055120',
    },
    {
      'id': 'c3',
      'cid': 'c3',
      'name': 'Bhavnaben Desai',
      'uniqueNumber': '3',
      'defaultLiters': 1.5,
      'defaultPrice': 62.0,
      'phoneNumber': '9904111882',
    },
    {
      'id': 'c4',
      'cid': 'c4',
      'name': 'Maheshbhai Yadav',
      'uniqueNumber': '4',
      'defaultLiters': 3.0,
      'defaultPrice': 64.0,
      'phoneNumber': '9724488017',
    },
    {
      'id': 'c5',
      'cid': 'c5',
      'name': 'Kiranbhai Chaudhary',
      'uniqueNumber': '5',
      'defaultLiters': 2.0,
      'defaultPrice': 60.0,
      'phoneNumber': '9825344991',
    },
  ];

  @override
  Future<Map<String, dynamic>> getDailySummary({
    String? date,
    bool showLoader = false,
  }) async => {
    'date': '2026-12-02',
    'dairyName': 'Gokul Milk Dairy',
    'summary': {
      'totalLiters': 184.5,
      'totalAmount': 11620.0,
      'totalCustomers': 48,
      'completedEntriesCount': 42,
      'missingEntriesCount': 6,
      'sentCount': 38,
      'openedCount': 2,
      'pendingCount': 0,
      'failedCount': 0,
      'notSentCount': 4,
    },
    'customers': [
      {
        'customer': {
          'id': 'c1',
          'name': 'Rameshbhai Patel',
          'uniqueNumber': '1',
          'defaultLiters': 2.5,
          'defaultPrice': 64.0,
          'phoneNumber': '9825122441',
        },
        'entry': {'id': 'e1', 'liters': 2.5, 'price': 64.0, 'total': 160.0},
        'hasEntry': true,
        'messageLog': {'status': 'sent'},
      },
      {
        'customer': {
          'id': 'c2',
          'name': 'Sureshbhai Shah',
          'uniqueNumber': '2',
          'defaultLiters': 2.0,
          'defaultPrice': 64.0,
          'phoneNumber': '9879055120',
        },
        'entry': {'id': 'e2', 'liters': 2.0, 'price': 64.0, 'total': 128.0},
        'hasEntry': true,
        'messageLog': {'status': 'sent'},
      },
      {
        'customer': {
          'id': 'c3',
          'name': 'Bhavnaben Desai',
          'uniqueNumber': '3',
          'defaultLiters': 1.5,
          'defaultPrice': 62.0,
          'phoneNumber': '9904111882',
        },
        'entry': {'id': 'e3', 'liters': 1.5, 'price': 62.0, 'total': 93.0},
        'hasEntry': true,
        'messageLog': {'status': 'not_sent'},
      },
      {
        'customer': {
          'id': 'c4',
          'name': 'Maheshbhai Yadav',
          'uniqueNumber': '4',
          'defaultLiters': 3.0,
          'defaultPrice': 64.0,
          'phoneNumber': '9724488017',
        },
        'entry': null,
        'hasEntry': false,
        'messageLog': {'status': 'not_sent'},
      },
      {
        'customer': {
          'id': 'c5',
          'name': 'Kiranbhai Chaudhary',
          'uniqueNumber': '5',
          'defaultLiters': 2.0,
          'defaultPrice': 60.0,
          'phoneNumber': '9825344991',
        },
        'entry': {'id': 'e5', 'liters': 2.0, 'price': 60.0, 'total': 120.0},
        'hasEntry': true,
        'messageLog': {'status': 'sent'},
      },
    ],
  };

  @override
  Future<Map<String, dynamic>> getMilkEntriesForMonth(
    String customerId, {
    required int year,
    required int month,
  }) async {
    final entries = [
      for (var d = 1; d <= 12; d++)
        {
          'id': 'me_$d',
          'entryDate':
              '$year-${month.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}',
          'liters': d % 3 == 0 ? 3.0 : 2.5,
          'price': 64.0,
          'total': (d % 3 == 0 ? 3.0 : 2.5) * 64.0,
        },
    ];
    return {
      'year': year,
      'month': month,
      'daysInMonth': 31,
      'entriesCount': entries.length,
      'totalLiters': 32.0,
      'totalAmount': 2048.0,
      'entries': entries,
    };
  }

  @override
  Future<Map<String, dynamic>> getCustomerBillSummary({
    required String customerId,
    required int year,
    required int month,
  }) async => {
    'grossPastDue': 0.0,
    'grossPastAdvance': 0.0,
    'pastMonthsDue': 0.0,
    'netBalanceDue': 1048.0,
    'netAdvance': 0.0,
    'thisMonthPaid': 1000.0,
    'hasPayment': true,
  };

  @override
  Future<Map<String, dynamic>?> getPaymentEntry({
    required String customerId,
    required int year,
    required int month,
  }) async => {
    'year': year,
    'month': month,
    'receivedAmount': 1000.0,
    'note': 'UPI',
  };

  @override
  Future<Map<String, dynamic>> planQuote(
    Map<String, dynamic> selection,
  ) async => {
    'amount': 299,
    'periodPrice': 299,
    'price': 299,
    'currency': 'INR',
    'customers': selection['customers'] ?? 300,
    'periodMonths': selection['periodMonths'] ?? 1,
    'tier': selection['tier'] ?? 'standard',
  };
}

Future<void> _saveBoundary(
  WidgetTester tester,
  GlobalKey key,
  String filename,
) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = byteData!.buffer.asUint8List();
    await File('playstore_assets/$filename').writeAsBytes(bytes);
  });
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  setUpAll(() async {
    await (FontLoader('Roboto')
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf')))
        .load();
    await (FontLoader('packages/lucide_icons_flutter/Lucide')..addFont(
          rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf'),
        ))
        .load();
    // Icons + google_fonts families can't load in tests; use the SDK's bundled MaterialIcons/Roboto.
    final sdkFonts =
        '${Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path}/bin/cache/artifacts/material_fonts';
    Future<ByteData> sdkFont(String f) async =>
        ByteData.sublistView(await File('$sdkFonts/$f').readAsBytes());
    await (FontLoader(
      'MaterialIcons',
    )..addFont(sdkFont('materialicons-regular.otf'))).load();
    const roboto = {
      100: 'thin',
      200: 'thin',
      300: 'light',
      400: 'regular',
      500: 'medium',
      600: 'bold',
      700: 'bold',
      800: 'black',
      900: 'black',
    };
    for (final family in [
      'SpaceGrotesk',
      'Manrope',
      'DMSans',
      'PlusJakartaSans',
    ]) {
      for (final MapEntry(key: w, value: file) in roboto.entries) {
        await (FontLoader(
          '${family}_${w == 400 ? 'regular' : w}',
        )..addFont(sdkFont('roboto-$file.ttf'))).load();
      }
    }
    // shortcut: Windows-only symbol font for the '✓' chip; skipped elsewhere (box glyph shows).
    final symbols = File('C:/Windows/Fonts/seguisym.ttf');
    if (symbols.existsSync()) {
      await (FontLoader(
        'Symbols',
      )..addFont(symbols.readAsBytes().then(ByteData.sublistView))).load();
    }
    for (final dir in ['foldable', 'tablet_7in', 'tablet_10in']) {
      await Directory('playstore_assets/$dir').create(recursive: true);
    }
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({'dairy_app_language': 'en'});
    Get.testMode = true;
  });

  tearDown(() {
    Get.reset();
  });

  testWidgets('Capture 4 phone screenshots', (tester) async {
    await _captureShots(tester, [
      (const Size(1080, 2160), 'dashboard', 'screenshot_1_dashboard.png'),
      (const Size(1080, 2160), 'daily', 'screenshot_2_daily_collection.png'),
      (const Size(1080, 2160), 'monthly', 'screenshot_3_monthly_bill.png'),
      (const Size(1080, 2160), 'plans', 'screenshot_4_plans.png'),
    ]);
  });

  // Play Console foldable set: unfolded 1:1 + 4:3, outer screen 10:16 portrait; sides 960–3840 px.
  testWidgets('Capture foldable screenshots', (tester) async {
    await _captureShots(tester, [
      (
        const Size(1800, 1800),
        'dashboard',
        'foldable/foldable_1_unfolded_1x1_dashboard.png',
      ),
      (
        const Size(2400, 1800),
        'daily',
        'foldable/foldable_2_unfolded_4x3_daily_collection.png',
      ),
      (
        const Size(1080, 1728),
        'dashboard',
        'foldable/foldable_3_outer_10x16_dashboard.png',
      ),
      (
        const Size(2400, 1800),
        'monthly',
        'foldable/foldable_4_unfolded_4x3_monthly_bill.png',
      ),
      (
        const Size(1800, 1800),
        'plans',
        'foldable/foldable_5_unfolded_1x1_plans.png',
      ),
    ]);
  });

  // Play Console tablets, 9:16 portrait: 7-inch sides 320–3840 px, 10-inch sides 1080–7680 px.
  testWidgets('Capture tablet screenshots', (tester) async {
    const t7 = Size(1728, 3072); // 576x1024 logical @3x
    const t10 = Size(2160, 3840); // 720x1280 logical @3x
    await _captureShots(tester, [
      for (final (size, dir) in [(t7, 'tablet_7in'), (t10, 'tablet_10in')]) ...[
        (size, 'dashboard', '$dir/1_dashboard.png'),
        (size, 'daily', '$dir/2_daily_collection.png'),
        (size, 'monthly', '$dir/3_monthly_bill.png'),
        (size, 'plans', '$dir/4_plans.png'),
      ],
    ]);
  });
}

// AppBar titleTextStyle has no fontFamily, so tests draw it in the box-glyph test font.
final _shotTheme = () {
  final t = testAppTheme();
  final bar = t.appBarTheme;
  return t.copyWith(
    // Noto Sans has no '✓'; the device falls back to a system font, tests need it named.
    textTheme: t.textTheme.apply(fontFamilyFallback: ['Symbols']),
    appBarTheme: bar.copyWith(
      titleTextStyle: bar.titleTextStyle?.copyWith(fontFamily: 'Roboto'),
      toolbarTextStyle: (bar.toolbarTextStyle ?? t.textTheme.bodyMedium)
          ?.copyWith(fontFamily: 'Roboto'),
    ),
  );
}();

Future<void> _captureShots(
  WidgetTester tester,
  List<(Size, String, String)> shots,
) async {
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  final api = _ShotApi();
  resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
  final ctrl = appContainer.read(dashboardProvider.notifier);
  await ctrl.load();
  ctrl.setPlan({
    'status': 'active',
    'tier': 'standard',
    'customers': 300,
    'quota': 300,
    'used': 48,
    'price': 299,
    'periodMonths': 1,
    'renewsAt': '2027-01-01T00:00:00.000Z',
    'features': {
      'monthly': true,
      'biweekly': false,
      'weekly': false,
      'daily': false,
      'qr': true,
    },
  });

  Future<void> pumpAndCapture(Widget child, String file) async {
    final key = GlobalKey();
    await tester.pumpWidget(withProviders(
      RepaintBoundary(
        key: key,
        child: GetMaterialApp(
          key: ValueKey(
            file,
          ), // fresh app per shot; a reused app keeps its first `home` route
          // GetX's default global Get.key would carry the first Navigator (and its route) across shots.
          navigatorKey: GlobalKey<NavigatorState>(),
          debugShowCheckedModeBanner: false,
          theme: _shotTheme,
          home: child,
        ),
      )),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await _saveBoundary(tester, key, file);
  }

  final customer = {
    'id': 'c1',
    'cid': 'c1',
    'name': 'Rameshbhai Patel',
    'uniqueNumber': '1',
    'defaultLiters': 2.5,
    'defaultPrice': 64.0,
    'phoneNumber': '9825122441',
  };
  final screens = <String, Widget Function()>{
    'dashboard': () => DashboardScreen(
      api: api,
      onNavigateTab: (_) {},
      onOpenAddCustomer: () {},
      onOpenBulkAdd: () {},
    ),
    'daily': () => Scaffold(
      backgroundColor: const Color(0xfff1f5f9),
      body: DailyCollectionScreen(api: api),
    ),
    'monthly': () => MonthlyEntriesScreen(api: api, customer: customer),
    'plans': () => const PlansScreen(),
  };

  for (final (size, screen, file) in shots) {
    tester.view.physicalSize = size;
    await pumpAndCapture(screens[screen]!(), file);
  }
}
