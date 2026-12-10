import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/bookings/data/models/booking_contact.dart';
import 'package:tts_bandmate/features/bookings/data/models/booking_contract.dart';

void main() {
  group('BookingContract.fromJson', () {
    test('parses buyer_name_override when present', () {
      final c = BookingContract.fromJson({
        'id': 1,
        'buyer_name_override': 'The City of Scott',
        'custom_terms': <dynamic>[],
      });
      expect(c.buyerNameOverride, 'The City of Scott');
    });

    test('buyer_name_override is null when absent', () {
      final c = BookingContract.fromJson({'id': 1});
      expect(c.buyerNameOverride, isNull);
    });

    test('parses balance_due_days, null when absent', () {
      expect(
        BookingContract.fromJson({'id': 1, 'balance_due_days': 0})
            .balanceDueDays,
        0,
      );
      expect(BookingContract.fromJson({'id': 1}).balanceDueDays, isNull);
    });
  });

  group('BookingContact title', () {
    test('signatureName appends the title when set', () {
      final c = BookingContact.fromJson(
          {'id': 1, 'name': 'Devon Hyde', 'title': 'President/CEO'});
      expect(c.title, 'President/CEO');
      expect(c.signatureName, 'Devon Hyde, President/CEO');
    });

    test('signatureName is the name when title is blank', () {
      expect(BookingContact.fromJson({'id': 1, 'name': 'Jane'}).signatureName,
          'Jane');
      expect(
          BookingContact.fromJson({'id': 1, 'name': 'Jane', 'title': ' '})
              .signatureName,
          'Jane');
    });
  });
}
