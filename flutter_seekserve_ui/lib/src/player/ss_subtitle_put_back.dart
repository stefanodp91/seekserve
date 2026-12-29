import 'ss_subtitle_choice.dart';

/// Puts the subtitle chosen for a film back in a new player, once: when the
/// player has loaded the file or, for a file the host lists later, when it
/// is there. A choice of the person comes first (app DEC-818, #575).
class SsSubtitlePutBack {
  SsSubtitlePutBack({required this.wanted, required this.restorable, required this.apply}) : _first = wanted();

  /// The host's choice, as it says it now.
  final SsSubtitleChoice? Function() wanted;

  /// The choice as this player can take it; null when it cannot.
  final SsSubtitleChoice? Function(SsSubtitleChoice choice) restorable;
  final void Function(SsSubtitleChoice choice) apply;

  /// What the host wanted as the player opened or, of a player that started
  /// again by itself, before it loaded the file.
  SsSubtitleChoice? _first;
  bool _loaded = false;
  bool _done = false;

  /// The player has loaded the file: its tracks are known.
  void loaded() {
    if (!_loaded) _first ??= _givenBack();
    _loaded = true;
    _try();
  }

  /// The host may have said something new.
  void changed() => _try();

  /// The person chose: there is nothing to put back.
  void chosen() => _done = true;

  /// What the player before showed, that the host gave back late (app #591).
  /// A file can still change until it is there.
  SsSubtitleChoice? _givenBack() => switch (wanted()) {
        SsSubtitleFile() => null,
        final choice => choice,
      };

  void _try() {
    if (_done || !_loaded) return;
    // Later only a file counts: anything else the host shows by itself.
    final choice = _first ?? switch (wanted()) { final SsSubtitleFile file => file, _ => null };
    if (choice == null) return;
    final restored = restorable(choice);
    _done = restored != null || choice is! SsSubtitleFile;
    if (restored != null) apply(restored);
  }
}
