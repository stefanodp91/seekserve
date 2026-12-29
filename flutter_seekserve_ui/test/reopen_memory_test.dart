import 'dart:async';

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

    test('each goes back alone, if the film has it', () {
      final film = Tracks(
        audio: [...const Tracks().audio, _audio('1'), _audio('2')],
        subtitle: [...const Tracks().subtitle, _subtitle('1')],
      );
      (String?, String?) back({AudioTrack? audio, SubtitleTrack? subtitle}) {
        final memory = SsReopenMemory()..chosen(audio: audio, subtitle: subtitle);
        return (memory.audioIn(film)?.id, memory.subtitleIn(film)?.id);
      }

      expect(back(), (null, null));
      expect(back(audio: _audio('2'), subtitle: _subtitle('1')), ('2', '1'));
      expect(back(audio: _audio('no'), subtitle: _subtitle('no')), ('no', 'no'));
      expect(back(audio: _audio('2'), subtitle: _subtitle('2')), ('2', null));
      expect(back(audio: _audio('3'), subtitle: _subtitle('1')), (null, '1'));
      const file = 'http://127.0.0.1:1/film.srt';
      expect(back(subtitle: SubtitleTrack.uri(file)), (null, file));
    });
  });

  group('playing or not', () {
    test('is asked of the player that tries again only after a film opened paused', () {
      bool next(SsReopenMemory memory) => memory.next().play;
      expect(next(SsReopenMemory(paused: true)), isFalse);
      expect(next(SsReopenMemory(paused: true).next()), isFalse);
      expect(next(SsReopenMemory(paused: true)..askedToPlay(true)), isTrue);
      expect(next(SsReopenMemory(paused: true)..askedToPlayOrPause()), isTrue);
      expect(next(SsReopenMemory()..askedToPlay(false)), isTrue);
    });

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

    // App #605: a slow command before them, and the player still plays.
    test('is what was asked until the player has done all of it', () async {
      final first = Completer<void>();
      final second = Completer<void>();
      final memory = SsReopenMemory()
        ..askedToPlayOrPause(playing: true, done: first.future)
        ..askedToPlayOrPause(playing: true, done: second.future)
        ..askedToPlay(false, second.future);
      bool opensAgain({required bool playing}) =>
          (memory..reopens(playing: playing, reopening: false)).play;

      expect(opensAgain(playing: true), isFalse);
      first.complete();
      await pumpEventQueue();
      expect(opensAgain(playing: true), isFalse);
      second.complete();
      await pumpEventQueue();
      expect(opensAgain(playing: true), isTrue);
    });

    test('two quick presses are two', () {
      final never = Completer<void>().future;
      final memory = SsReopenMemory()
        ..askedToPlayOrPause(playing: true, done: never)
        ..askedToPlayOrPause(playing: true, done: never);
      expect(memory.play, isTrue);
    });

    test('is what the player does again after a pause it could not do', () async {
      final memory = SsReopenMemory();
      final said = <Object>[];
      runZonedGuarded(
        () => memory.askedToPlay(false, Future.error(StateError('no pause'))),
        (error, _) => said.add(error),
      );
      expect(memory.play, isFalse);
      await pumpEventQueue();

      expect((memory..reopens(playing: true, reopening: false)).play, isTrue);
      expect(said, hasLength(1), reason: 'still told');
    });

    test('starts from what the player does: it stops by itself at the end', () {
      expect((SsReopenMemory()..askedToPlayOrPause(playing: false)).play, isTrue);
      expect((SsReopenMemory()..askedToPlayOrPause(playing: true)).play, isFalse);
    });
  });
}
