import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/core_providers.dart';
import 'models/event_detail.dart';
import 'models/event_summary.dart';
import 'models/sub_entry.dart';

class EventsRepository {
  EventsRepository(this._dio);

  final Dio _dio;

  /// Parses the events-list payload. Shared by live fetches and the offline
  /// cache so both go through identical decoding.
  static List<EventSummary> parseBandEvents(Map<String, dynamic> data) {
    final rawList = data['events'] as List<dynamic>? ?? [];
    return rawList
        .cast<Map<String, dynamic>>()
        .map(EventSummary.fromJson)
        .toList();
  }

  /// Parses the event-detail payload (same sharing rationale).
  static EventDetail parseEventDetail(Map<String, dynamic> data) =>
      EventDetail.fromJson(data['event'] as Map<String, dynamic>);

  /// Fetches the list of events for [bandId].
  ///
  /// Optional [from] and [to] are ISO date strings used to filter the range,
  /// e.g. "2026-04-01".
  Future<List<EventSummary>> getBandEvents(
    int bandId, {
    String? from,
    String? to,
  }) async =>
      (await getBandEventsRaw(bandId, from: from, to: to)).parsed;

  /// Like [getBandEvents] but also returns the raw response JSON so callers
  /// can persist it verbatim (the models have no `toJson`).
  Future<({List<EventSummary> parsed, Map<String, dynamic> raw})>
      getBandEventsRaw(
    int bandId, {
    String? from,
    String? to,
  }) async {
    final queryParams = <String, String>{};
    if (from != null) queryParams['from'] = from;
    if (to != null) queryParams['to'] = to;

    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileBandEvents(bandId),
      queryParameters: queryParams.isEmpty ? null : queryParams,
    );

    final data = response.data!;
    return (parsed: parseBandEvents(data), raw: data);
  }

  /// Fetches the full detail for the event identified by [key].
  Future<EventDetail> getEventDetail(String key) async =>
      (await getEventDetailRaw(key)).parsed;

  /// Like [getEventDetail] but also returns the raw response JSON.
  Future<({EventDetail parsed, Map<String, dynamic> raw})> getEventDetailRaw(
      String key) async {
    final response = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileEventDetail(key),
    );

    final data = response.data!;
    return (parsed: parseEventDetail(data), raw: data);
  }

  /// Update an existing event's fields. All parameters are optional;
  /// only keys with non-null values are sent in the payload.
  ///
  /// Mirrors the backend's `Mobile/UpdateBookingEventRequest` shape.
  Future<void> updateEvent(
    String key, {
    String? title,
    String? date,
    String? startTime,
    String? endTime,
    String? venueName,
    String? venueAddress,
    String? price,
    String? notes,
    String? attire,
    List<EventTimelineEntry>? timeline,
    bool? isPublic,
    bool? outside,
    bool? backlineProvided,
    bool? productionNeeded,
    Map<String, dynamic>? wedding,
  }) async {
    final body = <String, dynamic>{
      if (title != null) 'title': title,
      if (date != null) 'date': date,
      if (startTime != null) 'start_time': startTime,
      if (endTime != null) 'end_time': endTime,
      if (venueName != null) 'venue_name': venueName,
      if (venueAddress != null) 'venue_address': venueAddress,
      if (price != null) 'price': price,
      if (notes != null) 'notes': notes,
      // additional_data fields. The backend keys each off `$request->has(...)`,
      // so include them only when the screen has a real value to send (the
      // four toggles are nullable on the model — null means "this event
      // doesn't track this field").
      if (attire != null) 'attire': attire,
      if (isPublic != null) 'is_public': isPublic,
      if (outside != null) 'outside': outside,
      if (backlineProvided != null) 'backline_provided': backlineProvided,
      if (productionNeeded != null) 'production_needed': productionNeeded,
      // Timeline replaces the stored list wholesale (matches backend semantics
      // in EventDataService::applyAdditionalData). Pass an empty list to clear.
      if (timeline != null)
        'timeline': timeline
            .map((e) => {'title': e.title, 'time': e.time, 'end': e.end})
            .toList(),
      // Wedding sub-object: send only for events that have a wedding block.
      // Shape mirrors UpdateEventRequest: {onsite: bool?, dances: [{title, data}]}.
      if (wedding != null) 'wedding': wedding,
    };
    await _dio.patch<void>(ApiEndpoints.mobileUpdateEvent(key), data: body);
  }

  /// Uploads a single file attachment for the event identified by [key].
  Future<EventAttachment> uploadAttachment(
    String key, {
    required List<int> bytes,
    required String filename,
  }) async {
    final formData = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: filename),
    });
    final response = await _dio.post<Map<String, dynamic>>(
      ApiEndpoints.mobileEventAttachments(key),
      data: formData,
    );
    return EventAttachment.fromJson(
      response.data!['attachment'] as Map<String, dynamic>,
    );
  }

  /// Deletes the attachment with [attachmentId] from the event identified by [key].
  Future<void> deleteAttachment(String key, int attachmentId) async {
    await _dio.delete<void>(
      ApiEndpoints.mobileDeleteEventAttachment(key, attachmentId),
    );
  }

  /// Fetches the substitute call list for a given role on [eventKey].
  Future<List<SubEntry>> fetchSubs(String eventKey, int bandRoleId) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      ApiEndpoints.mobileEventSubs(eventKey),
      queryParameters: {'band_role_id': bandRoleId},
    );
    final raw = resp.data!['subs'] as List;
    return raw.cast<Map<String, dynamic>>().map(SubEntry.fromJson).toList();
  }

  /// Assigns or clears a substitute for a roster slot on [eventKey].
  ///
  /// [memberId] is the EventMember id. Pass 0 when the slot has no EventMember
  /// row yet (synthetic unfilled slot) — in that case [slotId] is required.
  ///
  /// Pass [clear] = true to remove the current sub.
  /// Pass [rosterMemberId] to assign from the call list.
  /// Pass [name] (and optionally [email]) to assign a custom sub.
  Future<void> assignSub(
    String eventKey,
    int memberId, {
    int? slotId,
    int? rosterMemberId,
    String? name,
    String? email,
    bool clear = false,
  }) async {
    final body = <String, dynamic>{};
    if (slotId != null) body['slot_id'] = slotId;
    if (clear) {
      body['clear'] = true;
    } else if (rosterMemberId != null) {
      body['roster_member_id'] = rosterMemberId;
    } else if (name != null) {
      body['name'] = name;
      if (email != null) body['email'] = email;
    }
    await _dio.post<void>(
      ApiEndpoints.mobileEventMemberSub(eventKey, memberId),
      data: body,
    );
  }
}

final eventsRepositoryProvider = Provider<EventsRepository>((ref) {
  return EventsRepository(ref.watch(apiClientProvider).dio);
});
