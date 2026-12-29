import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_seekserve_ui/src/player/ss_subtitle_put_back.dart';
import 'package:flutter_test/flutter_test.dart';

const _track = SsSubtitleEmbedded(id: '3', language: 'ita');
const _file = SsSubtitleFile(fileIndex: 7);

void main() {
  late SsSubtitleChoice? wanted;
  late bool there;
  late List<SsSubtitleChoice> applied;

  SsSubtitlePutBack putBack() => SsSubtitlePutBack(
        wanted: () => wanted,
        restorable: (choice) => there ? choice : null,
        apply: applied.add,
      );

  setUp(() {
    wanted = null;
    there = true;
    applied = [];
  });

  test('the choice goes back once, when the file is loaded', () {
    wanted = _track;
    final back = putBack();
    expect(applied, isEmpty);
    back
      ..loaded()
      ..loaded()
      ..changed();
    expect(applied, [_track]);
  });

  test('a file the host lists later goes back when it is there', () {
    final back = putBack()..loaded();
    expect(applied, isEmpty);
    wanted = _file;
    there = false;
    back.changed();
    expect(applied, isEmpty);
    there = true;
    back
      ..changed()
      ..changed();
    expect(applied, [_file]);
  });

  test('listed before the player has loaded, it waits for it', () {
    final back = putBack();
    wanted = _file;
    back.changed();
    expect(applied, isEmpty);
    back.loaded();
    expect(applied, [_file]);
  });

  // App #591: a player that starts again by itself is there before the host
  // gives back what the person chose in the one before.
  test('what the host gives back before the player has loaded', () {
    for (final choice in [_track, const SsSubtitleNone(), const SsSubtitleExtra(id: 'translated')]) {
      wanted = null;
      applied = [];
      final back = putBack();
      wanted = choice;
      back
        ..changed()
        ..loaded()
        ..loaded();
      expect(applied, [choice]);
    }
  });

  test('a file can be another until one is there', () {
    final back = putBack();
    wanted = _file;
    there = false;
    back.loaded();
    const other = SsSubtitleFile(fileIndex: 8);
    wanted = other;
    there = true;
    back.changed();
    expect(applied, [other]);
  });

  test('what the person chooses meanwhile stays', () {
    final back = putBack()..loaded();
    back.chosen();
    wanted = _file;
    back.changed();
    expect(applied, isEmpty);
  });

  test('another choice the host makes later is its own to show', () {
    final back = putBack()..loaded();
    wanted = const SsSubtitleExtra(id: 'translated');
    back.changed();
    wanted = _track;
    back
      ..changed()
      ..loaded();
    expect(applied, isEmpty);
  });

  test('a track that is no longer in the file does not come back later', () {
    wanted = _track;
    there = false;
    final back = putBack()..loaded();
    there = true;
    back.changed();
    expect(applied, isEmpty);
  });
}
