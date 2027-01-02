import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// mpv as media_kit's player drives it, without mpv: `open()` stops the
/// player, which then says 0:00 and automatic tracks, and comes back before
/// the file is loaded ([loads]). What it is asked runs one at a time, in
/// order: a track or a pause asked during `open()` waits for it.
class FakeMpv extends Fake implements NativePlayer {
  final _said = _Said();
  Future<void> _last = Future.value();
  bool _disposed = false;

  /// Whether it is gone, and plays no more.
  @override
  bool get disposed => _disposed;

  Future<void> _inTurn(FutureOr<void> Function() command) {
    final done = _last.then((_) {
      if (_disposed) throw AssertionError('[Player] has been disposed');
      return command();
    });
    _last = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  @override
  PlayerConfiguration get configuration => _said.configuration;

  @override
  PlayerState get state => _said.state;

  @override
  set state(PlayerState value) => _said.state = value;

  @override
  PlayerStream get stream => _said.stream;

  /// How long `open()` takes.
  static const opening = Duration(milliseconds: 20);

  /// What it was asked, in order: `open 0:30:00 play`, `audio 2`…
  final asked = <String>[];

  final _options = <String, String>{};

  /// The properties set before each `open()`, as mpv reads them there.
  final openedWith = <Map<String, String>>[];

  /// What mpv answers to a property; empty for one it does not know.
  final properties = <String, String>{};
  final _observers = <String, Future<void> Function(String)>{};

  @override
  Future<void> open(Playable playable, {bool play = true, bool synchronized = true}) =>
      _inTurn(() => _open(playable, play: play));

  Future<void> _open(Playable playable, {required bool play}) async {
    final start = (playable as Media).start;
    openedWith.add({..._options});
    asked.add('open ${formatDuration(start ?? Duration.zero)} ${play ? 'play' : 'pause'}');
    state = PlayerState(volume: state.volume);
    _said.playingController.add(false);
    _said.positionController.add(Duration.zero);
    _said.trackController.add(state.track);
    _said.tracksController.add(state.tracks);
    _said.videoParamsController.add(const VideoParams());
    await Future<void>.delayed(opening);
    saysPlaying(play);
    saysBuffering(true);
  }

  /// The file is open: it lists its tracks, and the film goes from [at].
  void loads({
    List<VideoTrack> video = const [VideoTrack('1', null, null)],
    List<AudioTrack> audio = const [],
    List<SubtitleTrack> subtitles = const [],
    Duration at = const Duration(minutes: 1),
  }) {
    state = state.copyWith(
      tracks: Tracks(
        video: [...const Tracks().video, ...video],
        audio: [...const Tracks().audio, ...audio],
        subtitle: [...const Tracks().subtitle, ...subtitles],
      ),
      duration: const Duration(hours: 2),
      position: at,
    );
    _said.tracksController.add(state.tracks);
    _said.durationController.add(state.duration);
    _said.positionController.add(at);
    saysBuffering(false);
  }

  /// The film is over: media_kit forgets the tracks and what was chosen.
  void ends() {
    saysPlaying(false);
    state = state.copyWith(completed: true, tracks: const Tracks(), track: const Track());
    _said.completedController.add(true);
    _said.tracksController.add(state.tracks);
    _said.trackController.add(state.track);
    saysBuffering(false);
  }

  /// mpv gives the file up: it lets its tracks go, and is not at the end.
  void stops() {
    state = state.copyWith(tracks: const Tracks(), track: const Track());
    _said.tracksController.add(state.tracks);
    _said.trackController.add(state.track);
  }

  void saysPlaying(bool playing) {
    state = state.copyWith(playing: playing);
    _said.playingController.add(playing);
  }

  void saysBuffering(bool buffering) {
    state = state.copyWith(buffering: buffering);
    _said.bufferingController.add(buffering);
  }

  void saysError(String error) => _said.errorController.add(error);

  /// An error of the decoder of a track, in the log and among the errors, as
  /// media_kit tells it: [prefix] is `vd` for the video, `ad` for the audio.
  void saysDecoderError(String prefix, String error) {
    _said.logController.add(PlayerLog(prefix: prefix, level: 'error', text: error));
    saysError(error);
  }

  /// The file has nothing mpv can play.
  void saysNothingToPlay() => saysFatal('No video or audio streams selected.');

  /// What stops a part of mpv for good: in the log alone, as media_kit makes
  /// an error only of the level `error`.
  void saysFatal(String text, {String prefix = 'cplayer'}) =>
      _said.logController.add(PlayerLog(prefix: prefix, level: 'fatal', text: text));

  /// The decoder gave a picture.
  void saysPicture() => _said.videoParamsController.add(const VideoParams(dw: 1920, dh: 1080));

  /// The film is at [position].
  void saysPosition(Duration position) {
    state = state.copyWith(position: position);
    _said.positionController.add(position);
  }

  Future<void> says(String property, String value) async => _observers[property]?.call(value);

  void _uses(Track track) {
    state = state.copyWith(track: track);
    _said.trackController.add(track);
  }

  @override
  Future<void> playOrPause({bool notify = true, bool synchronized = true}) =>
      _inTurn(() => saysPlaying(!state.playing));

  @override
  Future<void> seek(Duration duration, {bool synchronized = true}) =>
      _inTurn(() => asked.add('seek ${formatDuration(duration)}'));

  @override
  Future<void> setAudioTrack(AudioTrack track, {bool synchronized = true}) => _inTurn(() {
        asked.add('audio ${track.id}');
        _uses(state.track.copyWith(audio: track));
      });

  /// A subtitle takes this long to open, and all that is asked next waits.
  Future<void>? subtitleOpens;

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track, {bool synchronized = true}) => _inTurn(() async {
        final opens = subtitleOpens;
        if (opens != null) await opens;
        asked.add('subtitle ${track.id}');
        _uses(state.track.copyWith(subtitle: track));
      });

  @override
  Future<void> setVolume(double volume, {bool synchronized = true}) => _inTurn(() {
        asked.add('volume ${volume.round()}');
        state = state.copyWith(volume: volume);
      });

  /// The film's own subtitle on now.
  void saysSubtitle(String line) {
    state = state.copyWith(subtitle: [line]);
    _said.subtitleController.add([line]);
  }

  @override
  Future<void> setProperty(String property, String value, {bool waitForInitialization = true}) async =>
      _options[property] = value;

  @override
  Future<String> getProperty(String property, {bool waitForInitialization = true}) async =>
      properties[property] ?? '';

  @override
  Future<void> observeProperty(
    String property,
    Future<void> Function(String) listener, {
    bool waitForInitialization = true,
  }) async => _observers[property] = listener;

  @override
  Future<void> play({bool synchronized = true}) => _inTurn(() => saysPlaying(true));

  @override
  Future<void> pause({bool synchronized = true}) => _inTurn(() => saysPlaying(false));

  @override
  Future<void> dispose({bool synchronized = true}) => _inTurn(() {
        _disposed = true;
        return _said.dispose();
      });
}

/// media_kit's own state and streams.
class _Said extends PlatformPlayer {
  _Said() : super(configuration: const PlayerConfiguration());
}

class _Texture extends PlatformVideoController {
  _Texture(Player player) : super(player, const VideoControllerConfiguration()) {
    id.value = 1;
    rect.value = const Rect.fromLTWH(0, 0, 320, 180);
  }

  @override
  Future<void> setSize({int? width, int? height}) async {}
}

/// The video of a [FakeMpv], whose first frame comes when a test says so.
class FakeVideo extends Fake implements VideoController {
  final mpv = FakeMpv();
  final firstFrame = Completer<void>();

  @override
  late final Player player = Player(platformPlayer: mpv);

  @override
  late final ValueNotifier<PlatformVideoController?> notifier = ValueNotifier(_Texture(player));

  @override
  Future<void> get waitUntilFirstFrameRendered => firstFrame.future;
}

/// A server that answers every request with [status], when it is there.
class FakeAnswers extends HttpOverrides {
  FutureOr<int> status = HttpStatus.ok;

  @override
  HttpClient createHttpClient(SecurityContext? context) => _Client(this);
}

class _Client extends Fake implements HttpClient {
  _Client(this._answers);
  final FakeAnswers _answers;

  @override
  set connectionTimeout(Duration? value) {}

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _Request(_answers);

  @override
  void close({bool force = false}) {}
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this._answers);
  final FakeAnswers _answers;

  @override
  Future<HttpClientResponse> close() async => _Response(await _answers.status);
}

class _Response extends Fake implements HttpClientResponse {
  _Response(this.statusCode);

  @override
  final int statusCode;
}
