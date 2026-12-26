import 'package:flutter/widgets.dart';
import 'package:flutter_seekserve/seekserve.dart';
import 'package:flutter_seekserve_ui/src/player/ss_buffering_overlay.dart';
import 'package:flutter_seekserve_ui/src/player/ss_extra_subtitles.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_controls_controller.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_overlay.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_timeline.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_tracks.dart';
import 'package:flutter_seekserve_ui/src/player/ss_track_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import 'support/controls_of.dart';
import 'support/fake_player.dart';

const _english = SubtitleTrack('1', 'English', 'eng');
const _beside = SubtitleTrack('2', 'film.ita.srt', null);

/// The player's own controls over what an app's controls read too.
void main() {
  late FakePlayer player;
  late SsPlayerTimeline timeline;
  late List<Duration> sought;

  Future<SsPlayerControlsController> open(WidgetTester tester) async {
    player = FakePlayer(
      position: const Duration(minutes: 1),
      duration: const Duration(minutes: 90),
      subtitles: const [_english, _beside],
    );
    timeline = SsPlayerTimeline()
      ..heardDuration(player.state.duration)
      ..heardPosition(player.state.position);
    addTearDown(timeline.dispose);
    sought = [];
    final controls = controlsOf(
      player,
      timeline,
      config: SsPlayerControlsConfig(
        subtitleFiles: const [
          FileInfo(index: 7, path: 'film.ita.srt', size: 10),
          FileInfo(index: 8, path: 'Subs/3_fre.srt', size: 10),
        ],
        subtitleFileUrl: (index) => index == 7 ? '/films/film.ita.srt' : '/films/Subs/3_fre.srt',
        subtitleFileNames: const {7: SsSubtitleFileName('Italian'), 8: SsSubtitleFileName('French')},
        onSought: sought.add,
      ),
    );
    final scale = ValueNotifier<double>(1);
    addTearDown(scale.dispose);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          pageBuilder: (_, _, _) => SsPlayerOverlay(
            player: player,
            controls: controls,
            timeline: timeline,
            subtitleScale: scale,
          ),
        ),
      ),
    );
    return controls;
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('the menu ticks what the player shows by itself, each file once and by its name (app #575, #576)', (
    tester,
  ) async {
    final controls = await open(tester);
    controls.heardTracksInUse(const SsTracksInUse(subtitle: '2', subtitleFiles: {'2': '/films/film.ita.srt'}));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Subtitles'));
    await tester.pumpAndSettle();
    final menu = tester.widget<TrackPanel>(find.byType(TrackPanel)).groups.single;
    expect([for (final o in menu.options) o.label], ['Off', 'English', 'Italian', 'French']);
    expect(menu.selected, 'external:7');
    await end(tester);
  });

  testWidgets('a film that stands without saying so has the circle (app #571)', (tester) async {
    final controls = await open(tester);
    expect(find.byType(SsSpinner), findsNothing);
    controls.stands(true);
    await tester.pump();
    expect(find.byType(SsSpinner), findsOneWidget);
    controls.stands(false);
    await tester.pump();
    expect(find.byType(SsSpinner), findsNothing);
    await end(tester);
  });

  testWidgets('a plain jump is followed until the film goes on from there (app #571)', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Forward 10 seconds'));
    await tester.pump();
    expect(player.asked, ['seek 01:10']);
    expect(sought, [const Duration(seconds: 70)]);
    await end(tester);
  });
}
