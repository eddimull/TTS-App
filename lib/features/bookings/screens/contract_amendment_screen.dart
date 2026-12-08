import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../events/data/models/event_summary.dart';
import '../data/bookings_repository.dart';
import '../data/models/booking_detail.dart';
import '../data/models/contract_amendment.dart';
import '../providers/contract_amendments_provider.dart';
import '../widgets/contract/contract_send_sheet.dart';

/// Draw up an amendment to a signed contract: new performance times, a new
/// price and/or extra terms. The client signs only the amendment; the
/// booking updates once they have.
///
/// Pops `true` once the amendment has been sent.
class ContractAmendmentScreen extends ConsumerStatefulWidget {
  const ContractAmendmentScreen({super.key, required this.booking});

  final BookingDetail booking;

  @override
  ConsumerState<ContractAmendmentScreen> createState() =>
      _ContractAmendmentScreenState();
}

class _ContractAmendmentScreenState
    extends ConsumerState<ContractAmendmentScreen> {
  late final List<EventSummary> _events;
  final Map<int, String?> _startTimes = {};
  final Map<int, String?> _endTimes = {};
  late final TextEditingController _price;
  final TextEditingController _note = TextEditingController();
  bool _sending = false;

  double get _currentPrice => double.tryParse(widget.booking.price ?? '') ?? 0;

  @override
  void initState() {
    super.initState();
    _events = widget.booking.events.where((e) => e.id != null).toList();
    for (final e in _events) {
      _startTimes[e.id!] = e.startTime;
      _endTimes[e.id!] = e.endTime;
    }
    _price = TextEditingController(text: _currentPrice.toStringAsFixed(2));
    _price.addListener(_rebuild);
    _note.addListener(_rebuild);
  }

  void _rebuild() => setState(() {});

  @override
  void dispose() {
    _price.dispose();
    _note.dispose();
    super.dispose();
  }

  /// The entered total, or null when it isn't a valid dollar amount
  /// (e.g. "-500", "5..500"). Commas and a leading "$" are allowed.
  double? get _enteredPrice {
    final text = _price.text.trim().replaceAll(',', '').replaceFirst(r'$', '');
    if (!RegExp(r'^\d+(\.\d{0,2})?$').hasMatch(text)) return null;
    return double.parse(text);
  }

  bool get _priceInvalid => _enteredPrice == null;

  /// The new total when it differs from the current one; null when unchanged
  /// or invalid (an invalid total also blocks sending).
  double? get _newPrice {
    final entered = _enteredPrice;
    if (entered == null) return null;
    return (entered * 100).round() == (_currentPrice * 100).round()
        ? null
        : entered;
  }

  List<AmendmentEventChange> get _eventChanges => [
        for (final e in _events)
          if (_startTimes[e.id!] != e.startTime ||
              _endTimes[e.id!] != e.endTime)
            AmendmentEventChange(
              eventId: e.id!,
              startTime:
                  _startTimes[e.id!] != e.startTime ? _startTimes[e.id!] : null,
              endTime: _endTimes[e.id!] != e.endTime ? _endTimes[e.id!] : null,
            ),
      ];

  List<String> get _summary {
    final lines = <String>[];
    for (final e in _events) {
      final parts = <String>[];
      if (_startTimes[e.id!] != e.startTime) {
        parts.add(
            'start ${formatTime12(e.startTime)} → ${formatTime12(_startTimes[e.id!])}');
      }
      if (_endTimes[e.id!] != e.endTime) {
        parts.add(
            'end ${formatTime12(e.endTime)} → ${formatTime12(_endTimes[e.id!])}');
      }
      if (parts.isNotEmpty) lines.add('${_eventLabel(e)}: ${parts.join(', ')}');
    }
    final price = _newPrice;
    if (price != null) {
      lines.add('Price: ${formatMoney(_currentPrice)} → ${formatMoney(price)}');
    }
    if (_note.text.trim().isNotEmpty) lines.add('Additional terms');
    return lines;
  }

  String _eventLabel(EventSummary e) {
    final date = DateTime.tryParse(e.date);
    final dateText =
        date == null ? e.date : '${date.month}/${date.day}/${date.year}';
    return _events.length > 1 && e.title.isNotEmpty
        ? '$dateText – ${e.title}'
        : dateText;
  }

  Future<void> _pickTime(int eventId, {required bool start}) async {
    final current = start ? _startTimes[eventId] : _endTimes[eventId];
    final parts = (current ?? (start ? '19:00' : '23:00')).split(':');
    var selected = DateTime(2000, 1, 1, int.tryParse(parts[0]) ?? 19,
        int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0);

    final picked = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (ctx) => Container(
        height: 300,
        color: CupertinoColors.systemBackground.resolveFrom(ctx),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  CupertinoButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                  CupertinoButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Done',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
              Expanded(
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.time,
                  initialDateTime: selected,
                  onDateTimeChanged: (dt) => selected = dt,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != true || !mounted) return;

    final hhmm =
        '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}';
    setState(() {
      if (start) {
        _startTimes[eventId] = hhmm;
      } else {
        _endTimes[eventId] = hhmm;
      }
    });
  }

  Future<void> _send() async {
    final recipients = await showContractSendSheet(
      context,
      contacts: widget.booking.contacts,
      title: 'Send Amendment',
      subtitle: 'Signers sign the amendment; CCs only receive a copy.',
    );
    if (recipients == null || !mounted) return;

    final bandId = widget.booking.band!.id;
    setState(() => _sending = true);
    try {
      await ref.read(bookingsRepositoryProvider).sendContractAmendment(
            bandId,
            widget.booking.id,
            price: _newPrice,
            events: _eventChanges,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            signerIds: recipients.signerIds,
            ccIds: recipients.ccIds,
          );
      ref.invalidate(contractAmendmentsProvider(
          (bandId: bandId, bookingId: widget.booking.id)));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      await showCupertinoDialog<void>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('Amendment not sent'),
          content: Text(apiErrorMessage(
              e, 'The amendment couldn\'t be sent. Please try again.')),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final canSend = summary.isNotEmpty &&
        !_priceInvalid &&
        widget.booking.contacts.isNotEmpty &&
        !_sending;
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);

    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Amend Contract'),
        trailing: CupertinoButton(
          key: const Key('amendment-next'),
          padding: EdgeInsets.zero,
          onPressed: canSend ? _send : null,
          child: _sending
              ? const CupertinoActivityIndicator()
              : const Text('Next',
                  style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'The signed contract stays as it is. The client signs a short '
              'amendment with just these changes, and the booking updates '
              'once every signer has signed it.',
              style: TextStyle(fontSize: 14, color: secondary),
            ),
            if (_events.isNotEmpty) ...[
              const _SectionHeader('Performance times'),
              for (final e in _events)
                _EventTimesRow(
                  label: _eventLabel(e),
                  start: _startTimes[e.id!],
                  end: _endTimes[e.id!],
                  startChanged: _startTimes[e.id!] != e.startTime,
                  endChanged: _endTimes[e.id!] != e.endTime,
                  onPickStart: () => _pickTime(e.id!, start: true),
                  onPickEnd: () => _pickTime(e.id!, start: false),
                ),
            ],
            const _SectionHeader('Total price'),
            CupertinoTextField(
              key: const Key('amendment-price'),
              controller: _price,
              prefix: const Padding(
                padding: EdgeInsets.only(left: 10),
                child: Text('\$'),
              ),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _priceInvalid
                  ? Text(
                      'Enter a total in dollars, e.g. 5500 or 5500.00.',
                      key: const Key('amendment-price-error'),
                      style: TextStyle(
                          fontSize: 13,
                          color:
                              CupertinoColors.systemRed.resolveFrom(context)),
                    )
                  : Text(
                      'Currently ${formatMoney(_currentPrice)}. The deposit '
                      'already agreed stays the same.',
                      style: TextStyle(fontSize: 13, color: secondary),
                    ),
            ),
            const _SectionHeader('Additional terms (optional)'),
            CupertinoTextField(
              key: const Key('amendment-note'),
              controller: _note,
              minLines: 3,
              maxLines: 6,
              maxLength: 5000,
              placeholder:
                  'e.g. Band will perform an additional 30-minute set.',
            ),
            const _SectionHeader('Changes in this amendment'),
            if (summary.isEmpty)
              Text('Nothing yet. Change a time or the price, or add terms.',
                  style: TextStyle(color: secondary))
            else
              for (final line in summary)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('• $line'),
                ),
            if (widget.booking.contacts.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'Add a contact to this booking so someone can sign the amendment.',
                  style: TextStyle(
                      color: CupertinoColors.systemRed.resolveFrom(context)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Text(text,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      );
}

class _EventTimesRow extends StatelessWidget {
  const _EventTimesRow({
    required this.label,
    required this.start,
    required this.end,
    required this.startChanged,
    required this.endChanged,
    required this.onPickStart,
    required this.onPickEnd,
  });

  final String label;
  final String? start;
  final String? end;
  final bool startChanged;
  final bool endChanged;
  final VoidCallback onPickStart;
  final VoidCallback onPickEnd;

  @override
  Widget build(BuildContext context) {
    final accent = CupertinoTheme.of(context).primaryColor;
    Widget timeButton(
            String caption, String? value, bool changed, VoidCallback onTap) =>
        Expanded(
          child: CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 8),
            color: CupertinoColors.tertiarySystemFill.resolveFrom(context),
            onPressed: onTap,
            child: Column(
              children: [
                Text(caption,
                    style: TextStyle(
                        fontSize: 12,
                        color: CupertinoColors.secondaryLabel
                            .resolveFrom(context))),
                Text(
                  formatTime12(value),
                  style: TextStyle(
                    fontWeight: changed ? FontWeight.w700 : FontWeight.w400,
                    color: changed
                        ? accent
                        : CupertinoColors.label.resolveFrom(context),
                  ),
                ),
              ],
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          const SizedBox(height: 6),
          Row(
            children: [
              timeButton('Start', start, startChanged, onPickStart),
              const SizedBox(width: 8),
              timeButton('End', end, endChanged, onPickEnd),
            ],
          ),
        ],
      ),
    );
  }
}

/// "23:30" → "11:30 PM"; null → "TBD".
String formatTime12(String? hhmm) {
  if (hhmm == null || hhmm.isEmpty) return 'TBD';
  final parts = hhmm.split(':');
  final h = int.tryParse(parts[0]) ?? 0;
  final m = parts.length > 1 ? parts[1].padLeft(2, '0').substring(0, 2) : '00';
  final suffix = h >= 12 ? 'PM' : 'AM';
  return '${(h + 11) % 12 + 1}:$m $suffix';
}

/// 5500 → "$5,500.00".
String formatMoney(double value) {
  final fixed = value.toStringAsFixed(2);
  final whole = fixed.split('.')[0];
  final cents = fixed.split('.')[1];
  final grouped =
      whole.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  return '\$$grouped.$cents';
}

/// The API's `message` for a failed request, or [fallback].
String apiErrorMessage(Object e, String fallback) {
  if (e is DioException) {
    final data = e.response?.data;
    if (data is Map) {
      final message = data['message'];
      if (message is String && message.isNotEmpty) return message;
    }
  }
  return fallback;
}
