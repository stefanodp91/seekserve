import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_seekserve/seekserve.dart';
import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_controls_controller.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_tracks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import 'support/fake_player.dart';

const _minute = Duration(minutes: 1);
const _film = Duration(minutes: 100);
const _english = AudioTrack('1', 'English 5.1', 'eng');
const _italian = AudioTrack('2', null, 'ita');
const _forced = SubtitleTrack('3', 'Forced', 'ita');
const _translated = SsExtraSubtitle(id: 'translated', label: 'Italian');

/// A media_kit player with its timeline and its host, as the widget opens
/// them.
class _Opened {
  _Opened({FakePlayer? player}) : player = player ?? FakePlayer() {
    this.player.stream.position.listen(timeline.heardPosition);
    this.player.stream.duration.listen(timeline.heardDuration);
  }

  final FakePlayer player;
  final timeline = SsPlayerTimeline();
  late final host = SsSubtitleHostController(FakePlayerPort(player));

  void to(SsPlayerControlsController controls) => controls.attach(player, timeline, host);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final plays = <bool>[];
  setUp(plays.clear);
  SsPlayerControlsConfig config({ValueNotifier<SsHold?>? appWait, List<SsExtraSubtitle> extras = const []}) =>
      SsPlayerControlsConfig(
        appWait: appWait,
        extraSubtitles: extras,
        onPlayPause: ({required bool isPlaying}) => plays.add(isPlaying),
      );

  group('a new player', () {
    test('takes the place of the one before, which is heard no more', () {
      final controls = SsPlayerControlsController();
      final first = _Opened()..to(controls);
      first.player
        ..saysDuration(_film)
        ..saysPosition(_minute)
        ..saysTracks(audio: const [_english, _italian]);
      expect(controls.position.value, _minute);
      expect(controls.duration.value, _film);
      expect(controls.playing.value, isTrue);

      final second = _Opened(player: FakePlayer(playing: false))..to(controls);
      expect(controls.position.value, Duration.zero);
      expect(controls.duration.value, isNull);
      expect(controls.playing.value, isFalse);
      expect(controls.audio.value.hasChoices, isFalse);
      first.player
        ..saysPosition(_film)
        ..saysPlaying(true)
        ..saysBuffering(true);
      first.host.hold(const SsHold(message: 'Old'));
      expect(controls.position.value, Duration.zero);
      expect(controls.playing.value, isFalse);
      expect(controls.buffering.value, isFalse);
      expect(controls.wait.value, isNull);

      controls.playOrPause();
      expect(second.player.asked, ['playOrPause']);
      expect(first.player.asked, isNot(contains('playOrPause')));
    });

    test('none at all: nothing to ask and nothing breaks', () {
      final controls = SsPlayerControlsController(config());
      controls
        ..playOrPause()
        ..seekTo(_minute)
        ..skip(_minute)
        ..selectAudio('1')
        ..selectSubtitle('embedded:3');
      expect(plays, isEmpty);
      expect(controls.position.value, Duration.zero);
    });
  });

  group('a player that stands and says it does not load (app #571)', () {
    late List<bool> told;
    late List<Duration> sought;
    late List<Duration> reopened;
    late SsPlayerControlsController controls;
    late _Opened open;

    setUp(() {
      told = [];
      sought = [];
      reopened = [];
      controls = SsPlayerControlsController(
        SsPlayerControlsConfig(
          onBuffering: told.add,
          onSought: sought.add,
          onReopenAt: (target) async => reopened.add(target),
        ),
      );
      open = _Opened()..to(controls);
    });

    test('loads for the controls and for the app, until both say no', () {
      controls.stands(true);
      expect(controls.buffering.value, isTrue);
      open.player
        ..saysBuffering(true)
        ..saysBuffering(false);
      expect(controls.buffering.value, isTrue);
      controls.stands(false);
      expect(controls.buffering.value, isFalse);
      expect(told, [true, false]);
    });

    test('has a jump to take until the player has done it', () async {
      final done = Completer<void>();
      open.player.seekDone = done.future;
      expect(controls.takeJump(), isNull);
      controls
        ..seekTo(_film)
        ..seekTo(_minute);
      expect(controls.takeJump(), _minute, reason: 'the last one');
      expect(controls.takeJump(), isNull, reason: 'taken');
      done.complete();
      await pumpEventQueue();
      expect(sought, isEmpty, reason: 'the stream opens again there');

      controls.seekTo(_minute);
      await pumpEventQueue();
      expect(controls.takeJump(), isNull, reason: 'done');
      expect(sought, [_minute]);
    });

    test('forgets a jump the player could not do, or one of another player', () async {
      final said = <Object>[];
      runZonedGuarded(() {
        open.player.seekDone = Future.error(StateError('no seek'));
        controls.seekTo(_minute);
      }, (error, _) => said.add(error));
      await pumpEventQueue();
      expect(said, hasLength(1), reason: 'still told');
      expect(controls.takeJump(), isNull);
      expect(sought, isEmpty);

      open.player.seekDone = Completer<void>().future;
      controls.seekTo(_minute);
      _Opened().to(controls);
      expect(controls.takeJump(), isNull);
    });

    test('opens the stream again for a jump', () async {
      open.player.seekDone = Completer<void>().future;
      controls
        ..seekTo(_film)
        ..stands(true)
        ..seekTo(_minute);
      await Future<void>.delayed(Duration.zero);
      expect(reopened, [_minute]);
      expect(sought, isEmpty);
      expect(controls.takeJump(), isNull, reason: 'that before counts no more');
    });

    test('a plain jump is told once the player has it', () async {
      controls.seekTo(_minute);
      expect(sought, isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(sought, [_minute]);
      expect(reopened, isEmpty);
    });

    test('of two jumps only the last is told', () async {
      controls
        ..seekTo(_minute)
        ..seekTo(_minute * 2);
      await Future<void>.delayed(Duration.zero);
      expect(sought, [_minute * 2]);
    });

    test('a plain jump is not told once another opened the stream again', () async {
      controls
        ..seekTo(_minute)
        ..stands(true)
        ..seekTo(_minute * 2);
      await Future<void>.delayed(Duration.zero);
      expect(reopened, [_minute * 2]);
      expect(sought, isEmpty);
    });

    test('a jump of a player that has gone is told to nobody', () async {
      controls
        ..seekTo(_minute)
        ..detach();
      await Future<void>.delayed(Duration.zero);
      expect(sought, isEmpty);
    });

    test('a new player does not stand', () {
      controls.stands(true);
      final next = _Opened()..to(controls);
      expect(controls.buffering.value, isFalse);
      next.player.saysBuffering(false);
      expect(controls.buffering.value, isFalse);
      controls.stands(true);
      expect(told, [true, true]);
    });
  });

  group('the wait', () {
    test('of the host is held by the person\'s pause alone', () {
      final controls = SsPlayerControlsController(config());
      final open = _Opened()..to(controls);
      const hold = SsHold(message: 'Preparing');
      open.host.hold(hold);
      expect(controls.playing.value, isFalse);
      expect(controls.wait.value, const SsPlayerWait(hold: hold));
      controls.playOrPause();
      expect(controls.wait.value, const SsPlayerWait(hold: hold, paused: true, panelHidden: true));
      expect(plays, isEmpty);
      controls.playOrPause();
      expect(controls.wait.value, const SsPlayerWait(hold: hold));
      open.host.hold(null);
      expect(controls.wait.value, isNull);
    });

    test('stopped keeps its words during the person\'s pause', () {
      final controls = SsPlayerControlsController();
      final open = _Opened()..to(controls);
      const hold = SsHold(message: 'Stopped', stopped: true);
      open.host.hold(hold);
      controls.playOrPause();
      expect(controls.wait.value, const SsPlayerWait(hold: hold, paused: true));
    });

    test('of the app says a player that stands still, and keeps its words', () {
      final appWait = ValueNotifier<SsHold?>(null);
      final controls = SsPlayerControlsController(config(appWait: appWait));
      final open = _Opened()..to(controls);
      const loading = SsHold(message: 'Loading');
      appWait.value = loading;
      expect(controls.wait.value, const SsPlayerWait(hold: loading));
      open.player.saysPlaying(false);
      expect(controls.wait.value, const SsPlayerWait(hold: loading, paused: true));
      controls.playOrPause();
      expect(open.player.asked, ['playOrPause']);
      expect(plays, [true]);
    });

    test('of the app goes over the host\'s hold, whose pause it takes', () {
      final appWait = ValueNotifier<SsHold?>(null);
      final controls = SsPlayerControlsController(config(appWait: appWait));
      final open = _Opened()..to(controls);
      const hold = SsHold(message: 'Preparing');
      const loading = SsHold(message: 'Loading');
      open.host.hold(hold);
      appWait.value = loading;
      expect(controls.wait.value, const SsPlayerWait(hold: loading));
      controls.playOrPause();
      expect(controls.wait.value, const SsPlayerWait(hold: loading, paused: true, panelHidden: true));
      appWait.value = null;
      expect(controls.wait.value, const SsPlayerWait(hold: hold, paused: true, panelHidden: true));
    });

    test('given again by the app takes the place of the one before', () {
      final before = ValueNotifier<SsHold?>(const SsHold(message: 'Before'));
      final after = ValueNotifier<SsHold?>(null);
      final controls = SsPlayerControlsController(config(appWait: before));
      expect(controls.wait.value?.hold.message, 'Before');
      controls.configure(config(appWait: after));
      expect(controls.wait.value, isNull);
      before.value = const SsHold(message: 'Late');
      expect(controls.wait.value, isNull);
      after.value = const SsHold(message: 'After');
      expect(controls.wait.value?.hold.message, 'After');
    });
  });

  group('a way out of the wait', () {
    test('that puts it back to work ends the person\'s pause, after its own work', () {
      final controls = SsPlayerControlsController();
      final open = _Opened()..to(controls);
      final pausedAtWork = <bool>[];
      final retry = SsHoldAction(
        label: 'Retry',
        onPressed: () => pausedAtWork.add(open.host.holdPaused.value),
        backToWaiting: true,
      );
      open.host.hold(const SsHold(message: 'Stopped', stopped: true));
      controls.playOrPause();
      controls.runWaitAction(retry);
      expect(pausedAtWork, [true]);
      expect(open.host.holdPaused.value, isFalse);
      // Not paused, it stays so.
      controls.runWaitAction(retry);
      expect(open.host.holdPaused.value, isFalse);
    });

    test('of another kind leaves the pause', () {
      final controls = SsPlayerControlsController();
      final open = _Opened()..to(controls);
      open.host.hold(const SsHold(message: 'Stopped', stopped: true));
      controls.playOrPause();
      controls.runWaitAction(SsHoldAction(label: 'Other', onPressed: () {}));
      expect(open.host.holdPaused.value, isTrue);
    });

    test('that ends the hold never pauses the film that went on', () {
      final controls = SsPlayerControlsController(config());
      final open = _Opened()..to(controls);
      open.host.hold(const SsHold(message: 'Stopped', stopped: true));
      controls.playOrPause();
      controls.runWaitAction(SsHoldAction(label: 'Go on', onPressed: open.host.goOn, backToWaiting: true));
      expect(open.player.state.playing, isTrue);
      expect(open.player.asked, isNot(contains('playOrPause')));
    });
  });

  group('the menus', () {
    test('follow the file, the choice and the app', () async {
      final controls = SsPlayerControlsController();
      final open = _Opened()..to(controls);
      expect(controls.subtitles.value.hasChoices, isFalse);
      expect(controls.subtitles.value.selectedId, 'off');
      open.player.saysTracks(audio: const [_english, _italian], subtitles: const [_forced]);
      expect([for (final o in controls.audio.value.options) o.label], ['Off', 'English 5.1', 'ita']);
      expect(controls.subtitles.value.hasChoices, isTrue);
      controls.selectAudio('2');
      expect(controls.audio.value.selectedId, '2');
      await open.player.setSubtitleTrack(_forced);
      expect(controls.subtitles.value.selectedId, 'embedded:3');
      await open.player.setSubtitleTrack(SubtitleTrack.uri('file:///a.srt'));
      expect(controls.subtitles.value.selectedId, isNull);
      controls.configure(const SsPlayerControlsConfig(
        extraSubtitles: [_translated],
        selectedExtraSubtitleId: 'translated',
        subtitleFiles: [FileInfo(index: 7, path: 'a/film.srt', size: 10)],
        pendingSubtitleFiles: {7},
      ));
      expect(controls.subtitles.value.selectedId, 'extra:translated');
      expect(controls.subtitles.value.options.last, isA<SsTrackOption>().having((o) => o.enabled, 'enabled', isFalse));
    });

    group('with nobody having chosen (app #576)', () {
      late SsPlayerControlsController controls;
      late _Opened open;

      setUp(() {
        controls = SsPlayerControlsController(SsPlayerControlsConfig(
          subtitleFiles: const [
            FileInfo(index: 7, path: 'film.srt', size: 10),
            FileInfo(index: 8, path: 'Subs/2 it.srt', size: 10),
          ],
          subtitleFileUrl: (index) => index == 7 ? 'file:///a/film.srt' : 'file:///a/Subs/2%20it.srt',
        ));
        open = _Opened()..to(controls);
        open.player.saysTracks(audio: const [_english, _italian], subtitles: const [_forced, SubtitleTrack('4', null, null)]);
      });

      List<String> ids() => [for (final o in controls.subtitles.value.options) o.id];

      test('without the player\'s word nothing is ticked', () {
        expect(controls.subtitles.value.selectedId, isNull);
        expect(controls.audio.value.selectedId, isNull);
      });

      test('the track the player shows is ticked, and the voice it plays', () {
        controls.heardTracksInUse(const SsTracksInUse(audio: '2', subtitle: '3'));
        expect(controls.subtitles.value.selectedId, 'embedded:3');
        expect(controls.audio.value.selectedId, '2');
      });

      test('none shown, «Off» is', () {
        controls.heardTracksInUse(const SsTracksInUse(audio: '1'));
        expect(controls.subtitles.value.selectedId, 'off');
      });

      test('a file the app offers is there once, and ticked', () {
        controls.heardTracksInUse(const SsTracksInUse(subtitle: '4', subtitleFiles: {'4': '/a/Subs/2 it.srt'}));
        expect(controls.subtitles.value.selectedId, 'external:8');
        expect(ids(), ['off', 'embedded:3', 'external:7', 'external:8']);
      });

      test('a file goes by the name the app gives it', () {
        controls.configure(const SsPlayerControlsConfig(
          subtitleFiles: [FileInfo(index: 8, path: 'Subs/2 it.srt', size: 10)],
          subtitleFileNames: {8: SsSubtitleFileName('Italiano', note: '2 it.srt')},
        ));
        final file = controls.subtitles.value.options.last;
        expect((file.label, file.subtitle), ('Italiano', '2 it.srt'));
      });

      test('a file the app does not offer stays a track', () {
        controls.heardTracksInUse(const SsTracksInUse(subtitle: '4', subtitleFiles: {'4': '/b/other.srt'}));
        expect(controls.subtitles.value.selectedId, 'embedded:4');
        expect(ids(), contains('embedded:4'));
      });

      test('a choice of the app comes first', () {
        controls
          ..heardTracksInUse(const SsTracksInUse(subtitle: '3'))
          ..configure(const SsPlayerControlsConfig(extraSubtitles: [_translated], selectedExtraSubtitleId: 'translated'));
        expect(controls.subtitles.value.selectedId, 'extra:translated');
      });

      test('another player says its own', () {
        controls.heardTracksInUse(const SsTracksInUse(subtitle: '3'));
        final next = _Opened()..to(controls);
        next.player.saysTracks(subtitles: const [_forced]);
        expect(controls.subtitles.value.selectedId, isNull);
      });
    });

    test('are told only when they change', () {
      final controls = SsPlayerControlsController(config(extras: const [_translated]));
      _Opened().to(controls);
      var told = 0;
      controls.subtitles.addListener(() => told++);
      controls.audio.addListener(() => told++);
      controls.configure(config(extras: [SsExtraSubtitle(id: _translated.id, label: _translated.label)]));
      expect(told, 0);
      controls.configure(config(extras: const [SsExtraSubtitle(id: 'translated', label: 'Italian', note: '12 %')]));
      expect(told, 1);
    });

    test('an option that is not there chooses nothing', () {
      final chosen = <SsSubtitleChoice>[];
      final controls = SsPlayerControlsController(SsPlayerControlsConfig(onSubtitleChosen: chosen.add));
      final open = _Opened()..to(controls);
      controls
        ..selectSubtitle('embedded:9')
        ..selectAudio('9');
      expect(chosen, isEmpty);
      expect(open.player.asked, isEmpty);
      controls.selectSubtitle('off');
      expect(chosen, [const SsSubtitleNone()]);
    });
  });

  testWidgets('what the app gives while it builds is told after the frame, also to a widget elsewhere', (tester) async {
    final controls = SsPlayerControlsController();
    late StateSetter rebuild;
    SsExtraSubtitle? extra;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Column(children: [
        ValueListenableBuilder(
          valueListenable: controls.subtitles,
          builder: (context, menu, _) => Text('${menu.options.length} options'),
        ),
        StatefulBuilder(builder: (context, setState) {
          rebuild = setState;
          controls.configure(SsPlayerControlsConfig(extraSubtitles: [?extra]));
          return const SizedBox.shrink();
        }),
      ]),
    ));
    expect(find.text('1 options'), findsOneWidget);
    rebuild(() => extra = _translated);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(find.text('2 options'), findsOneWidget);
  });

  testWidgets('gone, they hear nobody: not the app\'s waits, not the host', (tester) async {
    final before = ValueNotifier<SsHold?>(null);
    final after = ValueNotifier<SsHold?>(null);
    final controls = SsPlayerControlsController(config(appWait: before));
    final open = _Opened()..to(controls);
    controls
      ..configure(config(appWait: after))
      ..dispose();
    const late = SsHold(message: 'Late');
    after.value = late;
    before.value = late;
    open.host.hold(late);
    open.player
      ..saysPosition(_minute)
      ..saysPlaying(true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('changed twice in a frame, they are told once', (tester) async {
    final controls = SsPlayerControlsController();
    var told = 0;
    controls.subtitles.addListener(() => told++);
    await tester.pumpWidget(Builder(builder: (context) {
      controls
        ..configure(const SsPlayerControlsConfig(extraSubtitles: [_translated]))
        ..configure(const SsPlayerControlsConfig(extraSubtitles: [_translated], selectedExtraSubtitleId: 'translated'));
      return const SizedBox.shrink();
    }));
    expect(told, 1);
  });

  testWidgets('gone before the frame ends, nobody is told', (tester) async {
    final controls = SsPlayerControlsController();
    var told = 0;
    controls.subtitles.addListener(() => told++);
    await tester.pumpWidget(Builder(builder: (context) {
      controls
        ..configure(const SsPlayerControlsConfig(extraSubtitles: [_translated]))
        ..dispose();
      return const SizedBox.shrink();
    }));
    expect(tester.takeException(), isNull);
    expect(told, 0);
  });
}
