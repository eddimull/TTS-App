import 'package:intl/intl.dart';

import 'models/event_detail.dart';

/// Where a timeline item stands relative to now.
enum SpanState { done, now, upcoming }

/// What sort of item a timeline entry is, guessed from its title. Used to
/// colour run-of-show blocks; [other] when nothing matches.
enum SpanKind { setup, ceremony, moment, set, pause, other }

/// How long an item with nothing after it (and no event end) is treated as
/// lasting when deciding whether it is still happening.
const Duration openEndedSpan = Duration(hours: 1);

/// One timeline item placed on the event's day: it runs from [start] until
/// the next item that starts later, or the event's end for the last one.
class TimelineSpan {
  const TimelineSpan({
    required this.title,
    required this.rawTime,
    required this.start,
    required this.end,
    this.isShowTime = false,
    this.sourceIndex,
    this.hasFixedEnd = false,
  });

  final String title;

  /// The entry's time as stored ("19:00" or "2026-04-15 19:00"), for display
  /// helpers such as `toAmPm` and `isNextDay`.
  final String? rawTime;

  /// Null when the entry has no usable time; such items sort last.
  final DateTime? start;

  /// The stored end when the entry has one, else the next later start or
  /// the event's end. Null when nothing later is known.
  final DateTime? end;

  /// [end] was set on the entry rather than worked out.
  final bool hasFixedEnd;

  /// The pinned row made from the event's show time, not a timeline entry.
  final bool isShowTime;

  /// Index into the entries passed to [buildTimelineSpans]; null for the
  /// show-time pin.
  final int? sourceIndex;

  Duration? get duration =>
      (start != null && end != null) ? end!.difference(start!) : null;

  SpanKind get kind => isShowTime ? SpanKind.set : spanKindOf(title);

  SpanState stateAt(DateTime now) {
    final s = start;
    if (s == null || now.isBefore(s)) return SpanState.upcoming;
    final e = end ?? s.add(openEndedSpan);
    return now.isBefore(e) ? SpanState.now : SpanState.done;
  }

  /// 0–1 through the span, for a progress bar. 0 when it has no end.
  double progressAt(DateTime now) {
    final s = start, e = end;
    if (s == null || e == null || !e.isAfter(s)) return 0;
    final f = now.difference(s).inSeconds / e.difference(s).inSeconds;
    return f.clamp(0.0, 1.0);
  }
}

// The written clock time at the end of a value: "19:00", "19:00:00",
// "2026-11-28 19:00" or ISO "2026-11-28T19:00:00.000Z" / "...+02:00". The
// zone suffix is ignored: times are the band's local wall-clock time.
final _clockRe = RegExp(
    r'(?:^|[T\s])(\d{1,2}):(\d{2})(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}(?::?\d{2})?)?$');
final _dateRe = RegExp(r'^(\d{4})-(\d{2})-(\d{2})');

/// Places a stored time on the event's day. Dates in timeline times are
/// sometimes left over from another year, so only the clock time is trusted,
/// except that a date exactly one day after the event marks an after-midnight
/// item.
DateTime? placeOnDay(DateTime eventDate, String? raw) {
  final value = raw?.trim() ?? '';
  final m = _clockRe.firstMatch(value);
  if (m == null) return null;
  final day = DateTime(eventDate.year, eventDate.month, eventDate.day);
  var at = DateTime(day.year, day.month, day.day, int.parse(m.group(1)!),
      int.parse(m.group(2)!));
  final d = _dateRe.firstMatch(value);
  if (d != null) {
    final written = DateTime(
        int.parse(d.group(1)!), int.parse(d.group(2)!), int.parse(d.group(3)!));
    if (written == DateTime(day.year, day.month, day.day + 1)) {
      at = at.add(const Duration(days: 1));
    }
  }
  return at;
}

/// Whether [start] falls after the event's calendar day.
bool isAfterEventDay(DateTime? start, DateTime eventDate) {
  if (start == null) return false;
  final day = DateTime(eventDate.year, eventDate.month, eventDate.day);
  return !start.isBefore(DateTime(day.year, day.month, day.day + 1));
}

/// The event's timeline as spans, sorted by start, with the show time pinned
/// in when [showTime] is set. [endTime] closes the last span; an end not
/// after the show (or, with no show time, the first item) is taken to be
/// after midnight.
List<TimelineSpan> buildTimelineSpans({
  required List<EventTimelineEntry> entries,
  required DateTime eventDate,
  String? showTime,
  String? endTime,
}) {
  final items = <({String title, String? raw, DateTime? start, DateTime? end, bool pin, int? idx})>[
    for (var i = 0; i < entries.length; i++)
      (
        title: entries[i].title,
        raw: entries[i].time,
        start: placeOnDay(eventDate, entries[i].time),
        end: placeOnDay(eventDate, entries[i].end),
        pin: false,
        idx: i,
      ),
    if (showTime != null && showTime.isNotEmpty)
      (
        title: 'Show Time',
        raw: _dateRe.hasMatch(showTime)
            ? showTime
            : '${DateFormat('yyyy-MM-dd').format(eventDate)} $showTime',
        start: placeOnDay(eventDate, showTime),
        end: null,
        pin: true,
        idx: null,
      ),
  ];

  // Stable sort by start; untimed items go last in their original order.
  final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
  indexed.sort((a, b) {
    final as = a.$2.start, bs = b.$2.start;
    if (as == null && bs == null) return a.$1.compareTo(b.$1);
    if (as == null) return 1;
    if (bs == null) return -1;
    final c = as.compareTo(bs);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  final sorted = [for (final p in indexed) p.$2];

  final timed = [for (final it in sorted) if (it.start != null) it.start!];
  final showStart = placeOnDay(eventDate, showTime);
  final anchor = showStart ?? (timed.isNotEmpty ? timed.first : null);
  DateTime? eventEnd = placeOnDay(eventDate, endTime);
  if (eventEnd != null && anchor != null && !eventEnd.isAfter(anchor)) {
    eventEnd = eventEnd.add(const Duration(days: 1));
  }

  return [
    for (final it in sorted)
      TimelineSpan(
        title: it.title,
        rawTime: it.raw,
        start: it.start,
        end: _fixedEnd(it.start, it.end) ?? _endFor(it.start, timed, eventEnd),
        hasFixedEnd: _fixedEnd(it.start, it.end) != null,
        isShowTime: it.pin,
        sourceIndex: it.idx,
      ),
  ];
}

/// A stored end, moved past midnight when it isn't after the start.
DateTime? _fixedEnd(DateTime? start, DateTime? end) {
  if (start == null || end == null || end == start) return null;
  return end.isAfter(start) ? end : end.add(const Duration(days: 1));
}

DateTime? _endFor(DateTime? start, List<DateTime> timed, DateTime? eventEnd) {
  if (start == null) return null;
  for (final t in timed) {
    if (t.isAfter(start)) return t;
  }
  return (eventEnd != null && eventEnd.isAfter(start)) ? eventEnd : null;
}

/// The span happening at [now], or null.
TimelineSpan? currentSpan(List<TimelineSpan> spans, DateTime now) {
  for (final s in spans) {
    if (s.stateAt(now) == SpanState.now) return s;
  }
  return null;
}

/// The first span that starts after [now], or null.
TimelineSpan? nextSpan(List<TimelineSpan> spans, DateTime now) {
  for (final s in spans) {
    if (s.start != null && s.start!.isAfter(now)) return s;
  }
  return null;
}

final _pauseRe = RegExp(r'\b(break|dinner|meal|rest|intermission)\b',
    caseSensitive: false);
final _setupRe = RegExp(
    r'load[\s_-]*(in|out)|sound[\s_-]*check|line[\s_-]*check|set[\s_-]*up|\barriv|strike|tear[\s_-]*down|\bcall\b',
    caseSensitive: false);
final _momentRe = RegExp(
    r'dance|entrance|toast|cake|bouquet|garter|intro|send[\s_-]*off|blessing|speech|announce',
    caseSensitive: false);
final _ceremonyRe =
    RegExp(r'ceremony|cocktail|quiet|vows', caseSensitive: false);
final _setRe = RegExp(r'\bset\b|\bsets\b|show|perform|music|play',
    caseSensitive: false);

/// Guesses an item's kind from its title.
SpanKind spanKindOf(String title) {
  if (_pauseRe.hasMatch(title)) return SpanKind.pause;
  if (_setupRe.hasMatch(title)) return SpanKind.setup;
  if (_momentRe.hasMatch(title)) return SpanKind.moment;
  if (_ceremonyRe.hasMatch(title)) return SpanKind.ceremony;
  if (_setRe.hasMatch(title)) return SpanKind.set;
  return SpanKind.other;
}

/// "45 min", "2 hr", "1 hr 15 min". Rounds to the minute; never negative.
String shortDuration(Duration d) {
  final mins = d.isNegative ? 0 : (d.inSeconds / 60).round();
  final h = mins ~/ 60, m = mins % 60;
  if (h == 0) return '$m min';
  if (m == 0) return '$h hr';
  return '$h hr $m min';
}

/// "3:00 – 4:00 PM", or "11:30 PM – 12:15 AM" across meridiems; just the
/// start when [end] is null.
String spanRange(DateTime start, DateTime? end) {
  final full = DateFormat('h:mm a');
  if (end == null) return full.format(start);
  final sameHalf = (start.hour < 12) == (end.hour < 12) &&
      end.difference(start) < const Duration(hours: 12);
  final a = sameHalf ? DateFormat('h:mm').format(start) : full.format(start);
  return '$a – ${full.format(end)}';
}
