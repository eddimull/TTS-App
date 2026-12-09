import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../shared/cache/cache_invalidator.dart';
import '../../data/bookings_repository.dart';
import '../../data/models/booking_detail.dart';
import '../../data/models/contract_amendment.dart';
import '../../providers/contract_amendments_provider.dart';
import '../../screens/contract_amendment_screen.dart';

/// Whether [booking]'s contract is signed, which is when amendments apply.
bool canAmendSignedContract(BookingDetail booking) =>
    booking.status == 'confirmed' && booking.contract?.status == 'completed';

/// Amendments to a signed contract: what has been sent, its status, and a
/// button to draw up a new one.
class ContractAmendmentsSection extends ConsumerStatefulWidget {
  const ContractAmendmentsSection({super.key, required this.booking});

  final BookingDetail booking;

  @override
  ConsumerState<ContractAmendmentsSection> createState() =>
      _ContractAmendmentsSectionState();
}

class _ContractAmendmentsSectionState
    extends ConsumerState<ContractAmendmentsSection> {
  int? _busyId;

  ContractAmendmentsKey get _key =>
      (bandId: widget.booking.band!.id, bookingId: widget.booking.id);

  Future<void> _newAmendment() async {
    final sent = await Navigator.of(context).push<bool>(
      CupertinoPageRoute(
        builder: (_) => ContractAmendmentScreen(booking: widget.booking),
      ),
    );
    if (sent == true) ref.invalidate(contractAmendmentsProvider(_key));
  }

  Future<void> _view(ContractAmendment a) async {
    setState(() => _busyId = a.id);
    try {
      final url = await ref
          .read(bookingsRepositoryProvider)
          .fetchContractAmendmentViewUrl(_key.bandId, _key.bookingId, a.id);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) {
        _error('Could not open PDF',
            apiErrorMessage(e, 'Please try again in a moment.'));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _cancel(ContractAmendment a) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('Cancel ${a.title}?'),
        content: const Text('The client will no longer be able to sign it.'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel Amendment'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyId = a.id);
    try {
      await ref
          .read(bookingsRepositoryProvider)
          .cancelContractAmendment(_key.bandId, _key.bookingId, a.id);
      ref.invalidate(contractAmendmentsProvider(_key));
      ref.read(cacheInvalidatorProvider).onBookingDetailChanged(
          bandId: _key.bandId, bookingId: _key.bookingId);
    } catch (e) {
      if (mounted) {
        _error(
            'Cancel failed',
            apiErrorMessage(
                e, 'Could not cancel the amendment. Please try again.'));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  void _error(String title, String message) {
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(contractAmendmentsProvider(_key));
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    final amendments = async.value ?? const <ContractAmendment>[];
    final hasOpen = amendments.any((a) => a.isOpen);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: double.infinity,
          child: CupertinoButton.filled(
            key: const Key('new-amendment'),
            onPressed: async.isLoading || hasOpen ? null : _newAmendment,
            child: const Text('New Amendment'),
          ),
        ),
        const SizedBox(height: 8),
        if (hasOpen)
          Text(
            'An amendment is out for signature. Cancel it to send a different one.',
            style: TextStyle(fontSize: 13, color: secondary),
          ),
        if (async.hasError && amendments.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('Could not load amendments.',
                style: TextStyle(color: secondary)),
          )
        else if (async.isLoading && amendments.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: CupertinoActivityIndicator(),
          )
        else if (amendments.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Need to change the time or price after the client signed? '
              'Send an amendment: the client signs just the changes, and the '
              'booking updates once they have.',
              style: TextStyle(fontSize: 14, color: secondary),
            ),
          )
        else
          for (final a in amendments.reversed)
            _AmendmentTile(
              amendment: a,
              busy: _busyId == a.id,
              onView: a.hasPdf ? () => _view(a) : null,
              onCancel: a.isOpen ? () => _cancel(a) : null,
            ),
      ],
    );
  }
}

class _AmendmentTile extends StatelessWidget {
  const _AmendmentTile({
    required this.amendment,
    required this.busy,
    this.onView,
    this.onCancel,
  });

  final ContractAmendment amendment;
  final bool busy;
  final VoidCallback? onView;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    final statusColor = switch (amendment.status) {
      'completed' => CupertinoColors.systemGreen,
      'sent' => CupertinoColors.systemBlue,
      _ => CupertinoColors.systemGrey,
    }
        .resolveFrom(context);

    return Container(
      key: Key('amendment-${amendment.id}'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CupertinoColors.secondarySystemGroupedBackground
            .resolveFrom(context),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(amendment.title,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              Text(amendment.statusLabel,
                  style: TextStyle(fontSize: 13, color: statusColor)),
            ],
          ),
          const SizedBox(height: 6),
          for (final line in amendment.summary)
            Text('• $line', style: const TextStyle(fontSize: 14)),
          if ((amendment.note ?? '').isNotEmpty)
            Text('• Additional terms: ${amendment.note}',
                style: const TextStyle(fontSize: 14)),
          if (onView != null || onCancel != null)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (busy)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: CupertinoActivityIndicator(),
                  ),
                if (onView != null)
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    onPressed: busy ? null : onView,
                    child: const Text('View PDF'),
                  ),
                if (onCancel != null)
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    onPressed: busy ? null : onCancel,
                    child: Text('Cancel',
                        style: TextStyle(
                            color: CupertinoColors.systemRed
                                .resolveFrom(context))),
                  ),
              ],
            )
          else
            const SizedBox.shrink(),
          if (amendment.signedAt != null)
            Text(
              'Signed ${amendment.signedAt!.toLocal().month}/${amendment.signedAt!.toLocal().day}/${amendment.signedAt!.toLocal().year}',
              style: TextStyle(fontSize: 12, color: secondary),
            ),
        ],
      ),
    );
  }
}
