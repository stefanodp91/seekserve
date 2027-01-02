import 'package:media_kit/media_kit.dart';

import 'ss_player_recovery.dart';
import 'ss_strings.dart';
import 'ss_subtitle_choice.dart';

/// The audio that mpv gives up for good, when it is all the file has: mpv
/// stops, and may say nothing more (app #770).
///
/// A file may list its audio before its video: the error waits until mpv has
/// stopped, which is when it lists no track any more, and goes with the first
/// video listed. The log and the tracks come by two roads, in any order. It
/// goes also when the file moves on: with a cover mpv does not stop, and
/// another track may be heard.
class SsSoundOver {
  String? _said;
  final _movesOn = SsPlayerRecovery();
  bool _loaded = false;
  bool _stopped = false;
  bool _told = false;

  /// Whether the file open now has a video. Not read from the player: at the
  /// end of the film media_kit forgets its tracks.
  bool get hasVideo => _hasVideo;
  bool _hasVideo = false;

  /// mpv said [log]: the error to tell, if it is time.
  String? heard(PlayerLog log) {
    if (_hasVideo || !ssIsSoundOver(log)) return null;
    _said ??= log.text;
    _movesOn.failed();
    return _stopped ? _tell() : null;
  }

  /// The file has [tracks] now: the error to tell, if it is time.
  String? listed(Tracks tracks) {
    if (!ssTracksLoaded(tracks)) {
      _stopped = _loaded;
      return _tell();
    }
    _loaded = true;
    _stopped = false;
    _hasVideo = ssHasVideo(tracks);
    if (_hasVideo) _said = null;
    return null;
  }

  /// The player is at [position].
  void moved(Duration position) {
    if (_movesOn.moved(position)) _said = null;
  }

  /// Somebody tells that the file stopped: false when it was already told.
  bool tells() {
    if (_told) return false;
    _said = null;
    return _told = true;
  }

  /// The stream opens again: it lists no track for a moment.
  void opens() {
    _said = null;
    _loaded = _stopped = _told = false;
  }

  String? _tell() {
    final said = _said;
    return said != null && tells() ? said : null;
  }
}
