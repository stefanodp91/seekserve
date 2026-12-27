import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'ss_extra_subtitles.dart';
import 'ss_player_controls_api.dart';
import 'ss_player_controls_controller.dart';
import 'ss_subtitle_text.dart';

/// Draws the controls over the video in place of the player's own.
typedef SsPlayerControlsBuilder = Widget Function(BuildContext context, SsPlayerControls controls);

/// The video under controls the app draws: the film once there is one, black
/// until then, the host's subtitle line, and [builder] over them. The player
/// writes nothing of its own here. The same place for [builder] in every
/// phase and over every new film: what it keeps (a finger on the bar, a
/// sheet open) is not lost.
class SsPlayerFrame extends StatelessWidget {
  const SsPlayerFrame({
    super.key,
    required this.video,
    required this.controls,
    required this.host,
    required this.builder,
    this.subtitleScale,
  });

  /// The film's picture; null before there is one.
  final Widget? video;
  final SsPlayerControlsController controls;
  final SsSubtitleHostController? host;
  final SsPlayerControlsBuilder builder;

  /// The size the viewer wants for the host's line; null for 24 dp.
  final ValueListenable<double>? subtitleScale;

  static const _black = Color(0xFF000000);

  @override
  Widget build(BuildContext context) {
    final host = this.host;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: _black, child: video),
        if (host == null)
          const SizedBox.shrink()
        else
          ListenableBuilder(
            listenable: Listenable.merge([controls.bottomInset, subtitleScale]),
            builder: (context, _) => SsSubtitleLine(
              text: host.line,
              bottom: SsSubtitleLine.bottomMargin + controls.bottomInset.value,
              percent: switch (subtitleScale) {
                null => null,
                final scale => subtitlePercent(scale.value),
              },
            ),
          ),
        Builder(builder: (context) => builder(context, controls)),
      ],
    );
  }
}
