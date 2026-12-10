import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/bookings/data/models/booking_contact.dart';
import 'package:tts_bandmate/features/bookings/widgets/contract/contract_signature_block.dart';

void main() {
  Finder richTextContaining(String text) => find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains(text),
      );

  Widget wrap(Widget child) => CupertinoApp(
        home: CupertinoPageScaffold(child: child),
      );

  group('ContractSignatureBlock', () {
    const signer = BookingContact(id: 1, name: 'Mayor Jane Doe');

    testWidgets('no override shows signer name, no "on behalf of"',
        (t) async {
      await t.pumpWidget(wrap(
        const ContractSignatureBlock(firstContact: signer),
      ));

      expect(richTextContaining('Mayor Jane Doe'), findsWidgets);
      expect(richTextContaining('on behalf of'), findsNothing);
    });

    testWidgets('override shows buyer name, signer signs on behalf of it',
        (t) async {
      await t.pumpWidget(wrap(
        const ContractSignatureBlock(
          firstContact: signer,
          buyerNameOverride: 'The City of Scott',
        ),
      ));

      expect(richTextContaining('The City of Scott'), findsWidgets);
      expect(
          richTextContaining(
              'By: Mayor Jane Doe, on behalf of The City of Scott'),
          findsOneWidget);
    });

    testWidgets('whitespace-only override falls back, no "on behalf of"',
        (t) async {
      await t.pumpWidget(wrap(
        const ContractSignatureBlock(
          firstContact: signer,
          buyerNameOverride: '   ',
        ),
      ));

      expect(richTextContaining('Mayor Jane Doe'), findsWidgets);
      expect(richTextContaining('on behalf of'), findsNothing);
    });

    testWidgets('signer title is printed with the name', (t) async {
      await t.pumpWidget(wrap(
        const ContractSignatureBlock(
          firstContact:
              BookingContact(id: 2, name: 'Devon Hyde', title: 'President/CEO'),
          buyerNameOverride: 'Lake Charles Memorial Health System',
        ),
      ));

      expect(richTextContaining('Devon Hyde, President/CEO, on behalf of'),
          findsOneWidget);
    });
  });
}
