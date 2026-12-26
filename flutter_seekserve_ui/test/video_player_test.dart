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
const _otherFilm = 'http://127.0.0.1:1/stream/other/0';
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
  }) async {
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: SsVideoPlayer(
          streamUrl: url,
          unstickAfter: _stuckAfter,
          initialSubtitle: initialSubtitle,
          torrentFiles: files,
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
    ));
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

  /// What the player waits for can last seconds: nothing is left behind.
  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }

  /// mpv stands on a seek until the stream opens again.
  void stands() => mpv().properties.addAll(const {
        'pause': 'no',
        'core-idle': 'yes',
        'paused-for-cache': 'no',
        'vo-configured': 'yes',
        'current-vo': 'gpu',
      });

  List<String> opened() => mpv().asked.where((a) => a.startsWith('open')).toList();

  group('the tracks chosen stay through the jumps', () {
    Future<void> chooseTheSecond(WidgetTester tester) async {
      await show(tester);
      await loads(tester);
      controls
        ..selectAudio('2')
        ..selectSubtitle('embedded:2');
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

    testWidgets('a pause between two jumps stays', (tester) async {
      await chooseTheSecond(tester);
      await jump(tester, const Duration(minutes: 30));
      controls.playOrPause();
      await tester.pump(FakeMpv.opening);
      await jump(tester, const Duration(minutes: 60));

      expect(opened().last, 'open 1:00:00 pause');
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

  group('the subtitle put back', () {
    const file = FileInfo(index: 3, path: 'Film.it.srt', size: 10);

    testWidgets('comes when the host lists its file, later', (tester) async {
      await show(tester, initialSubtitle: const SsSubtitleFile(fileIndex: 3));
      await loads(tester);
      expect(mpv().state.track.subtitle.id, 'auto');

      await show(tester, initialSubtitle: const SsSubtitleFile(fileIndex: 3), files: [file]);

      expect(mpv().state.track.subtitle.id, endsWith('/stream/film/3'));
      await leave(tester);
    });

    testWidgets('not over what the person chose meanwhile', (tester) async {
      await show(tester, initialSubtitle: const SsSubtitleFile(fileIndex: 3));
      await loads(tester);
      controls.selectSubtitle('embedded:1');
      await tester.pump(FakeMpv.opening);

      await show(tester, initialSubtitle: const SsSubtitleFile(fileIndex: 3), files: [file]);

      expect(mpv().state.track.subtitle.id, '1');
      await leave(tester);
    });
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
}
