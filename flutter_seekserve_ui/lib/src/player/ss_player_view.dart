import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'ss_extra_subtitles.dart';
import 'ss_subtitle_text.dart';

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
/// ([SsPlayerFrame]): [bottomInset] is what those cover, [subtitleScale] the
/// size the viewer wants; null for the one media_kit gives them.
Widget ssPlayerPicture(
  VideoController controller, {
  required ValueListenable<double> bottomInset,
  required bool subtitles,
  ValueListenable<double>? subtitleScale,
}) => ListenableBuilder(
  listenable: Listenable.merge([bottomInset, subtitleScale]),
  builder: (context, _) => Video(
    key: ObjectKey(controller),
    controller: controller,
    subtitleViewConfiguration: _filmSubtitles(
      context,
      visible: subtitles,
      padding: EdgeInsets.fromLTRB(
        SsSubtitleLine.sideMargin,
        0,
        SsSubtitleLine.sideMargin,
        SsSubtitleLine.bottomMargin + bottomInset.value,
      ),
      scale: subtitleScale?.value,
    ),
  ),
);

SubtitleViewConfiguration _filmSubtitles(
  BuildContext context, {
  required bool visible,
  required EdgeInsets padding,
  required double? scale,
}) {
  final usual = SubtitleViewConfiguration(visible: visible, padding: padding);
  if (scale == null) return usual;
  return SubtitleViewConfiguration(
    visible: visible,
    padding: padding,
    style: usual.style.copyWith(
      fontSize: subtitleFontSize(context, subtitlePercent(scale)),
      // media_kit's style takes nothing from around it: the preview does.
      fontFamily: DefaultTextStyle.of(context).style.fontFamily,
    ),
    // Once, as the host's line does.
    textScaler: MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
  );
}
