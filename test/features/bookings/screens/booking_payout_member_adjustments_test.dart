import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/auth/data/models/auth_user.dart';
import 'package:tts_bandmate/features/auth/providers/auth_provider.dart';
import 'package:tts_bandmate/features/bookings/data/bookings_repository.dart';
import 'package:tts_bandmate/features/bookings/data/models/booking_payout.dart';
import 'package:tts_bandmate/features/bookings/screens/booking_payout_screen.dart';
import 'package:tts_bandmate/shared/cache/cache_invalidator.dart';

class _FakeAuth extends AuthNotifier {
  @override
  Future<AuthState> build() async => const AuthAuthenticated(
        user: AuthUser(id: 1, name: 'Owner', email: 'o@x.com'),
        bands: [],
      );
}

class _FakeCacheInvalidator extends CacheInvalidator {
  _FakeCacheInvalidator(super.ref);

  @override
  void onBookingDetailChanged({required int bandId, required int bookingId, String? contractEnvelopeId}) {}
}

class _FakeRepo extends BookingsRepository {
  _FakeRepo() : super(Dio());
  Map<String, dynamic>? lastBody;

  @override
  Future<BookingPayout> fetchPayout(int bandId, int bookingId) async => BookingPayout.fromJson({
        'payout': {'id': 1, 'base_amount': '2000.00', 'adjusted_amount': '2000.00', 'payout_config_id': 1},
        'config': {'id': 1, 'name': 'Flow', 'is_active': true},
        'result': {
          'band_cut': 200.0,
          'distributable_amount': 1800.0,
          'member_payouts': [
            {
              'name': 'Singer',
              'amount': 400.0,
              'user_id': 5,
              'adjustments': [
                {'id': 7, 'amount': 200.0, 'source': 'payout_group', 'source_label': 'Performers', 'reason': 'Covered piano'},
              ],
            },
            {'name': 'Pianist', 'amount': 350.0, 'user_id': 6, 'adjustment_deduction': 50.0},
          ],
          'payment_group_payouts': [],
        },
        'adjustments': [],
        'member_adjustments': [
          {
            'id': 7,
            'event_member_id': 12,
            'recipient_name': 'Singer',
            'amount': '200.00',
            'source': 'payout_group',
            'source_node_id': 'performers',
            'reason': 'Covered piano',
            'created_by': 'Owner',
          },
        ],
        'adjustment_sources': [
          {'source': 'extra_income', 'node_id': null, 'label': 'Extra income (not in the gross)'},
          {'source': 'payout_group', 'node_id': 'performers', 'label': 'Performers'},
        ],
        'events': [
          {
            'id': 1,
            'label': 'Sat',
            'value': '2000.00',
            'members': [
              {'id': 12, 'user_id': 5, 'name': 'Singer', 'attendance_status': 'attended'},
              {'id': 13, 'user_id': 6, 'name': 'Pianist', 'attendance_status': 'attended'},
            ],
          },
        ],
        'available_configs': [],
      });

  @override
  Future<void> addMemberPayoutAdjustment(int bandId, int bookingId, Map<String, dynamic> body) async {
    lastBody = body;
  }
}

Future<_FakeRepo> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 4000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final repo = _FakeRepo();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authProvider.overrideWith(_FakeAuth.new),
      bookingsRepositoryProvider.overrideWithValue(repo),
      cacheInvalidatorProvider.overrideWith((ref) => _FakeCacheInvalidator(ref)),
    ],
    child: const CupertinoApp(home: BookingPayoutScreen(bandId: 1, bookingId: 2)),
  ));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('shows individual adjustments and the per-person annotations', (tester) async {
    await _pump(tester);

    expect(find.text('Individual Adjustments'), findsOneWidget);
    expect(find.textContaining('Covered piano  ·  From Performers'), findsOneWidget);
    expect(find.text(r'+$200.00  ·  Covered piano  ·  from Performers'), findsOneWidget);
    expect(find.text(r'-$50.00 toward individual adjustments'), findsOneWidget);
  });

  testWidgets('add sheet needs a person, amount and source before saving', (tester) async {
    final repo = await _pump(tester);

    await tester.tap(find.text('Add').last);
    await tester.pumpAndSettle();
    expect(find.text('Individual Adjustment'), findsOneWidget);

    CupertinoButton saveButton() => tester.widget<CupertinoButton>(
          find.ancestor(of: find.text('Save'), matching: find.byType(CupertinoButton)),
        );
    expect(saveButton().onPressed, isNull);

    await tester.tap(find.text('Choose who gets it'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Singer').last);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(CupertinoTextField).first, '200');
    await tester.pump();
    expect(saveButton().onPressed, isNull, reason: 'source still missing');

    await tester.tap(find.text('Choose a source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Performers').last);
    await tester.pumpAndSettle();
    expect(find.text('The others in this group split less.'), findsOneWidget);

    await tester.enterText(find.byType(CupertinoTextField).last, 'Covered piano');
    await tester.pump();
    expect(saveButton().onPressed, isNotNull);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(repo.lastBody, {
      'event_member_id': 12,
      'amount': 200.0,
      'source': 'payout_group',
      'source_node_id': 'performers',
      'reason': 'Covered piano',
    });
    expect(find.text('Individual Adjustment'), findsNothing);
  });
}
