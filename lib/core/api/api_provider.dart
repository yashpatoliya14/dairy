import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:dairy/core/api/api_service.dart';

/// The one API client of the app (session, offline outbox and caches live in it).
final apiProvider = Provider<ApiService>((ref) => ApiService());
