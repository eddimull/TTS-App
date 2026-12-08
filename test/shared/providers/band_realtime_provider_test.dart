import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tts_bandmate/core/network/pusher_connection.dart';
import 'package:tts_bandmate/features/bookings/data/bookings_cache_storage.dart';
import 'package:tts_bandmate/features/bookings/providers/booking_payout_provider.dart';
import 'package:tts_bandmate/features/finances/providers/finances_provider.dart';
import 'package:tts_bandmate/features/bookings/providers/bookings_provider.dart';
import 'package:tts_bandmate/features/bookings/providers/bookings_window_provider.dart';
import 'package:tts_bandmate/features/bookings/providers/contract_amendments_provider.dart';
import 'package:tts_bandmate/features/chat/providers/conversations_provider.dart';
import 'package:tts_bandmate/features/chat/providers/topic_thread_provider.dart';
import 'package:tts_bandmate/features/dashboard/providers/dashboard_provider.dart';
import 'package:tts_bandmate/features/events/providers/attire_chips_provider.dart';
import 'package:tts_bandmate/features/events/providers/event_music_provider.dart';
import 'package:tts_bandmate/features/events/providers/events_provider.dart';
import 'package:tts_bandmate/features/library/providers/library_provider.dart';
import 'package:tts_bandmate/features/lodging/providers/lodging_provider.dart';
import 'package:tts_bandmate/features/media/providers/media_provider.dart';
import 'package:tts_bandmate/features/search/providers/music_provider.dart';
import 'package:tts_bandmate/features/personnel/providers/rosters_provider.dart';
import 'package:tts_bandmate/features/questionnaires/providers/questionnaire_instances_provider.dart';
import 'package:tts_bandmate/features/questionnaires/providers/questionnaires_provider.dart';
import 'package:tts_bandmate/shared/providers/band_realtime_provider.dart';
import 'package:tts_bandmate/shared/providers/selected_band_provider.dart';

class FakeSelectedBand extends SelectedBandNotifier {
  FakeSelectedBand(this.initial);
  final int? initial;

  @override
  Future<int?> build() async => initial;

  void set(int? id) => state = AsyncValue.data(id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> subscribedChannels;
  late List<String> unsubscribedChannels;
  late PusherJsonHandler? capturedHandler;
  late List<ProviderOrFamily> invalidated;
  late FakeSelectedBand fakeBand;
  late BookingsCacheStorage cacheStorage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    cacheStorage = BookingsCacheStorage(await SharedPreferences.getInstance());
  });

  ProviderContainer makeContainer({int? bandId = 7}) {
    subscribedChannels = [];
    unsubscribedChannels = [];
    capturedHandler = null;
    invalidated = [];
    fakeBand = FakeSelectedBand(bandId);
    final container = ProviderContainer(overrides: [
      selectedBandProvider.overrideWith(() => fakeBand),
      bandRealtimeDebounceProvider.overrideWithValue(Duration.zero),
      providerInvalidatorProvider.overrideWithValue((p) => invalidated.add(p)),
      bookingsCacheStorageProvider.overrideWithValue(cacheStorage),
      bandChannelBinderProvider.overrideWithValue((channel, onEvent) async {
        subscribedChannels.add(channel);
        capturedHandler = onEvent;
        return () async => unsubscribedChannels.add(channel);
      }),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  /// Activates the provider and lets the async subscribe settle.
  Future<void> activate(ProviderContainer c) async {
    c.read(bandRealtimeProvider);
    await c.read(selectedBandProvider.future);
    await Future<void>.delayed(Duration.zero);
  }

  test('subscribes to the selected band channel', () async {
    final c = makeContainer();
    await activate(c);

    expect(subscribedChannels, ['private-band.7']);
    expect(c.read(bandRealtimeProvider), 7);
  });

  test('does not subscribe when no band is selected', () async {
    final c = makeContainer(bandId: null);
    await activate(c);

    expect(subscribedChannels, isEmpty);
    expect(c.read(bandRealtimeProvider), isNull);
  });

  test('resubscribes when the band changes', () async {
    final c = makeContainer();
    await activate(c);

    fakeBand.set(9);
    await Future<void>.delayed(Duration.zero);

    expect(unsubscribedChannels, ['private-band.7']);
    expect(subscribedChannels, ['private-band.7', 'private-band.9']);
    expect(c.read(bandRealtimeProvider), 9);
  });

  test('a burst of signals for one model invalidates its targets once',
      () async {
    final c = makeContainer();
    await activate(c);

    for (var i = 0; i < 3; i++) {
      capturedHandler!('band.data-changed',
          {'model': 'bookings', 'id': i, 'action': 'updated'});
    }
    await Future<void>.delayed(Duration.zero);

    expect(
        invalidated,
        containsAll(<ProviderOrFamily>[
          bandBookingsProvider,
          bookingDetailProvider,
          dashboardProvider,
        ]));
    expect(invalidated.length, invalidated.toSet().length,
        reason: 'burst must be debounced into one invalidation per target');
  });

  test('a bookings signal clears the bookings disk cache before invalidating',
      () async {
    final c = makeContainer();
    // Seed a cached window so we can prove the signal drops it.
    final now = DateTime(2026, 7, 7);
    cacheStorage.write(BookingsWindowCache(
      from: now,
      to: now,
      cachedAt: now,
      rawBookings: const [
        {'id': 621, 'name': 'stale name'},
      ],
    ));
    expect(cacheStorage.read(), isNotNull,
        reason: 'precondition: cache seeded');

    await activate(c);

    capturedHandler!('band.data-changed',
        {'model': 'bookings', 'id': 621, 'action': 'updated'});
    await Future<void>.delayed(Duration.zero);

    expect(cacheStorage.read(), isNull,
        reason: 'bookings signal must drop the disk cache so the window '
            'provider takes the cold path instead of flashing stale data');
    // The invalidation still happens alongside the cache clear.
    expect(invalidated, contains(bookingsWindowProvider));
  });

  test('cacheClearersFor maps only the disk-backed models', () {
    expect(cacheClearersFor('bookings'), hasLength(1));
    expect(cacheClearersFor('events'), isEmpty);
    expect(cacheClearersFor('payout'), isEmpty);
    expect(cacheClearersFor('unknown'), isEmpty);
  });

  test('unknown models and foreign event names are ignored', () async {
    final c = makeContainer();
    await activate(c);

    capturedHandler!('band.data-changed',
        {'model': 'mystery', 'id': 1, 'action': 'created'});
    capturedHandler!('some.other.event',
        {'model': 'bookings', 'id': 1, 'action': 'created'});
    await Future<void>.delayed(Duration.zero);

    expect(invalidated, isEmpty);
  });

  test('registry maps events, rehearsal, and event_member', () {
    expect(invalidationTargetsFor('events'), contains(bandEventsProvider));
    // A show's date sets when its balance is due.
    expect(invalidationTargetsFor('events'),
        containsAll([paymentsDueProvider, bookingDetailProvider]));
    expect(invalidationTargetsFor('payments'), contains(paymentsDueProvider));
    expect(invalidationTargetsFor('bookings'), contains(paymentsDueProvider));
    expect(invalidationTargetsFor('bookings'),
        contains(contractAmendmentsProvider));
    expect(
        invalidationTargetsFor('event_member'), contains(eventDetailProvider));
    expect(invalidationTargetsFor('rehearsal'), isNotEmpty);
    expect(invalidationTargetsFor('unknown'), isEmpty);
  });

  test(
      'registry maps lodging signals to lodging providers plus booking/event detail',
      () {
    final targets = invalidationTargetsFor('lodging');
    expect(targets, contains(lodgingsProvider));
    expect(targets, contains(lodgingDetailProvider));
    expect(targets, contains(bookingDetailProvider));
    expect(targets, contains(eventDetailProvider));
  });

  test('registry maps payments/payout signals to booking payout providers', () {
    expect(invalidationTargetsFor('payments'), contains(bookingPayoutProvider));
    expect(invalidationTargetsFor('payout_adjustment'), isNotEmpty);
    expect(invalidationTargetsFor('media_file'), contains(mediaListProvider));
    expect(invalidationTargetsFor('song'), contains(songsProvider));
    expect(invalidationTargetsFor('charts'), contains(chartDetailProvider));
    expect(invalidationTargetsFor('chart_uploads'), isNotEmpty);
  });

  test('roster signals invalidate personnel providers in addition to events',
      () {
    final targets = invalidationTargetsFor('roster');
    expect(targets, contains(bandEventsProvider));
    expect(targets, contains(rostersProvider));
    expect(targets, contains(rosterDetailProvider));
  });

  test('registry maps questionnaire signals to questionnaire providers', () {
    expect(invalidationTargetsFor('questionnaires'),
        contains(questionnairesProvider));
    expect(invalidationTargetsFor('questionnaires'),
        contains(questionnaireDetailProvider));

    final instanceTargets = invalidationTargetsFor('questionnaire_instances');
    expect(instanceTargets, contains(questionnaireInstancesProvider));
    expect(instanceTargets, contains(instanceDetailProvider));
    expect(instanceTargets, contains(bookingQuestionnairesProvider));
    expect(instanceTargets, contains(eligibleBookingsProvider));
    expect(instanceTargets, contains(questionnairesProvider));

    final responseTargets = invalidationTargetsFor('questionnaire_responses');
    expect(responseTargets, contains(instanceDetailProvider));
    expect(responseTargets, contains(questionnaireInstancesProvider));
  });

  test('event page signals reach the event page providers', () {
    for (final m in [
      'bookings',
      'media_file',
      'rehearsal',
      'event_attachment',
      'live_setlist_session',
      'roster_member',
      'roster_slot',
    ]) {
      expect(invalidationTargetsFor(m), contains(eventDetailProvider),
          reason: m);
    }
    for (final m in [
      'events',
      'event_setlist',
      'song',
      'questionnaire_responses',
    ]) {
      expect(invalidationTargetsFor(m), contains(eventMusicProvider),
          reason: m);
    }
    expect(invalidationTargetsFor('rehearsal'),
        contains(rehearsalsBeforeEventProvider));
    expect(
        invalidationTargetsFor('attire_chip'), contains(attireChipsProvider));
  });

  test('every registered model has targets, and resume covers them all', () {
    for (final m in allRegisteredModels) {
      expect(invalidationTargetsFor(m), isNotEmpty, reason: m);
    }
    expect(allRegisteredModels.toSet().length, allRegisteredModels.length);
  });

  test('resume retries the subscribe when the first one failed', () async {
    var attempts = 0;
    final band = FakeSelectedBand(7);
    final channels = <String>[];
    final container = ProviderContainer(overrides: [
      selectedBandProvider.overrideWith(() => band),
      bandRealtimeDebounceProvider.overrideWithValue(Duration.zero),
      providerInvalidatorProvider.overrideWithValue((p) {}),
      bandChannelBinderProvider.overrideWithValue((channel, onEvent) async {
        if (attempts++ == 0) throw StateError('offline');
        channels.add(channel);
        return () async {};
      }),
    ]);
    addTearDown(container.dispose);

    container.read(bandRealtimeProvider);
    await container.read(selectedBandProvider.future);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(bandRealtimeProvider), isNull);

    final binding = TestWidgetsFlutterBinding.instance;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(channels, ['private-band.7']);
    expect(container.read(bandRealtimeProvider), 7);
  });

  test('rapid band switch during in-flight subscribe does not leak', () async {
    // A binder whose future we control by hand, per call, so the race
    // window inside _resubscribe (the await between "null out the old
    // unsubscribe" and "store the new one") is genuinely exercised rather
    // than settled-before-the-next-action.
    final calls = <String>[];
    final completers = <String, Completer<Future<void> Function()?>>{};
    final unsubscribed = <String>[];

    fakeBand = FakeSelectedBand(7);
    final container = ProviderContainer(overrides: [
      selectedBandProvider.overrideWith(() => fakeBand),
      bandRealtimeDebounceProvider.overrideWithValue(Duration.zero),
      providerInvalidatorProvider.overrideWithValue((p) {}),
      bandChannelBinderProvider.overrideWithValue((channel, onEvent) {
        calls.add(channel);
        final completer = Completer<Future<void> Function()?>();
        completers[channel] = completer;
        return completer.future;
      }),
    ]);
    addTearDown(container.dispose);

    container.read(bandRealtimeProvider);
    await container.read(selectedBandProvider.future);
    // First _resubscribe (band 7) is now awaiting the binder future.
    expect(calls, ['private-band.7']);

    // Switch bands before call 1 (band 7) resolves — this fires a second,
    // concurrent _resubscribe(9) from the ref.listen callback.
    fakeBand.set(9);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['private-band.7', 'private-band.9']);

    // Resolve call 2 (band 9) FIRST, then call 1 (band 7) — the classic
    // "loser resolves last" interleaving that used to overwrite the
    // winner's state and leak the loser's subscription.
    completers['private-band.9']!
        .complete(() async => unsubscribed.add('private-band.9'));
    await Future<void>.delayed(Duration.zero);

    completers['private-band.7']!
        .complete(() async => unsubscribed.add('private-band.7'));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    // The stale band-7 subscription must have been torn down immediately
    // (no leak) instead of being stored or left dangling.
    expect(unsubscribed, contains('private-band.7'));
    // The winner (band 9, the newest generation) owns state.
    expect(container.read(bandRealtimeProvider), 9);
    // Both calls were genuinely made (order recorded), confirming the
    // interleaving happened rather than being short-circuited.
    expect(calls, ['private-band.7', 'private-band.9']);
  });

  test('dispose during in-flight subscribe does not throw', () async {
    final completers = <String, Completer<Future<void> Function()?>>{};
    final unsubscribed = <String>[];

    fakeBand = FakeSelectedBand(7);
    final container = ProviderContainer(overrides: [
      selectedBandProvider.overrideWith(() => fakeBand),
      bandRealtimeDebounceProvider.overrideWithValue(Duration.zero),
      providerInvalidatorProvider.overrideWithValue((p) {}),
      bandChannelBinderProvider.overrideWithValue((channel, onEvent) {
        final completer = Completer<Future<void> Function()?>();
        completers[channel] = completer;
        return completer.future;
      }),
    ]);

    container.read(bandRealtimeProvider);
    await container.read(selectedBandProvider.future);

    // Dispose the container while _resubscribe is still awaiting the
    // binder future — the in-flight continuation must not write `state`
    // after disposal (that throws in Riverpod).
    container.dispose();

    // Now let the stale subscribe resolve — this must not surface an
    // exception (a post-dispose `state =` write would throw synchronously
    // inside the continuation, which `flutter test` reports as a failure).
    completers['private-band.7']!
        .complete(() async => unsubscribed.add('private-band.7'));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    // The late subscription must still be torn down (no leak) even though
    // the provider is gone.
    expect(unsubscribed, contains('private-band.7'));
  });

  test(
      'throwing binder is swallowed (fire-and-forget resubscribe), state stays null',
      () async {
    final band = FakeSelectedBand(7);
    final container = ProviderContainer(overrides: [
      selectedBandProvider.overrideWith(() => band),
      bandRealtimeDebounceProvider.overrideWithValue(Duration.zero),
      providerInvalidatorProvider.overrideWithValue((p) {}),
      bandChannelBinderProvider.overrideWithValue(
        (channel, onEvent) async => throw StateError('socket init failed'),
      ),
    ]);
    addTearDown(container.dispose);

    container.read(bandRealtimeProvider);
    await container.read(selectedBandProvider.future);
    // Let the failed subscribe settle: the error must be caught inside
    // _resubscribe (fire-and-forget call site), not become an unhandled
    // zone error that fails this test.
    await Future<void>.delayed(Duration.zero);

    expect(container.read(bandRealtimeProvider), isNull);
  });

  test('message signal invalidates chat + topic + dashboard providers',
      () async {
    final c = makeContainer();
    await activate(c);

    capturedHandler!('band.data-changed',
        {'model': 'message', 'id': 1, 'action': 'created'});
    await Future<void>.delayed(Duration.zero);

    expect(
        invalidated,
        containsAll(<ProviderOrFamily>[
          chatConversationsProvider,
          topicThreadProvider,
          dashboardProvider,
        ]));
  });
}
