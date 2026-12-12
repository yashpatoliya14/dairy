import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

/// The app's one Riverpod container; `main` and tests put it above the widget tree with
/// `UncontrolledProviderScope`.
///
/// shortcut: a global container so GetX controllers that are not migrated yet can read providers
/// (`appContainer.read(...)`); once the last GetX controller is gone, use a plain ProviderScope.
ProviderContainer appContainer = ProviderContainer();

/// Fresh state for the next test (providers keep their state for the whole app otherwise);
/// [overrides] swap in fakes, e.g. `apiProvider.overrideWithValue(fakeApi)`.
@visibleForTesting
void resetAppContainer({List<Override> overrides = const []}) {
  appContainer.dispose();
  appContainer = ProviderContainer(overrides: overrides);
}
