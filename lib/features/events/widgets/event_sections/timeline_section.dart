import 'package:flutter/cupertino.dart';
import 'package:tts_bandmate/core/theme/context_colors.dart';
import 'package:tts_bandmate/features/events/data/models/event_detail.dart';
import 'package:tts_bandmate/features/events/data/timeline_plan.dart';
import 'package:tts_bandmate/features/events/widgets/event_sections/section_primitives.dart';
import 'package:tts_bandmate/features/events/widgets/now_builder.dart';
import 'package:tts_bandmate/shared/utils/time_format.dart';
import 'package:tts_bandmate/shared/widgets/status_chip.dart' show NextDayBadge;

// ── Timeline ──────────────────────────────────────────────────────────────────

/// The event's timeline as a checklist: finished items get a check, each row
/// shows how long it runs, the current one gets a progress bar and the time
/// left, and wedding dances show their song under the matching row.
class TimelineSection extends StatelessWidget {
  const TimelineSection({
    super.key,
    required this.entries,
    required this.eventDate,
    this.showTime,
    this.endTime,
    this.dances = const [],
  });
  final List<EventTimelineEntry> entries;
  final DateTime eventDate;

  /// "HH:mm"; pinned in as a "Show Time" row.
  final String? showTime;

  /// "HH:mm"; closes the last row.
  final String? endTime;
  final List<WeddingDance> dances;

  @override
  Widget build(BuildContext context) {
    final spans = buildTimelineSpans(
      entries: entries,
      eventDate: eventDate,
      showTime: showTime,
      endTime: endTime,
    );
    return NowBuilder(builder: (context, now) {
      final done =
          spans.where((s) => s.stateAt(now) == SpanState.done).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (done > 0)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                '$done of ${spans.length} done',
                style: TextStyle(fontSize: 13, color: context.secondaryText),
              ),
            ),
          SectionCard(
            child: Column(
              children: [
                for (var i = 0; i < spans.length; i++) ...[
                  if (i > 0)
                    Container(
                      height: 0.5,
                      margin: const EdgeInsets.only(left: 32),
                      color: CupertinoColors.separator.resolveFrom(context),
                    ),
                  _TimelineRow(
                    span: spans[i],
                    next: nextSpan(spans, now),
                    now: now,
                    eventDate: eventDate,
                    song: _songFor(spans[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    });
  }

  /// The song of the wedding dance whose name matches [span]'s title.
  /// Dances saved by the editor use keys like "father_daughter", so both
  /// sides are reduced to lower-case words first.
  String? _songFor(TimelineSpan span) {
    final title = _words(span.title);
    if (title.isEmpty) return null;
    for (final d in dances) {
      final song = d.data?.trim();
      final name = _words(d.title);
      if (song == null || song.isEmpty || name.isEmpty) continue;
      if (title.contains(name) || name.contains(title)) return song;
    }
    return null;
  }

  static String _words(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.span,
    required this.next,
    required this.now,
    required this.eventDate,
    this.song,
  });
  final TimelineSpan span;
  final TimelineSpan? next;
  final DateTime now;
  final DateTime eventDate;
  final String? song;

  @override
  Widget build(BuildContext context) {
    final state = span.stateAt(now);
    final accent = CupertinoColors.activeBlue.resolveFrom(context);
    final isNow = state == SpanState.now;
    final isDone = state == SpanState.done;

    final titleColor = isNow
        ? accent
        : isDone
            ? context.secondaryText
            : span.isShowTime
                ? accent
                : context.primaryText;
    final start = span.start;
    final range = start == null
        ? toAmPm(span.rawTime, fallback: '—')
        : spanRange(start, span.end);
    final left = (isNow && span.end != null) ? span.end!.difference(now) : null;

    return Semantics(
      label: [
        span.title,
        range,
        if (song != null) 'song: $song',
        if (isDone) 'done',
        if (isNow) 'happening now',
        if (left != null) '${shortDuration(left)} left',
      ].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: _StateIcon(state: state, pinned: span.isShowTime),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          span.title,
                          style: TextStyle(
                            fontSize: isNow ? 17 : 15,
                            fontWeight: (isNow || span.isShowTime) && !isDone
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: titleColor,
                          ),
                        ),
                      ),
                      if (isAfterEventDay(span.start, eventDate)) ...[
                        const NextDayBadge(),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        range,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isNow ? FontWeight.w600 : FontWeight.w400,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: isNow ? accent : context.secondaryText,
                        ),
                      ),
                    ],
                  ),
                  if (song != null) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(CupertinoIcons.music_note,
                            size: 14, color: accent),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            song!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: isDone
                                  ? context.secondaryText
                                  : context.primaryText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (isNow && span.end != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: SizedBox(
                        height: 4,
                        child: Stack(
                          children: [
                            Container(
                              color: CupertinoColors.systemFill
                                  .resolveFrom(context),
                            ),
                            FractionallySizedBox(
                              widthFactor: span.progressAt(now),
                              child: Container(color: accent),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        '${shortDuration(left!)} left',
                        if (next != null) 'then ${next!.title}',
                      ].join(' · '),
                      style: TextStyle(
                          fontSize: 12, color: context.secondaryText),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StateIcon extends StatelessWidget {
  const _StateIcon({required this.state, required this.pinned});
  final SpanState state;
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final accent = CupertinoColors.activeBlue.resolveFrom(context);
    switch (state) {
      case SpanState.done:
        return Icon(CupertinoIcons.checkmark_circle_fill,
            size: 20, color: CupertinoColors.systemGreen.resolveFrom(context));
      case SpanState.now:
        return Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: accent, width: 2),
          ),
          child: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: accent),
          ),
        );
      case SpanState.upcoming:
        return Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: pinned ? accent : context.secondaryText,
              width: 2,
            ),
          ),
        );
    }
  }
}
