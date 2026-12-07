import 'package:flutter/cupertino.dart';

import '../../data/models/booking_contact.dart';

/// Bottom sheet that asks who signs before downloading a draft contract, so
/// the PDF carries their signature blocks as the sent contract would.
///
/// Signers are returned in the order they were picked (signer1, signer2, ...).
/// The first contact starts selected, matching the server's default. Returns
/// null on cancel.
Future<List<int>?> showContractDownloadSignersSheet(
  BuildContext context, {
  required List<BookingContact> contacts,
}) async {
  if (contacts.isEmpty) return null;

  return showCupertinoModalPopup<List<int>>(
    context: context,
    builder: (_) => _ContractDownloadSignersSheet(contacts: contacts),
  );
}

class _ContractDownloadSignersSheet extends StatefulWidget {
  const _ContractDownloadSignersSheet({required this.contacts});

  final List<BookingContact> contacts;

  @override
  State<_ContractDownloadSignersSheet> createState() =>
      _ContractDownloadSignersSheetState();
}

class _ContractDownloadSignersSheetState
    extends State<_ContractDownloadSignersSheet> {
  late final List<int> _selected = [widget.contacts.first.id];

  void _toggle(int id) {
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final textStyle = CupertinoTheme.of(context).textTheme.textStyle;
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    final accent = CupertinoTheme.of(context).primaryColor;
    final canDownload = _selected.isNotEmpty;

    return Container(
      color: CupertinoColors.systemBackground.resolveFrom(context),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Row(
                children: [
                  CupertinoButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const Expanded(
                    child: Text(
                      'Who Signs?',
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  CupertinoButton(
                    onPressed: canDownload
                        ? () => Navigator.pop(context, List.of(_selected))
                        : null,
                    child: const Text(
                      'Download',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                canDownload
                    ? 'The PDF gets a signature block for each signer.'
                    : 'Choose at least one signer.',
                style: textStyle.copyWith(fontSize: 13, color: secondary),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  for (final c in widget.contacts)
                    _SignerRow(
                      contact: c,
                      order: _selected.indexOf(c.id),
                      accent: accent,
                      onTap: () => _toggle(c.id),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignerRow extends StatelessWidget {
  const _SignerRow({
    required this.contact,
    required this.order,
    required this.accent,
    required this.onTap,
  });

  final BookingContact contact;

  /// Position among the chosen signers, or -1 when not chosen.
  final int order;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textStyle = CupertinoTheme.of(context).textTheme.textStyle;
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    final selected = order >= 0;
    final email = (contact.email ?? '').trim();

    // CupertinoButton (not a bare GestureDetector) so keyboard users on
    // desktop/web can focus and toggle each row.
    return Semantics(
      selected: selected,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        onPressed: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      contact.name,
                      style: textStyle.copyWith(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (email.isNotEmpty)
                      Text(
                        email,
                        style:
                            textStyle.copyWith(fontSize: 13, color: secondary),
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 28,
                height: 28,
                child: selected
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            '${order + 1}',
                            style: const TextStyle(
                              color: CupertinoColors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      )
                    : Icon(CupertinoIcons.circle, color: secondary, size: 28),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
