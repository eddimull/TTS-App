/// Tax reports from `GET /finances/reports/{report}`. Money is in dollars
/// (the API rounds to cents), unlike the cents-based revenue/trends payloads.
library;

double _money(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
int? _intOrNull(Object? v) => v == null ? null : _int(v);
String? _str(Object? v) => v == null || '$v'.isEmpty ? null : '$v';

List<Map<String, dynamic>> _list(Object? v) =>
    (v as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();

/// The three reports the backend serves, with the CSV exports for each.
enum FinanceReportKind {
  payroll('payroll', 'Payroll', [
    FinanceReportExport('payroll_summary', 'Per-payee totals'),
    FinanceReportExport('payroll', 'Every gig, every payee'),
  ]),
  deposits('deposits', 'Deposits', [
    FinanceReportExport('deposits', 'Deposits'),
  ]),
  payments('payments', 'Payments', [
    FinanceReportExport('payments', 'All payments received'),
  ]);

  const FinanceReportKind(this.key, this.label, this.exports);

  final String key;
  final String label;
  final List<FinanceReportExport> exports;
}

class FinanceReportExport {
  const FinanceReportExport(this.key, this.label);

  /// The `{export}` path segment of the CSV endpoint.
  final String key;
  final String label;
}

// ── Payroll ──────────────────────────────────────────────────────────────────

class PayrollPayee {
  const PayrollPayee({
    required this.payeeKey,
    required this.payee,
    required this.type,
    required this.gigs,
    required this.total,
    required this.meets1099Threshold,
  });

  /// Stable id for this person within the report; matches [PayrollRow.payeeKey]
  /// and the CSV endpoint's `payee` filter.
  final String payeeKey;
  final String payee;
  final String? type;
  final int gigs;
  final double total;
  final bool meets1099Threshold;

  factory PayrollPayee.fromJson(Map<String, dynamic> json) => PayrollPayee(
        payeeKey: '${json['payee_key'] ?? json['payee'] ?? ''}',
        payee: json['payee'] as String? ?? '',
        type: _str(json['type']),
        gigs: _int(json['gigs']),
        total: _money(json['total']),
        meets1099Threshold: json['meets_1099_threshold'] == true,
      );
}

/// One person's pay for one gig.
class PayrollRow {
  const PayrollRow({
    required this.payeeKey,
    required this.date,
    required this.booking,
    required this.role,
    required this.amount,
  });

  final String payeeKey;

  /// Performance date, YYYY-MM-DD.
  final String date;
  final String booking;
  final String? role;
  final double amount;

  factory PayrollRow.fromJson(Map<String, dynamic> json) => PayrollRow(
        payeeKey: '${json['payee_key'] ?? ''}',
        date: json['date'] as String? ?? '',
        booking: json['booking'] as String? ?? '',
        role: _str(json['role']),
        amount: _money(json['amount']),
      );
}

class PayrollReport {
  const PayrollReport({
    required this.year,
    required this.bookings,
    required this.bookingsWithoutConfig,
    required this.gross,
    required this.totalPaidOut,
    required this.bandCut,
    required this.necThreshold,
    required this.payees,
    this.rows = const [],
  });

  final int year;
  final int bookings;
  final int bookingsWithoutConfig;
  final double gross;
  final double totalPaidOut;
  final double bandCut;
  final double necThreshold;

  /// Highest total first.
  final List<PayrollPayee> payees;

  /// Every gig for every payee, by performance date.
  final List<PayrollRow> rows;

  List<PayrollRow> rowsFor(PayrollPayee payee) =>
      rows.where((r) => r.payeeKey == payee.payeeKey).toList();

  factory PayrollReport.fromJson(Map<String, dynamic> json) {
    final s = json['summary'] as Map<String, dynamic>? ?? const {};
    return PayrollReport(
      year: _int(json['year']),
      bookings: _int(s['bookings']),
      bookingsWithoutConfig: _int(s['bookings_without_payout_config']),
      gross: _money(s['gross']),
      totalPaidOut: _money(s['total_paid_out']),
      bandCut: _money(s['band_cut']),
      necThreshold: _money(s['nec_threshold']),
      payees: _list(s['payees']).map(PayrollPayee.fromJson).toList(),
      rows: _list(json['rows']).map(PayrollRow.fromJson).toList(),
    );
  }
}

// ── Payments (shared row for deposits and all payments) ─────────────────────

class ReportPayment {
  const ReportPayment({
    required this.date,
    required this.amount,
    required this.payer,
    required this.description,
    required this.method,
    required this.booking,
    required this.bookingStatus,
    required this.performanceDate,
    required this.performanceYear,
    required this.daysBefore,
    required this.beforePerformance,
  });

  /// YYYY-MM-DD.
  final String date;
  final double amount;
  final String? payer;
  final String? description;
  final String? method;
  final String? booking;
  final String? bookingStatus;
  final String? performanceDate;
  final int? performanceYear;
  final int? daysBefore;

  /// Null when the payment isn't tied to a dated booking.
  final bool? beforePerformance;

  bool get isCancelledBooking => bookingStatus == 'cancelled';

  factory ReportPayment.fromJson(Map<String, dynamic> json) {
    final timing = json['timing'];
    return ReportPayment(
      date: json['date'] as String? ?? '',
      amount: _money(json['amount']),
      payer: _str(json['payer']),
      description: _str(json['description']),
      method: _str(json['method']),
      booking: _str(json['booking']),
      bookingStatus: _str(json['booking_status']),
      performanceDate: _str(json['performance_date']),
      performanceYear: _intOrNull(json['performance_year']),
      daysBefore: _intOrNull(json['days_before']),
      // Deposits rows omit timing: every one of them is before.
      beforePerformance: json.containsKey('timing')
          ? (timing == null ? null : timing == 'before')
          : true,
    );
  }
}

class DepositsByYear {
  const DepositsByYear(
      {required this.performanceYear, required this.count, required this.amount});

  final int performanceYear;
  final int count;
  final double amount;

  factory DepositsByYear.fromJson(Map<String, dynamic> json) => DepositsByYear(
        performanceYear: _int(json['performance_year']),
        count: _int(json['count']),
        amount: _money(json['amount']),
      );
}

/// Unearned revenue at the end of [year]: deposits received on or before
/// Dec 31 for performances in later years, whenever they were received.
class DepositsReport {
  const DepositsReport({
    required this.year,
    required this.count,
    required this.total,
    required this.receivedThisYear,
    required this.receivedEarlier,
    required this.forCancelledBookings,
    required this.priorYearEndTotal,
    required this.byPerformanceYear,
    required this.rows,
  });

  final int year;
  final int count;

  /// Unearned at Dec 31 of [year].
  final double total;
  final double receivedThisYear;

  /// Part of [total] received before [year] and still held.
  final double receivedEarlier;
  final double forCancelledBookings;

  /// Unearned at Dec 31 of the previous year (the opening balance).
  final double priorYearEndTotal;
  final List<DepositsByYear> byPerformanceYear;
  final List<ReportPayment> rows;

  factory DepositsReport.fromJson(Map<String, dynamic> json) {
    final s = json['summary'] as Map<String, dynamic>? ?? const {};
    return DepositsReport(
      year: _int(json['year']),
      count: _int(s['count']),
      total: _money(s['total']),
      receivedThisYear: _money(s['received_this_year']),
      receivedEarlier: _money(s['received_earlier']),
      forCancelledBookings: _money(s['for_cancelled_bookings']),
      priorYearEndTotal: _money(s['prior_year_end_total']),
      byPerformanceYear:
          _list(s['by_performance_year']).map(DepositsByYear.fromJson).toList(),
      rows: _list(json['rows']).map(ReportPayment.fromJson).toList(),
    );
  }
}

class PaymentsByMethod {
  const PaymentsByMethod(
      {required this.method, required this.count, required this.amount});

  final String method;
  final int count;
  final double amount;

  factory PaymentsByMethod.fromJson(Map<String, dynamic> json) =>
      PaymentsByMethod(
        method: json['method'] as String? ?? 'Unspecified',
        count: _int(json['count']),
        amount: _money(json['amount']),
      );
}

class PaymentsReport {
  const PaymentsReport({
    required this.year,
    required this.count,
    required this.total,
    required this.beforePerformance,
    required this.onOrAfterPerformance,
    required this.byMethod,
    required this.rows,
  });

  final int year;
  final int count;
  final double total;
  final double beforePerformance;
  final double onOrAfterPerformance;
  final List<PaymentsByMethod> byMethod;
  final List<ReportPayment> rows;

  factory PaymentsReport.fromJson(Map<String, dynamic> json) {
    final s = json['summary'] as Map<String, dynamic>? ?? const {};
    return PaymentsReport(
      year: _int(json['year']),
      count: _int(s['count']),
      total: _money(s['total']),
      beforePerformance: _money(s['before_performance']),
      onOrAfterPerformance: _money(s['on_or_after_performance']),
      byMethod: _list(s['by_method']).map(PaymentsByMethod.fromJson).toList(),
      rows: _list(json['rows']).map(ReportPayment.fromJson).toList(),
    );
  }
}
