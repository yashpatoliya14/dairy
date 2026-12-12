import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/messages/whatsapp_fail_reason.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('WhatsApp failures read in plain words, never "API"', () {
    expect(whatsAppFailReason(const ApiException(0, 'Could not connect to the server. Check the API URL.')),
        'No internet. Please check your connection and try again.');
    expect(whatsAppFailReason('Customer has no valid mobile number.'),
        "This customer's mobile number is not correct. Please check it.");
    expect(whatsAppFailReason('(#131026) Message Undeliverable'), 'This number may not be on WhatsApp.');
    expect(whatsAppFailReason('Unknown WhatsApp error'), 'Please try again after some time.');
    expect(whatsAppFailReason(null), 'Please try again after some time.');
    // Plan limits from our server are already plain: shown as they are.
    const plan = 'Your WhatsApp messages are used up (0 left, 1 needed). Buy extra messages in Settings > Choose a plan.';
    expect(whatsAppFailReason(const ApiException(403, plan)), plan);
  });
}
