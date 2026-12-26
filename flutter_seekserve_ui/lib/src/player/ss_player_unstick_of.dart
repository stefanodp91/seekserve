import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'ss_player_unstick.dart';

/// The [SsPlayerUnstick] of a media_kit [player]: it reads mpv, arms itself
/// at the first frame of [video] and hears the player play and load. Null for a
/// player that is not mpv. The caller closes it with the player.
SsPlayerUnstick? ssUnstickOf(
  Player player,
  VideoController video, {
  required Duration after,
  required void Function(Duration? target) onStuck,
  required void Function(bool loading) onLoading,
  required void Function() onGoing,
}) {
  final platform = player.platform;
  if (platform is! NativePlayer) return null;
  final unstick = SsPlayerUnstick(
    after: after,
    read: () => ssReadPlayerMotion((name) => platform.getProperty(name, waitForInitialization: false)),
    onStuck: onStuck,
    onLoading: onLoading,
    onGoing: onGoing,
  );
  unawaited(video.waitUntilFirstFrameRendered.then((_) => unstick.arm(), onError: (Object _) {}));
  // They end with the player, which closes its streams.
  player.stream.playing.listen(unstick.playing);
  player.stream.buffering.listen((_) => unstick.look());
  return unstick;
}
