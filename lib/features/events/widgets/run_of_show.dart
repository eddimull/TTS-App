import 'package:flutter/cupertino.dart';
import 'package:tts_bandmate/core/theme/context_colors.dart';
import 'package:tts_bandmate/shared/utils/time_format.dart';
import 'package:tts_bandmate/shared/widgets/status_chip.dart' show NextDayBadge;

import '../data/timeline_plan.dart';

/// Pixels of block height per minute of an item.
const double _pxPerMinute = 0.9;
const double _minBlock = 52;
const double _maxBlock = 180;

/// Block height for a span: proportional to its length, within limits so
/// short items stay tappable and long soundchecks don't take the screen.
double runOfShowBlockHeight(Duration? d) {
  if (d == null) return _minBlock;
  return (d.inMinutes * _pxPerMinute).clamp(_minBlock, _maxBlock).toDouble();
}

/// The timeline as a run of show: one block per item, its height following
/// how long it runs and its colour what kind of item it is, so gaps, long
/// soundchecks and tight moments stand out while editing.
class RunOfShow extends StatelessWidget {
  const RunOfShow({
    super.key,
    required this.spans,
    required this.eventDate,
    required this.onEdit,
    this.onRemove,
    required this.onEditShowTime,
  });

  final List<TimelineSpan> spans;
  final DateTime eventDate;

  /// Called with the span's [TimelineSpan.sourceIndex].
  final ValueChanged<int> onEdit;

  /// Null hides the remove buttons.
  final ValueChanged<int>? onRemove;
  final VoidCallback onEditShowTime;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < spans.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
            child: _Block(
              span: spans[i],
              eventDate: eventDate,
              onTap: spans[i].isShowTime
                  ? onEditShowTime
                  : () => onEdit(spans[i].sourceIndex!),
              onRemove: spans[i].isShowTime || onRemove == null
                  ? null
                  : () => onRemove!(spans[i].sourceIndex!),
            ),
          ),
      ],
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({
    required this.span,
    required this.eventDate,
    required this.onTap,
    this.onRemove,
  });
  final TimelineSpan span;
  final DateTime eventDate;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final kind = span.kind;
    final tint = kindColor(kind).resolveFrom(context);
    final accent = CupertinoColors.activeBlue.resolveFrom(context);
    final isPause = kind == SpanKind.pause;
    final d = span.duration;
    final start = span.start;
    final when = start == null
        ? toAmPm(span.rawTime, fallback: 'No time')
        : spanRange(start, span.end);
    final subtitle = d == null ? when : '$when · ${shortDuration(d)}';

    return Semantics(
      button: true,
      label: '${span.title}, $subtitle${span.isShowTime ? ', edit show time' : ''}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          // A minimum, so scaled-up text can still grow the block.
          constraints: BoxConstraints(minHeight: runOfShowBlockHeight(d)),
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          decoration: BoxDecoration(
            color: isPause ? null : tint.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(8),
            border: span.isShowTime
                ? Border.all(color: accent, width: 1.5)
                : isPause
                    ? Border.all(
                        color: CupertinoColors.systemGrey.resolveFrom(context))
                    : null,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      span.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: span.isShowTime ? accent : context.primaryText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                              color: context.secondaryText,
                            ),
                          ),
                        ),
                        if (isAfterEventDay(span.start, eventDate)) ...[
                          const SizedBox(width: 4),
                          const NextDayBadge(),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (onRemove != null)
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 36),
                  onPressed: onRemove,
                  child: Icon(
                    CupertinoIcons.minus_circle,
                    size: 20,
                    semanticLabel: 'Remove ${span.title}',
                    color: CupertinoColors.systemRed.resolveFrom(context),
                  ),
                )
              else
                SizedBox(
                  width: 44,
                  height: 36,
                  child: Icon(CupertinoIcons.pencil, size: 14, color: accent),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The block colour for each kind of item.
CupertinoDynamicColor kindColor(SpanKind kind) => switch (kind) {
      SpanKind.setup => CupertinoColors.systemGrey,
      SpanKind.ceremony => CupertinoColors.systemTeal,
      SpanKind.moment => CupertinoColors.systemPurple,
      SpanKind.set => CupertinoColors.systemGreen,
      SpanKind.pause => CupertinoColors.systemGrey,
      SpanKind.other => CupertinoColors.systemBlue,
    };
