import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/finances/data/finances_repository.dart';
import 'package:tts_bandmate/features/finances/data/models/finance_report.dart';
import 'package:tts_bandmate/features/finances/payout_editor/providers/payout_flow_provider.dart';
import 'package:tts_bandmate/features/finances/screens/tax_reports_screen.dart';
import 'package:tts_bandmate/shared/providers/selected_band_provider.dart';

const _payrollJson = {
  'report': 'payroll',
  'year': 2026,
  'summary': {
    'bookings': 3,
    'bookings_without_payout_config': 1,
    'gross': 9000,
    'total_paid_out': 7650.5,
    'band_cut': 1349.5,
    'payee_count': 2,
    'nec_threshold': 2000,
    'payees': [
      {'payee_key': 'u4', 'payee': 'Alex Rivera', 'user_id': 4, 'type': 'member', 'gigs': 3, 'total': 4800, 'meets_1099_threshold': true},
      {'payee_key': 'nsam sub', 'payee': 'Sam Sub', 'user_id': null, 'type': 'sub', 'gigs': 1, 'total': 350.5, 'meets_1099_threshold': false},
    ],
  },
  'rows': [
    {'payee_key': 'u4', 'date': '2026-04-10', 'booking': 'Spring Gala', 'payee': 'Alex Rivera', 'role': 'Drums', 'amount': 1600},
    {'payee_key': 'nsam sub', 'date': '2026-04-10', 'booking': 'Spring Gala', 'payee': 'Sam Sub', 'role': null, 'amount': 350.5},
    {'payee_key': 'u4', 'date': '2026-07-04', 'booking': 'Summer Wedding', 'payee': 'Alex Rivera', 'role': 'Drums', 'amount': 3200},
  ],
};

const _depositsJson = {
  'report': 'deposits',
  'year': 2026,
  'summary': {
    'count': 2,
    'total': 3000,
    'for_this_year': 1000,
    'for_later_years': 2000,
    'for_cancelled_bookings': 500,
    'by_performance_year': [
      {'performance_year': 2026, 'count': 1, 'amount': 1000},
      {'performance_year': 2027, 'count': 1, 'amount': 2000},
    ],
  },
  'rows': [
    {
      'date': '2026-01-15', 'amount': 1000, 'payer': 'Jo Client', 'description': 'Deposit',
      'method': 'Check', 'booking_id': 7, 'booking': 'Hartley Wedding', 'booking_status': 'confirmed',
      'performance_date': '2026-03-14', 'performance_year': 2026, 'days_before': 58,
    },
    {
      'date': '2026-11-20', 'amount': 2000, 'payer': null, 'description': 'Deposit',
      'method': null, 'booking_id': 8, 'booking': 'New Year Gala', 'booking_status': 'cancelled',
      'performance_date': '2027-01-01', 'performance_year': 2027, 'days_before': 42,
    },
  ],
};

class _FakeRepo implements FinancesRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  final downloads = <String>[];
  int paymentRowCount = 0;
  int paymentFetches = 0;
  Completer<void>? paymentsGate;

  @override
  Future<PayrollReport> fetchPayrollReport(int bandId, int year) async =>
      PayrollReport.fromJson(_payrollJson);

  @override
  Future<DepositsReport> fetchDepositsReport(int bandId, int year) async =>
      DepositsReport.fromJson(_depositsJson);

  @override
  Future<PaymentsReport> fetchPaymentsReport(int bandId, int year) async {
    paymentFetches++;
    await paymentsGate?.future;
    return PaymentsReport.fromJson({
      'year': 2026,
      'summary': {'count': paymentRowCount},
      'rows': [
        for (var i = 0; i < paymentRowCount; i++)
          {'date': '2026-01-01', 'amount': 1, 'booking': 'Gig $i', 'timing': 'after'},
      ],
    });
  }

  @override
  Future<({Uint8List bytes, String filename})> downloadReportCsv(
      int bandId, String export, int year, {String? payeeKey}) async {
    downloads.add('$export/$year${payeeKey == null ? '' : '/$payeeKey'}');
    return (
      bytes: Uint8List.fromList(utf8.encode('a,b\n1,2\n')),
      filename: 'band-$export-$year.csv',
    );
  }
}

class _StubBand extends SelectedBandNotifier {
  @override
  Future<int?> build() async => 1;
}

Future<_FakeRepo> _pump(
  WidgetTester tester, {
  bool owner = true,
  List<String>? exported,
  _FakeRepo? repository,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final repo = repository ?? _FakeRepo();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      financesRepositoryProvider.overrideWithValue(repo),
      selectedBandProvider.overrideWith(_StubBand.new),
      isSelectedBandOwnerProvider.overrideWithValue(owner),
    ],
    child: CupertinoApp(
      home: TaxReportsScreen(
        exportFile: (bytes, filename, {origin}) async {
          exported?.add(filename);
          return null;
        },
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  // December: the default tax year is the current one.
  final december = DateTime(2026, 12, 5);

  testWidgets('payroll lists payees with totals and flags 1099 candidates',
      (tester) async {
    await withClock(Clock.fixed(december), () async {
      await _pump(tester);

      expect(find.text('Tax year 2026'), findsOneWidget);
      expect(find.text(r'$7,650.50'), findsOneWidget);
      expect(find.text('Alex Rivera'), findsOneWidget);
      expect(find.text('Member · 3 gigs'), findsOneWidget);
      expect(find.text('Sub · 1 gig'), findsOneWidget);
      // Only Alex is at or over the $2,000 threshold.
      expect(find.text('1099'), findsOneWidget);
      expect(find.textContaining('1 gig has no payout configuration'),
          findsOneWidget);
    });
  });

  testWidgets('January defaults to the year just ended', (tester) async {
    await withClock(Clock.fixed(DateTime(2027, 1, 15)), () async {
      await _pump(tester);
      expect(find.text('Tax year 2026'), findsOneWidget);
    });
  });

  testWidgets('deposits tab shows the year\'s deposits for upcoming shows',
      (tester) async {
    await withClock(Clock.fixed(december), () async {
      await _pump(tester);
      await tester.tap(find.text('Deposits'));
      await tester.pumpAndSettle();

      expect(find.text('Received in 2026'), findsOneWidget);
      expect(find.text(r'$3,000.00'), findsOneWidget);
      expect(find.text('For 2026 shows'), findsOneWidget);
      expect(find.text('For 2027+ shows'), findsOneWidget);
      expect(find.text('Hartley Wedding'), findsOneWidget);
      // January deposit for a March show the same year.
      expect(find.text('Received Jan 15, 2026 · show Mar 14, 2026 · Jo Client'),
          findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.textContaining(r'$500.00 of these deposits'), findsOneWidget);
    });
  });

  testWidgets('payroll export asks which CSV, then hands the file over',
      (tester) async {
    await withClock(Clock.fixed(december), () async {
      final exported = <String>[];
      final repo = await _pump(tester, exported: exported);

      await tester.tap(find.text('Download Payroll CSV'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Per-payee totals'));
      await tester.pumpAndSettle();

      expect(repo.downloads, ['payroll_summary/2026']);
      expect(exported, ['band-payroll_summary-2026.csv']);
    });
  });

  testWidgets('tapping a payee shows their gigs and downloads their CSV',
      (tester) async {
    await withClock(Clock.fixed(december), () async {
      final exported = <String>[];
      final repo = await _pump(tester, exported: exported);

      await tester.tap(find.text('Alex Rivera'));
      await tester.pumpAndSettle();

      expect(find.byType(PayrollPayeeScreen), findsOneWidget);
      expect(find.text('Spring Gala'), findsOneWidget);
      expect(find.text('Summer Wedding'), findsOneWidget);
      expect(find.text('Apr 10, 2026 · Drums'), findsOneWidget);
      expect(find.text(r'$3,200.00'), findsOneWidget);
      expect(find.text('Sam Sub'), findsNothing);
      expect(find.textContaining('1099-NEC threshold'), findsOneWidget);

      await tester.tap(find.text('Download CSV'));
      await tester.pumpAndSettle();
      expect(repo.downloads, ['payroll/2026/u4']);
      expect(exported, ['band-payroll-2026.csv']);
    });
  });

  testWidgets('payee rows open from the keyboard', (tester) async {
    await withClock(Clock.fixed(december), () async {
      await _pump(tester);
      Focus.of(tester.element(find.text('Alex Rivera'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byType(PayrollPayeeScreen), findsOneWidget);
    });
  });

  testWidgets('long ledgers only build the rows on screen', (tester) async {
    await withClock(Clock.fixed(december), () async {
      final repo = _FakeRepo()..paymentRowCount = 500;
      await _pump(tester, repository: repo);
      await tester.tap(find.text('Payments'));
      await tester.pumpAndSettle();

      expect(find.text('Gig 0'), findsOneWidget);
      expect(find.text('Gig 499'), findsNothing);
      await tester.scrollUntilVisible(find.text('Gig 499'), 2000,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Gig 499'), findsOneWidget);
    });
  });

  testWidgets('pull to refresh waits for the new report', (tester) async {
    await withClock(Clock.fixed(december), () async {
      final repo = _FakeRepo();
      await _pump(tester, repository: repo);
      await tester.tap(find.text('Payments'));
      await tester.pumpAndSettle();
      expect(repo.paymentFetches, 1);

      repo.paymentsGate = Completer<void>();
      await tester.fling(find.text('Tax year 2026'), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(repo.paymentFetches, 2);
      // Still waiting on the fetch, so the refresh indicator is still up.
      expect(find.byType(CupertinoActivityIndicator), findsWidgets);

      repo.paymentsGate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoActivityIndicator), findsNothing);
    });
  });

  testWidgets('deposits export downloads straight away', (tester) async {
    await withClock(Clock.fixed(december), () async {
      final repo = await _pump(tester);
      await tester.tap(find.text('Deposits'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download Deposits CSV'));
      await tester.pumpAndSettle();

      expect(repo.downloads, ['deposits/2026']);
    });
  });

  testWidgets('non-owners are told reports are owner-only', (tester) async {
    await withClock(Clock.fixed(december), () async {
      await _pump(tester, owner: false);
      expect(find.text('Only band owners can run tax reports.'), findsOneWidget);
      expect(find.text('Download Payroll CSV'), findsNothing);
    });
  });

  test('payments rows read timing; deposits rows are always before', () {
    final payments = PaymentsReport.fromJson({
      'year': 2026,
      'summary': {'total': '12.5', 'by_method': []},
      'rows': [
        {'date': '2026-01-01', 'amount': 10, 'timing': 'after'},
        {'date': '2026-01-02', 'amount': 2.5, 'timing': null},
      ],
    });
    expect(payments.total, 12.5);
    expect(payments.rows.first.beforePerformance, isFalse);
    expect(payments.rows.last.beforePerformance, isNull);

    final deposits = DepositsReport.fromJson(_depositsJson);
    expect(deposits.rows.every((r) => r.beforePerformance == true), isTrue);
    expect(deposits.byPerformanceYear.map((y) => y.performanceYear), [2026, 2027]);
    expect(deposits.forLaterYears, 2000);

    final payroll = PayrollReport.fromJson(_payrollJson);
    expect(payroll.rowsFor(payroll.payees.first).map((r) => r.booking),
        ['Spring Gala', 'Summer Wedding']);
  });
}
