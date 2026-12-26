import 'package:flutter_seekserve_ui/src/player/ss_player_tracks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_player.dart';

/// mpv's `track-list`, as it writes it in JSON.
const _list = '[{"id":1,"type":"video","selected":true},'
    '{"id":1,"type":"audio","lang":"eng","selected":false},'
    '{"id":2,"type":"audio","lang":"ita","selected":true},'
    '{"id":1,"type":"sub","lang":"eng","external":false,"selected":false},'
    '{"id":2,"type":"sub","external":true,"external-filename":"/films/a film 100%.srt","selected":true},'
    '{"id":3,"type":"sub","external":true,"external-filename":"file:///films/Subs/2%20it.srt","selected":false}]';

void main() {
  group('the tracks in use', () {
    test('are the selected ones, with the files outside the video', () {
      final inUse = ssTracksInUseOf(_list)!;
      expect(inUse.audio, '2');
      expect(inUse.subtitle, '2');
      expect(inUse.subtitleFiles, {'2': '/films/a film 100%.srt', '3': '/films/Subs/2 it.srt'});
    });

    test('are none when nothing is selected, or before the file', () {
      final off = ssTracksInUseOf('[{"id":1,"type":"sub","selected":false}]')!;
      expect(off.subtitle, isNull);
      expect(off.audio, isNull);
      expect(ssTracksInUseOf('[]')!.subtitle, isNull);
    });

    test('are not known from a text that is not the list', () {
      for (final text in ['', 'no', '{"id":1}', '[1]', '[{"type":"sub"}]']) {
        expect(ssTracksInUseOf(text)?.subtitle, isNull, reason: text);
      }
      expect(ssTracksInUseOf(''), isNull);
      expect(ssTracksInUseOf('{"id":1}'), isNull);
    });

    test('a player that is not mpv tells nothing', () async {
      await ssWatchTracksInUse(FakePlayer(), (_) => fail('told'));
    });
  });

  group('the file of a track', () {
    test('is its path, only an address is decoded', () {
      expect(ssTrackFile('file:///a/b%20c.srt'), '/a/b c.srt');
      expect(ssTrackFile('/a/b%20c.srt'), '/a/b%20c.srt');
      expect(ssTrackFile('/a/100%.srt'), '/a/100%.srt');
      expect(ssTrackFile('file:///a/100%.srt'), '/a/100%.srt');
      expect(ssTrackFile('file://host/a.srt'), 'file://host/a.srt');
      expect(ssTrackFile('http://127.0.0.1/1'), 'http://127.0.0.1/1');
    });
  });
}
