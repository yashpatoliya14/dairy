import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class ReminderTypeInfo {
  final String id;
  final String label;
  final String notificationTitle;
  final String notificationBody;
  final String payload;

  const ReminderTypeInfo({
    required this.id,
    required this.label,
    required this.notificationTitle,
    required this.notificationBody,
    required this.payload,
  });
}

const List<ReminderTypeInfo> kReminderTypes = [
  ReminderTypeInfo(
    id: 'whatsapp_messages',
    label: 'રાત: દૈનિક મેસેજ મોકલો / બિલ ચેક કરો 💬',
    notificationTitle: 'દૈનિક મેસેજ મોકલો 💬',
    notificationBody:
        'રાતનો સમય થઈ ગયો! બધા ગ્રાહકોને આજનો દૈનિક WhatsApp મેસેજ મોકલો અથવા તેમનાં બિલ ચેક કરો.',
    payload: 'whatsapp_messages',
  ),
  ReminderTypeInfo(
    id: 'check_ledger',
    label: 'બપોર: બિલની ગણતરી 🧾',
    notificationTitle: 'બિલની ગણતરી 🧾',
    notificationBody:
        'બપોરનો સમય થઈ ગયો! સવારની દૂધની એન્ટ્રીઓ અને ગ્રાહકોના બિલની ગણતરી ચેક કરો.',
    payload: 'check_ledger',
  ),
  ReminderTypeInfo(
    id: 'morning_delivery',
    label: 'સવાર: દૂધ વિતરણ / ડિલિવરી 🛵',
    notificationTitle: 'સવારનું દૂધ વિતરણ 🛵',
    notificationBody:
        'સુપ્રભાત! સવારના દૂધ વિતરણ અને કલેક્શન શરૂ કરવાનો સમય થઈ ગયો છે.',
    payload: 'morning_delivery',
  ),
  ReminderTypeInfo(
    id: 'evening_delivery',
    label: 'સાંજ: દૂધ વિતરણ / ડિલિવરી 🛵',
    notificationTitle: 'સાંજનું દૂધ વિતરણ 🛵',
    notificationBody:
        'સાંજનો સમય થઈ ગયો! સાંજના દૂધ વિતરણ અને એન્ટ્રી કરવાનો સમય થઈ ગયો છે.',
    payload: 'evening_delivery',
  ),
];

/// The reminder that suits a time of day: morning and evening milk delivery,
/// afternoon bill calculation, night daily messages / bill check.
String reminderTypeForHour(int hour) {
  if (hour >= 4 && hour < 11) return 'morning_delivery';
  if (hour >= 11 && hour < 16) return 'check_ledger';
  if (hour >= 16 && hour < 20) return 'evening_delivery';
  return 'whatsapp_messages';
}

ReminderTypeInfo getReminderTypeInfo(String id) {
  return kReminderTypes.firstWhere(
    (t) => t.id == id,
    orElse: () => kReminderTypes[0],
  );
}

class ReminderSlot {
  final String id;
  int hour;
  int minute;
  String type;
  bool isEnabled;

  ReminderSlot({
    required this.id,
    required this.hour,
    required this.minute,
    required this.type,
    this.isEnabled = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'hour': hour,
        'minute': minute,
        'type': type,
        'isEnabled': isEnabled,
      };

  factory ReminderSlot.fromJson(Map<String, dynamic> json) => ReminderSlot(
        id: json['id'] as String? ?? 'slot_${DateTime.now().millisecondsSinceEpoch}',
        hour: (json['hour'] as num?)?.toInt().clamp(0, 23) ?? 22,
        minute: (json['minute'] as num?)?.toInt().clamp(0, 59) ?? 0,
        type: json['type'] as String? ?? 'whatsapp_messages',
        isEnabled: json['isEnabled'] as bool? ?? true,
      );

  ReminderSlot copyWith({
    String? id,
    int? hour,
    int? minute,
    String? type,
    bool? isEnabled,
  }) =>
      ReminderSlot(
        id: id ?? this.id,
        hour: hour ?? this.hour,
        minute: minute ?? this.minute,
        type: type ?? this.type,
        isEnabled: isEnabled ?? this.isEnabled,
      );

  String get formattedTime {
    final h12 = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
    final ampm = hour >= 12 ? 'PM' : 'AM';
    final minuteStr = minute.toString().padLeft(2, '0');
    return '${h12.toString().padLeft(2, '0')}:$minuteStr $ampm';
  }
}

class NotificationService {
  static final NotificationService instance = NotificationService._internal();
  factory NotificationService() => instance;
  NotificationService._internal();

  static const int maxReminderSlots = 7;

  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _tzInitialized = false;
  Function(String?)? _onNotificationTap;
  static const String _prefKeySlots = 'daily_reminder_slots';

  /// Four reminders every new account starts with; users can change or remove them.
  static List<ReminderSlot> getDefaultSlots() => [
        ReminderSlot(
          id: 'slot_morning',
          hour: 7,
          minute: 0,
          type: 'morning_delivery',
          isEnabled: true,
        ),
        ReminderSlot(
          id: 'slot_afternoon',
          hour: 14,
          minute: 0,
          type: 'check_ledger',
          isEnabled: true,
        ),
        ReminderSlot(
          id: 'slot_evening',
          hour: 18,
          minute: 0,
          type: 'evening_delivery',
          isEnabled: true,
        ),
        ReminderSlot(
          id: 'slot_night',
          hour: 22,
          minute: 0,
          type: 'whatsapp_messages',
          isEnabled: true,
        ),
      ];

  @visibleForTesting
  static String resolveLocalTimeZoneName(DateTime sample) {
    final locations = tz.timeZoneDatabase.locations;
    final rawName = sample.timeZoneName.trim();
    if (locations.containsKey(rawName)) {
      return rawName;
    }

    final offsetMs = sample.timeZoneOffset.inMilliseconds;
    // Fast-path India Standard Time (+05:30) where Android reports 'IST' or 'GMT+05:30'
    if (offsetMs == 19800000 &&
        (rawName.isEmpty ||
            rawName == 'IST' ||
            rawName.contains('05:30') ||
            rawName.contains('Kolkata'))) {
      if (locations.containsKey('Asia/Kolkata')) {
        return 'Asia/Kolkata';
      }
    }

    for (final entry in locations.entries) {
      final loc = entry.value;
      if (loc.currentTimeZone.offset == offsetMs &&
          loc.currentTimeZone.abbreviation == rawName) {
        return entry.key;
      }
    }

    for (final entry in locations.entries) {
      if (entry.value.currentTimeZone.offset == offsetMs) {
        return entry.key;
      }
    }

    return 'UTC';
  }

  @visibleForTesting
  static void configureLocalTimeZone([DateTime? sample]) {
    tz_data.initializeTimeZones();
    final locationName = resolveLocalTimeZoneName(sample ?? DateTime.now());
    tz.setLocalLocation(tz.getLocation(locationName));
  }

  @visibleForTesting
  static tz.TZDateTime computeNextScheduledDate(
    int hour,
    int minute, {
    tz.TZDateTime? now,
  }) {
    final current = now ?? tz.TZDateTime.now(tz.local);
    var scheduledDate = tz.TZDateTime(
      tz.local,
      current.year,
      current.month,
      current.day,
      hour,
      minute,
    );
    if (!scheduledDate.isAfter(current)) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }
    return scheduledDate;
  }

  void _ensureTimeZoneConfigured() {
    if (_tzInitialized) return;
    configureLocalTimeZone();
    _tzInitialized = true;
  }

  Future<void> initialize({Function(String?)? onNotificationTap}) async {
    if (onNotificationTap != null) {
      _onNotificationTap = onNotificationTap;
    }
    if (_initialized || kIsWeb) return;

    try {
      _ensureTimeZoneConfigured();

      const AndroidInitializationSettings initializationSettingsAndroid =
          AndroidInitializationSettings('@mipmap/ic_launcher');

      const DarwinInitializationSettings initializationSettingsDarwin =
          DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );

      const InitializationSettings initializationSettings =
          InitializationSettings(
        android: initializationSettingsAndroid,
        iOS: initializationSettingsDarwin,
      );

      await flutterLocalNotificationsPlugin.initialize(
        initializationSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          developer.log('Notification tapped: ${response.payload}');
          _onNotificationTap?.call(response.payload);
        },
      );

      const AndroidNotificationChannel channel = AndroidNotificationChannel(
        'dairy_daily_reminders',
        'Daily Milk Reminders',
        description:
            'Daily scheduled reminders for WhatsApp messages and collection checks.',
        importance: Importance.high,
        playSound: true,
      );

      await flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(channel);

      _initialized = true;

      // Reschedule all active reminders from saved preferences (or the 4 default slots)
      await rescheduleAll();
    } catch (e, stack) {
      developer.log('Failed to initialize NotificationService: $e',
          error: e, stackTrace: stack);
    }
  }

  Future<bool> requestPermissions() async {
    if (kIsWeb) return false;
    try {
      final androidImplementation = flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidImplementation == null) return true;

      final notifGranted =
          await androidImplementation.requestNotificationsPermission() ?? true;
      final canExact =
          await androidImplementation.canScheduleExactNotifications() ?? false;
      if (!canExact) {
        await androidImplementation.requestExactAlarmsPermission();
      }
      return notifGranted;
    } catch (e) {
      developer.log('Request notifications permission error: $e');
      return false;
    }
  }

  Future<List<ReminderSlot>> getSavedSlots() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_prefKeySlots);
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(jsonStr);
        final list = decoded
            .map((item) => ReminderSlot.fromJson(Map<String, dynamic>.from(item as Map)))
            .take(maxReminderSlots)
            .toList();
        if (list.isNotEmpty) return list;
      }
    } catch (e) {
      developer.log('Error reading saved slots: $e');
    }
    return getDefaultSlots();
  }

  Future<void> saveSlots(List<ReminderSlot> slots) async {
    try {
      final capped = slots.take(maxReminderSlots).toList();
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = jsonEncode(capped.map((s) => s.toJson()).toList());
      await prefs.setString(_prefKeySlots, jsonStr);
      if (!_initialized) {
        await initialize();
      } else {
        await rescheduleAll(capped);
      }
    } catch (e) {
      developer.log('Error saving slots: $e');
    }
  }

  Future<void> rescheduleAll([List<ReminderSlot>? customSlots]) async {
    if (kIsWeb) return;
    try {
      _ensureTimeZoneConfigured();
      final slots = (customSlots ?? await getSavedSlots()).take(maxReminderSlots);

      for (int i = 0; i <= 50; i++) {
        await flutterLocalNotificationsPlugin.cancel(1000 + i);
      }

      final androidImplementation = flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      final canExact =
          await androidImplementation?.canScheduleExactNotifications() ?? false;
      final scheduleMode = canExact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;

      int activeIndex = 0;
      for (final slot in slots) {
        if (!slot.isEnabled) continue;

        final scheduledDate = computeNextScheduledDate(slot.hour, slot.minute);
        final typeInfo = getReminderTypeInfo(slot.type);

        final androidDetails = AndroidNotificationDetails(
          'dairy_daily_reminders',
          'Daily Milk Reminders',
          channelDescription:
              'Daily scheduled reminders for WhatsApp messages and collection checks.',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          styleInformation: BigTextStyleInformation(typeInfo.notificationBody),
          icon: '@mipmap/ic_launcher',
        );

        final platformDetails = NotificationDetails(android: androidDetails);

        await flutterLocalNotificationsPlugin.zonedSchedule(
          1000 + activeIndex,
          typeInfo.notificationTitle,
          typeInfo.notificationBody,
          scheduledDate,
          platformDetails,
          androidScheduleMode: scheduleMode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.time,
          payload: typeInfo.payload,
        );

        developer.log(
          'Daily reminder scheduled #${activeIndex + 1} (${tz.local.name}, exact=$canExact): $scheduledDate - ${typeInfo.label}',
        );
        activeIndex++;
      }
    } catch (e) {
      developer.log('Error rescheduling daily reminders: $e');
    }
  }

  Future<void> showTestNotification([String type = 'whatsapp_messages']) async {
    if (kIsWeb) return;
    try {
      final typeInfo = getReminderTypeInfo(type);
      final androidDetails = AndroidNotificationDetails(
        'dairy_daily_reminders',
        'Daily Milk Reminders',
        channelDescription:
            'Daily scheduled reminders for WhatsApp messages and collection checks.',
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        styleInformation: BigTextStyleInformation(typeInfo.notificationBody),
        icon: '@mipmap/ic_launcher',
      );

      final platformDetails = NotificationDetails(android: androidDetails);

      await flutterLocalNotificationsPlugin.show(
        9999,
        typeInfo.notificationTitle,
        typeInfo.notificationBody,
        platformDetails,
        payload: typeInfo.payload,
      );
    } catch (e) {
      developer.log('Error showing test notification: $e');
    }
  }
}
