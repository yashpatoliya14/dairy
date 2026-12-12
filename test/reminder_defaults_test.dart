import 'package:dairy/core/services/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('new accounts get 4 reminders, each with the text for its time of day', () {
    final slots = NotificationService.getDefaultSlots();
    expect(slots.map((s) => s.hour), [7, 14, 18, 22]);
    expect(slots.map((s) => s.type),
        ['morning_delivery', 'check_ledger', 'evening_delivery', 'whatsapp_messages']);
    for (final s in slots) {
      expect(reminderTypeForHour(s.hour), s.type);
      expect(getReminderTypeInfo(s.type).id, s.type);
    }
    expect(reminderTypeForHour(2), 'whatsapp_messages');
  });
}
