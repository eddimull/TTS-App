import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tts_bandmate/core/providers/core_providers.dart';
import '../../events/data/models/event_detail.dart';
import 'models/booking_contact.dart';
import 'models/booking_payout.dart';
import 'models/booking_detail.dart';
import 'models/booking_history_entry.dart';
import 'models/booking_summary.dart';
import 'models/contact_library_item.dart';
import 'models/contract_amendment.dart';
import 'models/contract_history_entry.dart';
import 'models/contract_term.dart';
import 'models/event_draft.dart';
import 'models/event_type.dart';

class BookingsRepository {
  BookingsRepository(this._dio);

  final Dio _dio;

  /// Fetches the list of bookings for [bandId].
  ///
  /// Optional [status] filters by booking status (e.g. "confirmed", "pending").
  /// When [upcomingOnly] is true, only bookings on or after today are returned.
  /// When [year] is provided, only bookings in that calendar year are returned.
  Future<List<BookingSummary>> getBandBookings(
    int bandId, {
    String? status,
    bool upcomingOnly = false,
    int? year,
  }) async {
    final queryParams = <String, String>{};
    if (status != null) queryParams['status'] = status;
    if (upcomingOnly) queryParams['upcoming'] = '1';
    if (year != null) queryParams['year'] = year.toString();

    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBandBookings(bandId),
      queryParameters: queryParams.isEmpty ? null : queryParams,
    );

    final data = response.data!;
    final rawList = data['bookings'] as List<dynamic>;
    return rawList
        .cast<Map<String, dynamic>>()
        .map(BookingSummary.fromJson)
        .toList();
  }

  /// Fetches bookings across all bands the authenticated user belongs to
  /// (owners + members only — subs are excluded server-side because bookings
  /// carry money/contract info subs shouldn't see).
  ///
  /// Used by the multi-band Bookings tab. Filters mirror [getBandBookings].
  /// [from] / [to] narrow to a date range (inclusive); pass either or both
  /// in `YYYY-MM-DD` form on the wire.
  Future<List<BookingSummary>> getAllUserBookings({
    String? status,
    bool upcomingOnly = false,
    int? year,
    DateTime? from,
    DateTime? to,
  }) async {
    final result = await getAllUserBookingsRaw(
      status: status,
      upcomingOnly: upcomingOnly,
      year: year,
      from: from,
      to: to,
    );
    return result.parsed;
  }

  /// Like [getAllUserBookings] but also returns the raw JSON maps from the
  /// response, so callers can persist them verbatim (the summary models have
  /// no `toJson`). `raw[i]` corresponds to `parsed[i]`.
  Future<({List<BookingSummary> parsed, List<Map<String, dynamic>> raw})>
      getAllUserBookingsRaw({
    String? status,
    bool upcomingOnly = false,
    int? year,
    DateTime? from,
    DateTime? to,
  }) async {
    final queryParams = <String, String>{};
    if (status != null) queryParams['status'] = status;
    if (upcomingOnly) queryParams['upcoming'] = '1';
    if (year != null) queryParams['year'] = year.toString();
    if (from != null) queryParams['from'] = _formatDate(from);
    if (to != null) queryParams['to'] = _formatDate(to);

    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileMeBookings,
      queryParameters: queryParams.isEmpty ? null : queryParams,
    );

    final data = response.data!;
    final raw = (data['bookings'] as List<dynamic>).cast<Map<String, dynamic>>();
    final parsed = raw.map(BookingSummary.fromJson).toList();
    return (parsed: parsed, raw: raw);
  }

  /// Formats [d] as `YYYY-MM-DD`. Time-of-day is dropped.
  static String _formatDate(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  /// Parses the booking-detail payload. Shared by live fetches and the
  /// offline cache so both go through identical decoding.
  static BookingDetail parseBookingDetail(Map<String, dynamic> data) =>
      BookingDetail.fromJson(data['booking'] as Map<String, dynamic>);

  Future<BookingDetail> getBookingDetail(int bandId, int bookingId) async =>
      (await getBookingDetailRaw(bandId, bookingId)).parsed;

  /// Like [getBookingDetail] but also returns the raw response JSON so
  /// callers can persist it verbatim (the models have no `toJson`).
  Future<({BookingDetail parsed, Map<String, dynamic> raw})>
      getBookingDetailRaw(int bandId, int bookingId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBookingDetail(bandId, bookingId),
    );

    final data = response.data!;
    return (parsed: parseBookingDetail(data), raw: data);
  }

  /// Create a new booking with at least one initial event.
  ///
  /// Booking-level fields go to the top-level payload keys; the initial
  /// event(s) ride in an `events:` array. Each event is serialized by
  /// [EventDraft.toJson].
  ///
  /// [depositType] and [depositValue] map to `deposit_type` / `deposit_value`
  /// in the POST body. When omitted the server applies its own default (50%).
  Future<BookingDetail> createBooking(
    int bandId, {
    required String name,
    required int eventTypeId,
    String? price,
    String? status,
    String? contractOption,
    String? notes,
    String? depositType,
    String? depositValue,
    required List<EventDraft> events,
  }) async {
    final body = <String, dynamic>{
      'name': name,
      'event_type_id': eventTypeId,
      if (price != null) 'price': price,
      if (status != null) 'status': status,
      if (contractOption != null) 'contract_option': contractOption,
      if (notes != null) 'notes': notes,
      if (depositType != null) 'deposit_type': depositType,
      if (depositValue != null) 'deposit_value': depositValue,
      'events': events.map((e) => e.toJson()).toList(),
    };

    final response =
        await _dio.post(ApiEndpoints.mobileBandBookings(bandId), data: body);
    return BookingDetail.fromJson(response.data['booking']);
  }

  /// Update booking-level fields only. Date / venue / time fields are
  /// **prohibited** by the backend (Chunk 3 of the bookings/events
  /// redesign) — those live on events. To mutate an event, use
  /// [EventsRepository.updateEvent]; to add or remove events use
  /// [addEventToBooking] / [removeEventFromBooking].
  Future<BookingDetail> updateBooking(
    int bandId,
    int bookingId, {
    String? name,
    int? eventTypeId,
    String? price,
    String? status,
    String? contractOption,
    String? notes,
    String? depositType,
    String? depositValue,
  }) async {
    final body = <String, dynamic>{
      if (name != null) 'name': name,
      if (eventTypeId != null) 'event_type_id': eventTypeId,
      if (price != null) 'price': price,
      if (status != null) 'status': status,
      if (contractOption != null) 'contract_option': contractOption,
      if (notes != null) 'notes': notes,
      if (depositType != null) 'deposit_type': depositType,
      if (depositValue != null) 'deposit_value': depositValue,
    };

    final response = await _dio.patch(
        ApiEndpoints.mobileBookingById(bandId, bookingId),
        data: body);
    return BookingDetail.fromJson(response.data['booking']);
  }

  /// Create a new event under an existing booking.
  Future<EventDetail> addEventToBooking(
    int bandId,
    int bookingId,
    EventDraft draft,
  ) async {
    final response = await _dio.post(
      ApiEndpoints.mobileBookingEvents(bandId, bookingId),
      data: draft.toJson(),
    );
    return EventDetail.fromJson(response.data['event']);
  }

  /// Delete an event from a booking. The backend rejects with HTTP 422
  /// when this would leave the booking with zero events; that surfaces
  /// as a [DioException] for the UI to handle.
  Future<void> removeEventFromBooking(
    int bandId,
    int bookingId,
    int eventId,
  ) async {
    await _dio.delete(
      ApiEndpoints.mobileBookingEvent(bandId, bookingId, eventId),
    );
  }

  Future<void> deleteBooking(int bandId, int bookingId) async {
    await _dio.delete(ApiEndpoints.mobileBookingById(bandId, bookingId));
  }

  Future<BookingDetail> cancelBooking(int bandId, int bookingId) async {
    final response = await _dio
        .post(ApiEndpoints.mobileCancelBooking(bandId, bookingId));
    return BookingDetail.fromJson(response.data['booking']);
  }

  Future<List<ContactLibraryItem>> getContactLibrary(int bandId,
      {String? query}) async {
    final response = await _dio.get(
      ApiEndpoints.mobileBandContacts(bandId),
      queryParameters:
          query != null && query.isNotEmpty ? {'q': query} : null,
    );
    final list = response.data['contacts'] as List<dynamic>;
    return list
        .map((e) =>
            ContactLibraryItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<BookingContact>> addContact(
      int bandId, int bookingId, Map<String, dynamic> body) async {
    final response = await _dio.post(
        ApiEndpoints.mobileBookingContacts(bandId, bookingId),
        data: body);
    final list = response.data['contacts'] as List<dynamic>;
    return list
        .map((e) => BookingContact.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<BookingContact>> updateContact(
      int bandId, int bookingId, int bcId, Map<String, dynamic> body) async {
    final response = await _dio.patch(
        ApiEndpoints.mobileBookingContact(bandId, bookingId, bcId),
        data: body);
    final list = response.data['contacts'] as List<dynamic>;
    return list
        .map((e) => BookingContact.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> removeContact(int bandId, int bookingId, int bcId) async {
    await _dio.delete(
        ApiEndpoints.mobileBookingContact(bandId, bookingId, bcId));
  }

  Future<Map<String, dynamic>> addPayment(
      int bandId, int bookingId, Map<String, dynamic> body) async {
    final response = await _dio.post(
        ApiEndpoints.mobileBookingPayments(bandId, bookingId),
        data: body);
    return response.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> deletePayment(
      int bandId, int bookingId, int paymentId) async {
    final response = await _dio.delete(
        ApiEndpoints.mobileBookingPayment(bandId, bookingId, paymentId));
    return response.data as Map<String, dynamic>;
  }

  /// Settles whatever is still owed without recording a payment. The client
  /// hears about it only when [notifyClient] is true.
  Future<Map<String, dynamic>> writeOffBalance(
    int bandId,
    int bookingId, {
    required bool notifyClient,
    String? note,
  }) async {
    final response = await _dio.post(
      ApiEndpoints.mobileBookingWriteOff(bandId, bookingId),
      data: {
        'notify_client': notifyClient,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
    return response.data as Map<String, dynamic>;
  }

  /// Puts a written-off balance back on the books. Never notifies the client.
  Future<Map<String, dynamic>> undoWriteOff(int bandId, int bookingId) async {
    final response = await _dio.delete(
        ApiEndpoints.mobileBookingWriteOff(bandId, bookingId));
    return response.data as Map<String, dynamic>;
  }

  Future<BookingDetail> uploadContract(
      int bandId, int bookingId, List<int> pdfBytes, String filename) async {
    final formData = FormData.fromMap({
      'pdf': MultipartFile.fromBytes(
        pdfBytes,
        filename: filename,
        contentType: DioMediaType('application', 'pdf'),
      ),
    });
    final response = await _dio.post(
        ApiEndpoints.mobileBookingContractUpload(bandId, bookingId),
        data: formData);
    return BookingDetail.fromJson(response.data['booking']);
  }

  /// Send the contract to one or more signers (who sign in parallel) and
  /// optionally CC other contacts. [signerIds] must contain at least one id.
  Future<BookingDetail> sendContract(
    int bandId,
    int bookingId, {
    required List<int> signerIds,
    List<int> ccIds = const [],
  }) async {
    final body = <String, dynamic>{
      'signer_ids': signerIds,
      'cc_ids': ccIds,
    };
    final response = await _dio.post(
        ApiEndpoints.mobileBookingContractSend(bandId, bookingId),
        data: body);
    return BookingDetail.fromJson(response.data['booking']);
  }

  /// Recall a contract that is out for signature so it can be edited and
  /// resent. The backend voids the PandaDoc document and puts the booking
  /// back in draft; the returned detail reflects the unlocked state.
  Future<BookingDetail> amendContract(int bandId, int bookingId) async {
    final response = await _dio.post(
      ApiEndpoints.mobileBookingContractAmend(bandId, bookingId),
    );
    return BookingDetail.fromJson(response.data['booking']);
  }

  /// Amendments to the booking's signed contract, oldest first.
  Future<List<ContractAmendment>> fetchContractAmendments(
      int bandId, int bookingId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBookingContractAmendments(bandId, bookingId),
    );
    return _parseAmendments(response.data!['amendments']);
  }

  /// Draw up an amendment to the signed contract and send it to [signerIds]
  /// for signature. Only what changes needs to be sent: [price] null keeps
  /// the price, and [events] lists only the events whose times change.
  /// Returns the updated list of amendments.
  Future<List<ContractAmendment>> sendContractAmendment(
    int bandId,
    int bookingId, {
    double? price,
    List<AmendmentEventChange> events = const [],
    String? note,
    required List<int> signerIds,
    List<int> ccIds = const [],
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      ApiEndpoints.mobileBookingContractAmendments(bandId, bookingId),
      data: {
        'price': price,
        'events': events.map((e) => e.toJson()).toList(),
        'note': note,
        'signer_ids': signerIds,
        'cc_ids': ccIds,
      },
    );
    return _parseAmendments(response.data!['amendments']);
  }

  /// Withdraw an amendment the client hasn't signed yet.
  Future<List<ContractAmendment>> cancelContractAmendment(
      int bandId, int bookingId, int amendmentId) async {
    final response = await _dio.post<Map<String, dynamic>>(
      ApiEndpoints.mobileBookingContractAmendmentCancel(
          bandId, bookingId, amendmentId),
    );
    return _parseAmendments(response.data!['amendments']);
  }

  /// Short-lived signed URL for an amendment's PDF.
  Future<String> fetchContractAmendmentViewUrl(
      int bandId, int bookingId, int amendmentId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBookingContractAmendmentViewUrl(
          bandId, bookingId, amendmentId),
    );
    return response.data!['url'] as String;
  }

  List<ContractAmendment> _parseAmendments(Object? raw) =>
      (raw as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>()
          .map(ContractAmendment.fromJson)
          .toList();

  Future<List<BookingHistoryEntry>> getHistory(
      int bandId, int bookingId) async {
    final response = await _dio
        .get(ApiEndpoints.mobileBookingHistory(bandId, bookingId));
    final list = response.data['history'] as List<dynamic>;
    return list
        .map((e) =>
            BookingHistoryEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<EventType>> getEventTypes() async {
    final response = await _dio.get(ApiEndpoints.mobileEventTypes);
    final list = response.data['event_types'] as List<dynamic>;
    return list
        .map((e) => EventType.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Save the booking's contract custom terms.
  Future<BookingDetail> saveContractTerms(
    int bandId,
    int bookingId,
    List<ContractTerm> terms, {
    String? buyerNameOverride,
    int? balanceDueDays,
  }) async {
    final response = await _dio.post(
      ApiEndpoints.mobileBookingContractTerms(bandId, bookingId),
      data: {
        'custom_terms': terms.map((t) => t.toJson()).toList(),
        'buyer_name_override': buyerNameOverride,
        // Always sent: null puts the contract back on the standard terms.
        'balance_due_days': balanceDueDays,
      },
    );
    return BookingDetail.fromJson(response.data['booking']);
  }

  /// Fetch the PandaDoc audit trail for the contract.
  ///
  /// The backend may shape the response as either
  /// `{"history": {"results": [...]}}` (PandaDoc's native pagination)
  /// or `{"history": [...]}` (already-flattened). We accept both.
  Future<List<ContractHistoryEntry>> fetchContractHistory(
    String envelopeId,
  ) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileContractHistory(envelopeId),
    );
    final raw = response.data!['history'];
    final list = raw is Map<String, dynamic>
        ? (raw['results'] as List<dynamic>? ?? const [])
        : (raw as List<dynamic>? ?? const []);
    return list
        .cast<Map<String, dynamic>>()
        .map(ContractHistoryEntry.fromJson)
        .toList();
  }

  /// Download the booking's contract PDF bytes.
  ///
  /// [signerIds] renders a draft contract with a signature block for each of
  /// those contacts, in order, as it would be sent to them. Without it the
  /// server uses the booking's first contact.
  Future<Uint8List> downloadContractPdf(
    int bandId,
    int bookingId, {
    List<int> signerIds = const [],
  }) async {
    final response = await _dio.get<List<int>>(
      ApiEndpoints.mobileBookingContractDownload(bandId, bookingId),
      queryParameters:
          signerIds.isEmpty ? null : {'signer_ids': signerIds},
      options: Options(
        responseType: ResponseType.bytes,
        listFormat: ListFormat.multiCompatible,
      ),
    );
    return Uint8List.fromList(response.data!);
  }

  /// Fetch a short-lived signed URL pointing at the contract view endpoint.
  /// Used on Flutter web where WebView cannot inject bearer headers.
  Future<String> fetchContractViewUrl(int bandId, int bookingId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBookingContractViewUrl(bandId, bookingId),
    );
    return response.data!['url'] as String;
  }

  /// Fetch the full payout breakdown for a booking.
  Future<BookingPayout> fetchPayout(int bandId, int bookingId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBookingPayout(bandId, bookingId),
    );
    return BookingPayout.fromJson(response.data!);
  }

  /// Add a payout adjustment to a booking.
  Future<void> addPayoutAdjustment(int bandId, int bookingId, Map<String, dynamic> body) async {
    await _dio.post(ApiEndpoints.mobileBookingPayoutAdjustments(bandId, bookingId), data: body);
  }

  /// Delete a payout adjustment from a booking.
  Future<void> deletePayoutAdjustment(int bandId, int bookingId, int adjustmentId) async {
    await _dio.delete(ApiEndpoints.mobileBookingPayoutAdjustment(bandId, bookingId, adjustmentId));
  }

  /// Add an individual (per-person) payout adjustment to a booking.
  Future<void> addMemberPayoutAdjustment(int bandId, int bookingId, Map<String, dynamic> body) async {
    await _dio.post(ApiEndpoints.mobileBookingPayoutMemberAdjustments(bandId, bookingId), data: body);
  }

  /// Delete an individual payout adjustment from a booking.
  Future<void> deleteMemberPayoutAdjustment(int bandId, int bookingId, int adjustmentId) async {
    await _dio.delete(ApiEndpoints.mobileBookingPayoutMemberAdjustment(bandId, bookingId, adjustmentId));
  }

  /// Set the active payout configuration for a booking.
  Future<void> updatePayoutConfiguration(int bandId, int bookingId, int configId) async {
    await _dio.put(ApiEndpoints.mobileBookingPayoutConfiguration(bandId, bookingId),
        data: {'payout_config_id': configId});
  }

  /// Update attendance status for a member on a booking event.
  Future<void> updateAttendance(int bandId, int bookingId, int eventId, int memberId, String status) async {
    await _dio.patch(ApiEndpoints.mobileEventMemberAttendance(bandId, bookingId, eventId, memberId),
        data: {'attendance_status': status});
  }
}

final bookingsRepositoryProvider = Provider<BookingsRepository>((ref) {
  return BookingsRepository(ref.watch(apiClientProvider).dio);
});
