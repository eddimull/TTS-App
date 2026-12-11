import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/shared/widgets/synced_text_field.dart';
import 'package:tts_bandmate/features/bookings/utils/balance_due.dart';

void main() {
  group('numberToWords', () {
    test('spells out small, hyphenated and hundreds', () {
      expect(numberToWords(0), 'zero');
      expect(numberToWords(10), 'ten');
      expect(numberToWords(21), 'twenty-one');
      expect(numberToWords(30), 'thirty');
      expect(numberToWords(105), 'one hundred five');
      expect(numberToWords(365), 'three hundred sixty-five');
    });
  });

  group('balanceDueClause', () {
    test('null falls back to the standard ten days', () {
      expect(effectiveBalanceDueDays(null), 10);
      expect(balanceDueClause(null),
          'at least ten (10) days before the Performance');
    });

    test('zero is due on the day of the performance', () {
      expect(balanceDueClause(0), 'on the day of the Performance');
    });

    test('one day is singular', () {
      expect(
          balanceDueClause(1), 'at least one (1) day before the Performance');
    });

    test('custom day count', () {
      expect(balanceDueClause(30),
          'at least thirty (30) days before the Performance');
    });
  });

  group('balance due days field', () {
    testWidgets('rejects input over 365 or non-digits, so shown == saved',
        (t) async {
      final saved = <String>[];
      await t.pumpWidget(CupertinoApp(
        home: CupertinoPageScaffold(
          child: SyncedTextField(
            value: '',
            inputFormatters: balanceDueDaysFormatters,
            onChanged: saved.add,
          ),
        ),
      ));
      final field = find.byType(CupertinoTextField);
      String shown() => t.widget<CupertinoTextField>(field).controller!.text;

      await t.enterText(field, '36');
      expect(shown(), '36');
      await t.enterText(field, '366');
      expect(shown(), '36');
      await t.enterText(field, '3a');
      expect(shown(), '3');
      await t.enterText(field, '365');
      expect(shown(), '365');
      expect(saved.last, '365');
      expect(saved, isNot(contains('366')));
    });
  });
}
