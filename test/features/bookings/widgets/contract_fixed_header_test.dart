import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/auth/data/models/band_summary.dart';
import 'package:tts_bandmate/features/bookings/data/models/booking_detail.dart';
import 'package:tts_bandmate/features/bookings/widgets/contract/contract_fixed_header.dart';

void main() {
  BookingDetail booking({String depositValue = '50.00'}) => BookingDetail(
        id: 1,
        name: 'Gala',
        startDate: '2027-05-01',
        endDate: '2027-05-01',
        eventCount: 1,
        isMultiEvent: false,
        isPaid: false,
        price: '2000.00',
        depositType: 'percent',
        depositValue: depositValue,
        contacts: const [],
        events: const [],
      );

  const band = BandSummary(id: 1, name: 'Band', isOwner: true);

  Future<String> balanceText(WidgetTester t, Widget header) async {
    await t.pumpWidget(CupertinoApp(
      home: CupertinoPageScaffold(child: SingleChildScrollView(child: header)),
    ));
    final rich = t.widget<RichText>(find.descendant(
      of: find.byKey(const Key('contract-balance-due')),
      matching: find.byType(RichText),
    ));
    return rich.text.toPlainText();
  }

  testWidgets('defaults to ten days before the performance', (t) async {
    final text = await balanceText(
      t,
      ContractFixedHeader(booking: booking(), band: band),
    );
    expect(text, contains('remaining gross compensation'));
    expect(text, contains('at least ten (10) days before the Performance'));
    expect(
        find.textContaining('deposit of', findRichText: true), findsOneWidget);
  });

  testWidgets('day-of payment with no deposit', (t) async {
    final text = await balanceText(
      t,
      ContractFixedHeader(
        booking: booking(depositValue: '0'),
        band: band,
        balanceDueDays: 0,
      ),
    );
    expect(text, contains('full gross compensation'));
    expect(text, contains('on the day of the Performance'));
    expect(find.textContaining('deposit of', findRichText: true), findsNothing);
  });
}
