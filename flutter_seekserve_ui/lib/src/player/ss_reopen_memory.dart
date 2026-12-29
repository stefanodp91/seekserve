import 'dart:async';

import 'package:media_kit/media_kit.dart';

/// Whether nobody chose the track with this [id]: the file's own default.
bool ssIsAutomaticTrack(String id) => id == 'auto';

/// Whether the track with this [id] is none: turned off.
bool ssIsNoTrack(String id) => id == 'no';

/// What a stream opened again keeps of the player before it (app BUG-836):
/// the tracks chosen, and playing or not.
///
/// The player cannot say it. media_kit's `open()` first stops it: it then
/// says it is paused, and on the automatic tracks until the new file lists
/// its own, which can be long after `open()` came back; the end of the film
/// does the same. And what is asked during `open()` waits for its turn. So a
/// choice is kept as soon as it is made. One memory for one player.
class SsReopenMemory {
  /// Of a player that plays as it opens, or is there [paused].
  SsReopenMemory({bool paused = false}) : _openedPaused = paused, _play = !paused;

  /// The film opened paused, for somebody to play it (app #635).
  final bool _openedPaused;

  AudioTrack _audio = AudioTrack.auto();
  SubtitleTrack _subtitle = SubtitleTrack.auto();
  bool _play;

  /// How many of the plays and pauses asked the player has not done yet: until
  /// their turn comes it says what it did before (app #605).
  int _pending = 0;

  AudioTrack get audio => _audio;
  SubtitleTrack get subtitle => _subtitle;

  /// Whether the stream opened again plays.
  bool get play => _play;

  /// A track asked of the player, or that it says it uses: an automatic one
  /// says nothing of what was chosen before.
  void chosen({AudioTrack? audio, SubtitleTrack? subtitle}) {
    if (audio != null && !ssIsAutomaticTrack(audio.id)) _audio = audio;
    if (subtitle != null && !ssIsAutomaticTrack(subtitle.id)) _subtitle = subtitle;
  }

  /// A pause (or play) asked, by whoever: the person, the app, the system.
  /// [done] ends when the player did it, or could not.
  void askedToPlay(bool play, [Future<void>? done]) {
    _play = play;
    _waitFor(done);
  }

  /// Play or pause asked, whichever the player is not doing: [playing] is what
  /// it does now, null while the stream opens. [done] as for [askedToPlay].
  void askedToPlayOrPause({bool? playing, Future<void>? done}) {
    // It stops by itself at the end of the film.
    if (_pending == 0 && playing != null) _play = playing;
    _play = !_play;
    _waitFor(done);
  }

  void _waitFor(Future<void>? done) {
    if (done == null) return;
    _pending++;
    unawaited(done.whenComplete(() => _pending--));
  }

  /// The memory of the player that tries this film again: paused only if the
  /// film opened so and nobody played it since.
  SsReopenMemory next() => SsReopenMemory(paused: _openedPaused && !_play);

  /// The stream is about to open again. The player [playing] or not counts,
  /// unless it is already [reopening], or has not done yet what it was asked:
  /// then what was asked does.
  void reopens({required bool playing, required bool reopening}) {
    if (!reopening && _pending == 0) _play = playing;
  }

  /// The chosen audio track; null when nobody chose one, or [film], the tracks
  /// a file listed, does not have it.
  AudioTrack? audioIn(Tracks film) =>
      !ssIsAutomaticTrack(_audio.id) && film.audio.any((t) => t.id == _audio.id) ? _audio : null;

  /// The chosen subtitle, as [audioIn]: one of another file is never missing.
  SubtitleTrack? subtitleIn(Tracks film) =>
      !ssIsAutomaticTrack(_subtitle.id) &&
              (_subtitle.uri || film.subtitle.any((t) => t.id == _subtitle.id))
          ? _subtitle
          : null;
}
