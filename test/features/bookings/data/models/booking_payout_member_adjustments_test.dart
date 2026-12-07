import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/bookings/data/models/booking_payout.dart';

Map<String, dynamic> _json() => {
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
          {'name': 'Performer 1', 'amount': 350.0, 'user_id': 1, 'adjustment_deduction': 50.0},
        ],
        'payment_group_payouts': [],
        'member_adjustments': [
          {'id': 7, 'amount': 200.0, 'source': 'payout_group', 'source_label': 'Performers', 'reason': 'Covered piano'},
        ],
        'adjustment_warnings': ['Everyone else for Bob: nobody to take it from.'],
      },
      'adjustments': [],
      'member_adjustments': [
        {
          'id': 7,
          'event_member_id': 12,
          'user_id': 5,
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
        {'source': 'band_cut', 'node_id': null, 'label': 'Band cut'},
        {'source': 'payout_group', 'node_id': 'subs', 'label': 'Subs'},
        {'source': 'payout_group', 'node_id': 'performers', 'label': 'Performers'},
        {'source': 'everyone_else', 'node_id': null, 'label': 'Everyone else being paid'},
      ],
      'events': [
        {
          'id': 1,
          'label': 'Sat',
          'value': '1000.00',
          'members': [
            {'id': 12, 'user_id': 5, 'name': 'Singer', 'attendance_status': 'attended'},
            {'id': 13, 'user_id': 1, 'name': 'Performer 1', 'attendance_status': 'attended'},
          ],
        },
        {
          'id': 2,
          'label': 'Sun',
          'value': '1000.00',
          'members': [
            {'id': 22, 'user_id': 5, 'name': 'Singer', 'attendance_status': 'attended'},
            {'id': 23, 'user_id': null, 'name': 'Fill In', 'attendance_status': 'attended'},
          ],
        },
      ],
      'available_configs': [],
    };

void main() {
  test('parses stored individual adjustments with their source label', () {
    final p = BookingPayout.fromJson(_json());

    expect(p.memberAdjustments, hasLength(1));
    final a = p.memberAdjustments.single;
    expect(a.recipientName, 'Singer');
    expect(a.amount, 200.0);
    expect(a.displayAmount, r'+$200.00');
    expect(a.sourceLabel, 'Performers');
    expect(a.reason, 'Covered piano');
    expect(a.createdBy, 'Owner');
  });

  test('parses sources, warnings and per-person annotations', () {
    final p = BookingPayout.fromJson(_json());

    expect(p.adjustmentSources.map((s) => s.label), contains('Performers'));
    expect(p.adjustmentSources.firstWhere((s) => s.nodeId == 'subs').source, AdjustmentSource.payoutGroup);
    expect(p.adjustmentWarnings, hasLength(1));

    final singer = p.members.firstWhere((m) => m.name == 'Singer');
    expect(singer.adjustments.single.sourceLabel, 'Performers');
    expect(singer.adjustments.single.displayAmount, r'+$200.00');

    final performer = p.members.firstWhere((m) => m.name == 'Performer 1');
    expect(performer.adjustmentDeduction, 50.0);
    expect(performer.displayAdjustmentDeduction, r'-$50.00');
  });

  test('recipients are each person once, across performances', () {
    final p = BookingPayout.fromJson(_json());

    expect(p.adjustmentRecipients.map((r) => r.name), ['Fill In', 'Performer 1', 'Singer']);
    expect(p.adjustmentRecipients.firstWhere((r) => r.name == 'Singer').eventMemberId, 12);
  });

  test('older servers without the new keys still parse', () {
    final json = _json()
      ..remove('member_adjustments')
      ..remove('adjustment_sources');
    (json['result'] as Map).remove('adjustment_warnings');

    final p = BookingPayout.fromJson(json);

    expect(p.memberAdjustments, isEmpty);
    expect(p.adjustmentSources, isEmpty);
    expect(p.adjustmentWarnings, isEmpty);
  });

  test('total includes extra income; gross stays for the gross delta', () {
    final json = _json();
    (json['result'] as Map)['total_amount'] = 2050.0;

    final p = BookingPayout.fromJson(json);

    expect(p.displayCalculatedTotal, r'$2,050.00');
    expect(p.adjustedTotal, 2000.0);
    expect(p.adjustmentDelta, 0);
  });

  test('total falls back to the gross without a calculated total', () {
    expect(BookingPayout.fromJson(_json()).calculatedTotal, 2000.0);
  });

  test('same-named unlinked people and roster members stay distinct', () {
    final json = _json();
    (json['events'] as List)[1] = {
      'id': 2,
      'label': 'Sun',
      'value': '1000.00',
      'members': [
        {'id': 30, 'user_id': null, 'roster_member_id': 8, 'name': 'Alex', 'attendance_status': 'attended'},
        {'id': 31, 'user_id': null, 'roster_member_id': 9, 'name': 'Alex', 'attendance_status': 'attended'},
        {'id': 32, 'user_id': null, 'name': 'Drum sub', 'attendance_status': 'attended'},
        {'id': 33, 'user_id': null, 'name': 'Drum sub', 'attendance_status': 'attended'},
      ],
    };

    final ids = BookingPayout.fromJson(json).adjustmentRecipients.map((r) => r.eventMemberId);

    expect(ids, containsAll([30, 31, 32, 33]));
  });
}
