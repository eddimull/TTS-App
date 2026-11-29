import '../../setlist/data/models/client_notes.dart';
import '../../setlist_editor/data/models/event_setlist.dart';
import 'client_requests_summary.dart';

/// Everything the Music tab and Music page read from the event's setlist
/// endpoint: the setlist, the band's catalog, the client's picks and the
/// requests the AI read from the questionnaire's free text.
class EventMusic {
  const EventMusic({
    this.setlist,
    this.bandSongs = const [],
    this.requests,
    this.clientNotes,
    this.canWrite = false,
  });

  final EventSetlist? setlist;
  final List<BandSongSummary> bandSongs;
  final ClientSongRequests? requests;
  final ClientNotes? clientNotes;
  final bool canWrite;

  /// The client's song-picker picks and the free-text requests read from
  /// the questionnaire, resolved to song names; null when there are none.
  ClientRequestsSummary? get requestsSummary =>
      summarizeClientRequests(requests, bandSongs, notes: clientNotes);

  int get songCount => setlist?.songCount ?? 0;

  /// Songs on this gig: the setlist's, or until it has any, the songs the
  /// client asked to hear (must-play and if-time, catalog or not).
  int get gigSongCount {
    if (songCount > 0) return songCount;
    final r = requestsSummary;
    return (r?.mustPlaySongs.length ?? 0) + (r?.ifTimeSongs.length ?? 0);
  }

  /// Worth a Music tab: setlist songs or client requests.
  bool get hasContent => songCount > 0 || requestsSummary != null;

  List<SongToLearn> get toLearn => songsToLearn(setlist, requestsSummary);
}

/// A song on this gig the band's catalog doesn't have: a typed-in setlist
/// entry ([entry] set) or a client request.
class SongToLearn {
  const SongToLearn({required this.title, this.artist, this.entry});

  factory SongToLearn.fromEntry(SetlistEntry e) =>
      SongToLearn(title: e.displayTitle, artist: e.displayArtist, entry: e);

  final String title;
  final String? artist;
  final SetlistEntry? entry;
}

/// Songs on this gig that aren't in the catalog, once each (by title,
/// ignoring case and punctuation): typed-in setlist entries in setlist
/// order, then must-play and if-time requests the catalog doesn't have.
/// Do-not-play requests are never to learn.
List<SongToLearn> songsToLearn(
  EventSetlist? setlist, [
  ClientRequestsSummary? requests,
]) {
  final seen = <String>{};
  bool fresh(String title) {
    final k = normalizeSongTitle(title);
    return k.isNotEmpty && seen.add(k);
  }

  return [
    for (final e in setlist?.songs ?? const <SetlistEntry>[])
      if (e.isCustom && fresh(e.displayTitle)) SongToLearn.fromEntry(e),
    for (final r in [
      ...?requests?.mustPlaySongs,
      ...?requests?.ifTimeSongs,
    ])
      if (r.songId == null && fresh(r.title))
        SongToLearn(title: r.title, artist: r.artist),
  ];
}

/// One set of the setlist: the songs between breaks.
class SetlistSet {
  const SetlistSet(this.number, this.songs);
  final int number;
  final List<SetlistEntry> songs;
}

/// Splits the setlist into sets at its breaks, skipping empty sets.
List<SetlistSet> splitSets(EventSetlist setlist) {
  final sets = <SetlistSet>[];
  var current = <SetlistEntry>[];
  void close() {
    if (current.isNotEmpty) sets.add(SetlistSet(sets.length + 1, current));
    current = [];
  }

  final ordered = [...setlist.songs]
    ..sort((a, b) => a.position.compareTo(b.position));
  for (final e in ordered) {
    if (e.isBreak) {
      close();
    } else {
      current.add(e);
    }
  }
  close();
  return sets;
}

/// How many of the summary's must-play songs are already on the setlist:
/// by catalog id, or by title (ignoring case and punctuation) for typed-in
/// setlist entries and requests the catalog doesn't have. Counts the same
/// songs as [ClientRequestsSummary.mustPlay], so it never exceeds it.
int mustPlaysOnSetlist(ClientRequestsSummary? summary, EventSetlist? setlist) {
  if (summary == null || setlist == null) return 0;
  final songs = [
    for (final e in setlist.songs)
      if (!e.isBreak) e
  ];
  return summary.mustPlaySongs
      .where((r) => songs.any((e) =>
          (r.songId != null && e.songId == r.songId) ||
          sameSongTitle(e.displayTitle, r.title)))
      .length;
}

final _nonWord = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

/// A song title reduced for matching: lowercased, apostrophes dropped and
/// everything but letters, marks and digits (in any script) collapsed to
/// single spaces. "Don't Stop Believin'" → "dont stop believin".
String normalizeSongTitle(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r"['’]"), '')
    .replaceAll(_nonWord, ' ')
    .trim();

/// Whether two song titles match, ignoring case and punctuation.
bool sameSongTitle(String a, String b) {
  final na = normalizeSongTitle(a);
  return na.isNotEmpty && na == normalizeSongTitle(b);
}

/// The catalog song with this title (ignoring case and punctuation), if any.
BandSongSummary? findCatalogSong(String title, List<BandSongSummary> songs) {
  for (final s in songs) {
    if (sameSongTitle(s.title, title)) return s;
  }
  return null;
}

/// "first_dance" → "First dance".
String danceLabel(String raw) {
  final t = raw.replaceAll('_', ' ').trim();
  return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
}

final _placeholder = RegExp(
    r'^(tbd|tba|n/?a|none|unknown|to be (determined|decided|announced)|-+|\?+)\.?$',
    caseSensitive: false);

/// A dance song that hasn't been picked yet ("TBD", "N/A", blank).
bool isPlaceholderSong(String? song) {
  final t = (song ?? '').trim();
  return t.isEmpty || _placeholder.hasMatch(t);
}
