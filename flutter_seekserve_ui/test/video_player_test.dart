import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_seekserve/seekserve.dart';
import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import 'support/fake_video.dart';

const _audio = [AudioTrack('1', 'Italiano', 'it'), AudioTrack('2', 'English', 'en')];
const _subtitles = [SubtitleTrack('1', 'Italiano', 'it'), SubtitleTrack('2', 'English', 'en')];
const _film = 'http://127.0.0.1:1/stream/film/0';
const _phoneFilm = 'file:///films/film.mkv';
const _otherFilm = 'http://127.0.0.1:1/stream/other/0';
const _subtitleFile = FileInfo(index: 3, path: 'Film.it.srt', size: 10);
const _stuckAfter = Duration(milliseconds: 80);

/// The whole [SsVideoPlayer], with the app's own controls and a player that
/// is not mpv: what each part does together with the others.
void main() {
  late FakeAnswers server;
  late List<FakeVideo> videos;
  late SsPlayerControls controls;

  setUp(() {
    server = FakeAnswers();
    HttpOverrides.global = server;
    videos = [];
  });
  tearDown(() => HttpOverrides.global = null);

  FakeMpv mpv() => videos.last.mpv;

  Future<void> show(
    WidgetTester tester, {
    String url = _film,
    SsSubtitleChoice? initialSubtitle,
    List<FileInfo> files = const [],
    void Function(SsSubtitleHost? host)? onHost,
    ValueNotifier<double>? subtitleScale,
    ValueNotifier<double>? volume,
    TextScaler textScaler = TextScaler.noScaling,
    String? fontFamily,
    bool startPaused = false,
    bool startsWithoutSubtitles = false,
    void Function(Duration position, Duration duration)? onPosition,
    void Function(SsSubtitleChoice choice)? onChosen,
    void Function(int fileIndex)? onFileRequested,
    void Function(String id, SsSubtitleHost host)? onExtra,
    void Function(String message)? onError,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(size: const Size(844, 390), textScaler: textScaler),
          child: DefaultTextStyle(
            style: TextStyle(fontFamily: fontFamily),
            child: SsVideoPlayer(
              streamUrl: url,
              subtitleScale: subtitleScale,
              volume: volume,
              unstickAfter: _stuckAfter,
              initialSubtitle: initialSubtitle,
              torrentFiles: files,
              pauseInBackground: true,
              startPaused: startPaused,
              startsWithoutSubtitles: startsWithoutSubtitles,
              onPosition: onPosition,
              onSubtitleChosen: onChosen,
              onFileSelectRequested: onFileRequested,
              onExtraSubtitleSelected: onExtra,
              onError: onError,
              onSubtitleHost: onHost,
              streamUrlBuilder: (index) => 'http://127.0.0.1:1/stream/film/$index',
              createVideo: () {
                videos.add(FakeVideo());
                return videos.last;
              },
              controlsBuilder: (context, given) {
                controls = given;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump(FakeMpv.opening * 2);
  }

  Future<void> loads(WidgetTester tester, {Duration at = const Duration(minutes: 1)}) async {
    mpv().loads(audio: _audio, subtitles: _subtitles, at: at);
    await tester.pump(FakeMpv.opening);
  }

  /// A jump while the film loads: the stream opens again.
  Future<void> jump(WidgetTester tester, Duration target) async {
    mpv().saysBuffering(true);
    controls.seekTo(target);
    await tester.pump(FakeMpv.opening * 2);
  }

  /// A jump whose `open()` still runs.
  Future<void> beginJump(WidgetTester tester, Duration target) async {
    mpv().saysBuffering(true);
    controls.seekTo(target);
    await tester.pump(FakeMpv.opening ~/ 4);
  }

  /// What the player waits for can last seconds: nothing is left behind.
  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }

  /// The torrent did not have enough of the file yet: another player.
  Future<void> triesAgain(WidgetTester tester) async {
    final before = videos.length;
    mpv().saysError('Failed to recognize file format.');
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(FakeMpv.opening * 2);
    expect(videos.length, before + 1);
  }

  /// mpv stands on a seek until the stream opens again.
  void stands() => mpv().properties.addAll(const {
    'pause': 'no',
    'core-idle': 'yes',
    'paused-for-cache': 'no',
    'vo-configured': 'yes',
    'current-vo': 'gpu',
  });

  /// mpv goes, with its image on the screen.
  void goes() {
    stands();
    mpv().properties['core-idle'] = 'no';
  }

  /// Long enough for a film that stands to open again: the time it stands is
  /// real, the turns that read the player are not.
  Future<void> turns(WidgetTester tester) async {
    const turn = Duration(milliseconds: 20);
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(turn));
      await tester.pump(turn);
    }
  }

  /// What the player was asked since it opened the stream last.
  List<String> askedSinceOpened() {
    final asked = mpv().asked;
    return asked.sublist(asked.lastIndexWhere((a) => a.startsWith('open')) + 1);
  }

  List<String> opened() => mpv().asked.where((a) => a.startsWith('open')).toList();

  group('the film\'s own subtitles', () {
    double drawn(WidgetTester tester) {
      final text = tester.widget<Text>(find.text('A line'));
      return text.textScaler!.scale(text.style!.fontSize!);
    }

    Future<void> says(WidgetTester tester, String line) async {
      mpv().saysSubtitle(line);
      // The stream first, then the text it brings.
      await tester.pump();
      await tester.pump();
    }

    testWidgets('follow the size of the viewer under the app\'s controls', (tester) async {
      final scale = ValueNotifier<double>(1);
      addTearDown(scale.dispose);
      await show(tester, subtitleScale: scale);
      await loads(tester);
      await says(tester, 'A line');
      expect(drawn(tester), 20);
      scale.value = 2;
      await tester.pump();
      expect(drawn(tester), 40);
      await leave(tester);
    });

    testWidgets('have the letters of the app, as the preview of their size', (tester) async {
      final scale = ValueNotifier<double>(1);
      addTearDown(scale.dispose);
      await show(tester, subtitleScale: scale, fontFamily: 'An app');
      await loads(tester);
      await says(tester, 'A line');
      expect(tester.widget<Text>(find.text('A line')).style?.fontFamily, 'An app');
      await leave(tester);
    });

    testWidgets('grow once with the text of the phone', (tester) async {
      final scale = ValueNotifier<double>(1);
      addTearDown(scale.dispose);
      await show(tester, subtitleScale: scale, textScaler: const TextScaler.linear(1.5));
      await loads(tester);
      await says(tester, 'A line');
      expect(drawn(tester), 30);
      await leave(tester);
    });
  });

  group('the subtitles nobody chose', () {
    testWidgets('are left to mpv', (tester) async {
      await show(tester, url: _phoneFilm);
      await tester.pump(FakeMpv.opening);

      expect(mpv().openedWith.single, isEmpty);
    });

    testWidgets('mpv turns none on, in the film or beside it, for an app that wants none', (tester) async {
      await show(tester, url: _phoneFilm, startsWithoutSubtitles: true);
      await tester.pump(FakeMpv.opening);

      expect(mpv().openedWith.single, {'sub-auto': 'no', 'subs-fallback': 'no'});
    });

    testWidgets('a stream still waits as long as it takes', (tester) async {
      await show(tester, startsWithoutSubtitles: true);
      await tester.pump(FakeMpv.opening);

      expect(mpv().openedWith.single, {'network-timeout': '0', 'sub-auto': 'no', 'subs-fallback': 'no'});
    });
  });

  testWidgets('the volume the app keeps is the one of every film', (tester) async {
    final volume = ValueNotifier<double>(100);
    addTearDown(volume.dispose);
    await show(tester, volume: volume);
    await loads(tester);
    expect(mpv().asked, isNot(contains(startsWith('volume'))));
    controls.setVolume(35);
    await tester.pump();
    expect(volume.value, 35);
    expect(mpv().asked, contains('volume 35'));
    await show(tester, url: _otherFilm, volume: volume);
    expect(videos, hasLength(2));
    expect(mpv().asked, contains('volume 35'));
    await leave(tester);
  });

  group('the tracks chosen stay through the jumps', () {
    Future<void> chooseTheSecond(WidgetTester tester, {String subtitle = 'embedded:2'}) async {
      await show(tester, files: [_subtitleFile]);
      await loads(tester);
      controls
        ..selectAudio('2')
        ..selectSubtitle(subtitle);
      await tester.pump(FakeMpv.opening);
    }

    testWidgets('one jump', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      await loads(tester, at: const Duration(minutes: 30));

      expect((mpv().state.track.audio.id, mpv().state.track.subtitle.id), ('2', '2'));
      await leave(tester);
    });

    testWidgets('a second jump before the file lists its tracks', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      await jump(tester, const Duration(minutes: 60));
      await loads(tester, at: const Duration(minutes: 60));

      expect((mpv().state.track.audio.id, mpv().state.track.subtitle.id), ('2', '2'));
      await leave(tester);
    });

    testWidgets('a third jump, with the file never loaded between', (tester) async {
      await chooseTheSecond(tester);
      for (final minutes in [30, 60, 90]) {
        await jump(tester, Duration(minutes: minutes));
      }
      await loads(tester, at: const Duration(minutes: 90));

      expect((mpv().state.track.audio.id, mpv().state.track.subtitle.id), ('2', '2'));
      // Only the last jump puts them back.
      expect(askedSinceOpened(), ['audio 2', 'subtitle 2']);
      await leave(tester);
    });

    testWidgets('what the person turns off between two jumps stays off', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      controls.selectSubtitle('off');
      await tester.pump(FakeMpv.opening);
      await jump(tester, const Duration(minutes: 60));
      await loads(tester, at: const Duration(minutes: 60));

      expect((mpv().state.track.audio.id, mpv().state.track.subtitle.id), ('2', 'no'));
      await leave(tester);
    });

    testWidgets('what the person turns off while the film opens stays off', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      controls.selectSubtitle('off');
      await tester.pump(FakeMpv.opening);
      await loads(tester, at: const Duration(minutes: 30));

      expect((mpv().state.track.audio.id, mpv().state.track.subtitle.id), ('2', 'no'));
      await leave(tester);
    });

    testWidgets('a subtitle of a file turned off during open() stays off', (tester) async {
      await chooseTheSecond(tester, subtitle: 'external:3');
      await beginJump(tester, const Duration(minutes: 30));
      controls.selectSubtitle('off');
      await tester.pump(FakeMpv.opening * 2);
      await loads(tester, at: const Duration(minutes: 30));

      expect((mpv().state.track.audio.id, mpv().state.track.subtitle.id), ('2', 'no'));
      await leave(tester);
    });

    testWidgets('subtitles off stay off at once, before the film shows its own', (tester) async {
      await chooseTheSecond(tester, subtitle: 'off');
      await jump(tester, const Duration(minutes: 30));
      expect(askedSinceOpened(), ['subtitle no']);

      await loads(tester, at: const Duration(minutes: 30));
      expect(askedSinceOpened(), ['subtitle no', 'audio 2']);
      await leave(tester);
    });

    testWidgets('turned off just as the film lists its tracks', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      mpv().loads(audio: _audio, subtitles: _subtitles);
      controls.selectSubtitle('off');
      await tester.pump(FakeMpv.opening);

      expect((mpv().state.track.audio.id, mpv().state.track.subtitle.id), ('2', 'no'));
      await leave(tester);
    });

    testWidgets('a film that lists its tracks before open() is back', (tester) async {
      await chooseTheSecond(tester);
      await beginJump(tester, const Duration(minutes: 30));
      mpv().loads(audio: _audio, subtitles: _subtitles);
      await tester.pump(FakeMpv.opening * 2);

      expect((mpv().state.track.audio.id, mpv().state.track.subtitle.id), ('2', '2'));
      await leave(tester);
    });

    testWidgets('what the person chooses while the film loads is asked once', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      controls
        ..selectAudio('no')
        ..selectSubtitle('external:3');
      await tester.pump(FakeMpv.opening);
      await loads(tester, at: const Duration(minutes: 30));

      expect(askedSinceOpened(), ['audio no', 'subtitle ${mpv().state.track.subtitle.id}']);
      expect(mpv().state.track.subtitle.id, endsWith('/stream/film/3'));
      await leave(tester);
    });

    // Added before the film lists its own, it would take the number of one
    // of them: mpv counts the tracks as they come.
    testWidgets('a subtitle of a file goes back after the tracks of the film', (tester) async {
      await chooseTheSecond(tester, subtitle: 'external:3');
      await jump(tester, const Duration(minutes: 30));
      expect(mpv().asked.last, startsWith('open'));
      await loads(tester, at: const Duration(minutes: 30));

      expect(mpv().state.track.audio.id, '2');
      expect(mpv().state.track.subtitle.id, endsWith('/stream/film/3'));
      await leave(tester);
    });

    testWidgets('a film that takes long to list its tracks', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      await tester.pump(const Duration(minutes: 5));
      await loads(tester, at: const Duration(minutes: 30));

      expect((mpv().state.track.audio.id, mpv().state.track.subtitle.id), ('2', '2'));
      await leave(tester);
    });

    testWidgets('a subtitle the film no longer has does not take the audio with it', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      mpv().loads(audio: _audio, subtitles: _subtitles.sublist(0, 1), at: const Duration(minutes: 30));
      await tester.pump(FakeMpv.opening);

      expect(askedSinceOpened(), ['audio 2']);
      await leave(tester);
    });

    testWidgets('nor an audio the film no longer has the subtitle', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      mpv().loads(audio: _audio.sublist(0, 1), subtitles: _subtitles, at: const Duration(minutes: 30));
      await tester.pump(FakeMpv.opening);

      expect(askedSinceOpened(), ['subtitle 2']);
      await leave(tester);
    });

    testWidgets('back from the end of the film, the last ones chosen', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      await loads(tester, at: const Duration(minutes: 30));
      controls
        ..selectAudio('1')
        ..selectSubtitle('off');
      await tester.pump(FakeMpv.opening);
      mpv().ends();
      await tester.pump(FakeMpv.opening);

      await jump(tester, const Duration(minutes: 30));
      await loads(tester, at: const Duration(minutes: 30));

      expect((mpv().state.track.audio.id, mpv().state.track.subtitle.id), ('1', 'no'));
      await leave(tester);
    });

    testWidgets('a pause between two jumps stays', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      controls.playOrPause();
      await tester.pump(FakeMpv.opening);
      await jump(tester, const Duration(minutes: 60));

      expect(opened().last, 'open 1:00:00 pause');
      await leave(tester);
    });

    testWidgets('a pause during open() stays through the next jump', (tester) async {
      await chooseTheSecond(tester);
      await beginJump(tester, const Duration(minutes: 30));
      controls.playOrPause();
      controls.seekTo(const Duration(minutes: 60));
      await tester.pump(FakeMpv.opening * 4);

      expect(opened().last, 'open 1:00:00 pause');
      expect(mpv().state.playing, isFalse);
      await leave(tester);
    });

    testWidgets('a pause while the next jump waits stays, and play again too', (tester) async {
      await chooseTheSecond(tester);
      await beginJump(tester, const Duration(minutes: 30));
      controls
        ..seekTo(const Duration(minutes: 60))
        ..playOrPause();
      await tester.pump(FakeMpv.opening * 4);
      expect((opened().last, mpv().state.playing), ('open 1:00:00 pause', false));

      controls.playOrPause();
      await tester.pump(FakeMpv.opening);
      await jump(tester, const Duration(minutes: 90));
      expect((opened().last, mpv().state.playing), ('open 1:30:00 play', true));
      await leave(tester);
    });

    testWidgets('a film the app lets go while a jump waits plays', (tester) async {
      late SsSubtitleHost host;
      await show(tester, onHost: (given) => host = given ?? host);
      await loads(tester);
      host.hold(const SsHold(message: 'wait'));
      await tester.pump(FakeMpv.opening);
      expect(mpv().state.playing, isFalse);

      await beginJump(tester, const Duration(minutes: 30));
      controls.seekTo(const Duration(minutes: 60));
      host.hold(null);
      await tester.pump(FakeMpv.opening * 4);

      expect((opened().last, mpv().state.playing), ('open 1:00:00 play', true));
      await leave(tester);
    });

    testWidgets('a film the app holds between two jumps opens again on a pause', (tester) async {
      late SsSubtitleHost host;
      await show(tester, onHost: (given) => host = given ?? host);
      await loads(tester);
      await jump(tester, const Duration(minutes: 30));
      host.hold(const SsHold(message: 'wait'));
      await tester.pump(FakeMpv.opening);
      await jump(tester, const Duration(minutes: 60));

      expect((opened().last, mpv().state.playing), ('open 1:00:00 pause', false));
      await leave(tester);
    });

    testWidgets('in the background a jump that waits does not play', (tester) async {
      await chooseTheSecond(tester);
      await beginJump(tester, const Duration(minutes: 30));
      controls.seekTo(const Duration(minutes: 60));
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump(FakeMpv.opening * 4);

      expect((opened().last, mpv().state.playing), ('open 1:00:00 pause', false));
      for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await leave(tester);
    });

    // A file can announce some of its tracks after the first ones.
    testWidgets('a track the film lists late', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      mpv().loads(audio: _audio, subtitles: _subtitles.sublist(0, 1));
      await tester.pump(FakeMpv.opening);
      expect(askedSinceOpened(), ['audio 2']);
      await loads(tester, at: const Duration(minutes: 30));
      await loads(tester, at: const Duration(minutes: 30));

      expect(askedSinceOpened(), ['audio 2', 'subtitle 2']);
      await leave(tester);
    });

    testWidgets('a track listed late, not over what the person chose', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      mpv().loads(audio: _audio, subtitles: _subtitles.sublist(0, 1));
      await tester.pump(FakeMpv.opening);
      controls.selectSubtitle('embedded:1');
      await tester.pump(FakeMpv.opening);
      await loads(tester, at: const Duration(minutes: 30));

      expect(askedSinceOpened(), ['audio 2', 'subtitle 1']);
      await leave(tester);
    });

    testWidgets('another film does not take them', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      await show(tester, url: _otherFilm);
      await loads(tester);
      await jump(tester, const Duration(minutes: 60));
      await loads(tester, at: const Duration(minutes: 60));

      expect(videos, hasLength(2));
      expect((mpv().state.track.audio.id, mpv().state.track.subtitle.id), ('auto', 'auto'));
      await leave(tester);
    });
  });

  // App #605: a file added first would take the number of a track of the film.
  group('a subtitle of a file, chosen while the film loads,', () {
    const file = 'subtitle http://127.0.0.1:1/stream/film/3';

    testWidgets('waits for the film to list its tracks, and the app does not', (tester) async {
      final chosen = <SsSubtitleChoice>[];
      final requested = <int>[];
      await show(tester, files: [_subtitleFile], onChosen: chosen.add, onFileRequested: requested.add);
      controls.selectSubtitle('external:3');
      await tester.pump(FakeMpv.opening);
      expect(chosen, [const SsSubtitleFile(fileIndex: 3)]);
      expect(requested, [3]);
      expect(askedSinceOpened(), isEmpty);
      expect(controls.subtitles.value.selectedId, 'external:3', reason: 'the menu says it is taken');

      await loads(tester);
      expect(askedSinceOpened(), [file]);
      await leave(tester);
    });

    testWidgets('waits also when the stream opens again', (tester) async {
      await show(tester, files: [_subtitleFile]);
      await loads(tester);
      await jump(tester, const Duration(minutes: 30));
      controls.selectSubtitle('external:3');
      await tester.pump(FakeMpv.opening);
      expect(askedSinceOpened(), isEmpty);

      await loads(tester, at: const Duration(minutes: 30));
      expect(askedSinceOpened(), [file]);
      await leave(tester);
    });

    testWidgets('gives way to what is chosen after it', (tester) async {
      await show(tester, files: [_subtitleFile]);
      controls
        ..selectSubtitle('external:3')
        ..selectSubtitle('off');
      await tester.pump(FakeMpv.opening);
      expect(controls.subtitles.value.selectedId, 'off');
      await loads(tester);

      expect(askedSinceOpened(), ['subtitle no']);
      await leave(tester);
    });

    testWidgets('is not lost to the answer to what was chosen before it', (tester) async {
      await show(tester, files: [_subtitleFile]);
      await loads(tester);
      await beginJump(tester, const Duration(minutes: 30));
      controls
        ..selectSubtitle('off')
        ..selectSubtitle('external:3');
      await tester.pump(FakeMpv.opening * 2);
      expect(controls.subtitles.value.selectedId, 'external:3');
      await loads(tester, at: const Duration(minutes: 30));

      expect(askedSinceOpened(), ['subtitle no', file]);
      await leave(tester);
    });

    testWidgets('still waits after another jump', (tester) async {
      await show(tester, files: [_subtitleFile]);
      await loads(tester);
      await beginJump(tester, const Duration(minutes: 30));
      controls
        ..selectSubtitle('off')
        ..selectSubtitle('external:3');
      await tester.pump(FakeMpv.opening * 2);
      await jump(tester, const Duration(minutes: 60));
      expect(askedSinceOpened(), isEmpty);
      await loads(tester, at: const Duration(minutes: 60));
      expect(askedSinceOpened(), [file]);

      controls.selectSubtitle('embedded:2');
      await tester.pump(FakeMpv.opening);
      await jump(tester, const Duration(minutes: 30));
      await loads(tester, at: const Duration(minutes: 30));
      expect(askedSinceOpened(), ['subtitle 2']);
      await leave(tester);
    });

    testWidgets('by the app too, which does not wait for it', (tester) async {
      late SsSubtitleHost host;
      await show(tester, onHost: (given) => host = given ?? host);
      var shown = false;
      unawaited(host.showFile('http://127.0.0.1:1/stream/film/3').then((_) => shown = true));
      await tester.pump(FakeMpv.opening);
      expect(shown, isTrue);
      expect(askedSinceOpened(), isEmpty);

      await loads(tester);
      expect(askedSinceOpened(), [file]);
      await leave(tester);
    });

    testWidgets('is asked once through a jump', (tester) async {
      await show(tester, initialSubtitle: const SsSubtitleFile(fileIndex: 3), files: [_subtitleFile]);
      await jump(tester, const Duration(minutes: 30));
      await loads(tester, at: const Duration(minutes: 30));

      expect(askedSinceOpened(), [file]);
      await leave(tester);
    });

    testWidgets('is told to the app though it takes long to open', (tester) async {
      final chosen = <SsSubtitleChoice>[];
      final opens = Completer<void>();
      await show(tester, files: [_subtitleFile], onChosen: chosen.add);
      await loads(tester);
      mpv().subtitleOpens = opens.future;
      controls.selectSubtitle('external:3');
      await tester.pump(FakeMpv.opening);
      expect(chosen, [const SsSubtitleFile(fileIndex: 3)]);
      opens.complete();
      await leave(tester);
    });

    testWidgets('after the end of the film is asked at once', (tester) async {
      await show(tester, files: [_subtitleFile]);
      await loads(tester);
      mpv().ends();
      await tester.pump(FakeMpv.opening);
      controls.selectSubtitle('external:3');
      await tester.pump(FakeMpv.opening);

      expect(askedSinceOpened(), [file]);
      await leave(tester);
    });
  });

  // App #277: the film stands with its data in memory, and the player has not
  // got to the jump yet.
  group('a jump behind a subtitle that takes long to open', () {
    Future<void> standsBeforeIt(WidgetTester tester, {Duration? after}) async {
      final opens = Completer<void>();
      await show(tester, files: [_subtitleFile]);
      await loads(tester);
      goes();
      await turns(tester);
      if (after != null) {
        controls.seekTo(after);
        await tester.pump();
      }
      mpv().subtitleOpens = opens.future;
      controls
        ..selectSubtitle('external:3')
        ..seekTo(const Duration(minutes: 40));
      stands();
      mpv().properties['demuxer-cache-duration'] = '171.250000';
      mpv().saysBuffering(true);
      await turns(tester);
      mpv().subtitleOpens = null;
      opens.complete();
      await tester.pump(FakeMpv.opening * 4);
    }

    testWidgets('is where the stream opens again, once', (tester) async {
      await standsBeforeIt(tester);
      expect(opened(), ['open 00:00 play', 'open 40:00 play']);

      await turns(tester);
      expect(opened(), hasLength(2));
      await leave(tester);
    });

    testWidgets('counts more than the jump before it', (tester) async {
      await standsBeforeIt(tester, after: const Duration(minutes: 20));

      expect(opened(), ['open 00:00 play', 'open 40:00 play']);
      await leave(tester);
    });
  });

  // App #605: media_kit does one thing at a time, and until its turn comes the
  // player still says it plays.
  group('a pause behind a subtitle that takes long to open', () {
    late Completer<void> opens;

    Future<void> pauseBehindIt(WidgetTester tester) async {
      opens = Completer<void>();
      await show(tester, files: [_subtitleFile]);
      await loads(tester);
      goes();
      await turns(tester);
      mpv().subtitleOpens = opens.future;
      controls
        ..selectSubtitle('external:3')
        ..playOrPause();
      await tester.pump(FakeMpv.opening);
      expect(mpv().state.playing, isTrue);
    }

    Future<void> opensNow(WidgetTester tester) async {
      mpv().subtitleOpens = null;
      opens.complete();
      await tester.pump(FakeMpv.opening * 4);
    }

    testWidgets('stays through a jump', (tester) async {
      await pauseBehindIt(tester);
      await jump(tester, const Duration(minutes: 30));
      await opensNow(tester);

      expect((opened().last, mpv().state.playing), ('open 30:00 pause', false));
      await leave(tester);
    });

    testWidgets('stays when the film stands and opens again', (tester) async {
      await pauseBehindIt(tester);
      stands();
      mpv().properties['demuxer-cache-duration'] = '171.250000';
      mpv().saysBuffering(true);
      await turns(tester);
      await opensNow(tester);

      expect((opened().last, mpv().state.playing), ('open 01:00 pause', false));
      await leave(tester);
    });

    testWidgets('and play again is play', (tester) async {
      await pauseBehindIt(tester);
      controls.playOrPause();
      await jump(tester, const Duration(minutes: 30));
      await opensNow(tester);

      expect((opened().last, mpv().state.playing), ('open 30:00 play', true));
      await leave(tester);
    });

    testWidgets('of a film played again after its end', (tester) async {
      await show(tester, files: [_subtitleFile]);
      await loads(tester);
      mpv().ends();
      await tester.pump(FakeMpv.opening);
      controls.playOrPause();
      await tester.pump(FakeMpv.opening);
      expect(mpv().state.playing, isTrue);

      opens = Completer<void>();
      mpv().subtitleOpens = opens.future;
      controls
        ..selectSubtitle('external:3')
        ..playOrPause();
      await jump(tester, const Duration(minutes: 30));
      await opensNow(tester);

      expect((opened().last, mpv().state.playing), ('open 30:00 pause', false));
      await leave(tester);
    });
  });

  group('a decoder that does not open', () {
    const attempt = 'Could not open codec.';
    const noVideo = "Failed to initialize a decoder for codec 'hevc'.";
    const noAudio = "Failed to initialize a decoder for codec 'eac3'.";
    late List<String> told;

    setUp(() => told = []);

    Future<void> moves(WidgetTester tester) async {
      for (final second in [1, 2, 3]) {
        mpv().saysPosition(Duration(minutes: 1, seconds: second));
        await tester.pump();
      }
    }

    testWidgets('is no error while mpv has another to try', (tester) async {
      await show(tester, onError: told.add);
      mpv().saysDecoderError('vd', attempt);
      await tester.pump();
      expect(controls.error.value, isNull);
      expect(told, isEmpty);
      await leave(tester);
    });

    testWidgets('is one when it was the last of the video', (tester) async {
      await show(tester, onError: told.add);
      mpv().saysDecoderError('vd', attempt);
      mpv().saysDecoderError('vd', noVideo);
      await tester.pump();
      expect(controls.error.value, noVideo);
      expect(told, [noVideo]);
      await leave(tester);
    });

    testWidgets('leaves the error while the audio alone goes on (app #767)', (tester) async {
      await show(tester);
      await loads(tester);
      mpv().saysDecoderError('vd', noVideo);
      await moves(tester);
      expect(controls.error.value, noVideo);
      await leave(tester);
    });

    testWidgets('until a picture comes, when the stream opens again', (tester) async {
      await show(tester);
      await loads(tester);
      mpv().saysDecoderError('vd', noVideo);
      await moves(tester);
      await jump(tester, const Duration(minutes: 30));
      await loads(tester, at: const Duration(minutes: 30));
      expect(controls.error.value, noVideo);
      mpv().saysPicture();
      await tester.pump();
      expect(controls.error.value, isNull);
      await leave(tester);
    });

    testWidgets('of the audio is no error of the video (app #767)', (tester) async {
      await show(tester, onError: told.add);
      mpv().saysDecoderError('ad', attempt);
      mpv().saysDecoderError('ad', noAudio);
      await tester.pump();
      expect(controls.error.value, isNull);
      expect(told, isEmpty);
      await leave(tester);
    });

    testWidgets('of the audio is one when the file has nothing else', (tester) async {
      await show(tester, onError: told.add);
      mpv().saysDecoderError('ad', noAudio);
      mpv().saysNothingToPlay();
      await tester.pump();
      expect(controls.error.value, 'No video or audio streams selected.');
      expect(told, hasLength(1));
      await leave(tester);
    });
  });

  testWidgets('a piece of the audio that is broken is no error of the video (app #767)', (tester) async {
    final told = <String>[];
    await show(tester, onError: told.add);
    mpv().saysDecoderError('ad', 'Error decoding audio.');
    await tester.pump();
    expect(controls.error.value, isNull);
    expect(told, isEmpty);
    await leave(tester);
  });

  group('what fails beside the video is no error of it (app #768)', () {
    const noSound = 'Could not open/initialize audio device -> no sound.';
    const subtitle = 'http://127.0.0.1:1/stream/film/3';
    late List<String> told;

    setUp(() => told = []);

    Future<void> says(WidgetTester tester, List<String> errors) async {
      errors.forEach(mpv().saysError);
      await tester.pump();
    }

    testWidgets('a subtitle file that does not open', (tester) async {
      await show(tester, onError: told.add, files: [_subtitleFile]);
      await loads(tester);
      controls.selectSubtitle('external:3');
      await tester.pump(FakeMpv.opening);
      await says(tester, ['Failed to open $subtitle.', 'Can not open external file $subtitle.']);
      expect(controls.error.value, isNull);
      expect(told, isEmpty);
      await leave(tester);
    });

    testWidgets('one chosen before another, that fails late', (tester) async {
      await show(tester, onError: told.add, files: [_subtitleFile]);
      await loads(tester);
      controls.selectSubtitle('external:3');
      await tester.pump(FakeMpv.opening);
      controls.selectSubtitle('off');
      await tester.pump(FakeMpv.opening);
      await says(tester, ['Failed to open $subtitle.']);
      expect(controls.error.value, isNull);
      await leave(tester);
    });

    testWidgets('but the film that does not open is one', (tester) async {
      await show(tester, onError: told.add, files: [_subtitleFile]);
      await loads(tester);
      controls.selectSubtitle('external:3');
      await tester.pump(FakeMpv.opening);
      await says(tester, ['Failed to open $_film.']);
      expect(told, ['Failed to open $_film.']);
      await leave(tester);
    });

    testWidgets('the sound that has no output, with the film on the screen', (tester) async {
      await show(tester, onError: told.add);
      await loads(tester);
      await says(tester, [noSound]);
      expect(controls.error.value, isNull);
      expect(told, isEmpty);
      await leave(tester);
    });

    testWidgets('the sound that fails at the end of the film', (tester) async {
      await show(tester, onError: told.add);
      await loads(tester);
      // media_kit forgets the tracks then.
      mpv().ends();
      await tester.pump();
      await says(tester, [noSound]);
      expect(told, isEmpty);
      await leave(tester);
    });

    testWidgets('a subtitle file that fails once the stream opens again', (tester) async {
      await show(tester, onError: told.add, files: [_subtitleFile]);
      await loads(tester);
      controls.selectSubtitle('external:3');
      await tester.pump(FakeMpv.opening);
      // Or the stream opened again would ask for it once more.
      controls.selectSubtitle('off');
      await tester.pump(FakeMpv.opening);
      await jump(tester, const Duration(minutes: 30));
      await loads(tester, at: const Duration(minutes: 30));
      await says(tester, ['Failed to open $subtitle.']);
      expect(told, isEmpty);
      await leave(tester);
    });

    testWidgets('but with no video there is nothing else', (tester) async {
      await show(tester, onError: told.add);
      mpv().loads(audio: _audio, video: const [VideoTrack('1', 'Cover', null, albumart: true)]);
      await tester.pump(FakeMpv.opening);
      await says(tester, [noSound]);
      expect(told, [noSound], reason: 'a cover is no video');
      await leave(tester);
    });
  });

  for (final noOutput in const [
    'Could not initialize video chain.',
    'Error opening/initializing the selected video_out (--vo) device.',
  ]) {
    testWidgets('a video with no output stays an error while the audio goes on (app #768): $noOutput', (tester) async {
      final told = <String>[];
      await show(tester, onError: told.add);
      await loads(tester);
      mpv().saysFatal(noOutput);
      for (final second in [1, 2, 3]) {
        mpv().saysPosition(Duration(minutes: 1, seconds: second));
        await tester.pump();
      }
      expect(controls.error.value, noOutput);
      expect(told, [noOutput]);
      mpv().saysPicture();
      await tester.pump();
      expect(controls.error.value, isNull);
      await leave(tester);
    });
  }

  group('a server that refuses the connection (app #770)', () {
    // ffmpeg's words, with the server and not the file.
    String refusedBy(String server) => 'tcp: Connection to tcp://$server failed: Connection refused';
    late List<String> told;

    setUp(() => told = []);

    Future<void> choosesAWebSubtitle(WidgetTester tester) async {
      SsSubtitleHost? host;
      await show(tester, onError: told.add, onHost: (given) => host = given ?? host);
      await loads(tester);
      unawaited(host!.showFile('http://192.0.2.7:8080/Film.it.srt'));
      await tester.pump(FakeMpv.opening);
    }

    testWidgets('is no error of the film when it has only the subtitle', (tester) async {
      await choosesAWebSubtitle(tester);
      mpv().saysError(refusedBy('192.0.2.7:8080'));
      await tester.pump();
      expect(controls.error.value, isNull);
      expect(told, isEmpty);
      await leave(tester);
    });

    testWidgets('is none either when the server has no address', (tester) async {
      const unknown = 'tcp: Failed to resolve hostname subtitles.example: nodename nor servname provided';
      SsSubtitleHost? host;
      await show(tester, onError: told.add, onHost: (given) => host = given ?? host);
      await loads(tester);
      unawaited(host!.showFile('https://subtitles.example/Film.it.srt'));
      await tester.pump(FakeMpv.opening);
      mpv().saysError(unknown);
      await tester.pump();
      expect(told, isEmpty);
      await leave(tester);
    });

    testWidgets('is one when it is the film\'s', (tester) async {
      await choosesAWebSubtitle(tester);
      mpv().saysError(refusedBy('127.0.0.1:1'));
      await tester.pump();
      expect(told, [refusedBy('127.0.0.1:1')]);
      await leave(tester);
    });
  });

  group('a file of audio alone that stops says so (app #770)', () {
    const noDecoder = "Failed to initialize a decoder for codec 'truehd'.";
    const noConversion = 'Cannot convert decoder/filter output to any format supported by the output.';
    late List<String> told;

    setUp(() => told = []);

    Future<void> loadsTheAudioAlone(WidgetTester tester) async {
      await show(tester, onError: told.add);
      mpv().loads(audio: _audio, video: const []);
      await tester.pump(FakeMpv.opening);
    }

    testWidgets('when no decoder opens for the track chosen', (tester) async {
      await loadsTheAudioAlone(tester);
      mpv().saysDecoderError('ad', 'Could not open codec.');
      mpv().saysDecoderError('ad', noDecoder);
      mpv().stops();
      await tester.pump();
      expect(controls.error.value, noDecoder);
      expect(told, [noDecoder]);
      await leave(tester);
    });

    testWidgets('when its sound cannot be converted', (tester) async {
      await loadsTheAudioAlone(tester);
      mpv().saysFatal(noConversion, prefix: 'af');
      mpv().stops();
      await tester.pump();
      expect(controls.error.value, noConversion);
      expect(told, [noConversion]);
      await leave(tester);
    });

    testWidgets('once, when mpv says it in other words as it opens', (tester) async {
      await loadsTheAudioAlone(tester);
      mpv().saysDecoderError('ad', noDecoder);
      await tester.pump();
      mpv().saysNothingToPlay();
      await tester.pump();
      mpv().stops();
      await tester.pump();
      expect(told, ['No video or audio streams selected.']);
      await leave(tester);
    });

    testWidgets('once, also when that comes after', (tester) async {
      await loadsTheAudioAlone(tester);
      mpv().saysDecoderError('ad', noDecoder);
      mpv().stops();
      await tester.pump();
      mpv().saysNothingToPlay();
      await tester.pump();
      expect(told, [noDecoder]);
      await leave(tester);
    });

    testWidgets('once, when its filters fail for that', (tester) async {
      const noFilter = 'Audio filter initialized failed!';
      await loadsTheAudioAlone(tester);
      mpv().saysFatal(noConversion, prefix: 'af');
      await tester.pump();
      mpv().saysError(noFilter);
      await tester.pump();
      mpv().stops();
      await tester.pump();
      expect(told, [noFilter]);
      await leave(tester);
    });

    testWidgets('not when its video is listed later', (tester) async {
      await loadsTheAudioAlone(tester);
      mpv().saysDecoderError('ad', noDecoder);
      mpv().saysFatal(noConversion, prefix: 'af');
      await tester.pump();
      expect(told, isEmpty);
      await loads(tester);
      mpv().ends();
      await tester.pump();
      expect(controls.error.value, isNull);
      expect(told, isEmpty);
      await leave(tester);
    });

    Future<void> loadsASongWithACover(WidgetTester tester) async {
      await show(tester, onError: told.add);
      mpv().loads(audio: _audio, video: const [VideoTrack('1', 'Cover', null, albumart: true)]);
      await tester.pump(FakeMpv.opening);
    }

    Future<void> goesOn(WidgetTester tester) async {
      for (final second in [1, 2, 3]) {
        mpv().saysPosition(Duration(minutes: 1, seconds: second));
        await tester.pump();
      }
    }

    // mpv does not stop: it has the cover.
    testWidgets('not at the end of a song heard with another track', (tester) async {
      await loadsASongWithACover(tester);
      mpv().saysDecoderError('ad', noDecoder);
      await tester.pump();
      await mpv().setAudioTrack(_audio[1]);
      await goesOn(tester);
      mpv().ends();
      await tester.pump();
      expect(controls.error.value, isNull);
      expect(told, isEmpty);
      await leave(tester);
    });

    testWidgets('when the other track fails too', (tester) async {
      await loadsASongWithACover(tester);
      mpv().saysDecoderError('ad', noDecoder);
      await goesOn(tester);
      mpv().saysFatal(noConversion, prefix: 'af');
      mpv().ends();
      await tester.pump();
      expect(told, [noConversion]);
      await leave(tester);
    });

    testWidgets('halfway, with the last point it was at said after', (tester) async {
      await loadsTheAudioAlone(tester);
      await goesOn(tester);
      mpv().saysDecoderError('ad', noDecoder);
      mpv().saysPosition(const Duration(minutes: 1, seconds: 4));
      mpv().stops();
      await tester.pump();
      expect(told, [noDecoder]);
      await leave(tester);
    });

    testWidgets('not when it is the video that cannot be converted', (tester) async {
      await loadsTheAudioAlone(tester);
      mpv().saysFatal(noConversion, prefix: 'vf');
      mpv().stops();
      await tester.pump();
      expect(controls.error.value, isNull);
      expect(told, isEmpty);
      await leave(tester);
    });

    testWidgets('not when the stream opens again, which lists no track', (tester) async {
      await loadsTheAudioAlone(tester);
      mpv().saysDecoderError('ad', noDecoder);
      await tester.pump();
      await jump(tester, const Duration(minutes: 30));
      expect(told, isEmpty);
      await leave(tester);
    });

    testWidgets('but a film goes on without that sound', (tester) async {
      await show(tester, onError: told.add);
      await loads(tester);
      mpv().saysDecoderError('ad', noDecoder);
      mpv().saysFatal(noConversion, prefix: 'af');
      await tester.pump();
      expect(controls.error.value, isNull);
      expect(told, isEmpty);
      await leave(tester);
    });
  });

  // mpv goes on to the next decoder after each of these.
  for (final attempt in const [
    'Could not copy back hardware decoded frame.',
    'Could not set codec parameters.',
  ]) {
    testWidgets('an attempt of the video decoder is no error (app #770): $attempt', (tester) async {
      final told = <String>[];
      await show(tester, onError: told.add);
      await loads(tester);
      mpv().saysDecoderError('vd', attempt);
      await tester.pump();
      expect(controls.error.value, isNull);
      expect(told, isEmpty);
      await leave(tester);
    });
  }

  testWidgets('any other error goes once the film moves on', (tester) async {
    await show(tester);
    await loads(tester);
    mpv().saysError('tcp: Connection reset');
    await tester.pump();
    expect(controls.error.value, 'tcp: Connection reset');
    for (final second in [1, 2, 3]) {
      mpv().saysPosition(Duration(minutes: 1, seconds: second));
      await tester.pump();
    }
    expect(controls.error.value, isNull);
    await leave(tester);
  });

  testWidgets('another address says nothing of the film before', (tester) async {
    await show(tester);
    await loads(tester);
    expect(controls.audio.value.options, isNotEmpty);
    mpv().saysBuffering(true);
    await tester.pump(FakeMpv.opening);
    expect(controls.buffering.value, isTrue);
    final answer = Completer<int>();
    server.status = answer.future;

    void saysNothing() {
      expect(controls.position.value, Duration.zero);
      expect(controls.duration.value, isNull);
      expect(controls.playing.value, isFalse);
      expect(controls.buffering.value, isFalse);
      expect(controls.audio.value.options, isEmpty);
    }

    await show(tester, url: _otherFilm);
    expect(controls.phase.value, SsPlayerPhase.opening);
    saysNothing();

    answer.complete(HttpStatus.notFound);
    await tester.pump(FakeMpv.opening);
    expect(controls.phase.value, SsPlayerPhase.failed);
    saysNothing();
    await leave(tester);
  });

  group('a film opened paused', () {
    testWidgets('stays so, and plays when it is asked', (tester) async {
      await show(tester, startPaused: true);
      expect(opened(), ['open 00:00 pause']);
      await loads(tester);
      expect(controls.playing.value, isFalse);
      controls.playOrPause();
      await tester.pump();
      expect(controls.playing.value, isTrue);
      await leave(tester);
    });

    testWidgets('any other plays at once', (tester) async {
      await show(tester);
      expect(opened(), ['open 00:00 play']);
      await leave(tester);
    });

    testWidgets('stays so when it is tried again', (tester) async {
      await show(tester, startPaused: true);
      await triesAgain(tester);
      expect(opened(), ['open 00:00 pause']);
      await leave(tester);
    });

    testWidgets('played by the person, it is tried again playing', (tester) async {
      await show(tester, startPaused: true);
      controls.playOrPause();
      await tester.pump();
      await triesAgain(tester);
      expect(opened(), ['open 00:00 play']);
      await triesAgain(tester);
      expect(opened(), ['open 00:00 play']);
      await leave(tester);
    });

    testWidgets('stays so through a jump', (tester) async {
      await show(tester, startPaused: true);
      await jump(tester, const Duration(minutes: 30));
      expect(opened(), ['open 00:00 pause', 'open 30:00 pause']);
      await leave(tester);
    });

    testWidgets('one paused later is tried again playing, as ever', (tester) async {
      await show(tester);
      controls.playOrPause();
      await tester.pump();
      await triesAgain(tester);
      expect(opened(), ['open 00:00 play']);
      await leave(tester);
    });
  });

  group('a film that stands on a seek opens again', () {
    /// The time a stand lasts is real, the turns that read the player are not.
    Future<void> stand(WidgetTester tester) async {
      const turn = Duration(milliseconds: 20);
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(turn));
        await tester.pump(turn);
      }
    }

    testWidgets('where a plain seek went', (tester) async {
      await show(tester);
      await loads(tester);
      stands();
      controls.seekTo(const Duration(minutes: 30));
      await stand(tester);

      expect(mpv().asked, contains('seek 30:00'));
      expect(opened().last, 'open 30:00 play');
      // Opened again, it has no right to another.
      await stand(tester);
      expect(opened(), hasLength(2));
      await leave(tester);
    });

    testWidgets('not when a jump has just opened it again', (tester) async {
      await show(tester);
      await loads(tester);
      stands();
      controls.seekTo(const Duration(minutes: 30));
      await tester.pump();
      await jump(tester, const Duration(minutes: 60));
      expect(opened(), hasLength(2));

      await stand(tester);

      expect(opened(), hasLength(2));
      await leave(tester);
    });

    testWidgets('back to the front, when Android gives another surface', (tester) async {
      await show(tester);
      await loads(tester);
      await stand(tester);
      expect(opened(), hasLength(1));

      stands();
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await stand(tester);

      expect(opened(), hasLength(2));
      await leave(tester);
    });
  });

  // App #277: the image came, the film went for an instant, then it stood for
  // good with minutes of it in the player's memory.
  group('a film that stands after it went', () {
    /// It goes, then stands with [ahead] seconds of the film in memory.
    Future<void> goesThenStands(WidgetTester tester, {required String ahead}) async {
      await show(tester);
      await loads(tester);
      goes();
      videos.last.firstFrame.complete();
      await turns(tester);
      expect(opened(), hasLength(1));
      stands();
      mpv().properties['demuxer-cache-duration'] = ahead;
      mpv().saysBuffering(true);
    }

    testWidgets('opens again where it is, with the film in memory', (tester) async {
      await goesThenStands(tester, ahead: '171.250000');
      await turns(tester);

      expect(opened(), ['open 00:00 play', 'open 01:00 play']);
      await leave(tester);
    });

    testWidgets('waits, with nothing in memory', (tester) async {
      await goesThenStands(tester, ahead: '0.000000');
      await turns(tester);

      expect(opened(), hasLength(1));
      await leave(tester);
    });

    testWidgets('is left alone once the person pauses it', (tester) async {
      await goesThenStands(tester, ahead: '171.250000');
      controls.playOrPause();
      mpv().properties['pause'] = 'yes';
      await turns(tester);

      expect(opened(), hasLength(1));
      expect(mpv().state.playing, isFalse);
      await leave(tester);
    });
  });

  group('the subtitle put back', () {
    testWidgets('comes when the host lists its file, later', (tester) async {
      await show(tester, initialSubtitle: const SsSubtitleFile(fileIndex: 3));
      await loads(tester);
      expect(mpv().state.track.subtitle.id, 'auto');

      await show(tester, initialSubtitle: const SsSubtitleFile(fileIndex: 3), files: [_subtitleFile]);

      expect(mpv().state.track.subtitle.id, endsWith('/stream/film/3'));
      await leave(tester);
    });

    testWidgets('not over what the person chose meanwhile', (tester) async {
      await show(tester, initialSubtitle: const SsSubtitleFile(fileIndex: 3));
      await loads(tester);
      controls.selectSubtitle('embedded:1');
      await tester.pump(FakeMpv.opening);

      await show(tester, initialSubtitle: const SsSubtitleFile(fileIndex: 3), files: [_subtitleFile]);

      expect(mpv().state.track.subtitle.id, '1');
      await leave(tester);
    });
  });

  // App #591: the film was open, and the player started again by itself.
  testWidgets('a track chosen in the player before comes back, given back late', (tester) async {
    await show(tester);
    await loads(tester);
    controls.selectSubtitle('embedded:2');
    await tester.pump(FakeMpv.opening);
    await triesAgain(tester);
    await show(tester, initialSubtitle: const SsSubtitleEmbedded(id: '2', language: 'en'));
    await loads(tester);

    expect(askedSinceOpened(), ['subtitle 2']);
    await leave(tester);
  });

  testWidgets('a subtitle of the app comes back too, once, and is no choice of the person', (tester) async {
    late SsSubtitleHost host;
    final shown = <(String, SsSubtitleHost)>[];
    final chosen = <SsSubtitleChoice>[];
    Future<void> page([SsSubtitleChoice? initial]) => show(
          tester,
          initialSubtitle: initial,
          onHost: (given) => host = given ?? host,
          onExtra: (id, host) => shown.add((id, host)),
          onChosen: chosen.add,
        );
    await page();
    await loads(tester);
    await triesAgain(tester);
    await page(const SsSubtitleExtra(id: 'translated'));
    await loads(tester);
    await loads(tester);

    expect(shown, [('translated', host)]);
    expect(chosen, isEmpty);
    await leave(tester);
  });

  testWidgets('the menu ticks the track mpv uses, not only one that was asked', (tester) async {
    await show(tester);
    await loads(tester);
    await mpv().says('track-list', '[{"type":"audio","id":1,"selected":true},{"type":"sub","id":2,"selected":true}]');
    await tester.pump(FakeMpv.opening);

    expect(controls.audio.value.selectedId, '1');
    expect(controls.subtitles.value.selectedId, 'embedded:2');
    await leave(tester);
  });

  testWidgets('goes also when the app fails on its last point', (tester) async {
    await show(tester, onPosition: (_, _) => throw StateError('the page is gone'));
    await loads(tester);
    final player = mpv();

    await tester.pumpWidget(const SizedBox());
    await tester.pump(FakeMpv.opening * 2);

    expect(tester.takeException(), isStateError);
    expect(player.disposed, isTrue);
  });
}
