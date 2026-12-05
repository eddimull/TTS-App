import 'package:clock/clock.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:tts_bandmate/core/theme/context_colors.dart';
import 'package:tts_bandmate/shared/providers/selected_band_provider.dart';
import 'package:tts_bandmate/shared/widgets/error_view.dart';

import '../data/finances_repository.dart';
import '../data/models/finance_report.dart';
import '../payout_editor/providers/payout_flow_provider.dart'
    show isSelectedBandOwnerProvider;
import '../providers/finances_provider.dart';
import '../services/report_export.dart';

final _cents = NumberFormat.currency(symbol: r'$');
String _money(double v) => _cents.format(v);

/// "Mar 3, 2026".
String _date(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso);
  return d == null ? (iso ?? '') : DateFormat('MMM d, yyyy').format(d);
}

/// Owner-only year-end reports for taxes: payroll, deposits and every payment
/// received, each previewed here and exported as CSV.
class TaxReportsScreen extends ConsumerStatefulWidget {
  const TaxReportsScreen({super.key, this.exportFile = exportReportFile});

  final ExportReportFile exportFile;

  @override
  ConsumerState<TaxReportsScreen> createState() => _TaxReportsScreenState();
}

class _TaxReportsScreenState extends ConsumerState<TaxReportsScreen> {
  // Through April you're most likely filing for the year just ended.
  int _year = clock.now().month <= 4 ? clock.now().year - 1 : clock.now().year;
  FinanceReportKind _kind = FinanceReportKind.payroll;
  bool _exporting = false;

  static const _minYear = 2000;
  int get _maxYear => clock.now().year;

  @override
  Widget build(BuildContext context) {
    final bandId = ref.watch(selectedBandProvider).value;
    final isOwner = ref.watch(isSelectedBandOwnerProvider);

    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.systemGroupedBackground,
      navigationBar: const CupertinoNavigationBar(middle: Text('Tax Reports')),
      child: SafeArea(
        child: bandId == null
            ? const ErrorView(message: 'No band selected.')
            : !isOwner
                ? const ErrorView(
                    message: 'Only band owners can run tax reports.')
                : _body(bandId),
      ),
    );
  }

  Widget _body(int bandId) {
    final params = FinancesParams(bandId: bandId, year: _year);

    return CustomScrollView(
      slivers: [
        CupertinoSliverRefreshControl(
          onRefresh: () => _refresh(params),
        ),
        SliverToBoxAdapter(child: _yearStepper()),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: CupertinoSlidingSegmentedControl<FinanceReportKind>(
              groupValue: _kind,
              onValueChanged: (k) => setState(() => _kind = k ?? _kind),
              children: {
                for (final k in FinanceReportKind.values)
                  k: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(k.label),
                  ),
              },
            ),
          ),
        ),
        SliverToBoxAdapter(child: _exportButton(bandId)),
        ...switch (_kind) {
          FinanceReportKind.payroll => _async(
              ref.watch(payrollReportProvider(params)), params,
              (r) => _payroll(r, bandId)),
          FinanceReportKind.deposits => _async(
              ref.watch(depositsReportProvider(params)), params, _deposits),
          FinanceReportKind.payments => _async(
              ref.watch(paymentsReportProvider(params)), params, _payments),
        },
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ],
    );
  }

  void _invalidate(FinancesParams params) {
    switch (_kind) {
      case FinanceReportKind.payroll:
        ref.invalidate(payrollReportProvider(params));
      case FinanceReportKind.deposits:
        ref.invalidate(depositsReportProvider(params));
      case FinanceReportKind.payments:
        ref.invalidate(paymentsReportProvider(params));
    }
  }

  /// Refetch the visible report and keep the refresh spinner up until it lands.
  Future<void> _refresh(FinancesParams params) async {
    _invalidate(params);
    try {
      await switch (_kind) {
        FinanceReportKind.payroll => ref.read(payrollReportProvider(params).future),
        FinanceReportKind.deposits =>
          ref.read(depositsReportProvider(params).future),
        FinanceReportKind.payments =>
          ref.read(paymentsReportProvider(params).future),
      };
    } catch (_) {
      // The error state renders in place; nothing more to do here.
    }
  }

  List<Widget> _async<T>(
    AsyncValue<T> value,
    FinancesParams params,
    List<Widget> Function(T) data,
  ) {
    return value.when(
      skipLoadingOnRefresh: true,
      loading: () => const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CupertinoActivityIndicator()),
        ),
      ],
      error: (e, _) => [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorView(
            message: ErrorView.friendlyMessage(e),
            onRetry: () => _invalidate(params),
          ),
        ),
      ],
      data: (d) => [
        for (final sliver in data(d))
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: sliver,
        ),
      ],
    );
  }

  // ── Controls ────────────────────────────────────────────────────────────

  Widget _yearStepper() {
    Widget arrow(IconData icon, String label, bool enabled, int delta) =>
        CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          onPressed: enabled ? () => setState(() => _year += delta) : null,
          child: Icon(icon,
              size: 18,
              semanticLabel: label,
              color: enabled ? context.primaryText : context.tertiaryText),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          arrow(CupertinoIcons.chevron_left, 'Previous year', _year > _minYear, -1),
          SizedBox(
            width: 110,
            child: Text(
              'Tax year $_year',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: context.primaryText),
            ),
          ),
          arrow(CupertinoIcons.chevron_right, 'Next year', _year < _maxYear, 1),
        ],
      ),
    );
  }

  Widget _exportButton(int bandId) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Builder(
        builder: (buttonContext) => CupertinoButton.filled(
          padding: const EdgeInsets.symmetric(vertical: 12),
          onPressed: _exporting ? null : () => _chooseExport(buttonContext, bandId),
          child: _exporting
              ? const CupertinoActivityIndicator(color: CupertinoColors.white)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(CupertinoIcons.square_arrow_down, size: 20),
                    const SizedBox(width: 8),
                    Text('Download ${_kind.label} CSV'),
                  ],
                ),
        ),
      ),
    );
  }

  Future<void> _chooseExport(BuildContext buttonContext, int bandId) async {
    final exports = _kind.exports;
    if (exports.length == 1) {
      return _export(buttonContext, bandId, exports.single);
    }
    final picked = await showCupertinoModalPopup<FinanceReportExport>(
      context: context,
      builder: (sheetContext) => CupertinoActionSheet(
        title: Text('${_kind.label} $_year'),
        message: const Text('Download as a CSV spreadsheet'),
        actions: [
          for (final e in exports)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(sheetContext, e),
              child: Text(e.label),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(sheetContext),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (picked != null && buttonContext.mounted) {
      await _export(buttonContext, bandId, picked);
    }
  }

  Future<void> _export(
      BuildContext buttonContext, int bandId, FinanceReportExport export) async {
    setState(() => _exporting = true);
    try {
      await _downloadAndExport(
        buttonContext: buttonContext,
        ref: ref,
        exportFile: widget.exportFile,
        bandId: bandId,
        exportKey: export.key,
        year: _year,
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  // ── Reports ─────────────────────────────────────────────────────────────
  //
  // Each builder returns slivers. Ledgers can run to hundreds of rows, so
  // they go through [_lazySection] and are only built when scrolled into view.

  static Widget _box(Widget child) => SliverToBoxAdapter(child: child);

  List<Widget> _lazySection({
    required String title,
    required String empty,
    required int count,
    required Widget Function(int) row,
  }) {
    return [
      _box(Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 6),
        child: _SectionTitle(title),
      )),
      if (count == 0)
        _box(_Section(title: null, empty: empty, children: const []))
      else
        DecoratedSliver(
          decoration: BoxDecoration(
            color: CupertinoColors.secondarySystemGroupedBackground
                .resolveFrom(context),
            borderRadius: BorderRadius.circular(12),
          ),
          sliver: SliverList.separated(
            itemCount: count,
            itemBuilder: (_, i) => row(i),
            separatorBuilder: (context, _) => Container(
              height: 0.5,
              margin: const EdgeInsets.only(left: 14),
              color: CupertinoColors.separator.resolveFrom(context),
            ),
          ),
        ),
    ];
  }

  List<Widget> _payroll(PayrollReport r, int bandId) => [
        _box(_Tiles(tiles: [
          // An estimate from each booking's payout split, not cash recorded
          // as paid out: the app doesn't track disbursements.
          ('Payroll (estimated)', _money(r.totalPaidOut)),
          ('Band cut', _money(r.bandCut)),
          ('Gross from gigs', _money(r.gross)),
          ('Gigs', '${r.bookings}'),
        ])),
        if (r.bookingsWithoutConfig > 0)
          _box(_Warning(
              '${r.bookingsWithoutConfig} gig${r.bookingsWithoutConfig == 1 ? ' has' : 's have'} '
              'no payout configuration, so ${r.bookingsWithoutConfig == 1 ? 'it isn\'t' : 'they aren\'t'} in payroll.')),
        ..._lazySection(
          title: 'PAYEES',
          empty: 'No payroll for performances in $_year.',
          count: r.payees.length,
          row: (i) {
            final p = r.payees[i];
            return _Row(
              title: p.payee,
              subtitle: [
                if (p.type != null) _titleCase(p.type!),
                '${p.gigs} ${p.gigs == 1 ? 'gig' : 'gigs'}',
              ].join(' · '),
              trailing: _money(p.total),
              badge: p.meets1099Threshold ? '1099' : null,
              onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(
                builder: (_) => PayrollPayeeScreen(
                  bandId: bandId,
                  year: _year,
                  payee: p,
                  rows: r.rowsFor(p),
                  necThreshold: r.necThreshold,
                  exportFile: widget.exportFile,
                ),
              )),
            );
          },
        ),
        _box(_Note(
          'Estimated earnings by performance date, split by each booking\'s '
          'payout configuration; the app doesn\'t record when people were '
          'actually paid. Cancelled and upcoming shows are left out. Tap a '
          'person for their gigs. '
          '"1099" marks totals of ${_money(r.necThreshold)} or more, the '
          'IRS 1099-NEC threshold for $_year; ask your accountant who needs '
          'one (band owners and partners usually don\'t).',
        )),
      ];

  List<Widget> _deposits(DepositsReport r) => [
        _box(_Tiles(tiles: [
          ('Received in $_year', _money(r.total)),
          ('Deposits', '${r.count}'),
          ('For $_year shows', _money(r.forThisYear)),
          ('For ${_year + 1}+ shows', _money(r.forLaterYears)),
        ])),
        if (r.forCancelledBookings > 0)
          _box(_Warning('${_money(r.forCancelledBookings)} of these deposits are on '
              'bookings that were later cancelled.')),
        ..._lazySection(
          title: 'DEPOSITS',
          empty: 'No deposits received in $_year.',
          count: r.rows.length,
          row: (i) => _paymentRow(r.rows[i]),
        ),
        _box(_Note('Payments received in $_year for shows that hadn\'t happened '
            'yet, later in $_year or in a later year. Each deposit is only on '
            'the report for the year it was received.')),
      ];

  List<Widget> _payments(PaymentsReport r) => [
        _box(_Tiles(tiles: [
          ('Total received', _money(r.total)),
          ('Payments', '${r.count}'),
          ('Before performance', _money(r.beforePerformance)),
          ('On/after performance', _money(r.onOrAfterPerformance)),
        ])),
        if (r.byMethod.isNotEmpty)
          _box(_Section(
            title: 'BY METHOD',
            empty: '',
            children: [
              for (final m in r.byMethod)
                _Row(
                  title: m.method,
                  subtitle: '${m.count} ${m.count == 1 ? 'payment' : 'payments'}',
                  trailing: _money(m.amount),
                ),
            ],
          )),
        ..._lazySection(
          title: 'PAYMENTS',
          empty: 'No payments received in $_year.',
          count: r.rows.length,
          row: (i) => _paymentRow(r.rows[i]),
        ),
      ];

  Widget _paymentRow(ReportPayment p) => _Row(
        title: p.booking ?? p.description ?? 'Payment',
        subtitle: [
          'Received ${_date(p.date)}',
          if (p.performanceDate != null) 'show ${_date(p.performanceDate)}',
          if (p.payer != null) p.payer!,
        ].join(' · '),
        trailing: _money(p.amount),
        badge: p.isCancelledBooking ? 'Cancelled' : null,
      );

  static String _titleCase(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).replaceAll('_', ' ');
}

/// Downloads one CSV export and hands it to [exportFile], reporting the
/// outcome in a dialog anchored to [buttonContext].
Future<void> _downloadAndExport({
  required BuildContext buttonContext,
  required WidgetRef ref,
  required ExportReportFile exportFile,
  required int bandId,
  required String exportKey,
  required int year,
  String? payeeKey,
}) async {
  // iPad's share popover needs an anchor: the button.
  final box = buttonContext.findRenderObject() as RenderBox?;
  final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;

  Future<void> alert(String title, String message) => showCupertinoDialog<void>(
        context: buttonContext,
        builder: (dialogContext) => CupertinoAlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        ),
      );

  try {
    final file = await ref
        .read(financesRepositoryProvider)
        .downloadReportCsv(bandId, exportKey, year, payeeKey: payeeKey);
    final status = await exportFile(file.bytes, file.filename, origin: origin);
    if (status != null && buttonContext.mounted) {
      await alert('Report saved', status);
    }
  } catch (e) {
    if (buttonContext.mounted) {
      await alert('Download failed', ErrorView.friendlyMessage(e));
    }
  }
}

// ── One person's payroll ──────────────────────────────────────────────────

/// Every gig [payee] was paid for in [year], with their CSV.
class PayrollPayeeScreen extends ConsumerStatefulWidget {
  const PayrollPayeeScreen({
    super.key,
    required this.bandId,
    required this.year,
    required this.payee,
    required this.rows,
    required this.necThreshold,
    this.exportFile = exportReportFile,
  });

  final int bandId;
  final int year;
  final PayrollPayee payee;
  final List<PayrollRow> rows;
  final double necThreshold;
  final ExportReportFile exportFile;

  @override
  ConsumerState<PayrollPayeeScreen> createState() => _PayrollPayeeScreenState();
}

class _PayrollPayeeScreenState extends ConsumerState<PayrollPayeeScreen> {
  bool _exporting = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.payee;
    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.systemGroupedBackground,
      navigationBar: CupertinoNavigationBar(
        middle: Text(p.payee, overflow: TextOverflow.ellipsis),
        previousPageTitle: 'Payroll',
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _Tiles(tiles: [
              ('Total ${widget.year}', _money(p.total)),
              ('Gigs', '${p.gigs}'),
            ]),
            if (p.meets1099Threshold)
              _Warning('At or over the ${_money(widget.necThreshold)} '
                  '1099-NEC threshold for ${widget.year}. Check with your '
                  'accountant whether ${p.payee} needs a 1099.'),
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Builder(
                builder: (buttonContext) => CupertinoButton.filled(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  onPressed: _exporting
                      ? null
                      : () async {
                          setState(() => _exporting = true);
                          try {
                            await _downloadAndExport(
                              buttonContext: buttonContext,
                              ref: ref,
                              exportFile: widget.exportFile,
                              bandId: widget.bandId,
                              exportKey: 'payroll',
                              year: widget.year,
                              payeeKey: p.payeeKey,
                            );
                          } finally {
                            if (mounted) setState(() => _exporting = false);
                          }
                        },
                  child: _exporting
                      ? const CupertinoActivityIndicator(
                          color: CupertinoColors.white)
                      : const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.square_arrow_down, size: 20),
                            SizedBox(width: 8),
                            Text('Download CSV'),
                          ],
                        ),
                ),
              ),
            ),
            _Section(
              title: 'GIGS',
              empty: 'No gigs.',
              children: [
                for (final r in widget.rows)
                  _Row(
                    title: r.booking,
                    subtitle: [_date(r.date), if (r.role != null) r.role!]
                        .join(' · '),
                    trailing: _money(r.amount),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Pieces ────────────────────────────────────────────────────────────────

class _Tiles extends StatelessWidget {
  const _Tiles({required this.tiles});

  final List<(String, String)> tiles;

  @override
  Widget build(BuildContext context) {
    Widget tile((String, String) t) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: CupertinoColors.secondarySystemGroupedBackground.resolveFrom(context),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.$1,
                  maxLines: 2,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.secondaryText)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(t.$2,
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );

    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      rows.add(Padding(
        padding: EdgeInsets.only(top: i == 0 ? 8 : 10),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tile(tiles[i])),
              const SizedBox(width: 10),
              Expanded(
                  child: i + 1 < tiles.length
                      ? tile(tiles[i + 1])
                      : const SizedBox.shrink()),
            ],
          ),
        ),
      ));
    }
    return Column(children: rows);
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Semantics(
          header: true,
          child: Text(text,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                  color: context.secondaryText)),
        ),
      );
}

class _Section extends StatelessWidget {
  const _Section(
      {required this.title, required this.children, required this.empty});

  /// Null when the caller draws the title itself.
  final String? title;
  final List<Widget> children;
  final String empty;

  @override
  Widget build(BuildContext context) {
    final background =
        CupertinoColors.secondarySystemGroupedBackground.resolveFrom(context);
    return Padding(
      padding: EdgeInsets.only(top: title == null ? 0 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            _SectionTitle(title!),
            const SizedBox(height: 6),
          ],
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              color: background,
              child: children.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(empty,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.secondaryText)),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < children.length; i++) ...[
                          if (i > 0)
                            Container(
                                height: 0.5,
                                margin: const EdgeInsets.only(left: 14),
                                color: CupertinoColors.separator
                                    .resolveFrom(context)),
                          children[i],
                        ],
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.badge,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final String trailing;
  final String? badge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = CupertinoColors.systemOrange.resolveFrom(context);
    final row = Semantics(
      container: true,
      button: onTap != null,
      label: [title, subtitle, trailing, if (badge != null) badge].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w600)),
                        ),
                        if (badge != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            // Label-colour text: orange on the orange tint
                            // is too faint to read at this size.
                            child: Text(badge!,
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: context.primaryText)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13, color: context.secondaryText)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(trailing,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()])),
              if (onTap != null) ...[
                const SizedBox(width: 6),
                Icon(CupertinoIcons.chevron_forward,
                    size: 16, color: context.tertiaryText),
              ],
            ],
          ),
        ),
      ),
    );
    return onTap == null ? row : _Tappable(onTap: onTap!, child: row);
  }
}

/// Tap, or Tab to it and press Enter/Space: interactive rows have to work
/// from a keyboard on web and desktop, with a visible focus ring.
class _Tappable extends StatefulWidget {
  const _Tappable({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Tappable> createState() => _TappableState();
}

class _TappableState extends State<_Tappable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: _focused
                ? Border.all(
                    color: CupertinoTheme.of(context).primaryColor, width: 2)
                : null,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final color = CupertinoColors.systemOrange.resolveFrom(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(CupertinoIcons.exclamationmark_triangle_fill,
              size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 13, color: context.primaryText)),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 12, 2, 0),
        child: Text(text,
            style: TextStyle(fontSize: 12, color: context.secondaryText)),
      );
}
