import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_seekserve/seekserve.dart';
import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _FakePort implements SsSubtitlePort {
  final positions = StreamController<Duration>.broadcast();
  final lines = StreamController<List<String>>.broadcast();
  final selected = <String>[];

  @override
  Stream<Duration> get position => positions.stream;

  @override
  bool get playing => false;

  @override
  Stream<bool> get playingChanges => const Stream.empty();

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Stream<List<String>> get subtitleLines => lines.stream;

  @override
  List<SsSubtitleTrackInfo> get tracks => const [SsSubtitleTrackInfo(id: '2', language: 'eng', title: 'English')];

  @override
  Future<void> selectTrack(String id) async => selected.add('track:$id');

  @override
  Future<void> selectUri(String uri, {String? title}) async => selected.add('uri:$uri');

  @override
  Future<void> selectNone() async => selected.add('none');
}

void main() {
  group('menu', () {
    test('puts the host choices right after off, before the tracks and the files, with their note '
        '(app DEC-968: a Blu-ray lists forty tracks)', () {
      final options = ssSubtitleMenuOptions(
        strings: const SsStrings(),
        embedded: const [SsSubtitleTrackInfo(id: '2', language: 'eng', title: 'English')],
        externalFiles: [const FileInfo(index: 4, path: 'film.en.srt', size: 10)],
        extras: const [
          SsExtraSubtitle(id: 'it-translated', label: 'Italiano (tradotto)', note: 'Preparo la traduzione… 40%'),
          SsExtraSubtitle(id: 'later', label: 'Spenta', enabled: false),
        ],
      );
      expect(options.map((o) => o.id), ['off', 'extra:it-translated', 'extra:later', 'embedded:2', 'external:4']);
      expect(options[1].label, 'Italiano (tradotto)');
      expect(options[1].subtitle, 'Preparo la traduzione… 40%');
      expect(options[1].enabled, isTrue);
      expect(options[2].enabled, isFalse);
    });

    test('a subtitle file not on the phone yet shows dimmed, saying so '
        '(app BUG-278, DEC-763)', () {
      final options = ssSubtitleMenuOptions(
        strings: const SsStrings(subtitlePending: 'Non ancora disponibile'),
        embedded: const [],
        externalFiles: [
          const FileInfo(index: 4, path: 'Subs/film.it.srt', size: 10),
          const FileInfo(index: 5, path: 'Subs/film.en.srt', size: 10),
        ],
        extras: const [],
        pending: const {4},
      );
      expect(options.map((o) => o.id), ['off', 'external:4', 'external:5']);
      expect(options[1].enabled, isFalse);
      expect(options[1].subtitle, 'Non ancora disponibile');
      expect(options[2].enabled, isTrue);
      expect(options[2].subtitle, isNull);
      expect(const SsStrings().subtitlePending, 'Not available yet');
    });

    test('a track inside the video is called as the host says (app #614)', () {
      List<(String, String?)> named(SsStrings strings) => [
            for (final o in ssSubtitleMenuOptions(
              strings: strings,
              embedded: const [SsSubtitleTrackInfo(id: '2', language: 'eng', title: 'SDH')],
              externalFiles: const [],
              extras: const [],
            ).skip(1))
              (o.label, o.subtitle),
          ];
      expect(named(const SsStrings()), [('SDH', 'eng')]);
      expect(
        named(SsStrings(trackNameBuilder: ({required id, title, language}) => (label: 'Inglese', note: title))),
        [('Inglese', 'SDH')],
      );
    });

    test('a file is called as the host says, else by its name', () {
      final options = ssSubtitleMenuOptions(
        strings: const SsStrings(subtitlePending: 'Non ancora disponibile'),
        embedded: const [],
        externalFiles: [
          for (final (index, name) in ['ita.srt', 'eng.srt', 'SDH.eng.srt', 'x.srt'].indexed)
            FileInfo(index: index, path: 'Subs/$name', size: 10),
        ],
        extras: const [],
        pending: const {2},
        names: const {
          0: SsSubtitleFileName('Italiano'),
          1: SsSubtitleFileName('English', note: 'eng.srt'),
          2: SsSubtitleFileName('English', note: 'SDH.eng.srt'),
        },
      );
      expect([for (final o in options.skip(1)) (o.label, o.subtitle)], [
        ('Italiano', null),
        ('English', 'eng.srt'),
        ('English', 'Non ancora disponibile'),
        ('x.srt', null),
      ]);
    });

    test('the subtitles button shows for tracks, files or host choices alone', () {
      const extra = [SsExtraSubtitle(id: 'translated', label: 'Italiano (tradotto)')];
      expect(ssHasSubtitleChoices(const [], hasExternalFiles: false, extras: const []), isFalse);
      expect(ssHasSubtitleChoices([SubtitleTrack.auto(), SubtitleTrack.no()], hasExternalFiles: false, extras: const []), isFalse);
      expect(ssHasSubtitleChoices(const [SubtitleTrack('1', 'SDH', 'eng')], hasExternalFiles: false, extras: const []), isTrue);
      expect(ssHasSubtitleChoices(const [], hasExternalFiles: true, extras: const []), isTrue);
      expect(ssHasSubtitleChoices(const [], hasExternalFiles: false, extras: extra), isTrue);
    });

    test('lists the audio tracks without auto and no, with the default one', () {
      final infos = ssAudioTrackInfos([
        AudioTrack.auto(),
        AudioTrack.no(),
        const AudioTrack('1', 'Español', 'spa', isDefault: true),
        const AudioTrack('2', 'Inglés [V.O.]', 'eng'),
      ]);
      expect(infos.map((t) => (t.id, t.language, t.title, t.isDefault)),
          [('1', 'spa', 'Español', true), ('2', 'eng', 'Inglés [V.O.]', false)]);
    });

    test('lists the player tracks without auto and no', () {
      final infos = ssSubtitleTrackInfos([
        SubtitleTrack.auto(),
        SubtitleTrack.no(),
        const SubtitleTrack('1', 'PGS', 'eng'),
        const SubtitleTrack('2', null, 'ita'),
      ]);
      expect(infos.map((t) => (t.id, t.language, t.title)), [('1', 'eng', 'PGS'), ('2', 'ita', null)]);
    });
  });

  group('the host line', () {
    testWidgets('draws italics and rows, and nothing for null', (tester) async {
      final text = ValueNotifier<String?>('<i>Opens here</i>\nsecond row');
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: SsSubtitleLine(text: text),
      ));
      final rich = tester.widget<RichText>(find.byType(RichText).first);
      final spans = <TextSpan>[];
      rich.text.visitChildren((span) {
        if (span is TextSpan && span.text != null) spans.add(span);
        return true;
      });
      expect(spans.map((s) => s.text).join(), 'Opens here\nsecond row');
      expect(spans.firstWhere((s) => s.text == 'Opens here').style?.fontStyle, FontStyle.italic);
      expect(spans.firstWhere((s) => s.text!.contains('second')).style?.fontStyle, isNot(FontStyle.italic));

      text.value = null;
      await tester.pump();
      expect(find.byType(RichText), findsNothing);
    });
  });

  group('the host', () {
    test('passes the lines of a track it listens to and does not draw them', () async {
      final port = _FakePort();
      final host = SsSubtitleHostController(port);
      final got = <String>[];
      await host.listenToTrack('2', got.add);
      expect(port.selected, ['track:2']);
      port.lines.add(['Hello', 'there']);
      port.lines.add(['', '']);
      await Future<void>.delayed(Duration.zero);
      expect(got, ['Hello\nthere', '']);
      expect(host.line.value, isNull);
    });

    test('showLine sets the drawn line; clear removes it and stops listening', () async {
      final port = _FakePort();
      final host = SsSubtitleHostController(port);
      final got = <String>[];
      await host.listenToTrack('2', got.add);
      host.showLine('Ciao');
      expect(host.line.value, 'Ciao');
      host.clear();
      expect(host.line.value, isNull);
      port.lines.add(['Later']);
      await Future<void>.delayed(Duration.zero);
      expect(got, isEmpty);
    });

    test('showFile and selectEmbedded hand over to a real subtitle', () async {
      final port = _FakePort();
      final host = SsSubtitleHostController(port);
      host.showLine('Ciao');
      await host.showFile('file:///film.it.srt', title: 'film.it.srt');
      expect(host.line.value, isNull);
      await host.selectEmbedded('3');
      expect(port.selected, ['uri:file:///film.it.srt', 'track:3']);
    });

    test('gives the position and the tracks of the player', () async {
      final port = _FakePort();
      final host = SsSubtitleHostController(port);
      final seen = <Duration>[];
      final sub = host.position.listen(seen.add);
      port.positions.add(const Duration(seconds: 3));
      await Future<void>.delayed(Duration.zero);
      expect(seen, [const Duration(seconds: 3)]);
      expect(host.embeddedTracks.single.id, '2');
      await sub.cancel();
    });
  });
}
