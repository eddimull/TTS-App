import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/auth/data/models/band_summary.dart';
import 'package:tts_bandmate/features/bookings/data/models/booking_contact.dart';
import 'package:tts_bandmate/features/bookings/data/models/booking_contract.dart';
import 'package:tts_bandmate/features/bookings/data/models/booking_detail.dart';
import 'package:tts_bandmate/features/bookings/data/models/contract_amendment.dart';
import 'package:tts_bandmate/features/bookings/providers/contract_amendments_provider.dart';
import 'package:tts_bandmate/features/bookings/screens/contract_amendment_screen.dart';
import 'package:tts_bandmate/features/bookings/widgets/contract/contract_amendments_section.dart';
import 'package:tts_bandmate/features/events/data/models/event_summary.dart';

BookingDetail _signedBooking(
        {String status = 'confirmed', String contractStatus = 'completed'}) =>
    BookingDetail(
      id: 42,
      name: 'Smith Wedding',
      startDate: '2027-06-12',
      endDate: '2027-06-12',
      eventCount: 1,
      isMultiEvent: false,
      isPaid: false,
      status: status,
      price: '5000.00',
      contractOption: 'default',
      contract: BookingContract(id: 5, status: contractStatus),
      contacts: const [
        BookingContact(id: 9, name: 'Bride Person', email: 'bride@example.com'),
      ],
      events: const [
        EventSummary(
          id: 3,
          key: 'k',
          title: 'Reception',
          date: '2027-06-12',
          startTime: '19:00',
          endTime: '23:00',
          eventSource: 'booking',
        ),
      ],
      band: const BandSummary(id: 1, name: 'Band', isOwner: true),
    );

void main() {
  group('canAmendSignedContract', () {
    test('only once the contract is signed and the booking confirmed', () {
      expect(canAmendSignedContract(_signedBooking()), isTrue);
      expect(
          canAmendSignedContract(
              _signedBooking(status: 'pending', contractStatus: 'sent')),
          isFalse);
    });
  });

  group('formatting helpers', () {
    test('formatTime12 and formatMoney', () {
      expect(formatTime12('23:30'), '11:30 PM');
      expect(formatTime12('00:05'), '12:05 AM');
      expect(formatTime12(null), 'TBD');
      expect(formatMoney(5500), '\$5,500.00');
      expect(formatMoney(1234567.5), '\$1,234,567.50');
    });
  });

  testWidgets('amendment screen needs a change before Next is enabled',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: CupertinoApp(
        home: ContractAmendmentScreen(booking: _signedBooking()),
      ),
    ));

    expect(find.text('Nothing yet. Change a time or the price, or add terms.'),
        findsOneWidget);
    CupertinoButton next() =>
        tester.widget<CupertinoButton>(find.byKey(const Key('amendment-next')));
    expect(next().onPressed, isNull);

    await tester.enterText(find.byKey(const Key('amendment-price')), '5500');
    await tester.pump();

    expect(find.text('• Price: \$5,000.00 → \$5,500.00'), findsOneWidget);
    expect(next().onPressed, isNotNull);
  });

  testWidgets('an invalid total shows an error and blocks Next',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: CupertinoApp(
        home: ContractAmendmentScreen(booking: _signedBooking()),
      ),
    ));
    CupertinoButton next() =>
        tester.widget<CupertinoButton>(find.byKey(const Key('amendment-next')));

    // A valid change elsewhere must not let a bad total through.
    await tester.enterText(
        find.byKey(const Key('amendment-note')), 'Extra 30-minute set.');
    for (final bad in ['-500', '5..500', 'abc', '']) {
      await tester.enterText(find.byKey(const Key('amendment-price')), bad);
      await tester.pump();
      expect(find.byKey(const Key('amendment-price-error')), findsOneWidget,
          reason: bad);
      expect(next().onPressed, isNull, reason: bad);
    }

    await tester.enterText(
        find.byKey(const Key('amendment-price')), '\$5,500.00');
    await tester.pump();
    expect(find.byKey(const Key('amendment-price-error')), findsNothing);
    expect(find.text('• Price: \$5,000.00 → \$5,500.00'), findsOneWidget);
    expect(next().onPressed, isNotNull);
  });

  testWidgets('amendments section lists amendments and blocks a second one',
      (tester) async {
    final booking = _signedBooking();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        contractAmendmentsProvider((bandId: 1, bookingId: 42))
            .overrideWith((ref) async => const [
                  ContractAmendment(
                    id: 7,
                    number: 1,
                    title: 'Amendment No. 1',
                    status: 'sent',
                    summary: ['Price: \$5,000.00 → \$5,500.00'],
                    hasPdf: true,
                  ),
                ]),
      ],
      child: CupertinoApp(
        home: CupertinoPageScaffold(
          child: SingleChildScrollView(
            child: ContractAmendmentsSection(booking: booking),
          ),
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('Amendment No. 1'), findsOneWidget);
    expect(find.text('Awaiting signature'), findsOneWidget);
    expect(find.text('• Price: \$5,000.00 → \$5,500.00'), findsOneWidget);
    expect(find.text('View PDF'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    final newButton =
        tester.widget<CupertinoButton>(find.byKey(const Key('new-amendment')));
    expect(newButton.onPressed, isNull);
  });

  testWidgets('empty list explains amendments and allows a new one',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        contractAmendmentsProvider((bandId: 1, bookingId: 42))
            .overrideWith((ref) async => const <ContractAmendment>[]),
      ],
      child: CupertinoApp(
        home: CupertinoPageScaffold(
          child: ContractAmendmentsSection(booking: _signedBooking()),
        ),
      ),
    ));
    await tester.pump();

    expect(find.textContaining('Send an amendment'), findsOneWidget);
    final newButton =
        tester.widget<CupertinoButton>(find.byKey(const Key('new-amendment')));
    expect(newButton.onPressed, isNotNull);
  });
}
