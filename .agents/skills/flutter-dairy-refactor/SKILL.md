---
name: flutter-dairy-refactor
description: >-
  Architectural patterns, Riverpod state management, offline-first sync, and modular refactoring guide
  for the DairyDesk Flutter mobile app. Use when editing or refactoring Flutter code in dairy/,
  splitting large widget files, managing local storage, or handling offline milk entry collection.
---

# DairyDesk Flutter App Architecture & Refactoring Skill

This skill guides development, state management, offline caching, and refactoring for the DairyDesk Flutter application (`dairy/`).

## Folder structure (feature-first)
```text
lib/
├── main.dart             # startup only: orientation, notifications, error widget, runApp
├── app/                  # DairyApp, theme, home shell (bottom bar), app-wide controller
├── core/                 # api/ (ApiService), l10n/ (T.t translations), services/, utils/ (phone, format, validators)
├── ui/                   # design system and shared widgets: tokens, buttons, dialogs, header,
│                         #   openPage/closePage, loader, date picker, paged list, states, settings tiles
└── features/<feature>/   # auth, dashboard, customers, entries, payments, messages, milk_card,
    ├── screens/          #   plans, settings, voice_entry, app_update
    ├── widgets/
    └── state/            # controllers / providers for that feature
```
- A widget used by two or more features goes in `ui/`; anything else stays in its feature.
- Navigate with `openPage` / `closePage` / `replaceAllPages` (`ui/app_nav.dart`, global `navigatorKey`);
  show messages with `showSnack` (an overlay card above sheets and dialogs). GetX is removed: do not add it back.

## State management: Riverpod
- Target: `flutter_riverpod` 3 (`Notifier` / `AsyncNotifier`, no code generation). New state goes in
  `features/<feature>/state/` as providers; widgets watch only what they show (`ref.watch(p.select(...))`).
- Migrated: app session (`app/app_session.dart`), bottom bar order, dashboard
  (`features/dashboard/state/dashboard_notifier.dart`: immutable `DashboardState`, `dashboardProvider`).
  Monthly entries (`features/entries/state/monthly_entries_notifier.dart`: `monthlyEntriesProvider`,
  an autoDispose family per customer that loads itself; tests keep it alive with `appContainer.listen`
  and await `notifier.ready`). Language: `languageProvider`
  (`core/l10n/app_language.dart`), mirrored in `T.current` for code without a `ref`. The update service
  exposes `ValueNotifier`s, read with `ListenableBuilder`.
- Code outside widgets reads providers through `appContainer` (`app/providers.dart`); tests swap the
  API with `resetAppContainer(overrides: [apiProvider.overrideWithValue(fake)])` and wrap
  `pumpWidget` in `withProviders` (`test/test_scope.dart`).
- Speed check: `flutter test test_perf/perf_baseline_test.dart`, compared with `test_perf/BASELINE.md`
  (compare the rebuild counts; the milliseconds are noisy).
- Keep it fast: the bottom-bar tabs are built when first opened and reused (`home_shell.dart`); filter
  lists with `customerSearch(query)` and sort with `sortCustomersByNumber` (`customer_search.dart`), never
  inside a comparator; parse big replies with `decodeJson` (`core/utils/json.dart`); wrap new
  always-running animations in a `RepaintBoundary`.

---

## Offline-First Milk Collection Pattern

In rural collection centers, internet connectivity fluctuates:
1. **Cache Locally First**:
   - Save entries to `shared_preferences` (or local SQLite/Hive queue) with status `'pending_sync'`.
2. **Background Sync**:
   - When network connectivity is restored, iterate through pending entries and dispatch them to the NestJS backend batch endpoint.
3. **Safe Numeric Parsing**:
   - Farmers or collectors may enter numbers with commas or trailing dots. Always sanitize before `double.tryParse()`:
   ```dart
   double parseInput(String input) {
     final clean = input.replaceAll(',', '.').trim();
     return double.tryParse(clean) ?? 0.0;
   }
   ```

---

## WhatsApp Receipt Launching via `url_launcher`

Direct WhatsApp delivery slip sharing from the mobile app:
```dart
import 'package:url_launcher/url_launcher.dart';

Future<void> sendWhatsAppSlip({required String phone, required String message}) async {
  final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
  final encodedMsg = Uri.encodeComponent(message);
  final uri = Uri.parse('whatsapp://send?phone=$cleanPhone&text=$encodedMsg');
  
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri);
  } else {
    // Fallback to web WhatsApp URL
    final webUri = Uri.parse('https://wa.me/$cleanPhone?text=$encodedMsg');
    await launchUrl(webUri, mode: LaunchMode.externalApplication);
  }
}
```

---

## Build & Release Verification
- Build APK:
  ```bash
  flutter build apk --release
  ```
- Build smaller per-architecture APKs:
  ```bash
  flutter build apk --split-per-abi
  ```
