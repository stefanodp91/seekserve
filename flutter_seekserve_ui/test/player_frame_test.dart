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

    Future<void> show(WidgetTester tester, {bool film = true}) => tester.pumpWidget(MaterialApp(
          home: SsPlayerFrame(
            video: film ? const SizedBox.expand(key: _film) : null,
            controls: controls,
            host: film ? host : null,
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
