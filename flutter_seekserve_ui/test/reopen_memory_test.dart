import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

SsReopenKept _kept(String audio, String subtitle, {bool play = true}) =>
    (audio: AudioTrack(audio, null, null), subtitle: SubtitleTrack(subtitle, null, null), play: play);

/// What a stream opened again keeps of the player before (app BUG-836, the
/// code reviews): playing or not, the audio and subtitle tracks. media_kit's
/// `open()` first stops the player, which then says it is paused; and it is on
/// the automatic tracks until the new file lists its own, which can be long
/// after `open()` came back.
void main() {
  test('a reopen takes what the player says now', () {
    final memory = SsReopenMemory();
    expect(memory.take(_kept('2', '3'), reopening: false), _kept('2', '3'));
  });

  test('a reopen during another keeps what the first one took', () {
    final memory = SsReopenMemory()..take(_kept('2', '3'), reopening: false);
    expect(memory.take(_kept('auto', 'auto', play: false), reopening: true), _kept('2', '3'));
  });

  test('before the file lists its tracks only the tracks are kept, not the pause', () {
    final memory = SsReopenMemory()..take(_kept('2', '3'), reopening: false);
    expect(
      memory.take(_kept('auto', 'auto', play: false), reopening: false),
      _kept('2', '3', play: false),
    );
  });

  test('a track chosen since then counts, the other stays', () {
    final memory = SsReopenMemory()..take(_kept('2', '3'), reopening: false);
    expect(memory.take(_kept('auto', 'no'), reopening: false), _kept('2', 'no'));
    expect(memory.take(_kept('1', 'auto'), reopening: true), _kept('1', 'no'));
  });

  test('a reopen during one this memory never saw takes the player', () {
    final memory = SsReopenMemory();
    expect(memory.take(_kept('auto', '1', play: false), reopening: true), _kept('auto', '1', play: false));
  });
}
