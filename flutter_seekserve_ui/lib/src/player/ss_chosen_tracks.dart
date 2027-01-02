import 'package:media_kit/media_kit.dart';

import 'ss_reopen_memory.dart';
import 'ss_strings.dart';
import 'ss_subtitle_choice.dart';

/// Asks a player for the tracks chosen, each time it opens the stream.
///
/// mpv numbers the tracks as they come: a subtitle of another file, added
/// before the film lists its own, would take the number of one of them (app
/// #605). So it is kept in the memory at once, and asked for only then.
class SsChosenTracks {
  SsChosenTracks(this._player, this._keeps, {required this.onWaiting});

  final Player _player;
  final SsReopenMemory _keeps;

  /// Told the subtitle file that waits for the film's tracks; null once none
  /// does.
  final void Function(SubtitleTrack? file) onWaiting;

  /// The film open now has listed its tracks. Not read from the player: at
  /// the end of the film media_kit forgets them.
  bool _listed = false;

  /// The subtitle last asked of the player since it opened the stream: what
  /// it says it draws comes later.
  String? _asked;

  /// The files of subtitles asked of this player: one may say that it does
  /// not open when another is already chosen.
  final Set<String> _files = {};

  /// Whether [error] is of a file of subtitles asked, not of [film] (app
  /// #768). A server that is also the film's may have refused either: it stays
  /// an error (app #770).
  bool isOfAFile(String error, {required String film}) => _files.any((file) =>
      ssSaysNotOpened(error, file) ||
      (ssSaysNotReached(error, file) && !ssSaysNotReached(error, film)));

  /// The player is about to open the stream again.
  void opens() {
    _listed = false;
    _asked = null;
  }

  /// Somebody chose [track]. For a file that waits it comes back at once.
  Future<void> useSubtitle(SubtitleTrack track) async {
    _keeps.chosen(subtitle: track);
    final waits = track.uri && !_listed;
    onWaiting(waits ? track : null);
    if (!waits) await _ask(track);
  }

  /// Puts the tracks chosen back in the film just opened, as it lists its own:
  /// with the pieces slow to come that can take minutes, and it may list some
  /// later than others. Read as late as possible: what the person chose
  /// meanwhile counts. Until [current] says that another opening came.
  Future<void> putBack(bool Function() current) async {
    try {
      // At once, or the film's default one shows.
      if (ssIsNoTrack(_keeps.subtitle.id)) await _putSubtitleBack(const Tracks());
      Tracks? film;
      var missing = true;
      while (missing) {
        film = await _listedAfter(film);
        if (!current()) return;
        _listed = true;
        final audio = await _putAudioBack(film);
        if (!current()) return;
        final subtitle = await _putSubtitleBack(film);
        if (!current()) return;
        missing = !audio || !subtitle;
      }
    } on StateError {
      // The player was disposed while waiting.
    } on AssertionError {
      // The same, with a track asked.
    }
  }

  Future<Tracks> _listedAfter(Tracks? before) async {
    bool isNew(Tracks film) => !identical(film, before) && ssTracksLoaded(film);
    final now = _player.state.tracks;
    return isNew(now) ? now : _player.stream.tracks.firstWhere(isNew);
  }

  /// Whether [film] is not missing the audio chosen.
  Future<bool> _putAudioBack(Tracks film) async {
    if (ssIsAutomaticTrack(_keeps.audio.id)) return true;
    final audio = _keeps.audioIn(film);
    if (audio != null && _player.state.track.audio.id != audio.id) await _player.setAudioTrack(audio);
    return audio != null;
  }

  /// Whether [film] is not missing the subtitle chosen.
  Future<bool> _putSubtitleBack(Tracks film) async {
    final chosen = _keeps.subtitle.id;
    if (ssIsAutomaticTrack(chosen) || chosen == _asked) return true;
    final subtitle = _keeps.subtitleIn(film);
    if (subtitle == null) return false;
    await _ask(subtitle);
    if (_keeps.subtitle.id == chosen) onWaiting(null);
    return true;
  }

  Future<void> _ask(SubtitleTrack track) {
    _asked = track.id;
    if (track.uri) _files.add(track.id);
    return _player.setSubtitleTrack(track);
  }
}
