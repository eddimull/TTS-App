import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:tts_bandmate/core/theme/context_colors.dart';

import '../data/models/event_detail.dart';
import '../data/timeline_plan.dart';
import '../widgets/run_of_show.dart' show kindColor;

/// What the editor hands back on Done.
class TimelineEditResult {
  const TimelineEditResult({
    required this.entries,
    required this.showTime,
    required this.endTime,
  });

  /// Entries with times as "YYYY-MM-DD HH:mm"; `end` null means the item
  /// runs until the next one.
  final List<EventTimelineEntry> entries;

  /// "HH:mm", or null when unset.
  final String? showTime;
  final String? endTime;
}

/// One item while editing.
class _Item {
  _Item({required this.title, this.start, this.end});
  String title;
  DateTime? start;

  /// Set when the item has its own end; null runs until the next item.
  DateTime? end;
  final Key key = UniqueKey();

  _Item copy() => _Item(title: title, start: start, end: end);
}

const _snap = Duration(minutes: 5);
const _gutter = 52.0;
const _minBlock = 22.0;
const _zooms = [0.6, 0.9, 1.3, 2.0];

final _stored = DateFormat('yyyy-MM-dd HH:mm');
final _hhmm = DateFormat('HH:mm');
final _clock = DateFormat('h:mm a');

DateTime _roundTo(DateTime t, Duration step) {
  final m = step.inMinutes;
  final mins = t.hour * 60 + t.minute + (t.second >= 30 ? 1 : 0);
  final r = ((mins + m ~/ 2) ~/ m) * m;
  return DateTime(t.year, t.month, t.day).add(Duration(minutes: r));
}

/// Calendar-style timeline editor: items are blocks on a day grid. Tap an
/// empty slot to add one, long-press a block to move it, drag a selected
/// block's top or bottom handle to change its start or end, tap a block for
/// its details. Show Time and End are lines you can drag. Everything snaps
/// to five minutes.
class TimelineEditorScreen extends StatefulWidget {
  const TimelineEditorScreen({
    super.key,
    required this.entries,
    required this.eventDate,
    this.showTime,
    this.endTime,
  });

  final List<EventTimelineEntry> entries;
  final DateTime eventDate;

  /// "HH:mm".
  final String? showTime;
  final String? endTime;

  @override
  State<TimelineEditorScreen> createState() => _TimelineEditorScreenState();
}

class _TimelineEditorScreenState extends State<TimelineEditorScreen> {
  late final List<_Item> _items;
  DateTime? _showAt;
  DateTime? _endAt;
  Key? _selected;
  int _zoom = 1;
  bool _dragging = false;
  final _scroll = ScrollController();
  final _contentKey = GlobalKey();
  final _viewportKey = GlobalKey();

  // Grid range, frozen while dragging so the grid doesn't shift under the
  // finger.
  late DateTime _rangeStart;
  late DateTime _rangeEnd;

  // Move bookkeeping.
  Duration _grab = Duration.zero;
  DateTime? _lastSnap;

  double get _ppm => _zooms[_zoom];

  DateTime get _day =>
      DateTime(widget.eventDate.year, widget.eventDate.month, widget.eventDate.day);

  @override
  void initState() {
    super.initState();
    _items = [
      for (final e in widget.entries)
        _Item(
          title: e.title,
          start: placeOnDay(widget.eventDate, e.time),
          end: placeOnDay(widget.eventDate, e.end),
        ),
    ];
    for (final it in _items) {
      final s = it.start, e = it.end;
      if (s != null && e != null && !e.isAfter(s)) {
        it.end = e == s ? null : e.add(const Duration(days: 1));
      }
      if (s == null) it.end = null;
    }
    _showAt = placeOnDay(widget.eventDate, widget.showTime);
    _endAt = placeOnDay(widget.eventDate, widget.endTime);
    final anchor = _showAt ?? _firstStart;
    if (_endAt != null && anchor != null && !_endAt!.isAfter(anchor)) {
      _endAt = _endAt!.add(const Duration(days: 1));
    }
    _computeRange();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToFirst());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  DateTime? get _firstStart {
    DateTime? first;
    for (final it in _items) {
      final s = it.start;
      if (s != null && (first == null || s.isBefore(first))) first = s;
    }
    return first;
  }

  void _computeRange() {
    final points = <DateTime>[
      for (final it in _items) ...[
        if (it.start != null) it.start!,
        if (it.end != null) it.end!,
      ],
      if (_showAt != null) _showAt!,
      if (_endAt != null) _endAt!,
    ];
    if (points.isEmpty) {
      _rangeStart = _day.add(const Duration(hours: 14));
      _rangeEnd = _day.add(const Duration(hours: 24));
      return;
    }
    points.sort();
    final lo = points.first.subtract(const Duration(hours: 1));
    final hi = points.last.add(const Duration(hours: 2));
    var start = DateTime(lo.year, lo.month, lo.day, lo.hour);
    if (start.isBefore(_day)) start = _day;
    var end = DateTime(hi.year, hi.month, hi.day, hi.hour);
    final limit = _day.add(const Duration(hours: 30));
    if (end.isAfter(limit)) end = limit;
    if (end.difference(start) < const Duration(hours: 4)) {
      end = start.add(const Duration(hours: 4));
    }
    _rangeStart = start;
    _rangeEnd = end;
  }

  void _scrollToFirst() {
    final first = _firstStart ?? _showAt;
    if (first == null || !_scroll.hasClients) return;
    final y = _y(first) - 24;
    _scroll.jumpTo(y.clamp(0.0, _scroll.position.maxScrollExtent));
  }

  double _y(DateTime t) => t.difference(_rangeStart).inSeconds / 60 * _ppm;

  DateTime _timeAtGlobal(Offset global) {
    final box = _contentKey.currentContext!.findRenderObject()! as RenderBox;
    final local = box.globalToLocal(global);
    return _rangeStart.add(Duration(seconds: (local.dy / _ppm * 60).round()));
  }

  DateTime _clampToRange(DateTime t) {
    if (t.isBefore(_rangeStart)) return _rangeStart;
    final last = _day.add(const Duration(hours: 30));
    return t.isAfter(last) ? last : t;
  }

  /// Scrolls when the finger is near the top or bottom of the grid.
  void _autoScroll(Offset global) {
    final vp = _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (vp == null || !_scroll.hasClients) return;
    final dy = vp.globalToLocal(global).dy;
    const edge = 48.0, step = 14.0;
    final pos = _scroll.position;
    if (dy < edge && pos.pixels > 0) {
      _scroll.jumpTo(math.max(0, pos.pixels - step));
    } else if (dy > vp.size.height - edge && pos.pixels < pos.maxScrollExtent) {
      _scroll.jumpTo(math.min(pos.maxScrollExtent, pos.pixels + step));
    }
  }

  void _tick(DateTime t) {
    if (_lastSnap != t) {
      _lastSnap = t;
      HapticFeedback.selectionClick();
    }
  }

  /// The end the block is drawn to: its own, else the next later start,
  /// else the event end, else 30 minutes.
  DateTime _visualEnd(_Item it) {
    final s = it.start!;
    if (it.end != null) return it.end!;
    DateTime? next;
    for (final o in _items) {
      final os = o.start;
      if (os != null && os.isAfter(s) && (next == null || os.isBefore(next))) {
        next = os;
      }
    }
    if (next != null) return next;
    if (_endAt != null && _endAt!.isAfter(s)) return _endAt!;
    return s.add(const Duration(minutes: 30));
  }

  // ── Gestures ──────────────────────────────────────────────────────────────

  void _beginDrag() => setState(() => _dragging = true);

  void _endDrag() {
    setState(() {
      _dragging = false;
      _lastSnap = null;
      _computeRange();
    });
  }

  void _moveStart(_Item it, LongPressStartDetails d) {
    HapticFeedback.mediumImpact();
    _grab = _timeAtGlobal(d.globalPosition).difference(it.start!);
    setState(() => _selected = it.key);
    _beginDrag();
  }

  void _moveUpdate(_Item it, LongPressMoveUpdateDetails d) {
    _autoScroll(d.globalPosition);
    final length = it.end?.difference(it.start!);
    final t = _clampToRange(
        _roundTo(_timeAtGlobal(d.globalPosition).subtract(_grab), _snap));
    if (t == it.start) return;
    _tick(t);
    setState(() {
      it.start = t;
      if (length != null) it.end = t.add(length);
    });
  }

  void _resizeTop(_Item it, DragUpdateDetails d) {
    _autoScroll(d.globalPosition);
    final limit = _visualEnd(it).subtract(_snap);
    var t = _clampToRange(_roundTo(_timeAtGlobal(d.globalPosition), _snap));
    if (t.isAfter(limit)) t = limit;
    if (t == it.start) return;
    _tick(t);
    setState(() => it.start = t);
  }

  void _resizeBottom(_Item it, DragUpdateDetails d) {
    _autoScroll(d.globalPosition);
    final limit = it.start!.add(_snap);
    var t = _clampToRange(_roundTo(_timeAtGlobal(d.globalPosition), _snap));
    if (t.isBefore(limit)) t = limit;
    if (t == it.end) return;
    _tick(t);
    setState(() => it.end = t);
  }

  void _movePin(bool show, DragUpdateDetails d) {
    _autoScroll(d.globalPosition);
    final t = _clampToRange(_roundTo(_timeAtGlobal(d.globalPosition), _snap));
    if (t == (show ? _showAt : _endAt)) return;
    _tick(t);
    setState(() => show ? _showAt = t : _endAt = t);
  }

  Future<void> _createAt(Offset global) async {
    if (_selected != null) {
      setState(() => _selected = null);
      return;
    }
    final t = _clampToRange(
        _roundTo(_timeAtGlobal(global), const Duration(minutes: 15)));
    final it = _Item(title: '', start: t, end: t.add(const Duration(minutes: 30)));
    setState(() => _items.add(it));
    await _openSheet(it, isNew: true);
  }

  /// Adds an item at the next free spot, for the toolbar's add button.
  Future<void> _addAfterLast() async {
    DateTime? last;
    for (final it in _items) {
      if (it.start == null) continue;
      final e = _visualEnd(it);
      if (last == null || e.isAfter(last)) last = e;
    }
    final t = last ?? _showAt ?? _day.add(const Duration(hours: 19));
    final it = _Item(title: '', start: t, end: t.add(const Duration(minutes: 30)));
    setState(() {
      _items.add(it);
      _computeRange();
    });
    await _openSheet(it, isNew: true);
  }

  Future<void> _openSheet(_Item it, {bool isNew = false}) async {
    final draft = it.copy();
    final action = await showCupertinoModalPopup<_SheetAction>(
      context: context,
      builder: (_) => _ItemSheet(
        item: draft,
        isNew: isNew,
        defaultStart: _showAt ?? _day.add(const Duration(hours: 19)),
        nextStartAfter: (s) {
          DateTime? next;
          for (final o in _items) {
            final os = o.start;
            if (!identical(o, it) &&
                os != null &&
                os.isAfter(s) &&
                (next == null || os.isBefore(next))) {
              next = os;
            }
          }
          return next;
        },
      ),
    );
    if (!mounted) return;
    setState(() {
      if (action == _SheetAction.delete ||
          (isNew && (action == null || draft.title.trim().isEmpty))) {
        _items.remove(it);
        if (_selected == it.key) _selected = null;
      } else if (action == _SheetAction.done && draft.title.trim().isNotEmpty) {
        it
          ..title = draft.title.trim()
          ..start = draft.start
          ..end = draft.end;
      }
      _computeRange();
    });
  }

  TimelineEditResult _result() {
    final sorted = [..._items]..sort((a, b) {
        final as = a.start, bs = b.start;
        if (as == null && bs == null) return 0;
        if (as == null) return 1;
        if (bs == null) return -1;
        return as.compareTo(bs);
      });
    return TimelineEditResult(
      entries: [
        for (final it in sorted)
          EventTimelineEntry(
            title: it.title,
            time: it.start == null ? null : _stored.format(it.start!),
            end: it.end == null ? null : _stored.format(it.end!),
          ),
      ],
      showTime: _showAt == null ? null : _hhmm.format(_showAt!),
      endTime: _endAt == null ? null : _hhmm.format(_endAt!),
    );
  }

  // ── Layout ────────────────────────────────────────────────────────────────

  /// Column index and column count per timed item, so overlapping items
  /// sit side by side.
  Map<Key, (int, int)> _columns(List<_Item> timed) {
    final out = <Key, (int, int)>{};
    final sorted = [...timed]..sort((a, b) => a.start!.compareTo(b.start!));
    var cluster = <_Item>[];
    var colEnds = <DateTime>[];
    DateTime? clusterEnd;

    void flush() {
      for (final it in cluster) {
        out[it.key] = (out[it.key]!.$1, colEnds.length);
      }
      cluster = [];
      colEnds = [];
      clusterEnd = null;
    }

    for (final it in sorted) {
      final s = it.start!;
      final e = _visualEnd(it);
      if (clusterEnd != null && !s.isBefore(clusterEnd!)) flush();
      var col = colEnds.indexWhere((end) => !end.isAfter(s));
      if (col == -1) {
        col = colEnds.length;
        colEnds.add(e);
      } else {
        colEnds[col] = e;
      }
      out[it.key] = (col, 0);
      cluster.add(it);
      if (clusterEnd == null || e.isAfter(clusterEnd!)) clusterEnd = e;
    }
    flush();
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final untimed = [for (final it in _items) if (it.start == null) it];
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        middle: const Text('Timeline'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(_result()),
          child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _toolbar(context),
            if (untimed.isNotEmpty) _untimedStrip(context, untimed),
            Expanded(
              child: LayoutBuilder(
                key: _viewportKey,
                builder: (context, c) => SingleChildScrollView(
                  controller: _scroll,
                  physics: _dragging
                      ? const NeverScrollableScrollPhysics()
                      : const ClampingScrollPhysics(),
                  child: _grid(context, c.maxWidth),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              DateFormat('EEE, MMM d').format(widget.eventDate),
              style: TextStyle(fontSize: 15, color: context.secondaryText),
            ),
          ),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: _zoom > 0 ? () => setState(() => _zoom--) : null,
            child: const Icon(CupertinoIcons.zoom_out, semanticLabel: 'Zoom out'),
          ),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed:
                _zoom < _zooms.length - 1 ? () => setState(() => _zoom++) : null,
            child: const Icon(CupertinoIcons.zoom_in, semanticLabel: 'Zoom in'),
          ),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: _addAfterLast,
            child: const Icon(CupertinoIcons.add, semanticLabel: 'Add item'),
          ),
        ],
      ),
    );
  }

  Widget _untimedStrip(BuildContext context, List<_Item> untimed) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('No time yet:',
              style: TextStyle(fontSize: 13, color: context.secondaryText)),
          for (final it in untimed)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 32),
              color: CupertinoColors.tertiarySystemFill.resolveFrom(context),
              borderRadius: BorderRadius.circular(16),
              onPressed: () => _openSheet(it),
              child: Text(it.title,
                  style: TextStyle(fontSize: 13, color: context.primaryText)),
            ),
        ],
      ),
    );
  }

  Widget _grid(BuildContext context, double width) {
    final height = _y(_rangeEnd) + 24;
    final separator = CupertinoColors.separator.resolveFrom(context);
    final timed = [for (final it in _items) if (it.start != null) it];
    final cols = _columns(timed);
    final laneLeft = _gutter + 4;
    final laneWidth = width - laneLeft - 8;

    final hours = <DateTime>[];
    for (var h = _rangeStart;
        !h.isAfter(_rangeEnd);
        h = h.add(const Duration(hours: 1))) {
      hours.add(h);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) => _createAt(d.globalPosition),
      child: SizedBox(
        key: _contentKey,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final h in hours) ...[
              Positioned(
                left: laneLeft - 4,
                right: 0,
                top: _y(h),
                child: Container(height: 0.5, color: separator),
              ),
              Positioned(
                left: 0,
                width: _gutter - 6,
                top: _y(h) - 7,
                child: Text(
                  DateFormat('h a').format(h),
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 11, color: context.secondaryText),
                ),
              ),
            ],
            for (final it in timed)
              _block(context, it, cols[it.key]!, laneLeft, laneWidth),
            if (_showAt != null)
              _pin(context, show: true, at: _showAt!, width: width),
            if (_endAt != null)
              _pin(context, show: false, at: _endAt!, width: width),
            for (final it in timed)
              if (it.key == _selected) ..._handles(it, cols[it.key]!, laneLeft, laneWidth),
          ],
        ),
      ),
    );
  }

  Widget _block(BuildContext context, _Item it, (int, int) col, double laneLeft,
      double laneWidth) {
    final s = it.start!;
    final e = _visualEnd(it);
    final top = _y(s);
    final h = math.max(_minBlock, _y(e) - top - 2);
    final w = laneWidth / col.$2;
    final kind = spanKindOf(it.title);
    final tint = kindColor(kind).resolveFrom(context);
    final selected = it.key == _selected;
    final range = it.end != null ? spanRange(s, it.end) : _clock.format(s);
    final roomy = h >= 38;

    return Positioned(
      key: it.key,
      left: laneLeft + w * col.$1,
      width: w - 2,
      top: top + 1,
      height: h,
      child: Semantics(
        button: true,
        label: '${it.title.isEmpty ? 'New item' : it.title}, $range',
        hint: 'Tap to edit, long-press and drag to move',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openSheet(it),
          onLongPressStart: (d) => _moveStart(it, d),
          onLongPressMoveUpdate: (d) => _moveUpdate(it, d),
          onLongPressEnd: (_) => _endDrag(),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 6, vertical: roomy ? 4 : 0),
            decoration: BoxDecoration(
              color: kind == SpanKind.pause ? null : tint.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(6),
              border: selected
                  ? Border.all(color: context.primaryText, width: 2)
                  : kind == SpanKind.pause
                      ? Border.all(color: tint)
                      : null,
            ),
            child: roomy
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(it.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                      Text(range,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11, color: context.secondaryText)),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(
                        child: Text(it.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w600)),
                      ),
                      Text(_clock.format(s),
                          style: TextStyle(
                              fontSize: 10, color: context.secondaryText)),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  List<Widget> _handles(
      _Item it, (int, int) col, double laneLeft, double laneWidth) {
    final w = laneWidth / col.$2;
    final left = laneLeft + w * col.$1;
    final top = _y(it.start!);
    final bottom = math.max(top + _minBlock, _y(_visualEnd(it)) - 1);
    Widget handle(String label, double y, double x,
            void Function(DragUpdateDetails) onUpdate) =>
        Positioned(
          left: x - 22,
          top: y - 22,
          width: 44,
          height: 44,
          child: Semantics(
            label: label,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) => _beginDrag(),
              onVerticalDragUpdate: onUpdate,
              onVerticalDragEnd: (_) => _endDrag(),
              child: Center(
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: CupertinoColors.white,
                    border: Border.all(
                        color: CupertinoColors.activeBlue.resolveFrom(context),
                        width: 2),
                  ),
                ),
              ),
            ),
          ),
        );
    return [
      handle('Drag to change start', top + 1, left + 22,
          (d) => _resizeTop(it, d)),
      handle('Drag to change end', bottom, left + w - 24,
          (d) => _resizeBottom(it, d)),
    ];
  }

  Widget _pin(BuildContext context,
      {required bool show, required DateTime at, required double width}) {
    final color = show
        ? CupertinoColors.activeBlue.resolveFrom(context)
        : CupertinoColors.systemOrange.resolveFrom(context);
    final y = _y(at);
    final label = '${show ? 'SHOW' : 'END'} ${DateFormat('h:mm').format(at)}';
    return Positioned(
      left: _gutter,
      right: 0,
      top: y - 22,
      height: 44,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 21,
            child: IgnorePointer(child: Container(height: 2, color: color)),
          ),
          Positioned(
            right: 4,
            top: 0,
            bottom: 0,
            child: Semantics(
              label: '${show ? 'Show time' : 'End time'} ${_clock.format(at)}, drag to change',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: (_) => _beginDrag(),
                onVerticalDragUpdate: (d) => _movePin(show, d),
                onVerticalDragEnd: (_) => _endDrag(),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: show ? CupertinoColors.white : CupertinoColors.black,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _SheetAction { done, delete }

/// Title, start and end with ±5 minute nudges, length presets and a "run
/// until next item" switch. Edits [item] in place; the caller applies it
/// on Done.
class _ItemSheet extends StatefulWidget {
  const _ItemSheet({
    required this.item,
    required this.isNew,
    required this.defaultStart,
    required this.nextStartAfter,
  });
  final _Item item;
  final bool isNew;
  final DateTime defaultStart;
  final DateTime? Function(DateTime start) nextStartAfter;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late final TextEditingController _title =
      TextEditingController(text: widget.item.title);

  _Item get it => widget.item;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _nudgeStart(int minutes) {
    setState(() {
      final s = it.start;
      if (s == null) {
        it.start = widget.defaultStart;
        return;
      }
      final length = it.end?.difference(s);
      it.start = s.add(Duration(minutes: minutes));
      if (length != null) it.end = it.start!.add(length);
    });
  }

  void _nudgeEnd(int minutes) {
    final s = it.start;
    if (s == null) return;
    setState(() {
      final e = (it.end ?? s.add(const Duration(minutes: 30)))
          .add(Duration(minutes: minutes));
      if (e.isAfter(s)) it.end = e;
    });
  }

  void _setLength(int minutes) {
    final s = it.start;
    if (s == null) return;
    setState(() => it.end = s.add(Duration(minutes: minutes)));
  }

  @override
  Widget build(BuildContext context) {
    final s = it.start;
    final untilNext = it.end == null;
    final next = s == null ? null : widget.nextStartAfter(s);
    final length = (s != null && it.end != null) ? it.end!.difference(s) : null;
    final fill = CupertinoColors.tertiarySystemFill.resolveFrom(context);
    final accent = CupertinoColors.activeBlue.resolveFrom(context);

    Widget stepper(String label, String value, String what,
            VoidCallback? minus, VoidCallback? plus) =>
        Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 17))),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: minus,
              child: Icon(CupertinoIcons.minus,
                  semanticLabel: '$what 5 minutes earlier'),
            ),
            SizedBox(
              width: 84,
              child: Text(value,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 17,
                      fontFeatures: [FontFeature.tabularFigures()])),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: plus,
              child: Icon(CupertinoIcons.plus,
                  semanticLabel: '$what 5 minutes later'),
            ),
          ],
        );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: CupertinoColors.systemBackground.resolveFrom(context),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => Navigator.pop(context,
                          widget.isNew ? null : _SheetAction.delete),
                      child: Text(
                        widget.isNew ? 'Cancel' : 'Delete',
                        style: TextStyle(
                          color: CupertinoColors.destructiveRed.resolveFrom(context),
                        ),
                      ),
                    ),
                    const Spacer(),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () {
                        it.title = _title.text;
                        if (it.title.trim().isEmpty) return;
                        Navigator.pop(context, _SheetAction.done);
                      },
                      child: Text(widget.isNew ? 'Add' : 'Done',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                CupertinoTextField(
                  controller: _title,
                  autofocus: widget.isNew,
                  placeholder: 'Title (e.g. Set 1)',
                  textCapitalization: TextCapitalization.sentences,
                  padding: const EdgeInsets.all(12),
                  onChanged: (v) => it.title = v,
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.only(left: 12),
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    children: [
                      stepper(
                        'Starts',
                        s == null ? 'Not set' : _clock.format(s),
                        'Start',
                        s == null ? null : () => _nudgeStart(-5),
                        () => _nudgeStart(5),
                      ),
                      stepper(
                        'Ends',
                        s == null
                            ? '—'
                            : it.end != null
                                ? _clock.format(it.end!)
                                : next != null
                                    ? _clock.format(next)
                                    : '—',
                        'End',
                        s == null ? null : () => _nudgeEnd(-5),
                        s == null ? null : () => _nudgeEnd(5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text('Length',
                    style: TextStyle(fontSize: 13, color: context.secondaryText)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (final m in const [15, 30, 45, 60, 90]) ...[
                      if (m != 15) const SizedBox(width: 6),
                      Expanded(
                        child: CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 40),
                          color: length?.inMinutes == m ? accent : fill,
                          onPressed: s == null ? null : () => _setLength(m),
                          child: Text(
                            m < 60 ? '${m}m' : (m == 60 ? '1h' : '90m'),
                            style: TextStyle(
                              fontSize: 14,
                              color: length?.inMinutes == m
                                  ? CupertinoColors.white
                                  : context.primaryText,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Run until next item',
                                style: TextStyle(fontSize: 17)),
                            Text('No fixed end',
                                style: TextStyle(
                                    fontSize: 12, color: context.secondaryText)),
                          ],
                        ),
                      ),
                      CupertinoSwitch(
                        value: untilNext,
                        onChanged: s == null
                            ? null
                            : (on) => setState(() => it.end = on
                                ? null
                                : (next ?? s.add(const Duration(minutes: 30)))),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
