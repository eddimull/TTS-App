import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/auth/data/models/band_summary.dart';
import 'package:tts_bandmate/features/bookings/data/bookings_repository.dart';
import 'package:tts_bandmate/features/bookings/data/models/booking_contact.dart';
import 'package:tts_bandmate/features/bookings/data/models/booking_detail.dart';
import 'package:tts_bandmate/features/bookings/providers/contract_editor_provider.dart';
import 'package:tts_bandmate/features/bookings/widgets/contract/contract_download_signers_sheet.dart';
import 'package:tts_bandmate/features/bookings/widgets/contract/contract_editor.dart';

// Downloading a draft contract must let the user choose its signers, so the
// PDF matches what the chosen contacts would be sent.

const _alice = BookingContact(id: 11, name: 'Alice', email: 'a@example.com');
const _bob = BookingContact(id: 22, name: 'Bob', email: 'b@example.com');
const _cara = BookingContact(id: 33, name: 'Cara');

BookingDetail _detail(List<BookingContact> contacts) => BookingDetail(
      id: 1,
      name: 'Test Booking',
      startDate: '2026-06-01',
      endDate: '2026-06-01',
      eventCount: 1,
      isMultiEvent: false,
      isPaid: false,
      status: 'draft',
      contractOption: 'default',
      contacts: contacts,
      events: const [],
      band: const BandSummary(id: 1, name: 'Band', isOwner: true),
    );

class _ReadyEditor extends ContractEditorNotifier {
  _ReadyEditor() : super((bandId: 1, bookingId: 1));

  @override
  Future<ContractEditorState> build() async =>
      const ContractEditorState(terms: [], unsavedChanges: false);

  @override
  Future<void> save({bool force = false}) async {}
}

/// A save that fails the way the real notifier does: recorded in state.
class _FailingSaveEditor extends _ReadyEditor {
  @override
  Future<void> save({bool force = false}) async {
    state = AsyncValue<ContractEditorState>.error(
        Exception('offline'), StackTrace.empty);
  }
}

/// Records the download call, then fails so the test never reaches the
/// platform file/open plugins.
class _RecordingRepo extends BookingsRepository {
  _RecordingRepo() : super(Dio());
  final calls = <List<int>>[];

  @override
  Future<Uint8List> downloadContractPdf(int bandId, int bookingId,
      {List<int> signerIds = const []}) async {
    calls.add(signerIds);
    throw Exception('stop');
  }
}

Future<_RecordingRepo> _pumpEditor(
    WidgetTester tester, List<BookingContact> contacts,
    {ContractEditorNotifier Function()? editor}) async {
  final repo = _RecordingRepo();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        bookingsRepositoryProvider.overrideWithValue(repo),
        contractEditorProvider((bandId: 1, bookingId: 1))
            .overrideWith(editor ?? () => _ReadyEditor()),
      ],
      child: CupertinoApp(home: ContractEditor(booking: _detail(contacts))),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return repo;
}

/// The download spinner keeps animating while the (expected) failure dialog
/// is up, so settle with bounded pumps instead of pumpAndSettle.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapDownloadPdf(WidgetTester tester) async {
  await tester.tap(find.byIcon(CupertinoIcons.ellipsis_circle));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Download PDF'));
  await _settle(tester);
}

void main() {
  testWidgets('several contacts: asks who signs and sends them in tap order',
      (tester) async {
    final repo = await _pumpEditor(tester, const [_alice, _bob, _cara]);

    await _tapDownloadPdf(tester);
    expect(find.text('Who Signs?'), findsOneWidget);
    expect(repo.calls, isEmpty);

    // Alice starts selected; drop her, then pick Cara then Bob.
    await tester.tap(find.text('Alice'));
    await tester.tap(find.text('Cara'));
    await tester.tap(find.text('Bob'));
    await tester.pump();
    await tester.tap(find.text('Download'));
    await _settle(tester);

    expect(repo.calls, [
      [33, 22]
    ]);
  });

  testWidgets('cancelling the signer sheet downloads nothing', (tester) async {
    final repo = await _pumpEditor(tester, const [_alice, _bob]);

    await _tapDownloadPdf(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(repo.calls, isEmpty);
  });

  testWidgets('a single contact downloads straight away', (tester) async {
    final repo = await _pumpEditor(tester, const [_alice]);

    await _tapDownloadPdf(tester);

    expect(find.text('Who Signs?'), findsNothing);
    expect(repo.calls, [<int>[]]);
  });

  testWidgets('a failed save of pending edits stops the download',
      (tester) async {
    final repo = await _pumpEditor(tester, const [_alice],
        editor: () => _FailingSaveEditor());

    await _tapDownloadPdf(tester);

    expect(repo.calls, isEmpty);
    expect(find.textContaining("couldn't be saved"), findsOneWidget);
  });

  testWidgets('Download is disabled with no signer chosen', (tester) async {
    await tester.pumpWidget(CupertinoApp(
      home: Builder(
        builder: (context) => CupertinoButton(
          onPressed: () => showContractDownloadSignersSheet(context,
              contacts: const [_alice, _bob]),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Rows are buttons, so keyboard users can focus and toggle them.
    expect(
        find.ancestor(
            of: find.text('Bob'), matching: find.byType(CupertinoButton)),
        findsOneWidget);

    await tester.tap(find.text('Alice')); // deselect the default signer
    await tester.pump();

    expect(find.text('Choose at least one signer.'), findsOneWidget);
    final download = tester.widget<CupertinoButton>(
        find.ancestor(of: find.text('Download'), matching: find.byType(CupertinoButton)));
    expect(download.onPressed, isNull);
  });
}
