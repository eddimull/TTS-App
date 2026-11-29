import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/events/data/models/event_detail.dart';
import 'package:tts_bandmate/features/events/data/timeline_plan.dart';

final _day = DateTime(2026, 11, 28);

List<TimelineSpan> _spans({String? show = '19:00', String? end = '23:00'}) =>
    buildTimelineSpans(
      entries: const [
        EventTimelineEntry(title: 'Soundcheck', time: '2026-11-28 16:00'),
        EventTimelineEntry(title: 'Load In', time: '2026-11-28 15:00'),
        EventTimelineEntry(title: 'Quiet', time: '18:00'),
        EventTimelineEntry(title: 'Ceremony', time: '2026-11-28 19:00'),
      ],
      eventDate: _day,
      showTime: show,
      endTime: end,
    );

void main() {
  group('buildTimelineSpans', () {
    test('sorts by start and ends each span at the next later start', () {
      final s = _spans();
      expect(s.map((e) => e.title),
          ['Load In', 'Soundcheck', 'Quiet', 'Ceremony', 'Show Time']);
      expect(s[0].duration, const Duration(hours: 1));
      expect(s[1].duration, const Duration(hours: 2));
      expect(s[2].end, DateTime(2026, 11, 28, 19));
    });

    test('items sharing a start both run to the event end', () {
      final s = _spans();
      expect(s[3].end, DateTime(2026, 11, 28, 23));
      expect(s[4].end, DateTime(2026, 11, 28, 23));
      expect(s[4].isShowTime, isTrue);
      expect(s[4].sourceIndex, isNull);
      expect(s[0].sourceIndex, 1);
    });

    test('without an end time the last span is open', () {
      final s = _spans(end: null);
      expect(s.last.end, isNull);
      expect(s.last.duration, isNull);
    });

    test('an end before the first start is after midnight', () {
      final s = _spans(end: '01:00');
      expect(s.last.end, DateTime(2026, 11, 29, 1));
    });

    test('a date from another year is ignored, the next day is kept', () {
      expect(placeOnDay(_day, '2024-03-01 15:00'), DateTime(2026, 11, 28, 15));
      expect(placeOnDay(_day, '2026-11-29 00:30'), DateTime(2026, 11, 29, 0, 30));
      expect(placeOnDay(_day, 'soon'), isNull);
    });

    test('ISO times with fractions and zones keep their written clock', () {
      expect(placeOnDay(_day, '2026-11-28T19:00:00.000'),
          DateTime(2026, 11, 28, 19));
      expect(placeOnDay(_day, '2026-11-28T19:00:00Z'), DateTime(2026, 11, 28, 19));
      expect(placeOnDay(_day, '2026-11-28T19:00:00+02:00'),
          DateTime(2026, 11, 28, 19));
      expect(placeOnDay(_day, '2026-11-29T00:30:00Z'),
          DateTime(2026, 11, 29, 0, 30));
    });

    test('end rollover is anchored to the show, not an early item', () {
      final s = buildTimelineSpans(
        entries: const [EventTimelineEntry(title: 'Load In', time: '00:30')],
        eventDate: _day,
        showTime: '19:00',
        endTime: '01:00',
      );
      expect(s.last.isShowTime, isTrue);
      expect(s.last.end, DateTime(2026, 11, 29, 1));
    });

    test('isAfterEventDay follows the placed start', () {
      expect(isAfterEventDay(placeOnDay(_day, '2027-03-01 15:00'), _day), isFalse);
      expect(isAfterEventDay(placeOnDay(_day, '2026-11-29 00:30'), _day), isTrue);
      expect(isAfterEventDay(null, _day), isFalse);
    });

    test('a stored end wins over the next start; past midnight rolls over', () {
      final s = buildTimelineSpans(
        entries: const [
          EventTimelineEntry(
              title: 'Set 1', time: '2026-11-28 20:00', end: '2026-11-28 20:45'),
          EventTimelineEntry(title: 'Set 2', time: '2026-11-28 21:00'),
          EventTimelineEntry(title: 'Send-off', time: '23:30', end: '00:15'),
        ],
        eventDate: _day,
      );
      expect(s[0].end, DateTime(2026, 11, 28, 20, 45));
      expect(s[0].hasFixedEnd, isTrue);
      expect(s[0].stateAt(DateTime(2026, 11, 28, 20, 50)), SpanState.done);
      expect(s[1].end, DateTime(2026, 11, 28, 23, 30));
      expect(s[1].hasFixedEnd, isFalse);
      expect(s[2].end, DateTime(2026, 11, 29, 0, 15));
    });

    test('untimed entries go last', () {
      final s = buildTimelineSpans(
        entries: const [
          EventTimelineEntry(title: 'TBD'),
          EventTimelineEntry(title: 'Load In', time: '15:00'),
        ],
        eventDate: _day,
      );
      expect(s.map((e) => e.title), ['Load In', 'TBD']);
      expect(s.last.stateAt(DateTime(2026, 11, 28, 20)), SpanState.upcoming);
    });
  });

  group('state', () {
    test('done, now and upcoming at 6:09 PM', () {
      final now = DateTime(2026, 11, 28, 18, 9);
      final s = _spans();
      expect(s.map((e) => e.stateAt(now)), [
        SpanState.done,
        SpanState.done,
        SpanState.now,
        SpanState.upcoming,
        SpanState.upcoming,
      ]);
      expect(currentSpan(s, now)!.title, 'Quiet');
      expect(nextSpan(s, now)!.title, 'Ceremony');
      expect(s[2].progressAt(now), closeTo(0.15, 0.001));
    });

    test('everything is done once the event is over', () {
      final now = DateTime(2026, 11, 29, 9);
      expect(_spans().every((e) => e.stateAt(now) == SpanState.done), isTrue);
    });

    test('an open last span lasts an hour', () {
      final s = _spans(end: null);
      expect(s.last.stateAt(DateTime(2026, 11, 28, 19, 30)), SpanState.now);
      expect(s.last.stateAt(DateTime(2026, 11, 28, 20, 1)), SpanState.done);
    });
  });

  test('spanKindOf', () {
    expect(spanKindOf('Load In'), SpanKind.setup);
    expect(spanKindOf('Soundcheck'), SpanKind.setup);
    expect(spanKindOf('Set up'), SpanKind.setup);
    expect(spanKindOf('Set Break'), SpanKind.pause);
    expect(spanKindOf('Dinner'), SpanKind.pause);
    expect(spanKindOf('First Dance'), SpanKind.moment);
    expect(spanKindOf('Grand Entrance'), SpanKind.moment);
    expect(spanKindOf('Ceremony'), SpanKind.ceremony);
    expect(spanKindOf('Quiet'), SpanKind.ceremony);
    expect(spanKindOf('Set 1'), SpanKind.set);
    expect(spanKindOf('Show'), SpanKind.set);
    expect(spanKindOf('Photos'), SpanKind.other);
  });

  test('shortDuration and spanRange', () {
    expect(shortDuration(const Duration(minutes: 51)), '51 min');
    expect(shortDuration(const Duration(hours: 4)), '4 hr');
    expect(shortDuration(const Duration(minutes: 75)), '1 hr 15 min');
    expect(spanRange(DateTime(2026, 1, 1, 15), DateTime(2026, 1, 1, 16)),
        '3:00 – 4:00 PM');
    expect(spanRange(DateTime(2026, 1, 1, 23, 30), DateTime(2026, 1, 2, 0, 15)),
        '11:30 PM – 12:15 AM');
    expect(spanRange(DateTime(2026, 1, 1, 15), null), '3:00 PM');
  });
}
