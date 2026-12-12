import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bottom bar tab order as page ids: 0 Home, 1 Customers, 2 Messages, 3 Settings.
final navOrderProvider = NotifierProvider<NavOrderNotifier, List<int>>(NavOrderNotifier.new);

class NavOrderNotifier extends Notifier<List<int>> {
  static const _key = 'bottom_nav_order';
  static const defaultOrder = [0, 1, 2, 3];

  @override
  List<int> build() {
    unawaited(_load());
    return defaultOrder;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_key)?.map(int.tryParse).toList();
      // Only accept a full permutation of the 4 pages; anything else keeps the default.
      if (saved != null && saved.length == 4 && {0, 1, 2, 3}.containsAll(saved) && saved.toSet().length == 4) {
        state = List.unmodifiable(saved.cast<int>());
      }
    } catch (_) {}
  }

  /// Saves the order the user dragged in Settings > Bottom bar order.
  Future<void> set(List<int> order) async {
    state = List.unmodifiable(order);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, order.map((e) => '$e').toList());
  }
}
