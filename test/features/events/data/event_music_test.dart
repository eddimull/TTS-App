import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/events/data/client_requests_summary.dart';
import 'package:tts_bandmate/features/events/data/event_music.dart';
import 'package:tts_bandmate/features/events/data/rehearsal_prep.dart';
import 'package:tts_bandmate/features/rehearsals/data/models/rehearsal_schedule.dart';
import 'package:tts_bandmate/features/setlist/data/models/client_notes.dart';
import 'package:tts_bandmate/features/setlist_editor/data/models/event_setlist.dart';

SetlistEntry _song(int pos, {int? id, String? title, String? custom}) =>
    SetlistEntry(
        type: 'song',
        position: pos,
        songId: id,
        title: title,
        customTitle: custom);
SetlistEntry _break(int pos) => SetlistEntry(type: 'break', position: pos);

RehearsalSchedule _schedule(List<Map<String, dynamic>> rehearsals,
        {bool active = true}) =>
    RehearsalSchedule.fromJson({
      'id': 1,
      'name': 'Weekly',
      'active': active,
      'upcoming_rehearsals': rehearsals,
    });

void main() {
  group('songsToLearn', () {
    test('typed-in songs only, once each, in setlist order', () {
      final list = songsToLearn(EventSetlist(id: 1, status: 'draft', songs: [
        _song(1, id: 5, title: 'September'),
        _song(2, custom: 'Here for a Good Time'),
        _break(3),
        _song(4, custom: 'Boogie Wonderland'),
        _song(5, custom: 'here for a good time '),
        _song(6, custom: ''),
      ]));
      expect(list.map((e) => e.title),
          ['Here for a Good Time', 'Boogie Wonderland']);
      expect(list.every((e) => e.entry != null), isTrue);
    });

    test('nothing without a setlist or requests', () {
      expect(songsToLearn(null), isEmpty);
    });

    test('out-of-catalog requests count before there is a setlist', () {
      const requests = ClientRequestsSummary(
        mustPlay: [],
        doNotPlay: ['Wagon Wheel'],
        mustPlaySongs: [
          RequestedSong(title: 'September', artist: 'EWF', songId: 5),
          RequestedSong(title: 'Valerie', artist: 'Amy Winehouse'),
        ],
        ifTimeSongs: [RequestedSong(title: 'Mr. Brightside')],
      );
      final list = songsToLearn(null, requests);
      expect(list.map((e) => e.title), ['Valerie', 'Mr. Brightside']);
      expect(list.first.artist, 'Amy Winehouse');
      expect(list.first.entry, isNull);
    });

    test('a request already typed into the setlist is listed once', () {
      const requests = ClientRequestsSummary(
        mustPlay: [],
        doNotPlay: [],
        mustPlaySongs: [RequestedSong(title: "Don't Stop Believin'")],
      );
      final list = songsToLearn(
          EventSetlist(id: 1, status: 'draft', songs: [
            _song(1, custom: 'Dont Stop Believin'),
          ]),
          requests);
      expect(list, hasLength(1));
      expect(list.single.entry, isNotNull);
    });

    test('keeps non-Latin and mixed-script titles apart', () {
      final list = songsToLearn(EventSetlist(id: 1, status: 'draft', songs: [
        _song(1, custom: '新宝島'),
        _song(2, custom: '東京 Love'),
        _song(3, custom: '大阪 Love'),
        _song(4, custom: 'Café Olé'),
        _song(5, custom: '新宝島 '),
      ]));
      expect(list.map((e) => e.title),
          ['新宝島', '東京 Love', '大阪 Love', 'Café Olé']);
    });

    test('distinct non-Latin free-text requests are not merged', () {
      final music = EventMusic(
        clientNotes: ClientNotes.fromJson({
          'requests': [
            {'title': '東京 Love', 'kind': 'must_play'},
            {'title': '大阪 Love', 'kind': 'must_play'},
            {'title': 'Песня', 'kind': 'if_time'},
          ],
        }),
      );
      expect(music.toLearn.map((e) => e.title),
          ['大阪 Love', '東京 Love', 'Песня']);
      expect(music.gigSongCount, 3);
    });

    test('EventMusic.toLearn includes free-text requests', () {
      final music = EventMusic(
        clientNotes: ClientNotes.fromJson({
          'requests': [
            {'title': 'Valerie', 'kind': 'must_play'},
            {'title': 'Wagon Wheel', 'kind': 'do_not_play'},
          ],
        }),
      );
      expect(music.toLearn.map((e) => e.title), ['Valerie']);
    });
  });

  group('sameSongTitle', () {
    test('ignores case, apostrophes and punctuation', () {
      expect(sameSongTitle("Don't Stop Believin'", 'dont stop believin'),
          isTrue);
      expect(sameSongTitle('Mr. Brightside', 'mr brightside'), isTrue);
    });

    test('matches and separates titles in any script', () {
      expect(sameSongTitle('新宝島', '新宝島'), isTrue);
      expect(sameSongTitle('東京 Love', '大阪 Love'), isFalse);
      expect(sameSongTitle('Café', 'cafe'), isFalse);
      expect(sameSongTitle('', ''), isFalse);
    });
  });

  group('gigSongCount', () {
    final notes = ClientNotes.fromJson({
      'requests': [
        {'title': 'Valerie', 'kind': 'must_play'},
        {'title': 'Mr. Brightside', 'kind': 'if_time'},
        {'title': 'Wagon Wheel', 'kind': 'do_not_play'},
      ],
    });

    test('counts requested songs when there is no setlist', () {
      expect(EventMusic(clientNotes: notes).gigSongCount, 2);
    });

    test('counts requested songs when the setlist is empty', () {
      final music = EventMusic(
          setlist: const EventSetlist(id: 1, status: 'draft', songs: []),
          clientNotes: notes);
      expect(music.gigSongCount, 2);
    });

    test('uses the setlist once it has songs', () {
      final music = EventMusic(
          setlist: EventSetlist(id: 1, status: 'draft', songs: [
            _song(1, id: 5, title: 'September'),
          ]),
          clientNotes: notes);
      expect(music.gigSongCount, 1);
    });

    test('zero with neither', () {
      expect(const EventMusic().gigSongCount, 0);
    });
  });

  test('splitSets splits at breaks and skips empty sets', () {
    final sets = splitSets(EventSetlist(id: 1, status: 'ready', songs: [
      _break(0),
      _song(1, title: 'A'),
      _song(2, title: 'B'),
      _break(3),
      _break(4),
      _song(5, title: 'C'),
    ]));
    expect(sets.map((s) => s.number), [1, 2]);
    expect(sets[0].songs.map((e) => e.displayTitle), ['A', 'B']);
    expect(sets[1].songs.map((e) => e.displayTitle), ['C']);
  });

  test('mustPlaysOnSetlist ignores songs also marked do-not-play', () {
    const songs = [
      BandSongSummary(id: 1, title: 'A'),
      BandSongSummary(id: 2, title: 'B'),
      BandSongSummary(id: 3, title: 'C'),
    ];
    const requests =
        ClientSongRequests(mustPlayIds: {1, 2, 3}, doNotPlayIds: {3});
    final setlist = EventSetlist(id: 1, status: 'ready', songs: [
      _song(1, id: 1, title: 'A'),
      _song(2, id: 3, title: 'C'),
    ]);
    final summary = summarizeClientRequests(requests, songs);
    expect(mustPlaysOnSetlist(summary, setlist), 1);
    expect(mustPlaysOnSetlist(null, setlist), 0);
  });

  test('findCatalogSong ignores case and punctuation', () {
    const songs = [
      BandSongSummary(id: 1, title: "Isn't She Lovely"),
      BandSongSummary(id: 2, title: 'Forever and Ever, Amen'),
    ];
    expect(findCatalogSong('isnt she lovely', songs)?.id, 1);
    expect(findCatalogSong('Forever and Ever Amen', songs)?.id, 2);
    expect(findCatalogSong('Shout', songs), isNull);
    expect(findCatalogSong('', songs), isNull);
  });

  test('EventMusic.hasContent needs songs or picks', () {
    expect(const EventMusic().hasContent, isFalse);
    expect(
        EventMusic(
            setlist: EventSetlist(id: 1, status: 'draft', songs: [
          _song(1, id: 1),
        ])).hasContent,
        isTrue);
  });

  group('rehearsalsBefore', () {
    final now = DateTime(2026, 10, 30, 9);
    final gig = DateTime(2026, 11, 7);

    test('soonest first, between today and the day before the gig', () {
      final list = rehearsalsBefore([
        _schedule([
          {'id': 1, 'date': '2026-11-03', 'time': '19:00'},
          {'id': 2, 'date': '2026-10-29', 'time': '19:00'}, // past
          {'id': 3, 'date': '2026-11-07', 'time': '10:00'}, // gig day
          {'id': 4, 'date': '2026-10-30', 'time': '19:00'}, // today
          {'id': 5, 'date': '2026-11-05', 'is_cancelled': true},
        ]),
      ], gig, now);
      expect(list.map((r) => r.id), [4, 1]);
    });

    test('virtual rehearsals count when they have a key', () {
      final list = rehearsalsBefore([
        _schedule([
          {'date': '2026-11-02', 'is_virtual': true, 'event_key': 'v-1'},
          {'date': '2026-11-01', 'is_virtual': true},
        ]),
      ], gig, now);
      expect(list.single.eventKey, 'v-1');
    });

    test('inactive schedules are left out', () {
      expect(
          rehearsalsBefore([
            _schedule([
              {'id': 1, 'date': '2026-11-03'}
            ], active: false)
          ], gig, now),
          isEmpty);
    });
  });

  group('appendLearnLine', () {
    final gig = DateTime(2026, 11, 7);

    test('appends a line to existing notes', () {
      final r = appendLearnLine(
        notes: 'Bring the PA',
        eventTitle: 'Terreson Wedding',
        eventDate: gig,
        titles: ['Here for a Good Time', 'Boogie Wonderland'],
      )!;
      expect(
          r.notes,
          'Bring the PA\n'
          'Learn for Terreson Wedding (Nov 7): Here for a Good Time, '
          'Boogie Wonderland');
      expect(r.added, ['Here for a Good Time', 'Boogie Wonderland']);
    });

    test('skips songs already in the notes', () {
      final r = appendLearnLine(
        notes: 'Learn for Terreson Wedding (Nov 7): Here for a Good Time',
        eventTitle: 'Terreson Wedding',
        eventDate: gig,
        titles: ['here for a good time', 'Boogie Wonderland'],
      )!;
      expect(r.added, ['Boogie Wonderland']);
      expect(r.notes.split('\n').last,
          'Learn for Terreson Wedding (Nov 7): Boogie Wonderland');
    });

    test('null when everything is already there', () {
      expect(
        appendLearnLine(
          notes: 'Boogie Wonderland',
          eventTitle: 'T',
          eventDate: gig,
          titles: ['Boogie Wonderland'],
        ),
        isNull,
      );
    });

    test('empty notes get just the line', () {
      expect(
        appendLearnLine(
                notes: null, eventTitle: 'T', eventDate: gig, titles: ['A'])!
            .notes,
        'Learn for T (Nov 7): A',
      );
    });
  });

  test('rehearsalLabel', () {
    final s = _schedule([
      {'id': 1, 'date': '2026-11-03', 'time': '19:00'},
      {'id': 2, 'date': '2026-11-04'},
    ]).upcomingRehearsals;
    expect(rehearsalLabel(s[0]), 'Tue, Nov 3, 7:00 PM');
    expect(rehearsalLabel(s[1]), 'Wed, Nov 4');
  });

  test('danceLabel turns keys into words', () {
    expect(danceLabel('first_dance'), 'First dance');
    expect(danceLabel('father_daughter'), 'Father daughter');
    expect(danceLabel('Mother-son'), 'Mother-son');
  });

  test('isPlaceholderSong spots unpicked songs', () {
    for (final s in [
      'TBD',
      'tba',
      'N/A',
      'na',
      'none',
      '?',
      '--',
      '',
      null,
      'To be determined'
    ]) {
      expect(isPlaceholderSong(s), isTrue, reason: '$s');
    }
    expect(isPlaceholderSong('Forever and Ever, Amen'), isFalse);
    expect(isPlaceholderSong('Nonesuch'), isFalse);
  });

  group('mustPlaysOnSetlist with free-text requests', () {
    const catalog = [
      BandSongSummary(id: 1, title: 'September'),
      BandSongSummary(id: 2, title: 'Casanova'),
    ];
    const requests = ClientSongRequests(mustPlayIds: {1}, doNotPlayIds: {});

    test('counts by id or title, each song once', () {
      final setlist = EventSetlist(id: 1, status: 'draft', songs: [
        _song(1, id: 1, title: 'September'),
        _song(2, id: 2, title: 'Casanova'),
        _song(3, custom: 'Atomic Dog'),
      ]);
      const notes = ClientNotes(requests: [
        // Also picked: one song, not two.
        ClientRequest(title: 'September', kind: ClientRequestKind.mustPlay),
        ClientRequest(
            title: 'Casanova', kind: ClientRequestKind.mustPlay, songId: 2),
        ClientRequest(title: 'atomic dog', kind: ClientRequestKind.mustPlay),
        ClientRequest(title: 'Baby Got Back', kind: ClientRequestKind.mustPlay),
      ]);
      final summary = summarizeClientRequests(requests, catalog, notes: notes)!;
      expect(summary.mustPlay, hasLength(4));
      expect(mustPlaysOnSetlist(summary, setlist), 3);
    });

    test('a catalog request matches a typed-in setlist entry by title', () {
      final setlist = EventSetlist(id: 1, status: 'draft', songs: [
        _song(1, custom: 'Casanova'),
      ]);
      const notes = ClientNotes(requests: [
        ClientRequest(
            title: 'Casanova', kind: ClientRequestKind.mustPlay, songId: 2),
      ]);
      final summary = summarizeClientRequests(null, catalog, notes: notes)!;
      expect(mustPlaysOnSetlist(summary, setlist), 1);
    });
  });

  test('free-text requests alone give the event music content', () {
    const music = EventMusic(
      clientNotes: ClientNotes(requests: [
        ClientRequest(title: 'Atomic Dog', kind: ClientRequestKind.mustPlay),
      ]),
    );
    expect(music.hasContent, isTrue);
    expect(music.requestsSummary?.mustPlay, ['Atomic Dog']);
  });
}
