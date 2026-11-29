import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/events/data/models/event_detail.dart';
import 'package:tts_bandmate/features/events/screens/timeline_editor_screen.dart';

final _day = DateTime(2026, 11, 28);

/// Pumps a page that opens the editor and records what it returns.
Future<TimelineEditResult? Function()> _open(
  WidgetTester tester, {
  List<EventTimelineEntry> entries = const [],
  String? showTime = '19:00',
  String? endTime = '23:00',
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  TimelineEditResult? result;
  await tester.pumpWidget(CupertinoApp(
    home: Builder(
      builder: (context) => CupertinoPageScaffold(
        child: Center(
          child: CupertinoButton(
            child: const Text('open'),
            onPressed: () async {
              result = await Navigator.of(context).push<TimelineEditResult>(
                CupertinoPageRoute(
                  builder: (_) => TimelineEditorScreen(
                    entries: entries,
                    eventDate: _day,
                    showTime: showTime,
                    endTime: endTime,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => result;
}

Future<void> _done(WidgetTester tester) async {
  await tester.tap(find.text('Done').last);
  await tester.pumpAndSettle();
}

void main() {
  const entries = [
    EventTimelineEntry(title: 'Load In', time: '2026-11-28 15:00'),
    EventTimelineEntry(
        title: 'Set 1', time: '2026-11-28 20:00', end: '2026-11-28 21:00'),
  ];

  testWidgets('Done hands back the entries, keeping ends', (tester) async {
    final result = await _open(tester, entries: entries);
    await _done(tester);
    final r = result()!;
    expect(r.entries.map((e) => (e.title, e.time, e.end)), [
      ('Load In', '2026-11-28 15:00', null),
      ('Set 1', '2026-11-28 20:00', '2026-11-28 21:00'),
    ]);
    expect(r.showTime, '19:00');
    expect(r.endTime, '23:00');
  });

  testWidgets('Cancel hands back nothing', (tester) async {
    final result = await _open(tester, entries: entries);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result(), isNull);
  });

  testWidgets('long-press and drag moves a block in 5-minute steps',
      (tester) async {
    final result = await _open(tester, entries: entries);
    final g = await tester.startGesture(tester.getCenter(find.text('Set 1')));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    // 0.9 px per minute at the default zoom: 27 px is 30 minutes.
    await g.moveBy(const Offset(0, 14));
    await g.moveBy(const Offset(0, 13));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    await _done(tester);
    final set1 = result()!.entries.firstWhere((e) => e.title == 'Set 1');
    expect(set1.time, '2026-11-28 20:30');
    expect(set1.end, '2026-11-28 21:30');
  });

  testWidgets('tapping a block opens the sheet; length presets set the end',
      (tester) async {
    final result = await _open(tester, entries: entries);
    await tester.tap(find.text('Load In'));
    await tester.pumpAndSettle();
    expect(find.text('Run until next item'), findsOneWidget);
    await tester.tap(find.text('45m'));
    await tester.pump();
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    await _done(tester);
    final loadIn = result()!.entries.firstWhere((e) => e.title == 'Load In');
    expect(loadIn.end, '2026-11-28 15:45');
  });

  testWidgets('"Run until next item" clears a fixed end', (tester) async {
    final result = await _open(tester, entries: entries);
    await tester.tap(find.text('Set 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CupertinoSwitch));
    await tester.pump();
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    await _done(tester);
    expect(result()!.entries.firstWhere((e) => e.title == 'Set 1').end, isNull);
  });

  testWidgets('the sheet nudges the start by 5 minutes, keeping the length',
      (tester) async {
    final result = await _open(tester, entries: entries);
    await tester.tap(find.text('Set 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Start 5 minutes later'));
    await tester.pump();
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    await _done(tester);
    final set1 = result()!.entries.firstWhere((e) => e.title == 'Set 1');
    expect(set1.time, '2026-11-28 20:05');
    expect(set1.end, '2026-11-28 21:05');
  });

  testWidgets('Delete in the sheet removes the item', (tester) async {
    final result = await _open(tester, entries: entries);
    await tester.tap(find.text('Load In'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await _done(tester);
    expect(result()!.entries.map((e) => e.title), ['Set 1']);
  });

  testWidgets('the add button creates a 30-minute item after the last one',
      (tester) async {
    final result = await _open(tester, entries: entries);
    await tester.tap(find.bySemanticsLabel('Add item'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoTextField), 'Send-off');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await _done(tester);
    final added = result()!.entries.firstWhere((e) => e.title == 'Send-off');
    expect(added.time, '2026-11-28 21:00');
    expect(added.end, '2026-11-28 21:30');
  });

  testWidgets('a new item with no title is discarded', (tester) async {
    final result = await _open(tester, entries: entries);
    await tester.tap(find.bySemanticsLabel('Add item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    await _done(tester);
    expect(result()!.entries, hasLength(2));
  });

  testWidgets('tapping an empty slot adds an item there', (tester) async {
    final result = await _open(tester, entries: entries);
    // An hour above the 11 PM end line, after Set 1 ends at 9 PM.
    final endLine = tester.getCenter(find.text('END 11:00'));
    await tester.tapAt(Offset(120, endLine.dy - 54));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoTextField), 'Toast');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await _done(tester);
    final toast = result()!.entries.firstWhere((e) => e.title == 'Toast');
    expect(toast.time, '2026-11-28 22:00');
    expect(toast.end, '2026-11-28 22:30');
  });
}
