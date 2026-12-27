import 'package:flutter/foundation.dart';
import 'package:flutter_seekserve/seekserve.dart';

import 'ss_extra_subtitles.dart';
import 'ss_track_selector.dart';

/// Where the player is with the stream it was given.
enum SsPlayerPhase {
  /// It asks for the stream: there is no film yet.
  opening,

  /// The stream did not answer: there is no film, and [SsPlayerControls.error]
  /// says why.
  failed,

  /// The film is open; it can still wait, or have an error to get over.
  ready,
}

/// What the controls over the video read and ask, whoever draws them: the
/// player's own or the app's. It belongs to the player's widget and goes on
/// over each new media_kit player it opens (a format not ready yet, a new
/// address), so whoever listens here never holds an old one.
///
/// Everything read here can change while a widget is being built: listeners
/// are told after that frame then, never during it.
abstract interface class SsPlayerControls {
  ValueListenable<SsPlayerPhase> get phase;

  /// Where the film is or, while its stream opens again after a jump, where
  /// it goes.
  ValueListenable<Duration> get position;

  /// How long the film is; null while not known.
  ValueListenable<Duration?> get duration;

  /// Whether the film plays. During a hold of the host it does not.
  ValueListenable<bool> get playing;

  /// Whether the player waits for data.
  ValueListenable<bool> get buffering;

  /// The words of the error on now; null without one. The film may still get
  /// over it.
  ValueListenable<String?> get error;

  /// The audio tracks to choose from, the entry that turns the audio off
  /// among them once the file has any.
  ValueListenable<SsTrackMenu> get audio;

  /// The subtitles to choose from: none, the host's, the file's, the
  /// torrent's.
  ValueListenable<SsTrackMenu> get subtitles;

  /// What the video waits for: the app's own wait or, without one, the
  /// host's hold; null while it waits for nothing that says so.
  ValueListenable<SsPlayerWait?> get wait;

  /// The engine's status, as the app gives it.
  ValueListenable<TorrentStatus?> get torrentStatus;

  /// How loud the film is, from 0 to [maxVolume]. It stays through each new
  /// media_kit player.
  ValueListenable<double> get volume;

  /// The film at its own volume.
  static const double maxVolume = 100;

  /// ▶ or ⏸. During a hold of the host it is the person's real pause, or
  /// back to waiting, and the film is never let go.
  void playOrPause();

  /// Jumps to [target]; a film that waits for data opens its stream again
  /// there.
  void seekTo(Duration target);

  /// Jumps by [delta] from where the film is, or goes: two are two.
  void skip(Duration delta);

  /// Chooses an option of [audio].
  void selectAudio(String id);

  /// Chooses an option of [subtitles].
  void selectSubtitle(String id);

  /// Makes the film as loud as [level], kept within 0 and [maxVolume]. It is
  /// the film's volume, not the phone's.
  void setVolume(double level);

  /// A way out of [wait]: its own work, then the person's pause ends if the
  /// way out puts the wait back to work ([SsHoldAction.backToWaiting]).
  void runWaitAction(SsHoldAction action);

  /// Keeps the lowest [inset] pixels of the video free of subtitles, the
  /// film's own and the host's: what is drawn there would cover them.
  void setBottomInset(double inset);
}

/// The options of a track menu and the one in use, null when it cannot be
/// told (a file of the torrent has no id in the player).
@immutable
class SsTrackMenu {
  const SsTrackMenu({this.options = const [], this.selectedId});

  final List<SsTrackOption> options;
  final String? selectedId;

  /// Whether there is something to choose: more than the entry that turns
  /// the tracks off.
  bool get hasChoices => options.length > 1;

  @override
  bool operator ==(Object other) =>
      other is SsTrackMenu && other.selectedId == selectedId && listEquals(other.options, options);

  @override
  int get hashCode => Object.hash(selectedId, Object.hashAll(options));
}

/// A wait of the video as it stands now, with the person's pause already
/// counted (app DEC-1012, DEC-1016, DEC-1056).
@immutable
class SsPlayerWait {
  const SsPlayerWait({required this.hold, this.paused = false, this.panelHidden = false});

  /// What the video waits for: [SsHold.visible], [SsHold.panel] and
  /// [SsHold.stopped] are as its owner says.
  final SsHold hold;

  /// Whether the button shows ▶: the person's pause during a hold of the
  /// host, a player that stands still otherwise.
  final bool paused;

  /// Whether the person's pause takes the words away. Never those of a
  /// stopped hold, which waits for a choice.
  final bool panelHidden;

  @override
  bool operator ==(Object other) =>
      other is SsPlayerWait &&
      identical(other.hold, hold) &&
      other.paused == paused &&
      other.panelHidden == panelHidden;

  @override
  int get hashCode => Object.hash(hold, paused, panelHidden);
}
