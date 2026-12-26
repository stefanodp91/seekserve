import 'package:flutter/material.dart';
import 'package:flutter_seekserve/seekserve.dart';
import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_controls_controller.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_overlay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import 'support/fake_player.dart';

/// Icons as the controls draw them.
const _back = IconData(0xe092, fontFamily: 'MaterialIcons');
const _playArrow = IconData(0xe4cb, fontFamily: 'MaterialIcons');
const _pause = IconData(0xe47c, fontFamily: 'MaterialIcons');
const _replay10 = IconData(0xe524, fontFamily: 'MaterialIcons');
const _forward10 = IconData(0xe2c5, fontFamily: 'MaterialIcons');
const _audio = IconData(0xe0b6, fontFamily: 'MaterialIcons');
const _subtitles = IconData(0xe619, fontFamily: 'MaterialIcons');

const _length = Duration(minutes: 100);
const _minute = Duration(minutes: 1);

/// The controls over a [FakePlayer], with what they told their owner.
class _Bench {
  _Bench({FakePlayer? player, this.canReopen = true}) : player = player ?? FakePlayer();

  final FakePlayer player;
  final bool canReopen;
  final timeline = SsPlayerTimeline();
  late final host = SsSubtitleHostController(FakePlayerPort(player));
  late final SsPlayerControlsController controls;

  final seeks = <Duration>[];
  final reopens = <Duration>[];
  final plays = <bool>[];
  final chosen = <SsSubtitleChoice>[];

  Future<void> open(
    WidgetTester tester, {
    List<SsExtraSubtitle> extras = const [],
    String? selectedExtra,
    List<FileInfo> files = const [],
    ValueNotifier<SsHold?>? appWait,
    String? error,
    VoidCallback? onBack,
  }) async {
    player.stream.position.listen(timeline.heardPosition);
    player.stream.duration.listen(timeline.heardDuration);
    if (player.state.duration > Duration.zero) timeline.heardDuration(player.state.duration);
    if (player.state.position > Duration.zero) timeline.heardPosition(player.state.position);
    controls = SsPlayerControlsController(SsPlayerControlsConfig(
      subtitleFiles: files,
      onSeek: seeks.add,
      onPlayPause: ({required bool isPlaying}) => plays.add(isPlaying),
      onReopenAt: canReopen
          ? (target) async {
              reopens.add(target);
              timeline.reopen(target);
            }
          : null,
      extraSubtitles: extras,
      selectedExtraSubtitleId: selectedExtra,
      appWait: appWait,
      onSubtitleChosen: chosen.add,
    ))
      ..attach(player, timeline, host)
      ..error.value = error;
    await tester.pumpWidget(MaterialApp(
      home: SsPlayerOverlay(
        controls: controls,
        title: 'A film',
        onBack: onBack,
        subtitleHost: host,
        appWait: appWait,
      ),
    ));
  }
}

/// Whether the controls take a tap and show.
bool _shown(WidgetTester tester) => tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity == 1;

/// A place of the video without any button.
Future<void> _tapVideo(WidgetTester tester) => tester.tapAt(const Offset(80, 200));

/// The end of the timers the controls leave behind.
Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 10));
}

void main() {
  group('a jump', () {
    testWidgets('of ten seconds is a seek from where the film is, told to the app', (tester) async {
      final b = _Bench(player: FakePlayer(position: _minute, duration: _length));
      await b.open(tester);
      await tester.tap(find.byIcon(_forward10));
      expect(b.player.asked, ['seek 01:10']);
      expect(b.seeks, [const Duration(seconds: 70)]);
      expect(b.reopens, isEmpty);
      await tester.tap(find.byIcon(_replay10));
      expect(b.player.asked.last, 'seek 00:50');
      await _end(tester);
    });

    testWidgets('while the film waits for its data opens the stream again there', (tester) async {
      final b = _Bench(player: FakePlayer(position: _minute, duration: _length));
      await b.open(tester);
      b.player.saysBuffering(true);
      await tester.tap(find.byIcon(_forward10));
      expect(b.reopens, [const Duration(seconds: 70)]);
      expect(b.player.asked, isEmpty);
      expect(b.seeks, [const Duration(seconds: 70)]);
      // The stream is still opening: media_kit does not say it buffers, and
      // the second tap counts from where the film goes.
      b.player.saysBuffering(false);
      await tester.tap(find.byIcon(_forward10));
      expect(b.reopens.last, const Duration(seconds: 80));
      expect(b.player.asked, isEmpty);
      await _end(tester);
    });

    testWidgets('of a file on the phone is always a seek', (tester) async {
      final b = _Bench(player: FakePlayer(position: _minute, duration: _length), canReopen: false);
      await b.open(tester);
      b.player.saysBuffering(true);
      await tester.tap(find.byIcon(_forward10));
      expect(b.player.asked, ['seek 01:10']);
      await _end(tester);
    });

    testWidgets('never goes before the beginning nor after the end', (tester) async {
      final b = _Bench(player: FakePlayer(position: const Duration(seconds: 4), duration: _length));
      await b.open(tester);
      await tester.tap(find.byIcon(_replay10));
      expect(b.seeks.last, Duration.zero);
      b.player.saysPosition(_length - const Duration(seconds: 3));
      await tester.tap(find.byIcon(_forward10));
      expect(b.seeks.last, _length);
      await _end(tester);
    });
  });

  group('the seek bar', () {
    testWidgets('dragged says the time under the finger and jumps once, at the end', (tester) async {
      final b = _Bench(player: FakePlayer(position: _minute, duration: _length));
      await b.open(tester);
      final bar = tester.getRect(find.byType(SsSlider));
      final finger = await tester.startGesture(bar.centerLeft + const Offset(2, 0));
      await finger.moveTo(bar.center - Offset(bar.width / 4, 0));
      await tester.pump();
      await finger.moveTo(bar.center);
      await tester.pump();
      expect(find.text('50:00'), findsOneWidget);
      expect(b.seeks, isEmpty);
      await finger.up();
      await tester.pump();
      expect(b.seeks, [const Duration(minutes: 50)]);
      // The point stays until the player gets there, then the film's own.
      expect(find.text('50:00'), findsOneWidget);
      b.player.saysPosition(const Duration(minutes: 49));
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text('50:00'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('49:00'), findsOneWidget);
      await _end(tester);
    });

    testWidgets('taken again right after the release keeps the finger\'s time', (tester) async {
      final b = _Bench(player: FakePlayer(position: _minute, duration: _length));
      await b.open(tester);
      final bar = tester.getRect(find.byType(SsSlider));
      await tester.tapAt(bar.center);
      await tester.pump(const Duration(milliseconds: 500));
      final finger = await tester.startGesture(bar.centerLeft + const Offset(2, 0));
      await finger.moveTo(bar.center - Offset(bar.width / 4, 0));
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('25:00'), findsOneWidget);
      await finger.up();
      expect(b.seeks, [const Duration(minutes: 50), const Duration(minutes: 25)]);
      await _end(tester);
    });

    testWidgets('stays at the start while the length is not known', (tester) async {
      final b = _Bench(player: FakePlayer(position: _minute));
      await b.open(tester);
      expect(tester.widget<SsSlider>(find.byType(SsSlider)).value, 0);
      b.player.saysDuration(_length);
      await tester.pump();
      final bar = tester.widget<SsSlider>(find.byType(SsSlider));
      expect(bar.value, _minute.inMilliseconds);
      expect(bar.max, _length.inMilliseconds);
      expect(find.text(formatDuration(_length)), findsOneWidget);
      await _end(tester);
    });
  });

  group('▶ and ⏸', () {
    testWidgets('play and pause the film and tell the app', (tester) async {
      final b = _Bench();
      await b.open(tester);
      expect(find.byIcon(_pause), findsNWidgets(2));
      await tester.tap(find.byIcon(_pause).first);
      await tester.pump();
      expect(b.player.asked, ['playOrPause']);
      expect(b.plays, [false]);
      await tester.tap(find.byIcon(_playArrow).last);
      await tester.pump();
      expect(b.plays, [false, true]);
      expect(find.byIcon(_pause), findsNWidgets(2));
      await _end(tester);
    });

    testWidgets('during a hold of the host are the person\'s pause, the film never let go', (tester) async {
      final b = _Bench();
      await b.open(tester);
      b.host.hold(const SsHold(message: 'Preparing the subtitles', panel: false));
      await tester.pump();
      b.player.asked.clear();
      // The one of the row below; the big one gives way to the hold's own.
      expect(find.byType(SsHoldButton), findsNWidgets(2));
      await tester.tap(find.byType(SsHoldButton).last);
      await tester.pump();
      expect(b.host.holdPaused.value, isTrue);
      expect(b.player.asked, isEmpty);
      expect(b.plays, isEmpty);
      await tester.tap(find.byType(SsHoldButton).last);
      expect(b.host.holdPaused.value, isFalse);
      expect(b.player.asked, isEmpty);
      // The hold ends: the film goes on by itself.
      b.host.hold(null);
      expect(b.player.asked, ['play']);
      await _end(tester);
    });

    testWidgets('during a wait of the app play and pause the film', (tester) async {
      final wait = ValueNotifier<SsHold?>(const SsHold(message: 'Loading', panel: false));
      final b = _Bench();
      await b.open(tester, appWait: wait);
      await tester.tap(find.byType(SsHoldButton).last);
      expect(b.player.asked, ['playOrPause']);
      expect(b.plays, [false]);
      await _end(tester);
    });
  });

  group('the controls', () {
    testWidgets('go after four seconds, and a tap brings them back', (tester) async {
      final b = _Bench(player: FakePlayer(position: _minute, duration: _length));
      await b.open(tester);
      await tester.pump(const Duration(milliseconds: 3900));
      expect(_shown(tester), isTrue);
      await tester.pump(const Duration(milliseconds: 200));
      expect(_shown(tester), isFalse);
      await tester.pumpAndSettle();
      // Hidden, their buttons take no tap: it brings them back.
      await tester.tap(find.byIcon(_forward10), warnIfMissed: false);
      await tester.pump();
      expect(b.seeks, isEmpty);
      expect(_shown(tester), isTrue);
      await _tapVideo(tester);
      await tester.pump();
      expect(_shown(tester), isFalse);
      // Brought back, they go by themselves again.
      await _tapVideo(tester);
      await tester.pump(const Duration(milliseconds: 4100));
      expect(_shown(tester), isFalse);
      await _end(tester);
    });

    // Three seconds, a touch, three more and they are there; then they go.
    final touches = <String, Future<void> Function(WidgetTester tester)>{
      '+10': (tester) => tester.tap(find.byIcon(_forward10)),
      '⏸': (tester) => tester.tap(find.byIcon(_pause).first),
      'back': (tester) => tester.tap(find.byIcon(_back)),
      'a menu closed': (tester) async {
        await tester.tap(find.byIcon(_audio));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 3));
        tester.widget<SsTrackSelector>(find.byType(SsTrackSelector)).onSelected('1');
        await tester.pump();
      },
      'the end of a drag': (tester) async {
        final finger = await tester.startGesture(tester.getCenter(find.byType(SsSlider)));
        await finger.moveBy(const Offset(40, 0));
        await tester.pump(const Duration(seconds: 3));
        await finger.up();
      },
    };
    for (final MapEntry(key: name, value: touch) in touches.entries) {
      testWidgets('stay four seconds more after $name', (tester) async {
        final b = _Bench(
          player: FakePlayer(
            position: _minute,
            duration: _length,
            audio: const [AudioTrack('1', null, 'eng'), AudioTrack('2', null, 'ita')],
          ),
        );
        await b.open(tester, onBack: () {});
        await tester.pump(const Duration(seconds: 3));
        await touch(tester);
        await tester.pump(const Duration(milliseconds: 3900));
        expect(_shown(tester), isTrue);
        await tester.pump(const Duration(milliseconds: 200));
        expect(_shown(tester), isFalse);
        await _end(tester);
      });
    }

    testWidgets('go also with the film paused, today', (tester) async {
      final b = _Bench(player: FakePlayer(playing: false));
      await b.open(tester);
      await tester.pump(const Duration(milliseconds: 4100));
      expect(_shown(tester), isFalse);
      await _end(tester);
    });

    testWidgets('say the title and the error, and go back', (tester) async {
      var backs = 0;
      final b = _Bench();
      await b.open(tester, error: 'It broke', onBack: () => backs++);
      expect(find.text('A film'), findsOneWidget);
      expect(find.text('It broke'), findsOneWidget);
      await tester.tap(find.byIcon(_back));
      expect(backs, 1);
      await _end(tester);
    });
  });

  group('the tracks', () {
    const english = AudioTrack('1', 'English 5.1', 'eng');
    const italian = AudioTrack('2', null, 'ita');
    const subtitle = SubtitleTrack('3', 'Forced', 'ita');

    testWidgets('no buttons without any, and they come with the file\'s', (tester) async {
      final b = _Bench();
      await b.open(tester);
      expect(find.byIcon(_audio), findsNothing);
      expect(find.byIcon(_subtitles), findsNothing);
      b.player.saysTracks(audio: const [english, italian], subtitles: const [subtitle]);
      await tester.pump();
      expect(find.byIcon(_audio), findsOneWidget);
      expect(find.byIcon(_subtitles), findsOneWidget);
      await _end(tester);
    });

    testWidgets('an audio chosen in the menu goes to the player', (tester) async {
      final b = _Bench(player: FakePlayer(audio: const [english, italian]));
      await b.open(tester);
      await tester.tap(find.byIcon(_audio));
      await tester.pumpAndSettle();
      final menu = tester.widget<SsTrackSelector>(find.byType(SsTrackSelector));
      expect([for (final o in menu.options) o.id], ['no', '1', '2']);
      expect(menu.selectedId, isNull, reason: 'the player has not said which');
      menu.onSelected('2');
      await tester.pumpAndSettle();
      expect(b.player.asked, ['audio 2']);
      await _end(tester);
    });

    testWidgets('the subtitles menu says the one in use, and the choice goes to its owner', (tester) async {
      final b = _Bench(player: FakePlayer(subtitles: const [subtitle]));
      await b.open(
        tester,
        extras: const [SsExtraSubtitle(id: 'translated', label: 'Italian (translated)')],
        files: const [FileInfo(index: 7, path: 'a/film.srt', size: 10)],
      );
      Future<SsTrackSelector> menu() async {
        await tester.tap(find.byIcon(_subtitles));
        await tester.pumpAndSettle();
        return tester.widget<SsTrackSelector>(find.byType(SsTrackSelector));
      }

      var open = await menu();
      expect([for (final o in open.options) o.id], ['off', 'extra:translated', 'embedded:3', 'external:7']);
      expect(open.selectedId, isNull, reason: 'the player has not said which');
      open.onSelected('embedded:3');
      await tester.pumpAndSettle();
      expect((b.chosen.single as SsSubtitleEmbedded).id, '3');
      await b.player.setSubtitleTrack(subtitle);
      await tester.tap(find.byIcon(_subtitles));
      await tester.pumpAndSettle();
      open = tester.widget<SsTrackSelector>(find.byType(SsTrackSelector));
      expect(open.selectedId, 'embedded:3');
      open.onSelected('extra:translated');
      await tester.pumpAndSettle();
      expect((b.chosen.last as SsSubtitleExtra).id, 'translated');
      await _end(tester);
    });

    testWidgets('with a choice of the host the menu says that one', (tester) async {
      final b = _Bench(player: FakePlayer(subtitles: const [subtitle]));
      await b.player.setSubtitleTrack(subtitle);
      await b.open(
        tester,
        extras: const [SsExtraSubtitle(id: 'translated', label: 'Italian (translated)')],
        selectedExtra: 'translated',
      );
      await tester.tap(find.byIcon(_subtitles));
      await tester.pumpAndSettle();
      expect(tester.widget<SsTrackSelector>(find.byType(SsTrackSelector)).selectedId, 'extra:translated');
      await _end(tester);
    });
  });

  testWidgets('the player\'s circle shows only for a film that plays, waits and has no wait of the app', (tester) async {
    final wait = ValueNotifier<SsHold?>(null);
    final b = _Bench();
    await b.open(tester, appWait: wait);
    expect(find.byType(SsSpinner), findsNothing);
    b.player.saysBuffering(true);
    await tester.pump();
    await tester.pump();
    expect(find.byType(SsSpinner), findsOneWidget);
    wait.value = const SsHold(message: 'Loading');
    await tester.pump();
    expect(find.byType(SsSpinner), findsNothing);
    wait.value = null;
    b.player.saysPlaying(false);
    await tester.pump();
    expect(find.byType(SsSpinner), findsNothing);
    await _end(tester);
  });
}
