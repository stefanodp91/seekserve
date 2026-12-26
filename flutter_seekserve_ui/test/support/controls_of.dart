import 'package:flutter_seekserve_ui/src/player/ss_extra_subtitles.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_controls_controller.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_timeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

/// The controls of [player] as its widget opens them, until the test ends.
SsPlayerControlsController controlsOf(
  Player player,
  SsPlayerTimeline timeline, {
  SsSubtitleHostController? host,
  SsPlayerControlsConfig config = const SsPlayerControlsConfig(),
}) {
  final controls = SsPlayerControlsController(config)
    ..attach(player, timeline, host ?? SsSubtitleHostController(_Port(player)));
  addTearDown(controls.dispose);
  return controls;
}

/// A host that asks nothing of its player: these controls have no hold.
class _Port extends Fake implements SsSubtitlePort {
  _Port(this._player);

  final Player _player;

  @override
  bool get playing => _player.state.playing;

  @override
  Stream<bool> get playingChanges => _player.stream.playing;
}
