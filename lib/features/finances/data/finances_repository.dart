import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tts_bandmate/core/providers/core_providers.dart';
import 'models/band_revenue.dart';
import 'models/finance_booking.dart';
import 'models/finance_report.dart';
import 'models/finance_trends.dart';
import 'models/payments_due.dart';

class FinancesRepository {
  FinancesRepository(this._dio);

  final Dio _dio;

  /// Fetches every payment still owed on [bandId]'s contracted bookings.
  /// Owner-only on the backend.
  Future<PaymentsDue> fetchDue(int bandId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBandFinancesDue(bandId),
    );
    return PaymentsDue.fromJson(response.data!);
  }

  /// Fetches bookings with an outstanding balance for [bandId].
  /// Pass [year] to scope results to a specific calendar year.
  Future<List<FinanceBooking>> fetchUnpaid(int bandId, {int? year}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBandFinancesUnpaid(bandId),
      queryParameters: year != null ? {'year': year.toString()} : null,
    );
    final rawList = response.data!['bookings'] as List<dynamic>;
    return rawList
        .cast<Map<String, dynamic>>()
        .map(FinanceBooking.fromJson)
        .toList();
  }

  /// Fetches fully paid bookings for [bandId].
  /// Pass [year] to scope results to a specific calendar year.
  Future<List<FinanceBooking>> fetchPaid(int bandId, {int? year}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBandFinancesPaid(bandId),
      queryParameters: year != null ? {'year': year.toString()} : null,
    );
    final rawList = response.data!['bookings'] as List<dynamic>;
    return rawList
        .cast<Map<String, dynamic>>()
        .map(FinanceBooking.fromJson)
        .toList();
  }

  /// Fetches total recorded revenue grouped by year for [bandId], newest first.
  Future<BandRevenue> fetchRevenue(int bandId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBandFinancesRevenue(bandId),
    );
    return BandRevenue.fromJson(response.data!);
  }

  /// Fetches per-month finance trends for [bandId] and [year]. When
  /// [snapshotDate] (YYYY-MM-DD) is set, the primary series is as-of that date;
  /// [compareWithCurrent] (only meaningful with a snapshot) also returns the
  /// current series for comparison.
  Future<FinanceTrends> fetchTrends(
    int bandId, {
    required int year,
    String? snapshotDate,
    bool compareWithCurrent = false,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBandFinancesTrends(bandId),
      queryParameters: {
        'year': year.toString(),
        if (snapshotDate != null) 'snapshot_date': snapshotDate,
        if (compareWithCurrent) 'compare_with_current': '1',
      },
    );
    return FinanceTrends.fromJson(response.data!);
  }

  Future<Map<String, dynamic>> _report(
      int bandId, FinanceReportKind kind, int year) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBandFinanceReport(bandId, kind.key),
      queryParameters: {'year': year.toString()},
    );
    return response.data!;
  }

  /// Owner-only: what each person earned from [year]'s performances.
  Future<PayrollReport> fetchPayrollReport(int bandId, int year) async =>
      PayrollReport.fromJson(
          await _report(bandId, FinanceReportKind.payroll, year));

  /// Owner-only: payments received in [year] before their performance.
  Future<DepositsReport> fetchDepositsReport(int bandId, int year) async =>
      DepositsReport.fromJson(
          await _report(bandId, FinanceReportKind.deposits, year));

  /// Owner-only: every payment received in [year].
  Future<PaymentsReport> fetchPaymentsReport(int bandId, int year) async =>
      PaymentsReport.fromJson(
          await _report(bandId, FinanceReportKind.payments, year));

  /// Downloads one report export as CSV. The filename comes from the
  /// server's Content-Disposition, falling back to `<export>-<year>.csv`.
  /// [payeeKey] narrows the `payroll` export to one person's gigs.
  Future<({Uint8List bytes, String filename})> downloadReportCsv(
    int bandId,
    String export,
    int year, {
    String? payeeKey,
  }) async {
    final response = await _dio.get<List<int>>(
      ApiEndpoints.mobileBandFinanceReportCsv(bandId, export),
      queryParameters: {
        'year': year.toString(),
        if (payeeKey != null) 'payee': payeeKey,
      },
      options: Options(responseType: ResponseType.bytes),
    );
    final disposition = response.headers.value('content-disposition') ?? '';
    final match = RegExp(r'filename="?([^";]+)"?').firstMatch(disposition);
    return (
      bytes: Uint8List.fromList(response.data!),
      filename: match?.group(1) ?? '${export.replaceAll('_', '-')}-$year.csv',
    );
  }
}

final financesRepositoryProvider = Provider<FinancesRepository>((ref) {
  return FinancesRepository(ref.watch(apiClientProvider).dio);
});
