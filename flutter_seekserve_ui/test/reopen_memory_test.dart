import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

AudioTrack _audio(String id) => AudioTrack(id, null, null);
SubtitleTrack _subtitle(String id) => SubtitleTrack(id, null, null);

/// What a stream opened again keeps of the player before (app BUG-836, the
/// code reviews): the tracks chosen and playing or not, which the player does
/// not say while it opens, nor after the end of the film.
void main() {
  group('the tracks', () {
    test('none chosen: the ones of the file', () {
      final memory = SsReopenMemory();
      expect((memory.audio.id, memory.subtitle.id), ('auto', 'auto'));
    });

    test('the last chosen counts, an automatic one says nothing', () {
      final memory = SsReopenMemory()
        ..chosen(audio: _audio('2'), subtitle: _subtitle('3'))
        ..chosen(audio: _audio('auto'), subtitle: _subtitle('no'))
        ..chosen(audio: _audio('auto'), subtitle: _subtitle('auto'));
      expect((memory.audio.id, memory.subtitle.id), ('2', 'no'));
    });

    test('they are in the list only once the file gave its own', () {
      final film = Tracks(
        audio: [...const Tracks().audio, _audio('1'), _audio('2')],
        subtitle: [...const Tracks().subtitle, _subtitle('1')],
      );
      bool isIn(Tracks tracks, {AudioTrack? audio, SubtitleTrack? subtitle}) =>
          (SsReopenMemory()..chosen(audio: audio, subtitle: subtitle)).isIn(tracks);

      expect(isIn(film, audio: _audio('2'), subtitle: _subtitle('1')), isTrue);
      expect(isIn(film), isTrue);
      expect(isIn(film, subtitle: _subtitle('no')), isTrue);
      expect(isIn(film, audio: _audio('3')), isFalse);
      expect(isIn(film, subtitle: _subtitle('2')), isFalse);
      final file = SubtitleTrack.uri('http://127.0.0.1:1/film.srt');
      expect(isIn(film, subtitle: file), isTrue);
      expect(isIn(const Tracks(), subtitle: file), isFalse);
    });
  });

  group('playing or not', () {
    test('is what the player does', () {
      final memory = SsReopenMemory()..reopens(playing: false, reopening: false);
      expect(memory.play, isFalse);
      expect((memory..reopens(playing: true, reopening: false)).play, isTrue);
    });

    test('while it opens is what was asked, not what the player says', () {
      final memory = SsReopenMemory()
        ..reopens(playing: true, reopening: false)
        ..reopens(playing: false, reopening: true);
      expect(memory.play, isTrue);
      expect((memory..askedToPlayOrPause()).play, isFalse);
      expect((memory..reopens(playing: true, reopening: true)).play, isFalse);
      expect((memory..askedToPlay(true)).play, isTrue);
    });
  });
}
