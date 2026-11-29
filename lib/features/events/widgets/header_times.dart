import 'package:flutter/cupertino.dart';
import 'package:intl/intl.dart';
import 'package:tts_bandmate/core/theme/context_colors.dart';
import 'package:tts_bandmate/shared/utils/time_format.dart';

import '../data/event_header_times.dart';
import '../data/leave_plan.dart';
import '../data/models/event_detail.dart';
import '../data/timeline_plan.dart';
import 'now_builder.dart';

/// Load-in / Show / End tiles. On the day of the gig each tile says where it
/// stands ("Done", "in 51 min", "Now"), the next one is highlighted, and a
/// day bar underneath shows what's on now and what's next.
class HeaderTimes extends StatelessWidget {
  const HeaderTimes({super.key, required this.event});
  final EventDetail event;

  @override
  Widget build(BuildContext context) {
    return NowBuilder(
        builder: (context, now) => _build(context, headerStatus(event, now)));
  }

  Widget _build(BuildContext context, HeaderStatus s) {
    final times = headerTimes(event);
    final tiles = [
      (label: 'Load-in', raw: times.loadIn, status: s.loadIn),
      (label: 'Show', raw: times.show, status: s.show),
      (label: 'End', raw: times.end, status: s.end),
    ];
    // The first tile that isn't finished is the one to look at.
    final focus = s.live
        ? tiles.indexWhere(
            (t) => t.status != null && t.status!.state != SpanState.done)
        : -1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _TimeTile(
                    label: tiles[i].label,
                    raw: tiles[i].raw,
                    status: tiles[i].status,
                    focused: i == focus,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (s.day != null) ...[
          const SizedBox(height: 8),
          _DayBar(day: s.day!),
        ],
      ],
    );
  }
}

/// A tile's second line, e.g. "in 51 min".
class TileStatus {
  const TileStatus(this.text, this.state);
  final String text;
  final SpanState state;
}

/// Progress through the gig day, for the bar under the tiles.
class DayProgress {
  const DayProgress({
    required this.start,
    required this.end,
    required this.fraction,
    this.current,
    this.next,
  });
  final DateTime start;
  final DateTime end;
  final double fraction;
  final TimelineSpan? current;
  final TimelineSpan? next;
}

class HeaderStatus {
  const HeaderStatus({
    required this.live,
    this.loadIn,
    this.show,
    this.end,
    this.day,
  });

  /// The gig is today (or running past midnight into tomorrow).
  final bool live;
  final TileStatus? loadIn;
  final TileStatus? show;
  final TileStatus? end;

  /// Null outside the gig day, or once it is over.
  final DayProgress? day;
}

/// Works out the header's live state at [now]. Off the gig day only the End
/// tile gets a line: how long the show runs.
HeaderStatus headerStatus(EventDetail event, DateTime now) {
  final date = event.parsedDate;
  final times = headerTimes(event);
  // Same sources as the tiles. The show is pinned in only when it comes from
  // the event itself; a show found on the timeline is already a span.
  final eventShow = _nonEmpty(event.startTime) ?? _nonEmpty(event.time);
  final spans = buildTimelineSpans(
    entries: event.timeline,
    eventDate: date,
    showTime: eventShow,
    endTime: times.end,
  );
  final timed = [for (final s in spans) if (s.start != null) s];

  final loadIn = placeOnDay(date, times.loadIn);
  final show = placeOnDay(date, times.show);
  var end = placeOnDay(date, times.end);
  final anchor = show ?? loadIn;
  if (end != null && anchor != null && !end.isAfter(anchor)) {
    end = end.add(const Duration(days: 1));
  }

  final dayStart = timed.isNotEmpty ? timed.first.start! : (loadIn ?? show);
  // Without an end time, the day runs to the last item's effective end.
  final last = timed.isNotEmpty ? timed.last : null;
  final dayEnd = end ??
      (last != null
          ? (last.end ?? last.start!.add(openEndedSpan))
          : show?.add(openEndedSpan));
  final live = isLeaveDay(event, now) ||
      (dayStart != null &&
          dayEnd != null &&
          !now.isBefore(dayStart) &&
          now.isBefore(dayEnd));

  final setLength = (show != null && end != null)
      ? '${shortDuration(end.difference(show))} show'
      : null;

  if (!live) {
    return HeaderStatus(
      live: false,
      end: setLength == null ? null : TileStatus(setLength, SpanState.upcoming),
    );
  }

  TileStatus? statusOf(DateTime? at, DateTime? until) {
    if (at == null) return null;
    if (now.isBefore(at)) {
      return TileStatus('in ${shortDuration(at.difference(now))}',
          SpanState.upcoming);
    }
    final stop = until ?? at.add(openEndedSpan);
    return now.isBefore(stop)
        ? const TileStatus('Now', SpanState.now)
        : const TileStatus('Done', SpanState.done);
  }

  DateTime? after(DateTime? t) {
    if (t == null) return null;
    for (final s in timed) {
      if (s.start!.isAfter(t)) return s.start;
    }
    return null;
  }

  final endStatus = end == null
      ? null
      : !now.isBefore(end)
          ? const TileStatus('Done', SpanState.done)
          : setLength == null
              ? null
              : TileStatus(setLength, SpanState.upcoming);

  DayProgress? day;
  if (dayStart != null &&
      dayEnd != null &&
      dayEnd.isAfter(dayStart) &&
      now.isBefore(dayEnd)) {
    final f = now.difference(dayStart).inSeconds /
        dayEnd.difference(dayStart).inSeconds;
    day = DayProgress(
      start: dayStart,
      end: dayEnd,
      fraction: f.clamp(0.0, 1.0),
      current: currentSpan(spans, now),
      next: nextSpan(spans, now),
    );
  }

  return HeaderStatus(
    live: true,
    loadIn: statusOf(loadIn, after(loadIn)),
    show: statusOf(show, end),
    end: endStatus,
    day: day,
  );
}

class _TimeTile extends StatelessWidget {
  const _TimeTile({
    required this.label,
    required this.raw,
    this.status,
    this.focused = false,
  });
  final String label;
  final String? raw;
  final TileStatus? status;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final value = toAmPm(raw, fallback: '—');
    final done = status?.state == SpanState.done;
    const onAccent = CupertinoColors.white;
    final green = CupertinoColors.systemGreen.resolveFrom(context);
    final labelColor = focused ? onAccent : context.secondaryText;
    final valueColor = focused
        ? onAccent
        : raw == null
            ? context.tertiaryText
            : done
                ? context.secondaryText
                : context.primaryText;
    final statusColor = focused
        ? onAccent
        : done
            ? green
            : status?.state == SpanState.now
                ? CupertinoColors.activeBlue.resolveFrom(context)
                : context.secondaryText;

    return Semantics(
      label: [
        '$label ${raw == null ? 'not set' : value}',
        if (status != null) status!.text,
      ].join(', '),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: focused
              ? CupertinoColors.activeBlue.resolveFrom(context)
              : CupertinoColors.tertiarySystemBackground.resolveFrom(context),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: labelColor)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: valueColor,
                ),
              ),
            ),
            if (status != null) ...[
              const SizedBox(height: 2),
              Row(
                children: [
                  if (done) ...[
                    Icon(CupertinoIcons.checkmark_alt,
                        size: 12, color: statusColor),
                    const SizedBox(width: 3),
                  ],
                  Flexible(
                    child: Text(
                      status!.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            focused ? FontWeight.w600 : FontWeight.w400,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DayBar extends StatelessWidget {
  const _DayBar({required this.day});
  final DayProgress day;

  @override
  Widget build(BuildContext context) {
    final accent = CupertinoColors.activeBlue.resolveFrom(context);
    final fmt = DateFormat('h:mm a');
    final current = day.current;
    final next = day.next;
    final lead = current != null
        ? 'Now: ${current.title}'
        : next != null
            ? 'Up next: ${next.title}'
            : null;
    final tail = (current != null && next != null)
        ? 'Next: ${next.title} ${DateFormat('h:mm').format(next.start!)}'
        : null;

    return Semantics(
      label: [
        if (lead != null) lead,
        if (tail != null) tail,
        '${(day.fraction * 100).round()}% through the day',
      ].join(', '),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: CupertinoColors.tertiarySystemBackground.resolveFrom(context),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (lead != null || tail != null) ...[
              Row(
                children: [
                  if (lead != null)
                    Expanded(
                      child: Text(
                        lead,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  if (tail != null) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13, color: context.secondaryText),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
            ],
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 6,
                child: Stack(
                  children: [
                    Container(
                        color: CupertinoColors.systemFill.resolveFrom(context)),
                    FractionallySizedBox(
                      widthFactor: day.fraction,
                      child: Container(color: accent),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(fmt.format(day.start),
                    style:
                        TextStyle(fontSize: 12, color: context.secondaryText)),
                Text(fmt.format(day.end),
                    style:
                        TextStyle(fontSize: 12, color: context.secondaryText)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String? _nonEmpty(String? s) => (s == null || s.isEmpty) ? null : s;
