import 'package:clock/clock.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/events/data/models/event_detail.dart';
import 'package:tts_bandmate/features/events/data/timeline_plan.dart';
import 'package:tts_bandmate/features/events/widgets/event_sections/timeline_section.dart';
import 'package:tts_bandmate/features/events/widgets/header_times.dart';

EventDetail _event({
  String? time = '19:00',
  String? startTime,
  String? endTime = '23:00',
  List<Map<String, dynamic>>? timeline,
}) =>
    EventDetail.fromJson({
      'id': 1,
      'key': 'k',
      'title': 'Suire Reception',
      'date': '2026-11-28',
      'time': time,
      'start_time': startTime,
      'end_time': endTime,
      'can_write': true,
      'members': <dynamic>[],
      'timeline': timeline ??
          [
            {'title': 'Load In', 'time': '2026-11-28 15:00'},
            {'title': 'Soundcheck', 'time': '2026-11-28 16:00'},
            {'title': 'Quiet', 'time': '2026-11-28 18:00'},
            {'title': 'First Dance', 'time': '2026-11-28 19:50'},
          ],
    });

void main() {
  group('headerStatus', () {
    test('off the gig day only the End tile has a line', () {
      final s = headerStatus(_event(), DateTime(2026, 11, 20, 12));
      expect(s.live, isFalse);
      expect(s.loadIn, isNull);
      expect(s.show, isNull);
      expect(s.end!.text, '4 hr show');
      expect(s.day, isNull);
    });

    test('mid-afternoon on the day', () {
      final s = headerStatus(_event(), DateTime(2026, 11, 28, 18, 9));
      expect(s.live, isTrue);
      expect(s.loadIn!.text, 'Done');
      expect(s.show!.text, 'in 51 min');
      expect(s.end!.text, '4 hr show');
      expect(s.day!.current!.title, 'Quiet');
      expect(s.day!.next!.title, 'Show Time');
      expect(s.day!.fraction, closeTo(189 / 480, 0.001));
    });

    test('during the show, and after it', () {
      final during = headerStatus(_event(), DateTime(2026, 11, 28, 21));
      expect(during.show!.state, SpanState.now);
      final after = headerStatus(_event(), DateTime(2026, 11, 28, 23, 30));
      expect(after.show!.text, 'Done');
      expect(after.end!.text, 'Done');
      expect(after.day, isNull);
    });
  });

  test('the day bar uses start_time like the tiles do', () {
    final e = _event(time: null, startTime: '19:00', timeline: [
      {'title': 'Load In', 'time': '16:00'},
    ]);
    final s = headerStatus(e, DateTime(2026, 11, 28, 19, 30));
    expect(s.show!.state, SpanState.now);
    expect(s.day!.current!.title, 'Show Time');
  });

  test('without an end time the day runs an hour past the last item', () {
    final e = _event(time: '23:30', endTime: null, timeline: [
      {'title': 'Load In', 'time': '20:00'},
    ]);
    final s = headerStatus(e, DateTime(2026, 11, 29, 0, 10));
    expect(s.live, isTrue);
    expect(s.day, isNotNull);
    expect(s.day!.current!.title, 'Show Time');
  });

  testWidgets('timeline tab checks off past items and shows time left',
      (tester) async {
    final e = _event();
    await withClock(Clock.fixed(DateTime(2026, 11, 28, 18, 9)), () async {
      await tester.pumpWidget(CupertinoApp(
        home: CupertinoPageScaffold(
          child: SingleChildScrollView(
            child: TimelineSection(
              entries: e.timeline,
              eventDate: e.parsedDate,
              showTime: e.time,
              endTime: e.endTime,
              dances: const [
                WeddingDance(title: 'first_dance', data: 'At Last'),
              ],
            ),
          ),
        ),
      ));
    });
    expect(find.text('2 of 5 done'), findsOneWidget);
    expect(find.text('6:00 – 7:00 PM'), findsOneWidget);
    expect(find.text('51 min left · then Show Time'), findsOneWidget);
    expect(find.text('At Last'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.checkmark_circle_fill), findsNWidgets(2));
  });
}
