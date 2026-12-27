import 'package:flutter/material.dart';
import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_controls_controller.dart';
import 'package:flutter_seekserve_ui/src/player/ss_player_frame.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_player.dart';

/// Controls of an app that keep something of their own: how often tapped.
class _AppControls extends StatefulWidget {
  const _AppControls(this.controls);

  final SsPlayerControls controls;

  @override
  State<_AppControls> createState() => _AppControlsState();
}

class _AppControlsState extends State<_AppControls> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _taps++),
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.controls.phase, widget.controls.error]),
          builder: (context, _) => Text('${widget.controls.phase.value.name} ${widget.controls.error.value} $_taps'),
        ),
      );
}

const _film = Key('film');

/// media_kit says the new volume only once mpv has it.
class _LatePlayer extends FakePlayer {
  @override
  Future<void> setVolume(double volume) async => asked.add('volume ${volume.round()}');
}

double? _sizeOf(WidgetTester tester, String line) => tester
    .widget<RichText>(find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == line))
    .text
    .style
    ?.fontSize;

/// The lines of [line] the phone shows, all of them if it is not cut.
({Rect shown, bool whole}) _roomOf(WidgetTester tester, String line) {
  final finder = find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == line);
  final box = tester.renderObject<RenderBox>(finder);
  return (shown: tester.getRect(finder), whole: box.size.height >= box.getMaxIntrinsicHeight(box.size.width));
}

void main() {
  group('the app\'s controls', () {
    late SsPlayerControlsController controls;
    late FakePlayer player;
    late SsSubtitleHostController host;

    setUp(() {
      controls = SsPlayerControlsController();
      player = FakePlayer();
      host = SsSubtitleHostController(FakePlayerPort(player));
    });

    Future<void> show(
      WidgetTester tester, {
      bool film = true,
      ValueNotifier<double>? subtitleScale,
    }) => tester.pumpWidget(MaterialApp(
          home: SsPlayerFrame(
            video: film ? const SizedBox.expand(key: _film) : null,
            controls: controls,
            host: film ? host : null,
            subtitleScale: subtitleScale,
            builder: (context, controls) => _AppControls(controls),
          ),
        ));

    testWidgets('are there before the film, and keep what is theirs when it comes', (tester) async {
      await show(tester, film: false);
      expect(find.text('opening null 0'), findsOneWidget);
      await tester.tap(find.byType(_AppControls));
      controls.attach(player, SsPlayerTimeline(), host);
      await show(tester);
      await tester.pump();
      expect(find.byKey(_film), findsOneWidget);
      expect(find.text('ready null 1'), findsOneWidget);
    });

    testWidgets('are alone over the film: no circle, no panel of the player', (tester) async {
      controls.attach(player, SsPlayerTimeline(), host);
      await show(tester);
      player.saysBuffering(true);
      host.hold(const SsHold(message: 'Preparing'));
      await tester.pump();
      expect(find.byType(SsSpinner), findsNothing);
      expect(find.text('Preparing'), findsNothing);
      expect(controls.wait.value?.hold.message, 'Preparing');
    });

    testWidgets('push the host\'s line up by what they cover, and it never takes a tap', (tester) async {
      controls.attach(player, SsPlayerTimeline(), host);
      await show(tester);
      host.showLine('A line');
      await tester.pump();
      final line = find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == 'A line');
      final height = tester.getSize(find.byType(SsPlayerFrame)).height;
      expect(tester.getBottomLeft(line).dy, height - 24);
      controls.setBottomInset(120);
      await tester.pump();
      expect(tester.getBottomLeft(line).dy, height - 144);
      await tester.tapAt(tester.getCenter(line));
      await tester.pump();
      expect(find.text('ready null 1'), findsOneWidget);
    });
  });

  group('the size of the host\'s line', () {
    late SsPlayerControlsController controls;
    late SsSubtitleHostController host;

    Future<double?> shown(WidgetTester tester, ValueNotifier<double>? scale, {double text = 1}) async {
      final player = FakePlayer();
      host = SsSubtitleHostController(FakePlayerPort(player));
      controls = SsPlayerControlsController()..attach(player, SsPlayerTimeline(), host);
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(844, 390);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: SsPlayerFrame(
          video: const SizedBox.expand(),
          controls: controls,
          host: host,
          subtitleScale: scale,
          builder: (_, _) => const SizedBox.expand(),
        ),
      ));
      host.showLine('A line');
      await tester.pump();
      return _sizeOf(tester, 'A line');
    }

    testWidgets('is 24 for an app that gives none', (tester) async {
      expect(await shown(tester, null), 24);
    });

    testWidgets('is the viewer\'s, and follows it at once', (tester) async {
      final scale = ValueNotifier<double>(1);
      addTearDown(scale.dispose);
      expect(await shown(tester, scale), 20);
      scale.value = 1.5;
      await tester.pump();
      expect(_sizeOf(tester, 'A line'), 30);
    });

    testWidgets('gives way when a long line has no room, and none of it is cut', (tester) async {
      const long = 'One line of the film that is far too long for this phone';
      final scale = ValueNotifier<double>(2);
      addTearDown(scale.dispose);
      await shown(tester, scale, text: 2);
      final usual = tester.getRect(find.byType(SubtitleText));
      host.showLine(long);
      for (final covered in [0.0, 120.0]) {
        controls.setBottomInset(covered);
        await tester.pump();
        final room = _roomOf(tester, long);
        expect(room.whole, isTrue);
        expect(room.shown.top, greaterThanOrEqualTo(-0.01));
        expect(room.shown.bottom, closeTo(390 - 24 - covered, 0.01));
        expect(room.shown.center.dx, closeTo(422, 0.01));
      }
      controls.setBottomInset(0);
      host.showLine('A line');
      await tester.pump();
      expect(tester.getRect(find.byType(SubtitleText)), usual, reason: 'one that has room keeps its size');
    });

    for (final (text, covered) in [(1.3, 120.0), (2.0, 0.0), (2.0, 120.0)]) {
      testWidgets('never goes down as the viewer asks for more: text ×$text, $covered covered', (tester) async {
        const long = 'Somebody that you hold very dear to you\nor maybe a kindred spirit you have lost';
        final scale = ValueNotifier<double>(minSubtitlePercent / 100);
        addTearDown(scale.dispose);
        await shown(tester, scale, text: text);
        controls.setBottomInset(covered);
        host.showLine(long);
        final line = find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == long);
        var last = 0.0;
        for (var percent = minSubtitlePercent; percent <= maxSubtitlePercent; percent += subtitleStep) {
          scale.value = percent / 100;
          await tester.pump();
          final letters = tester.widget<RichText>(line);
          final drawn = letters.textScaler.scale(letters.text.style!.fontSize!) *
              tester.getRect(line).height /
              tester.getSize(line).height;
          // Flutter rounds the height of each line.
          expect(drawn, greaterThan(last - 0.5), reason: 'at $percent%');
          expect(_roomOf(tester, long).whole, isTrue, reason: 'at $percent%');
          last = drawn;
        }
      });
    }
  });

  group('the volume', () {
    test('goes to the player, and stays for the one after it', () {
      final first = FakePlayer();
      final controls = SsPlayerControlsController()
        ..attach(first, SsPlayerTimeline(), SsSubtitleHostController(FakePlayerPort(first)));
      expect(controls.volume.value, 100);
      expect(first.asked, isEmpty);
      controls.setVolume(40);
      expect(first.asked, ['volume 40']);
      final second = FakePlayer();
      controls.attach(second, SsPlayerTimeline(), SsSubtitleHostController(FakePlayerPort(second)));
      expect(second.asked, ['volume 40']);
      expect(controls.volume.value, 40);
    });

    test('is asked again of a player that has not got to it yet', () {
      final player = _LatePlayer();
      SsPlayerControlsController()
        ..attach(player, SsPlayerTimeline(), SsSubtitleHostController(FakePlayerPort(player)))
        ..setVolume(0)
        ..setVolume(100);
      expect(player.asked, ['volume 0', 'volume 100']);
    });

    test('stays between nothing and all', () {
      final controls = SsPlayerControlsController()..setVolume(140);
      expect(controls.volume.value, 100);
      controls.setVolume(-5);
      expect(controls.volume.value, 0);
    });

    test('is the app\'s own, when it gives one, and is left to it', () {
      final volume = ValueNotifier<double>(30);
      final player = FakePlayer();
      final controls = SsPlayerControlsController(const SsPlayerControlsConfig(), volume)
        ..attach(player, SsPlayerTimeline(), SsSubtitleHostController(FakePlayerPort(player)));
      expect(player.asked, ['volume 30']);
      controls
        ..setVolume(60)
        ..dispose();
      volume.value = 10;
      expect(player.asked, ['volume 30', 'volume 60']);
      volume.dispose();
    });
  });

  group('the phase', () {
    test('a stream that does not answer, asked again', () {
      final controls = SsPlayerControlsController()..failed('No answer');
      expect(controls.phase.value, SsPlayerPhase.failed);
      expect(controls.error.value, 'No answer');
      controls.opening();
      expect(controls.phase.value, SsPlayerPhase.opening);
      expect(controls.error.value, isNull);
    });

    test('an error of the open film leaves it open, and it can get over it', () {
      final player = FakePlayer();
      final controls = SsPlayerControlsController()
        ..attach(player, SsPlayerTimeline(), SsSubtitleHostController(FakePlayerPort(player)))
        ..failed('Decoder');
      expect(controls.phase.value, SsPlayerPhase.ready);
      expect(controls.error.value, 'Decoder');
      controls.recovered();
      expect(controls.error.value, isNull);
      // An app can have no words for it.
      controls.failed('');
      expect(controls.error.value, isNull);
      controls
        ..failed('Decoder')
        ..opening();
      expect(controls.error.value, isNull);
      expect(controls.phase.value, SsPlayerPhase.ready);
    });
  });

  test('a jump that opens the stream again shows where the film goes at once', () {
    final player = FakePlayer(position: const Duration(minutes: 1));
    final timeline = SsPlayerTimeline()..heardPosition(const Duration(minutes: 1));
    final controls = SsPlayerControlsController(
      SsPlayerControlsConfig(onReopenAt: (target) async => timeline.reopen(target)),
    )..attach(player, timeline, SsSubtitleHostController(FakePlayerPort(player)));
    player.saysBuffering(true);
    controls.skip(const Duration(seconds: 10));
    controls.skip(const Duration(seconds: 10));
    expect(controls.position.value, const Duration(seconds: 80));
  });

  // In a test every request is answered 400: the stream that does not answer.
  group('SsVideoPlayer whose stream does not answer', () {
    Future<void> open(WidgetTester tester, {SsPlayerControlsBuilder? controls}) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          home: SsVideoPlayer(
            streamUrl: 'http://127.0.0.1:1/stream',
            strings: SsStrings(connecting: 'Asking', serverErrorBuilder: (status) => 'It said $status'),
            controlsBuilder: controls,
          ),
        ));
        expect(find.text('Asking'), controls == null ? findsOneWidget : findsNothing);
        expect(find.text('opening null 0'), controls == null ? findsNothing : findsOneWidget);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
    }

    testWidgets('says so itself, with the address, as ever', (tester) async {
      await open(tester);
      expect(find.text('It said 400'), findsOneWidget);
      expect(find.text('http://127.0.0.1:1/stream'), findsOneWidget);
    });

    testWidgets('with the app\'s controls leaves the words to them', (tester) async {
      await open(tester, controls: (context, controls) => _AppControls(controls));
      expect(find.text('failed It said 400 0'), findsOneWidget);
      expect(find.text('It said 400'), findsNothing);
      expect(find.text('http://127.0.0.1:1/stream'), findsNothing);
    });

    testWidgets('and is given another address asks again, with no error left', (tester) async {
      SsPlayerControls? controls;
      Widget player(String url) => MaterialApp(
            home: SsVideoPlayer(
              streamUrl: url,
              controlsBuilder: (context, given) {
                controls = given;
                return const SizedBox.shrink();
              },
            ),
          );
      Future<void> answer() => Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.runAsync(() async {
        await tester.pumpWidget(player('http://127.0.0.1:1/one'));
        await answer();
        expect(controls!.phase.value, SsPlayerPhase.failed);
        final said = <String>[];
        void hear() => said.add('${controls!.phase.value.name} ${controls!.error.value == null}');
        controls!.phase.addListener(hear);
        await tester.pumpWidget(player('http://127.0.0.1:1/two'));
        await answer();
        controls!.phase.removeListener(hear);
        expect(said, ['opening true', 'failed false']);
      });
    });
  });

  test('a hold keeps the host\'s tag', () {
    const tag = Object();
    expect(const SsHold(message: 'Loading', tag: tag).tag, same(tag));
  });
}
