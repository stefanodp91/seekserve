import 'dart:async';

import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// The player that stands on a seek after its first frame opens the stream
/// again (app BUG-246, DEC-669): on Android media_kit switches the video
/// output after the first frame and seeks; mpv queues that seek behind a
/// read ahead that waits for a piece the phone does not have, and the video
/// stands with its data on the phone until the piece arrives.
void main() {
  const going = SsPlayerMotion(
    paused: false,
    idle: false,
    waitingForData: false,
    visible: true,
  );
  const standing = SsPlayerMotion(
    paused: false,
    idle: true,
    waitingForData: false,
    visible: false,
  );
  const paused = SsPlayerMotion(
    paused: true,
    idle: true,
    waitingForData: false,
    visible: false,
  );
  const pausedOnASeek = SsPlayerMotion(
    paused: true,
    idle: true,
    waitingForData: false,
    visible: true,
    seeking: true,
  );
  const waitingForData = SsPlayerMotion(
    paused: false,
    idle: true,
    waitingForData: true,
    visible: false,
  );

  group('the unstick', () {
    late Duration now;
    late SsPlayerMotion? motion;
    late int reads;
    late int stuck;
    late List<Duration?> targets;
    late List<bool> loading;
    late int wentOnScreen;
    late List<Duration> periods;
    late List<void Function()> ticks;
    late List<_FakeTimer> timers;
    late SsPlayerUnstick unstick;

    Timer fakePeriodic(Duration every, void Function(Timer) tick) {
      final timer = _FakeTimer();
      periods.add(every);
      timers.add(timer);
      ticks.add(() {
        if (timer.isActive) tick(timer);
      });
      return timer;
    }

    /// One read of the player [after] the one before.
    Future<void> tickAfter(Duration after, SsPlayerMotion? seen) async {
      now += after;
      motion = seen;
      for (final tick in List.of(ticks)) {
        tick();
      }
      await Future<void>.delayed(Duration.zero);
    }

    setUp(() {
      now = Duration.zero;
      motion = null;
      reads = 0;
      stuck = 0;
      targets = [];
      loading = [];
      wentOnScreen = 0;
      periods = [];
      ticks = [];
      timers = [];
      unstick = SsPlayerUnstick(
        after: const Duration(seconds: 2),
        read: () async {
          reads++;
          return motion;
        },
        onStuck: (target) {
          stuck++;
          targets.add(target);
        },
        onLoading: loading.add,
        onGoing: () => wentOnScreen++,
        elapsed: () => now,
        startPeriodicTimer: fakePeriodic,
      );
    });

    test('reads the player only from its first frame, a quarter of the time '
        'each', () async {
      expect(ticks, isEmpty);

      unstick.arm();

      expect(periods, [const Duration(milliseconds: 500)]);
    });

    test(
      'a player that stands on a seek for the whole time is unstuck once',
      () async {
        unstick.arm();
        for (var i = 0; i < 4; i++) {
          await tickAfter(const Duration(milliseconds: 500), standing);
        }
        expect(stuck, 0, reason: 'standing since the first read, 1.5 s ago');

        await tickAfter(const Duration(milliseconds: 500), standing);
        expect(stuck, 1);

        await tickAfter(const Duration(milliseconds: 500), standing);
        await tickAfter(const Duration(milliseconds: 500), standing);
        expect(stuck, 1, reason: 'once for each seek');
        expect(targets, [null], reason: 'where the player is');
        expect(loading, [true], reason: 'it still does not go');
      },
    );

    test('a player that goes in between starts the count again', () async {
      unstick.arm();
      await tickAfter(const Duration(milliseconds: 500), standing);
      await tickAfter(const Duration(milliseconds: 500), standing);
      await tickAfter(const Duration(milliseconds: 500), standing);
      await tickAfter(
        const Duration(milliseconds: 500),
        going.copyWithVisible(false),
      );
      await tickAfter(const Duration(milliseconds: 500), standing);
      await tickAfter(const Duration(milliseconds: 500), standing);
      await tickAfter(const Duration(milliseconds: 500), standing);

      expect(stuck, 0);
    });

    test('a paused player is not stuck', () async {
      unstick.arm();
      for (var i = 0; i < 8; i++) {
        await tickAfter(const Duration(milliseconds: 500), paused);
      }

      expect(stuck, 0);
    });

    test(
      'a player that waits for data is not stuck: the data is missing',
      () async {
        unstick.arm();
        for (var i = 0; i < 8; i++) {
          await tickAfter(const Duration(milliseconds: 500), waitingForData);
        }

        expect(stuck, 0);
      },
    );

    test('a player that cannot say how it stands is left alone', () async {
      unstick.arm();
      for (var i = 0; i < 8; i++) {
        await tickAfter(const Duration(milliseconds: 500), null);
      }

      expect(stuck, 0);
    });

    test('once the image is on the screen and going, the player is not read '
        'any more', () async {
      unstick.arm();
      await tickAfter(const Duration(milliseconds: 500), going);
      final readsSoFar = reads;

      await tickAfter(const Duration(milliseconds: 500), standing);
      for (var i = 0; i < 8; i++) {
        await tickAfter(const Duration(milliseconds: 500), standing);
      }

      expect(timers.single.isActive, isFalse);
      expect(reads, readsSoFar);
      expect(stuck, 0);
    });

    test('says once that it stopped because the video goes on the screen '
        '(app BUG-274)', () async {
      unstick.arm();
      await tickAfter(const Duration(milliseconds: 500), standing);
      expect(wentOnScreen, 0);

      await tickAfter(const Duration(milliseconds: 500), going);
      await tickAfter(const Duration(milliseconds: 500), going);

      expect(wentOnScreen, 1);
    });

    test('an unstick is not the video going on the screen', () async {
      unstick.arm();
      for (var i = 0; i < 6; i++) {
        await tickAfter(const Duration(milliseconds: 500), standing);
      }

      expect(stuck, 1);
      expect(wentOnScreen, 0);
    });

    test('armed twice, it reads once', () async {
      unstick
        ..arm()
        ..arm();

      expect(timers.where((t) => t.isActive), hasLength(1));
    });

    Future<void> stand(int reads, [SsPlayerMotion seen = standing]) async {
      for (var i = 0; i < reads; i++) {
        await tickAfter(const Duration(milliseconds: 500), seen);
      }
    }

    // App #571: before its first frame, the player never armed the unstick.
    test('a jump arms it, and the stream opens again where it was asked', () async {
      unstick.sought(const Duration(minutes: 6));
      await stand(5);

      expect(targets, [const Duration(minutes: 6)]);
      await stand(8);
      expect(stuck, 1);
    });

    test('after a jump that opened the stream again, the first frame can do '
        'it once more', () async {
      unstick.sought(const Duration(minutes: 6));
      await stand(5);
      unstick.reopened();
      await stand(5);
      expect(stuck, 1);

      unstick.arm();
      await stand(5);

      expect(targets, [const Duration(minutes: 6), null]);
    });

    test('a jump after the video went on the screen starts it again', () async {
      unstick.arm();
      await tickAfter(const Duration(milliseconds: 500), going);
      unstick.sought(const Duration(minutes: 6));
      await stand(5);

      expect(stuck, 1);
      expect(wentOnScreen, 1);
    });

    test('a second jump starts the count again, to its own place', () async {
      unstick.sought(const Duration(minutes: 6));
      await stand(4);
      unstick.sought(const Duration(minutes: 9));
      await stand(4);
      expect(stuck, 0);

      await stand(1);
      expect(targets, [const Duration(minutes: 9)]);
    });

    test('a stream opened again meanwhile is not opened once more', () async {
      unstick.sought(const Duration(minutes: 6));
      await stand(4);
      unstick.reopened();
      await stand(8);

      expect(stuck, 0);
    });

    test('a player that cannot say how it stands starts the count again', () async {
      unstick.arm();
      await stand(4);
      await tickAfter(const Duration(milliseconds: 500), null);
      await stand(4);

      expect(stuck, 0);
    });

    test('from the opening it only says the film loads, until it goes', () async {
      unstick.watch();
      await stand(8);
      expect(stuck, 0);
      expect(loading, [true]);

      await tickAfter(const Duration(milliseconds: 500), going);
      expect(loading, [true, false]);
      expect(timers.last.isActive, isFalse);
    });

    test('to a place that is missing: opened again once, and it loads until '
        'it goes', () async {
      unstick.sought(const Duration(minutes: 40));
      await stand(5);
      unstick.reopened();
      await tickAfter(const Duration(milliseconds: 500), null);
      await stand(40);
      expect(stuck, 1);
      expect(loading, [true]);

      await tickAfter(const Duration(milliseconds: 500), going);
      expect(loading, [true, false]);
    });

    test('paused, it does not load and is not read, until it plays', () async {
      unstick.sought(const Duration(minutes: 6));
      await stand(2);
      await tickAfter(const Duration(milliseconds: 500), paused);
      expect(loading, [true, false]);
      final readsSoFar = reads;
      await stand(8, paused);
      expect(reads, readsSoFar);

      unstick.playing(true);
      await stand(5);
      expect(stuck, 1);
    });

    test('paused on a seek that does not end: opened again, still paused', () async {
      unstick.sought(const Duration(minutes: 6));
      await stand(5, pausedOnASeek);
      expect(targets, [const Duration(minutes: 6)]);
      expect(loading, isEmpty);

      await stand(2, pausedOnASeek);
      final readsSoFar = reads;
      await stand(8, pausedOnASeek);
      expect(reads, readsSoFar);
    });

    test('the first frame does not take away the place of a jump', () async {
      unstick.sought(const Duration(minutes: 6));
      await stand(2);
      unstick.arm();
      await stand(5);

      expect(targets, [const Duration(minutes: 6)]);
    });

    test('a jump that got there leaves the first frame no place', () async {
      unstick.sought(const Duration(minutes: 6));
      await tickAfter(const Duration(milliseconds: 500), going);
      unstick.arm();
      await stand(5);

      expect(targets, [null]);
    });

    test('a player that goes without an image waits for nothing', () async {
      final sound = going.copyWithVisible(false);
      unstick
        ..watch()
        ..sought(const Duration(minutes: 6));
      await tickAfter(const Duration(milliseconds: 500), sound);

      expect(timers.last.isActive, isFalse);
      expect(wentOnScreen, 0, reason: 'nothing on the screen');
      unstick.playing(true);
      await stand(8);
      expect(stuck, 0);
    });

    test('after the first frame it waits for the image, whatever comes '
        'between', () async {
      unstick
        ..arm()
        ..sought(const Duration(minutes: 6));
      await tickAfter(
        const Duration(milliseconds: 500),
        going.copyWithVisible(false),
      );
      await stand(5);

      expect(stuck, 1);
      expect(targets, [null], reason: 'the film went on from there');
    });

    test('an event starts the turns again: the first read that counts is one '
        'turn after it', () async {
      unstick.watch();
      await stand(1);
      unstick.sought(const Duration(minutes: 6));

      expect(timers.where((t) => t.isActive), [timers.last]);
      expect(timers, hasLength(2));
      await tickAfter(const Duration(milliseconds: 500), going);
      expect(loading.last, isFalse);
      expect(timers.last.isActive, isFalse);
    });

    test('a jump the player has not begun yet does not end the wait', () async {
      unstick.sought(const Duration(minutes: 6));
      motion = going;
      unstick.look();
      await Future<void>.delayed(Duration.zero);
      expect(wentOnScreen, 0);

      await stand(5);
      expect(targets, [const Duration(minutes: 6)]);
    });

    test('paused where it stands, it loads again as soon as it plays', () async {
      unstick.sought(const Duration(minutes: 40));
      await stand(2);
      await stand(1, pausedOnASeek);
      expect(loading, [true, false]);

      unstick.playing(true);
      expect(loading, [true, false, true]);
    });

    test('a new jump while paused forgets where it stood', () async {
      unstick.sought(const Duration(minutes: 40));
      await stand(1, pausedOnASeek);
      unstick
        ..sought(const Duration(minutes: 6))
        ..playing(true);

      expect(loading, isEmpty, reason: 'not read there yet');
    });

    test('paused where it had got to, it does not', () async {
      unstick.sought(const Duration(minutes: 6));
      await stand(1, pausedOnASeek);
      await stand(1, paused);
      unstick.playing(true);

      expect(loading, isEmpty);
    });

    test('what the player says makes it look at once', () async {
      unstick.sought(const Duration(minutes: 6));
      await stand(1);
      expect(loading, [true]);
      motion = going;
      unstick.look();
      await Future<void>.delayed(Duration.zero);

      expect(loading, [true, false]);
      expect(wentOnScreen, 1);
      final readsSoFar = reads;
      unstick.look();
      await Future<void>.delayed(Duration.zero);
      expect(reads, readsSoFar, reason: 'the video goes');
    });

    test('a player that goes needs no reading when it plays again', () async {
      unstick.arm();
      await tickAfter(const Duration(milliseconds: 500), going);
      unstick
        ..playing(false)
        ..playing(true);

      expect(timers.where((t) => t.isActive), isEmpty);
    });

    test('what it read before a jump does not count after it', () async {
      final answer = Completer<SsPlayerMotion?>();
      final slow = SsPlayerUnstick(
        after: const Duration(seconds: 2),
        read: () => answer.future,
        onStuck: (_) => stuck++,
        elapsed: () => now,
        startPeriodicTimer: fakePeriodic,
      )..arm();
      ticks.last();
      slow.sought(const Duration(minutes: 6));
      answer.complete(going);
      await Future<void>.delayed(Duration.zero);

      expect(timers.last.isActive, isTrue);
      slow.close();
    });

    group('a film that went and stands again (app #277)', () {
      SsPlayerMotion holding(
        Duration ahead, {
        bool paused = false,
        bool seeking = false,
        bool waitingForData = false,
      }) => SsPlayerMotion(
        paused: paused,
        idle: true,
        waitingForData: waitingForData,
        visible: true,
        seeking: seeking,
        ahead: ahead,
      );
      final withFilm = holding(const Duration(seconds: 171));

      Future<void> go(int reads) => stand(reads, going);

      /// The player says it stopped, and is found so at once.
      Future<void> stops(SsPlayerMotion seen) async {
        motion = seen;
        unstick.loads(true);
        await Future<void>.delayed(Duration.zero);
      }

      setUp(() async {
        unstick.arm();
        await go(1);
        expect(timers.last.isActive, isFalse);
      });

      test('with the film in memory it is opened again once, where it '
          'is', () async {
        await stops(withFilm);
        expect(loading, [true]);
        await stand(3, withFilm);
        expect(stuck, 0);
        await stand(1, withFilm);
        expect(targets, [null]);

        await stand(8, withFilm);
        expect(stuck, 1);
      });

      test('a wait for data is left alone, said by the player or not', () async {
        for (final wait in [
          holding(Duration.zero),
          holding(const Duration(milliseconds: 1999)),
          holding(const Duration(seconds: 171), waitingForData: true),
        ]) {
          await stops(wait);
          await stand(12, wait);
          expect(stuck, 0);
          unstick.loads(false);
          await go(6);
        }
      });

      test('nor is it opened when the data comes and the film goes', () async {
        await stops(holding(Duration.zero));
        await stand(12, holding(Duration.zero));
        await stand(3, withFilm);
        await go(1);

        expect(stuck, 0);
        expect(timers.where((t) => t.isActive), isEmpty);
      });

      test('paused by the person it stays so, on a seek or at the end of the '
          'film too', () async {
        for (final seeking in [false, true]) {
          await stops(withFilm);
          await stand(3, withFilm);
          unstick.playing(false);
          await stand(
            12,
            holding(
              const Duration(seconds: 171),
              paused: true,
              seeking: seeking,
            ),
          );
          expect(stuck, 0);
          expect(timers.where((t) => t.isActive), isEmpty);
          unstick.playing(true);
          await go(1);
        }
      });

      test('played again it has the whole time to go', () async {
        await stops(withFilm);
        await stand(3, withFilm);
        unstick.playing(false);
        await stand(1, holding(const Duration(seconds: 171), paused: true));
        unstick.playing(true);
        await stand(4, withFilm);
        expect(stuck, 0);

        await stand(1, withFilm);
        expect(stuck, 1);
      });

      test('a film that goes in fits and starts is opened again once', () async {
        for (var i = 0; i < 5; i++) {
          await stops(withFilm);
          await stand(6, withFilm);
          unstick
            ..reopened()
            ..loads(false);
          await go(2);
        }
        expect(stuck, 1);
      });

      test('a pause is no going', () async {
        await stops(withFilm);
        await stand(4, withFilm);
        expect(stuck, 1);
        unstick.reopened();
        await go(2);
        unstick.playing(false);
        now += const Duration(minutes: 1);
        unstick.playing(true);
        await stops(withFilm);
        await stand(8, withFilm);

        expect(stuck, 1);
      });

      test('once it went for the whole time it can be opened again', () async {
        await stops(withFilm);
        await stand(4, withFilm);
        expect(stuck, 1);
        unstick.reopened();
        await go(1);
        now += const Duration(seconds: 2);
        await stops(withFilm);
        await stand(4, withFilm);

        expect(stuck, 2);
      });

      test('the place of a jump on its way stays, and its right', () async {
        unstick.sought(const Duration(minutes: 6));
        await stops(standing);
        await stand(4);

        expect(targets, [const Duration(minutes: 6)]);
      });

      // A jump in between would open the stream again, for nothing.
      test('after a stop of an instant it does not load any more', () async {
        await stops(withFilm);
        expect(loading, [true]);
        now += const Duration(milliseconds: 100);
        motion = going;
        unstick.loads(false);
        await Future<void>.delayed(Duration.zero);

        expect(loading, [true, false]);
        await go(1);
        expect(timers.where((t) => t.isActive), isEmpty);
      });

      test('it is not read again only because it no longer loads', () async {
        unstick.loads(false);

        expect(timers.where((t) => t.isActive), isEmpty);
      });
    });

    group('what is being read when the player', () {
      late List<Completer<SsPlayerMotion?>> answers;
      late SsPlayerUnstick slow;

      Future<void> answer(SsPlayerMotion seen) async {
        answers.last.complete(seen);
        await Future<void>.delayed(Duration.zero);
      }

      Future<void> readAndAnswer(SsPlayerMotion seen) async {
        now += const Duration(milliseconds: 500);
        ticks.last();
        await answer(seen);
      }

      setUp(() {
        answers = [];
        slow = SsPlayerUnstick(
          after: const Duration(seconds: 2),
          read: () {
            answers.add(Completer());
            return answers.last.future;
          },
          onStuck: (_) => stuck++,
          onGoing: () => wentOnScreen++,
          onLoading: loading.add,
          elapsed: () => now,
          startPeriodicTimer: fakePeriodic,
        )..arm();
        addTearDown(slow.close);
      });

      test('stops does not end the wait, though it says it goes', () async {
        now += const Duration(milliseconds: 500);
        ticks.last();
        slow.loads(true);
        await answer(going);

        expect(wentOnScreen, 0);
        expect(timers.last.isActive, isTrue);
      });

      test('goes on again does not say it loads', () async {
        const stopped = SsPlayerMotion(
          paused: false,
          idle: true,
          waitingForData: false,
          visible: true,
        );
        await readAndAnswer(going);
        slow
          ..loads(true)
          ..loads(false);
        await answer(stopped);
        expect(loading, isEmpty, reason: 'read before it went on');
        await answer(going);
        expect(loading, isEmpty);
      });

      test('is paused does not open the stream again', () async {
        const withFilm = SsPlayerMotion(
          paused: false,
          idle: true,
          waitingForData: false,
          visible: true,
          ahead: Duration(seconds: 171),
        );
        await readAndAnswer(going);
        slow.loads(true);
        await answer(withFilm);
        for (var i = 0; i < 3; i++) {
          await readAndAnswer(withFilm);
        }
        now += const Duration(milliseconds: 500);
        ticks.last();
        slow.playing(false);
        await answer(withFilm);

        expect(stuck, 0);
      });
    });

    test('before the film is open its loading starts nothing', () {
      unstick.loads(true);
      expect(timers, isEmpty);
    });

    test('closed, it reads no more and is never armed again', () async {
      unstick
        ..arm()
        ..close();
      expect(timers.single.isActive, isFalse);

      unstick
        ..arm()
        ..watch()
        ..sought(Duration.zero)
        ..reopened()
        ..playing(true)
        ..loads(true)
        ..look();
      expect(timers, hasLength(1));
      expect(reads, 0);
    });
  });

  group('how the player stands, from its properties', () {
    Future<SsPlayerMotion?> read(Map<String, String> properties) =>
        ssReadPlayerMotion((name) async {
          final value = properties[name];
          if (value == null) throw StateError('no such property: $name');
          return value;
        });

    test('standing on a seek behind the output just switched', () async {
      final motion = await read({
        'pause': 'no',
        'core-idle': 'yes',
        'paused-for-cache': 'no',
        'vo-configured': 'no',
        'current-vo': 'gpu',
      });

      expect(motion?.standsOnASeek, isTrue);
      expect(motion?.visible, isFalse);
    });

    test('paused, on a seek that has not ended', () async {
      Future<SsPlayerMotion?> pausedWith(String? seeking) => read({
        'pause': 'yes',
        'core-idle': 'yes',
        'paused-for-cache': 'no',
        'vo-configured': 'yes',
        'current-vo': 'gpu',
        'seeking': ?seeking,
      });

      expect((await pausedWith('yes'))?.standsOnASeek, isTrue);
      expect((await pausedWith('no'))?.standsOnASeek, isFalse);
      expect((await pausedWith(null))?.standsOnASeek, isFalse);
    });

    test('how much of the film it holds; nothing when it does not say', () async {
      Future<Duration?> ahead(String? seconds) async => (await read({
        'pause': 'no',
        'core-idle': 'yes',
        'paused-for-cache': 'no',
        'vo-configured': 'yes',
        'current-vo': 'gpu',
        'demuxer-cache-duration': ?seconds,
      }))?.ahead;

      expect(await ahead('171.250000'), const Duration(milliseconds: 171250));
      for (final unknown in [null, '', 'nan', 'inf']) {
        expect(await ahead(unknown), Duration.zero);
      }
    });

    test('going on the screen', () async {
      final motion = await read({
        'pause': 'no',
        'core-idle': 'no',
        'paused-for-cache': 'no',
        'vo-configured': 'yes',
        'current-vo': 'gpu',
      });

      expect(motion?.standsOnASeek, isFalse);
      expect(motion?.visible, isTrue);
    });

    test('the first output, on Android, is not seen', () async {
      final motion = await read({
        'pause': 'no',
        'core-idle': 'no',
        'paused-for-cache': 'no',
        'vo-configured': 'yes',
        'current-vo': 'null',
      });

      expect(motion?.visible, isFalse);
    });

    test('waiting for data is not standing on a seek', () async {
      final motion = await read({
        'pause': 'no',
        'core-idle': 'yes',
        'paused-for-cache': 'yes',
        'vo-configured': 'yes',
        'current-vo': 'gpu',
      });

      expect(motion?.standsOnASeek, isFalse);
    });

    test('a property the player does not give: it cannot say', () async {
      expect(await read({'pause': 'no'}), isNull);
    });

    test(
      'an image is on the screen with an output that is not the empty one',
      () {
        expect(
          ssIsVisibleOutput(voConfigured: 'yes', currentVo: 'gpu'),
          isTrue,
        );
        expect(
          ssIsVisibleOutput(voConfigured: 'yes', currentVo: 'libmpv'),
          isTrue,
        );
        expect(
          ssIsVisibleOutput(voConfigured: 'no', currentVo: 'gpu'),
          isFalse,
        );
        expect(
          ssIsVisibleOutput(voConfigured: 'yes', currentVo: 'null'),
          isFalse,
        );
        expect(ssIsVisibleOutput(voConfigured: 'yes', currentVo: ''), isFalse);
      },
    );

    // App BUG-254: the output's change can come while the player closes;
    // a player that has gone throws, and that says no image, quietly.
    test('an image on the screen, read when the output changes', () async {
      Future<String> gpu(String name) async =>
          name == 'current-vo' ? 'gpu' : '';
      expect(await ssShowsImage('yes', gpu), isTrue);
      expect(await ssShowsImage('no', gpu), isFalse);
    });

    test('a player that has gone: no image, and no error', () async {
      Future<String> gone(String name) async =>
          throw AssertionError('[Player] has been disposed');
      expect(await ssShowsImage('yes', gone), isFalse);
    });
  });
}

extension on SsPlayerMotion {
  SsPlayerMotion copyWithVisible(bool visible) => SsPlayerMotion(
    paused: paused,
    idle: idle,
    waitingForData: waitingForData,
    visible: visible,
  );
}

class _FakeTimer implements Timer {
  bool _active = true;

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}
