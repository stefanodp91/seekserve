import 'dart:async';

import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:media_kit/media_kit.dart';

/// A media_kit [Player] without mpv: it says what a test makes it say, as
/// media_kit does (the state first, then the stream), and keeps what it was
/// asked.
class FakePlayer implements Player {
  FakePlayer({
    bool playing = true,
    Duration position = Duration.zero,
    Duration duration = Duration.zero,
    List<AudioTrack> audio = const [],
    List<SubtitleTrack> subtitles = const [],
  }) : state = PlayerState(
          playing: playing,
          position: position,
          duration: duration,
          tracks: tracksOf(audio, subtitles),
        );

  static Tracks tracksOf(List<AudioTrack> audio, List<SubtitleTrack> subtitles) => Tracks(
        audio: [...const Tracks().audio, ...audio],
        subtitle: [...const Tracks().subtitle, ...subtitles],
      );

  final _playing = StreamController<bool>.broadcast(sync: true);
  final _buffering = StreamController<bool>.broadcast(sync: true);
  final _position = StreamController<Duration>.broadcast(sync: true);
  final _duration = StreamController<Duration>.broadcast(sync: true);
  final _tracks = StreamController<Tracks>.broadcast(sync: true);
  final _track = StreamController<Track>.broadcast(sync: true);
  final _subtitle = StreamController<List<String>>.broadcast(sync: true);
  final _error = StreamController<String>.broadcast(sync: true);
  final _completed = StreamController<bool>.broadcast(sync: true);

  /// What it was asked, in order: `seek 0:01:00`, `play`, `audio 2`…
  final asked = <String>[];

  @override
  PlatformPlayer? platform;

  @override
  PlayerState state;

  @override
  late final PlayerStream stream = PlayerStream(
    const Stream.empty(),
    _playing.stream,
    _completed.stream,
    _position.stream,
    _duration.stream,
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    _buffering.stream,
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    _track.stream,
    _tracks.stream,
    const Stream.empty(),
    const Stream.empty(),
    _subtitle.stream,
    const Stream.empty(),
    _error.stream,
  );

  void saysPlaying(bool playing) {
    state = state.copyWith(playing: playing);
    _playing.add(playing);
  }

  void saysBuffering(bool buffering) {
    state = state.copyWith(buffering: buffering);
    _buffering.add(buffering);
  }

  void saysPosition(Duration position) {
    state = state.copyWith(position: position);
    _position.add(position);
  }

  void saysDuration(Duration duration) {
    state = state.copyWith(duration: duration);
    _duration.add(duration);
  }

  void saysTracks({List<AudioTrack> audio = const [], List<SubtitleTrack> subtitles = const []}) {
    state = state.copyWith(tracks: tracksOf(audio, subtitles));
    _tracks.add(state.tracks);
  }

  void saysError(String message) => _error.add(message);

  void _chosen(Track track) {
    state = state.copyWith(track: track);
    _track.add(track);
  }

  @override
  Future<void> play() async {
    asked.add('play');
    saysPlaying(true);
  }

  @override
  Future<void> pause() async {
    asked.add('pause');
    saysPlaying(false);
  }

  @override
  Future<void> playOrPause() async {
    asked.add('playOrPause');
    saysPlaying(!state.playing);
  }

  /// media_kit says the new point when mpv gets there: here a test does.
  @override
  Future<void> seek(Duration duration) async {
    asked.add('seek ${formatDuration(duration)}');
    await seekDone;
  }

  /// A seek waits for this, and fails with it.
  Future<void>? seekDone;

  @override
  Future<void> setAudioTrack(AudioTrack track) async {
    asked.add('audio ${track.id}');
    _chosen(state.track.copyWith(audio: track));
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    asked.add('subtitle ${track.id}');
    _chosen(state.track.copyWith(subtitle: track));
  }

  @override
  Future<void> setVolume(double volume) async {
    asked.add('volume ${volume.round()}');
    state = state.copyWith(volume: volume);
  }

  @override
  Future<void> dispose() async => asked.add('dispose');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The host's side of a [FakePlayer], as the widget's own port.
class FakePlayerPort implements SsSubtitlePort {
  FakePlayerPort(this.player);

  final FakePlayer player;

  @override
  Stream<Duration> get position => player.stream.position;

  @override
  bool get playing => player.state.playing;

  @override
  Stream<bool> get playingChanges => player.stream.playing;

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Stream<List<String>> get subtitleLines => player.stream.subtitle;

  @override
  List<SsSubtitleTrackInfo> get tracks => ssSubtitleTrackInfos(player.state.tracks.subtitle);

  @override
  Future<void> selectTrack(String id) async => player.asked.add('host track $id');

  @override
  Future<void> selectUri(String uri, {String? title}) async => player.asked.add('host file $uri');

  @override
  Future<void> selectNone() async => player.asked.add('host none');
}
