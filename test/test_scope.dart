import 'package:dairy/app/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Puts the app's Riverpod container above [app], as `main` does.
Widget withProviders(Widget app) => UncontrolledProviderScope(container: appContainer, child: app);
