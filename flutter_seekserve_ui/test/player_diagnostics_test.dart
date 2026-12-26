import 'dart:async';

import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the video player says of itself, for the app's debug log (app
/// BUG-238, BUG-239, DEC-662): its messages with no address, at most so
/// many, the stages of its life with the time each took, and its state.
void main() {
  group('the messages carry no address', () {
    test('a stream address, with its token, becomes <url>', () {
      expect(
        ssRedactPlayerLog(
          'Opening http://127.0.0.1:41234/stream/abc123/0?token=secret done',
        ),
        'Opening <url> done',
      );
    });

    test('a file on the phone becomes <file>, with the rest of its line', () {
      expect(
        ssRedactPlayerLog(
          'Opening /data/user/0/it.app/files/Show.S01E01.mkv for reading',
        ),
        'Opening <file>',
      );
      expect(ssRedactPlayerLog('file:///storage/emulated/0/a.mp4'), '<url>');
    });

    test('no part of a name with spaces is left (app BUG-271)', () {
      expect(
        ssRedactPlayerLog(
          'Opening /data/user/0/it.app/files/Night Of The Living Dead '
          '1990 1080p BluRay HEVC x265 5.1.mkv',
        ),
        'Opening <file>',
      );
      expect(
        ssRedactPlayerLog(
          'Loading external files in /storage/emulated/0/A Film/\n'
          'next line',
        ),
        'Loading external files in <file>\nnext line',
      );
    });

    test('a network address becomes <address>', () {
      expect(
        ssRedactPlayerLog('connected to 192.168.1.20:8080 now'),
        'connected to <address> now',
      );
    });

    test('which torrent it is and its token stay out, also without the host (app #602)', () {
      final code = 'aB' * 20;
      expect(
        ssRedactPlayerLog('request: GET /stream/$code/0?token=secret HTTP/1.1'),
        'request: GET <url> HTTP/1.1',
      );
      expect(ssRedactPlayerLog('no reader for $code, nor for ${'0' * 64}'), 'no reader for <id>, nor for <id>');
    });

    test('the name the film gives itself stays out', () {
      expect(ssRedactPlayerLog(' Title: A Film (2020)'), ' Title: <text>');
      expect(ssRedactPlayerLog('  title           : A Film (2020)'), '  title           : <text>');
      expect(
        ssRedactPlayerLog("Set property: force-media-title=\"A Film\" -> 1"),
        'Set property: force-media-title=<text>',
      );
      expect(
        ssRedactPlayerLog(" (+) Video --vid=1 (*) 'A Film's end' (h264 1920x1080 23.976fps)"),
        ' (+) Video --vid=1 (*) <text> (h264 1920x1080 23.976fps)',
      );
    });

    test('nor does it come out of what the file says of itself', () {
      for (final tag in const ['Title: A Film', 'Comment: A Film', 'Description: a man', 'Series: A Film', 'Album: A Film']) {
        expect(ssRedactPlayerLog('info display-tags:  $tag'), 'info display-tags:  <text>');
      }
      expect(
        ssRedactPlayerLog("info cplayer:  (+) --edition=0 'A Film' (*)"),
        'info cplayer:  (+) --edition=0 <text> (*)',
      );
    });

    test('nor out of a name that mpv cuts, and its closing quote with it', () {
      for (final name in const ['A Film that goes on', "The film's name that goes on"]) {
        expect(
          ssRedactPlayerLog("info cplayer:  (+) --edition=0 '$name"),
          'info cplayer:  (+) --edition=0 <text>',
        );
      }
      expect(
        ssRedactPlayerLog("info cplayer:  (+) Subs  --sid=3 'The film's name' (subrip) (external)"),
        'info cplayer:  (+) Subs  --sid=3 <text> (subrip) (external)',
      );
    });

    test('nor out of a command that failed: a subtitle has the name of its file', () {
      for (final address in const ['file:///data/user/0/x/A%20Film.srt', 'http://127.0.0.1:1/stream/x/3']) {
        expect(
          ssRedactPlayerLog('error running command _command(sub-add, $address, select, A Film.srt, auto)'),
          'error running command _command(sub-add <text>)',
        );
      }
    });

    test('the rest stays as it is', () {
      expect(
        ssRedactPlayerLog('h264_mediacodec: queueInputBuffer failed: -22'),
        'h264_mediacodec: queueInputBuffer failed: -22',
      );
      for (final line in const [
        "Selected decoder: h264 - 'H.264 / AVC'",
        'colour 0123456789abcdef0123456789abcdef',
        'Subtitle track 2 is on',
      ]) {
        expect(ssRedactPlayerLog(line), line);
      }
    });
  });

  test('at most so many lines, then one that says the rest is left out', () {
    final lines = <String>[];
    final log = SsCappedLog(max: 2, write: lines.add);

    log
      ..add('one')
      ..add('two')
      ..add('three')
      ..add('four');

    expect(lines, ['one', 'two', 'more lines left out (at most 2)']);
  });

  group('the stages of a player', () {
    late Duration now;
    late List<SsPlayerStageEvent> events;
    late List<void Function()> timers;
    late SsPlayerLife life;

    Timer fakeTimer(Duration after, void Function() fire) {
      timers.add(fire);
      return _FakeTimer();
    }

    setUp(() {
      now = Duration.zero;
      events = [];
      timers = [];
      life = SsPlayerLife(
        lateAfter: const Duration(seconds: 10),
        onEvent: events.add,
        elapsed: () => now,
        startTimer: fakeTimer,
      );
    });

    test('each with the time since the player was made', () {
      life.reach(SsPlayerStage.created);
      now = const Duration(milliseconds: 40);
      life.reach(SsPlayerStage.ready);
      now = const Duration(milliseconds: 900);
      life.reach(SsPlayerStage.firstFrame);

      expect(events.map((e) => (e.stage, e.elapsed.inMilliseconds, e.late)), [
        (SsPlayerStage.created, 0, false),
        (SsPlayerStage.ready, 40, false),
        (SsPlayerStage.firstFrame, 900, false),
      ]);
    });

    test(
      'a stage that does not come in time says where the player stopped',
      () {
        life.reach(SsPlayerStage.created);
        now = const Duration(seconds: 10);
        timers.last();

        expect(events.last.stage, SsPlayerStage.created);
        expect(events.last.late, isTrue);
        expect(events.last.elapsed, const Duration(seconds: 10));
      },
    );

    test('the image on the screen and the end are not waited after', () {
      life.reach(SsPlayerStage.visible);
      life.reach(SsPlayerStage.disposed);

      expect(timers, isEmpty);
    });

    test('nor the unstick that stopped because the video goes on the screen '
        '(app BUG-274)', () {
      life.reach(SsPlayerStage.going);

      expect(events.single.stage, SsPlayerStage.going);
      expect(timers, isEmpty);
    });

    test(
      'after the first frame the image on the screen is waited for: on '
      'Android the first frame goes to an output nobody sees (app BUG-246)',
      () {
        life.reach(SsPlayerStage.firstFrame);
        now = const Duration(seconds: 10);
        timers.last();

        expect(events.last.stage, SsPlayerStage.firstFrame);
        expect(events.last.late, isTrue);
      },
    );

    test('the unstick is a stage, said once (app BUG-246, DEC-669)', () {
      life.reach(SsPlayerStage.firstFrame);
      now = const Duration(seconds: 2);
      life.reach(SsPlayerStage.unstuck);
      life.reach(SsPlayerStage.unstuck);

      expect(events.map((e) => (e.stage, e.elapsed.inSeconds)), [
        (SsPlayerStage.firstFrame, 0),
        (SsPlayerStage.unstuck, 2),
      ]);
    });

    test('a stage reached again is said once', () {
      life.reach(SsPlayerStage.created);
      life.reach(SsPlayerStage.created);

      expect(events, hasLength(1));
    });
  });

  group('the state of a player', () {
    test('read from its properties', () async {
      final probe = SsPlayerProbe()
        ..attach(
          (name) async => switch (name) {
            'hwdec-current' => 'mediacodec',
            'video-format' => 'h264',
            'demuxer-cache-duration' => '12.500000',
            'pause' => 'no',
            'paused-for-cache' => 'yes',
            'core-idle' => 'no',
            'decoder-frame-drop-count' => '3',
            _ => '',
          },
        );

      final state = await probe.read();

      expect(state?.decoder, 'mediacodec');
      expect(state?.format, 'h264');
      expect(state?.cacheSeconds, 12.5);
      expect(state?.paused, isFalse);
      expect(state?.pausedForCache, isTrue);
      expect(state?.idle, isFalse);
      expect(state?.drops, 3);
    });

    test('what the player does not say stays unknown', () async {
      final probe = SsPlayerProbe()
        ..attach((name) async => throw StateError('no such property'));

      final state = await probe.read();

      expect(state?.decoder, isNull);
      expect(state?.cacheSeconds, isNull);
      expect(state?.paused, isNull);
      expect(state?.pausedForCache, isNull);
      expect(state?.drops, isNull);
    });

    test('no player, no state', () async {
      final probe = SsPlayerProbe();
      expect(await probe.read(), isNull);
      probe
        ..attach((name) async => 'x')
        ..detach();
      expect(await probe.read(), isNull);
    });
  });
}

class _FakeTimer implements Timer {
  @override
  void cancel() {}

  @override
  bool get isActive => false;

  @override
  int get tick => 0;
}
