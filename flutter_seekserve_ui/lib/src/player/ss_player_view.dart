import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'ss_extra_subtitles.dart';

/// VideoState subscribes to the player's dimensions in initState only.
/// A retry can replace a controller without an intervening loading frame.
Video ssPlayerView(VideoController controller, VideoControlsBuilder controls) =>
    Video(
      key: ObjectKey(controller),
      controller: controller,
      controls: controls,
      // SsPlayerOverlay handles both kinds of text in a single cue layer.
      subtitleViewConfiguration: const SubtitleViewConfiguration(
        visible: false,
      ),
    );

/// The film and its own subtitles, for controls drawn elsewhere
/// ([SsPlayerFrame]): [bottomInset] is what those cover.
Widget ssPlayerPicture(
  VideoController controller, {
  required ValueListenable<double> bottomInset,
  required bool subtitles,
}) => ValueListenableBuilder<double>(
  valueListenable: bottomInset,
  builder: (context, inset, _) => Video(
    key: ObjectKey(controller),
    controller: controller,
    subtitleViewConfiguration: SubtitleViewConfiguration(
      visible: subtitles,
      padding: EdgeInsets.fromLTRB(
        SsSubtitleLine.sideMargin,
        0,
        SsSubtitleLine.sideMargin,
        SsSubtitleLine.bottomMargin + inset,
      ),
    ),
  ),
);
