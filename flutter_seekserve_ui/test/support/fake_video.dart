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
/// the file is loaded ([loads]).
class FakeMpv extends Fake implements NativePlayer {
  final _said = _Said();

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

  /// What mpv answers to a property; empty for one it does not know.
  final properties = <String, String>{};
  final _observers = <String, Future<void> Function(String)>{};

  @override
  Future<void> open(Playable playable, {bool play = true, bool synchronized = true}) async {
    final start = (playable as Media).start;
    asked.add('open ${formatDuration(start ?? Duration.zero)} ${play ? 'play' : 'pause'}');
    state = PlayerState(volume: state.volume);
    _said.playingController.add(false);
    _said.positionController.add(Duration.zero);
    _said.trackController.add(state.track);
    _said.tracksController.add(state.tracks);
    await Future<void>.delayed(opening);
    saysPlaying(play);
    saysBuffering(true);
  }

  /// The file is open: it lists its tracks, and the film goes from [at].
  void loads({
    List<AudioTrack> audio = const [],
    List<SubtitleTrack> subtitles = const [],
    Duration at = const Duration(minutes: 1),
  }) {
    state = state.copyWith(
      tracks: Tracks(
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

  void saysPlaying(bool playing) {
    state = state.copyWith(playing: playing);
    _said.playingController.add(playing);
  }

  void saysBuffering(bool buffering) {
    state = state.copyWith(buffering: buffering);
    _said.bufferingController.add(buffering);
  }

  Future<void> says(String property, String value) async => _observers[property]?.call(value);

  void _uses(Track track) {
    state = state.copyWith(track: track);
    _said.trackController.add(track);
  }

  @override
  Future<void> playOrPause({bool notify = true, bool synchronized = true}) async => saysPlaying(!state.playing);

  @override
  Future<void> seek(Duration duration, {bool synchronized = true}) async => asked.add('seek ${formatDuration(duration)}');

  @override
  Future<void> setAudioTrack(AudioTrack track, {bool synchronized = true}) async {
    asked.add('audio ${track.id}');
    _uses(state.track.copyWith(audio: track));
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track, {bool synchronized = true}) async {
    asked.add('subtitle ${track.id}');
    _uses(state.track.copyWith(subtitle: track));
  }

  @override
  Future<void> setProperty(String property, String value, {bool waitForInitialization = true}) async {}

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
  Future<void> play({bool synchronized = true}) async => saysPlaying(true);

  @override
  Future<void> pause({bool synchronized = true}) async => saysPlaying(false);

  @override
  Future<void> dispose({bool synchronized = true}) => _said.dispose();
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
