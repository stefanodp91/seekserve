/// An error of the player that the video gets over (app BUG-279): mpv may
/// say one and play on. The error goes once the video moves on after it.
///
/// The first point said after the error is where the video stands, the
/// point a player opens at included: only a later point past it says that
/// the video goes. A video that no decoder opens, or that has no output, is
/// different: the audio that was already playing moves the film on, and only
/// a picture takes the error away (app #767, #768).
class SsPlayerRecovery {
  bool _failed = false;
  bool _videoLost = false;
  Duration? _from;

  /// The player told an error.
  void failed() {
    _failed = true;
    _from = null;
  }

  /// The player has no decoder for the video, or no output.
  void videoLost() {
    failed();
    _videoLost = true;
  }

  /// A decoder gave a picture: whether this says the video is back, once.
  bool pictured() {
    if (!_videoLost) return false;
    _videoLost = _failed = false;
    return true;
  }

  /// The player is at [position]: whether this says the video got over the
  /// error, once.
  bool moved(Duration position) {
    if (!_failed || _videoLost) return false;
    final from = _from;
    // A jump back stands the video at a new point.
    if (from == null || position <= from) {
      _from = position;
      return false;
    }
    _failed = false;
    return true;
  }
}
