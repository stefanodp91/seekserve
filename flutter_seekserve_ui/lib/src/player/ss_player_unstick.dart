import 'dart:async';

import '../utils/clock.dart';
import 'ss_player_probe.dart';

/// How a video player stands at one moment, for [SsPlayerUnstick]: mpv's
/// `pause`, `core-idle`, `paused-for-cache`, `seeking`, and whether an image
/// is on the screen ([ssIsVisibleOutput]).
class SsPlayerMotion {
  const SsPlayerMotion({
    required this.paused,
    required this.idle,
    required this.waitingForData,
    required this.visible,
    this.seeking = false,
  });

  /// Paused by the user or the app.
  final bool paused;

  /// Doing nothing at all (`core-idle`).
  final bool idle;

  /// Standing until data arrives (`paused-for-cache`).
  final bool waitingForData;

  /// An image is on the screen.
  final bool visible;

  /// A seek has not ended (`seeking`): for a paused player, which does
  /// nothing anyway.
  final bool seeking;

  /// Not waiting for data, and yet not going: the player waits for a seek
  /// that mpv queued behind a read (app BUG-246).
  bool get standsOnASeek => idle && !waitingForData && (!paused || seeking);

  /// It plays, with an image on the screen or not.
  bool get goes => !idle;
}

/// Whether mpv shows images where they can be seen: an output is set up
/// (`vo-configured`) and it is not the empty one media_kit uses on Android
/// until the surface of the video is ready (`current-vo` `null`).
bool ssIsVisibleOutput({
  required String voConfigured,
  required String currentVo,
}) => voConfigured == 'yes' && currentVo.isNotEmpty && currentVo != 'null';

/// Whether an image is on the screen when mpv says [voConfigured]: reads
/// `current-vo` with [get]. The change can come while the player closes,
/// and a player that has gone throws: then no image, quietly (app BUG-254).
Future<bool> ssShowsImage(String voConfigured, SsGetPlayerProperty get) async {
  try {
    return ssIsVisibleOutput(
      voConfigured: voConfigured,
      currentVo: await get('current-vo'),
    );
  } catch (_) {
    return false;
  }
}

/// Reads how the player stands; null if it does not give one of the
/// properties, or has gone.
Future<SsPlayerMotion?> ssReadPlayerMotion(SsGetPlayerProperty get) async {
  try {
    final paused = await get('pause');
    final idle = await get('core-idle');
    final waitingForData = await get('paused-for-cache');
    final voConfigured = await get('vo-configured');
    final currentVo = await get('current-vo');
    if ([paused, idle, waitingForData, voConfigured].any((v) => v.isEmpty)) {
      return null;
    }
    final seeking = paused == 'yes' && await _isSeeking(get);
    return SsPlayerMotion(
      paused: paused == 'yes',
      idle: idle == 'yes',
      waitingForData: waitingForData == 'yes',
      seeking: seeking,
      visible: ssIsVisibleOutput(
        voConfigured: voConfigured,
        currentVo: currentVo,
      ),
    );
  } catch (_) {
    // Not there in this player, or the player went: it cannot say.
    return null;
  }
}

/// A player that does not say it is not seeking.
Future<bool> _isSeeking(SsGetPlayerProperty get) async {
  try {
    return await get('seeking') == 'yes';
  } catch (_) {
    return false;
  }
}

/// Starts a periodic timer: [Timer.periodic] outside tests.
typedef SsStartPeriodicTimer =
    Timer Function(Duration every, void Function(Timer timer) tick);

/// Opens the stream again when the player stands on a seek (app BUG-246,
/// DEC-669; app #571), and says while the film does not go.
///
/// mpv queues a seek behind the read it is doing. If that read waits for a
/// piece the phone does not have, the screen stays black, with the data of
/// the point on the phone, until the piece arrives. Opening again aborts
/// the read, as for a seek while loading (app BUG-83). It happens:
///
/// - at the first frame ([arm]): on Android media_kit shows it on an output
///   nobody sees, then switches to the surface of the video and seeks to
///   where it is; mpv makes its decoder again and seeks too. So it does
///   when the app comes back to the front with a new surface;
/// - at a seek ([sought]) while the player does not say it loads: once the
///   file is open media_kit says it does not, though the point is missing.
///
/// Each of the two gives the right to one [onStuck], with the point asked,
/// when the player has stood on a seek for [after]; it is read every quarter
/// of it. Until the video goes, and after [arm] with its image on the screen
/// ([onGoing]), the player is read, and [onLoading] says that it stands: a
/// place whose data is missing is still a wait. A paused player is not read.
class SsPlayerUnstick {
  SsPlayerUnstick({
    required this.after,
    required Future<SsPlayerMotion?> Function() read,
    required void Function(Duration? target) onStuck,
    void Function()? onGoing,
    void Function(bool loading)? onLoading,
    Duration Function()? elapsed,
    SsStartPeriodicTimer? startPeriodicTimer,
  }) : _read = read,
       _onStuck = onStuck,
       _onGoing = onGoing,
       _onLoading = onLoading,
       _elapsed = elapsed ?? ssElapsedFromNow(),
       _startPeriodicTimer = startPeriodicTimer ?? Timer.periodic;

  /// How long the player may stand on a seek before the stream opens again.
  final Duration after;
  final Future<SsPlayerMotion?> Function() _read;
  final void Function(Duration? target) _onStuck;
  final void Function()? _onGoing;
  final void Function(bool loading)? _onLoading;
  final Duration Function() _elapsed;
  final SsStartPeriodicTimer _startPeriodicTimer;

  /// How often the player is read.
  Duration get every => after ~/ 4;

  Timer? _timer;
  bool _over = false;
  bool _reading = false;

  /// The video is not going yet, since the last event.
  bool _waits = false;

  /// The first frame came, on an output that may not be the screen's: the
  /// wait ends only with the image there.
  bool _wantsImage = false;

  /// Paused, it stood on a seek when it was last read.
  bool _stoodPaused = false;

  /// The last event gives the right to open the stream again.
  bool _mayReopen = false;

  /// Where the last seek goes; null for where the player is.
  Duration? _target;

  /// Since when the player stands on a seek; null while it does not.
  Duration? _standingSince;

  /// When the last event came: mpv may not have begun its seek at once.
  Duration _begunAt = Duration.zero;

  /// Counts the events: a read begun before one says nothing after it.
  int _events = 0;
  bool _saidLoading = false;

  /// The player opened the stream: it may stand there without saying so.
  void watch() => _begin(mayReopen: false);

  /// The player showed its first frame, or may have a new surface to show it
  /// on. A jump still on its way keeps its place.
  void arm() {
    _wantsImage = true;
    _begin(mayReopen: true, target: _waits ? _target : null);
  }

  /// The player was asked a plain seek to [target].
  void sought(Duration target) => _begin(mayReopen: true, target: target);

  /// The stream is being opened again: no read holds a seek any more.
  void reopened() => _begin(mayReopen: false);

  /// The player plays, or is paused.
  void playing(bool value) {
    if (!value || !_waits) return;
    // Said at once: the app would take it for a wait that ended.
    if (_stoodPaused) _sayLoading(true);
    _start();
  }

  /// The player says something new of its loading: read now, not at the next
  /// turn, or a film that goes would still be told as loading.
  void look() {
    if (_waits) unawaited(_check());
  }

  /// No more reads of this player.
  void close() {
    _over = true;
    _stop();
  }

  void _begin({required bool mayReopen, Duration? target}) {
    _events++;
    _waits = true;
    _mayReopen = mayReopen;
    _target = target;
    _standingSince = null;
    _stoodPaused = false;
    _begunAt = _elapsed();
    // The turns start again: a read before one has passed would not count.
    _stop();
    _start();
  }

  void _start() {
    if (_over) return;
    _timer ??= _startPeriodicTimer(every, (_) => unawaited(_check()));
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _check() async {
    if (_reading || _over) return;
    _reading = true;
    final event = _events;
    final SsPlayerMotion? motion;
    try {
      motion = await _read();
    } finally {
      _reading = false;
    }
    if (_over || event != _events) return;
    if (motion == null) {
      _standingSince = null;
      return;
    }
    final settled = _elapsed() - _begunAt >= every;
    // The film went on from there: later it stands where it is.
    if (motion.goes && settled) _target = null;
    if (motion.goes && (motion.visible || !_wantsImage)) {
      if (!settled) return;
      _waits = false;
      _stop();
      _sayLoading(false);
      if (!motion.visible) return;
      _wantsImage = false;
      _onGoing?.call();
      return;
    }
    _stoodPaused = motion.paused && motion.standsOnASeek;
    _sayLoading(motion.standsOnASeek && !motion.paused);
    final mayReopen = motion.standsOnASeek && _mayReopen;
    if (!mayReopen) {
      _standingSince = null;
      // Nothing changes until it plays ([playing]).
      if (motion.paused) _stop();
      return;
    }
    final now = _elapsed();
    final since = _standingSince ??= now;
    if (now - since < after) return;
    _mayReopen = false;
    _standingSince = null;
    _onStuck(_target);
  }

  void _sayLoading(bool loading) {
    if (loading == _saidLoading) return;
    _saidLoading = loading;
    _onLoading?.call(loading);
  }
}
