import 'package:media_kit/media_kit.dart';

/// What a stream opened again goes on with: playing or not, and its tracks.
typedef SsReopenKept = ({AudioTrack audio, SubtitleTrack subtitle, bool play});

/// Whether nobody chose the track with this [id]: the file's own default.
bool ssIsAutomaticTrack(String id) => id == 'auto';

/// What a stream opened again keeps of the player before it (app BUG-836).
///
/// media_kit's `open()` first stops the player, which then says it is
/// paused, and on the automatic tracks until the new file lists its own:
/// that can be long after `open()` came back. So a player on an automatic
/// track says nothing of what was chosen before. One memory for one player.
class SsReopenMemory {
  SsReopenKept? _kept;

  /// What to keep: [now], read from the player. A track that is automatic is
  /// the one taken before; while a reopen is [reopening], so is the pause.
  SsReopenKept take(SsReopenKept now, {required bool reopening}) {
    final kept = _kept;
    if (kept == null) return _kept = now;
    return _kept = (
      audio: ssIsAutomaticTrack(now.audio.id) ? kept.audio : now.audio,
      subtitle: ssIsAutomaticTrack(now.subtitle.id) ? kept.subtitle : now.subtitle,
      play: reopening ? kept.play : now.play,
    );
  }
}
