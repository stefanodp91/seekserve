import 'package:media_kit/media_kit.dart';

import 'ss_subtitle_choice.dart';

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
  AudioTrack _audio = AudioTrack.auto();
  SubtitleTrack _subtitle = SubtitleTrack.auto();
  bool _play = true;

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
  void askedToPlay(bool play) => _play = play;

  /// Play or pause asked, whichever the player is not doing.
  void askedToPlayOrPause() => _play = !_play;

  /// The stream is about to open again. The player [playing] or not counts,
  /// unless it is already [reopening]: then what was asked meanwhile does.
  void reopens({required bool playing, required bool reopening}) {
    if (!reopening) _play = playing;
  }

  /// Whether [tracks] are the file's, with the chosen ones among them. A
  /// subtitle of another file waits for them too: mpv numbers the tracks as
  /// they come, and added before them it would take the number of one of them.
  bool isIn(Tracks tracks) =>
      ssTracksLoaded(tracks) &&
      tracks.audio.any((t) => t.id == _audio.id) &&
      (_subtitle.uri || tracks.subtitle.any((t) => t.id == _subtitle.id));
}
