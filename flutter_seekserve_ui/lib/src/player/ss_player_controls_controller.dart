import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_seekserve/seekserve.dart';
import 'package:media_kit/media_kit.dart';

import 'ss_extra_subtitles.dart';
import 'ss_frame_notifier.dart';
import 'ss_player_controls_api.dart';
import 'ss_player_timeline.dart';
import 'ss_player_tracks.dart';
import 'ss_strings.dart';
import 'ss_subtitle_choice.dart';
import 'ss_track_selector.dart';

/// What the app gives the controls, as its widget says it now.
class SsPlayerControlsConfig {
  const SsPlayerControlsConfig({
    this.strings = const SsStrings(),
    this.torrentStatus,
    this.subtitleFiles = const [],
    this.subtitleFileUrl,
    this.subtitleFileNames = const {},
    this.pendingSubtitleFiles = const {},
    this.extraSubtitles = const [],
    this.selectedExtraSubtitleId,
    this.appWait,
    this.onReopenAt,
    this.onSought,
    this.onBuffering,
    this.onSeek,
    this.onPlayPause,
    this.onAskedToPlayOrPause,
    this.onSubtitleChosen,
  });

  final SsStrings strings;
  final TorrentStatus? torrentStatus;

  /// The subtitle files of the torrent that can be opened.
  final List<FileInfo> subtitleFiles;

  /// The address of one of [subtitleFiles], by its index.
  final String Function(int fileIndex)? subtitleFileUrl;

  /// How the host calls [subtitleFiles], by index; the others by their names.
  final Map<int, SsSubtitleFileName> subtitleFileNames;
  final Set<int> pendingSubtitleFiles;
  final List<SsExtraSubtitle> extraSubtitles;
  final String? selectedExtraSubtitleId;
  final ValueListenable<SsHold?>? appWait;

  /// Opens the stream again at a position: for a jump while playback waits
  /// for data, which a plain seek could not interrupt. Null for a file.
  final Future<void> Function(Duration target)? onReopenAt;

  /// The player has a plain seek to a position: it may still queue behind a
  /// read ([SsPlayerUnstick.sought]).
  final void Function(Duration target)? onSought;

  /// The film loads, or no longer: the player says so, or it [stands].
  final void Function(bool buffering)? onBuffering;
  final void Function(Duration position)? onSeek;
  final void Function({required bool isPlaying})? onPlayPause;

  /// The player was asked to play or pause, whichever it does not do: the
  /// future ends once it did, or could not.
  final void Function(Future<void> done)? onAskedToPlayOrPause;
  final void Function(SsSubtitleChoice choice)? onSubtitleChosen;
}

/// The [SsPlayerControls] of a player's widget, over the media_kit [Player]
/// it has now ([attach]).
class SsPlayerControlsController implements SsPlayerControls {
  /// [volume] is the app's own, to keep it over this player: it is disposed
  /// there. Without one the volume lasts as long as these controls.
  SsPlayerControlsController([
    this._config = const SsPlayerControlsConfig(),
    ValueNotifier<double>? volume,
  ]) : _ownVolume = volume == null {
    this.volume = volume ?? SsFrameNotifier(SsPlayerControls.maxVolume);
    this.volume.addListener(_tellVolume);
    _config.appWait?.addListener(_tellWait);
    torrentStatus.value = _config.torrentStatus;
    _tellMenus();
    _tellWait();
  }

  SsPlayerControlsConfig _config;
  Player? _player;
  SsPlayerTimeline? _timeline;
  SsSubtitleHostController? _host;
  final _heard = <StreamSubscription<Object?>>[];
  bool _stands = false;

  /// Null until the player says it: then what was asked of it counts.
  SsTracksInUse? _inUse;

  /// The address of the subtitle file chosen that waits for the film's
  /// tracks ([waitsForSubtitle]).
  String? _waitingSubtitle;

  /// Counts the jumps: only the last one says where the film goes.
  int _jumps = 0;

  /// Where a plain seek goes that the player has not done yet.
  Duration? _jumpsTo;
  bool _saidBuffering = false;

  @override
  final SsFrameNotifier<SsPlayerPhase> phase = SsFrameNotifier(SsPlayerPhase.opening);
  @override
  final SsFrameNotifier<Duration> position = SsFrameNotifier(Duration.zero);
  @override
  final SsFrameNotifier<Duration?> duration = SsFrameNotifier(null);
  @override
  final SsFrameNotifier<bool> playing = SsFrameNotifier(false);
  @override
  final SsFrameNotifier<bool> buffering = SsFrameNotifier(false);
  @override
  final SsFrameNotifier<String?> error = SsFrameNotifier(null);
  @override
  final SsFrameNotifier<SsTrackMenu> audio = SsFrameNotifier(const SsTrackMenu());
  @override
  final SsFrameNotifier<SsTrackMenu> subtitles = SsFrameNotifier(const SsTrackMenu());
  @override
  final SsFrameNotifier<SsPlayerWait?> wait = SsFrameNotifier(null);
  @override
  final SsFrameNotifier<TorrentStatus?> torrentStatus = SsFrameNotifier(null);

  @override
  late final ValueNotifier<double> volume;
  final bool _ownVolume;

  /// How much of the bottom the subtitles leave free.
  final SsFrameNotifier<double> bottomInset = SsFrameNotifier(0);

  @override
  void setBottomInset(double inset) => bottomInset.value = inset;

  @override
  void setVolume(double level) => volume.value = level.clamp(0, SsPlayerControls.maxVolume);

  /// The volume last asked of [_volumePlayer]: what it says itself comes later,
  /// after what it still has to do.
  double? _volumeAsked;
  Player? _volumePlayer;

  void _tellVolume() {
    final player = _player;
    if (player == null) return;
    if (!identical(player, _volumePlayer)) {
      _volumePlayer = player;
      _volumeAsked = player.state.volume;
    }
    if (_volumeAsked == volume.value) return;
    _volumeAsked = volume.value;
    unawaited(player.setVolume(volume.value));
  }

  /// The stream is asked for again: no error, and no film until it answers.
  void opening() {
    error.value = null;
    if (_player != null) return;
    phase.value = SsPlayerPhase.opening;
    // Nothing of the film before: it may be another one.
    position.value = Duration.zero;
    duration.value = null;
    playing.value = false;
    _stands = false;
    _saidBuffering = buffering.value = false;
    _tellMenus();
    _tellWait();
  }

  /// An error of the film or, without one, of the stream that did not answer.
  void failed(String message) {
    error.value = message.isEmpty ? null : message;
    if (_player == null) phase.value = SsPlayerPhase.failed;
  }

  /// The film got over its error.
  void recovered() => error.value = null;

  /// What the app says now, at each build of the widget.
  void configure(SsPlayerControlsConfig config) {
    if (config.appWait != _config.appWait) {
      _config.appWait?.removeListener(_tellWait);
      config.appWait?.addListener(_tellWait);
    }
    _config = config;
    torrentStatus.value = config.torrentStatus;
    _tellMenus();
    _tellWait();
  }

  /// The player's widget opened [player]: from now on the controls are its.
  void attach(Player player, SsPlayerTimeline timeline, SsSubtitleHostController host) {
    detach();
    _player = player;
    _timeline = timeline;
    _host = host;
    phase.value = SsPlayerPhase.ready;
    position.value = timeline.position;
    duration.value = _known(timeline.duration);
    playing.value = player.state.playing;
    _stands = false;
    _saidBuffering = buffering.value = player.state.buffering;
    _heard.addAll([
      timeline.positions.listen((p) => position.value = p),
      timeline.durations.listen((d) => duration.value = _known(d)),
      player.stream.playing.listen((value) {
        playing.value = value;
        _tellWait();
      }),
      player.stream.buffering.listen((_) => _tellBuffering()),
      player.stream.tracks.listen((_) => _tellMenus()),
      player.stream.track.listen((_) => _tellMenus()),
    ]);
    _tellVolume();
    host.held.addListener(_tellWait);
    host.holdPaused.addListener(_tellWait);
    _tellMenus();
    _tellWait();
  }

  /// The tracks the player uses, as it says them itself.
  void heardTracksInUse(SsTracksInUse inUse) {
    _inUse = inUse;
    _tellMenus();
  }

  /// A subtitle file was chosen, by its [address], that the player is asked for
  /// only later: the menu ticks it already (app #605). Null once it was.
  void waitsForSubtitle(String? address) {
    if (address == _waitingSubtitle) return;
    _waitingSubtitle = address;
    _tellMenus();
  }

  /// The player is about to go: what it still says changes nothing.
  void detach() {
    for (final one in _heard) {
      unawaited(one.cancel());
    }
    _heard.clear();
    _host?.held.removeListener(_tellWait);
    _host?.holdPaused.removeListener(_tellWait);
    _host = null;
    _timeline = null;
    _player = null;
    _inUse = null;
    _waitingSubtitle = null;
    _jumpsTo = null;
  }

  void dispose() {
    detach();
    _config.appWait?.removeListener(_tellWait);
    volume.removeListener(_tellVolume);
    if (_ownVolume) volume.dispose();
    for (final one in [
      phase,
      position,
      duration,
      playing,
      buffering,
      error,
      audio,
      subtitles,
      wait,
      torrentStatus,
      bottomInset,
    ]) {
      one.dispose();
    }
  }

  static Duration? _known(Duration duration) => duration > Duration.zero ? duration : null;

  @override
  void playOrPause() => _host?.holding ?? false ? _host?.toggleHoldPause() : _playOrPausePlayer();

  void _playOrPausePlayer() {
    final player = _player;
    if (player == null) return;
    final wasPlaying = playing.value;
    final done = player.playOrPause();
    unawaited(done);
    _config.onAskedToPlayOrPause?.call(done);
    _config.onPlayPause?.call(isPlaying: !wasPlaying);
  }

  /// The player does not go, though it may say it loads nothing (app #571).
  void stands(bool value) {
    _stands = value;
    _tellBuffering();
  }

  bool get _loads => _stands || (_player?.state.buffering ?? false);

  void _tellBuffering() {
    final loads = _loads;
    buffering.value = loads;
    if (loads == _saidBuffering) return;
    _saidBuffering = loads;
    _config.onBuffering?.call(loads);
  }

  @override
  void seekTo(Duration target) {
    final player = _player;
    final timeline = _timeline;
    if (player == null || timeline == null) return;
    final jump = ++_jumps;
    final reopen = _config.onReopenAt;
    // A stream being opened again is not buffering for media_kit, but a
    // seek would queue behind it.
    final waits = _loads || timeline.isReopening;
    if (reopen != null && waits) {
      _jumpsTo = null;
      unawaited(reopen(target));
      // Where the film goes: the player says nothing until it is there.
      position.value = timeline.position;
    } else {
      unawaited(_seek(player, target, jump));
    }
    _config.onSeek?.call(target);
  }

  Future<void> _seek(Player player, Duration target, int jump) async {
    bool isLast() => jump == _jumps && identical(player, _player);
    _jumpsTo = target;
    try {
      await player.seek(target);
    } finally {
      if (isLast()) _jumpsTo = null;
    }
    if (isLast()) _config.onSought?.call(target);
  }

  /// Where a jump goes that still waits behind another command, for a stream
  /// that opens again there: the player's own seek then says nothing more
  /// (app #277). Null when none waits.
  Duration? takeJump() {
    final target = _jumpsTo;
    if (target == null) return null;
    _jumpsTo = null;
    _jumps++;
    return target;
  }

  /// Counted from where the player is, or goes while it gets there (app
  /// BUG-836): two taps are two.
  @override
  void skip(Duration delta) {
    final timeline = _timeline;
    if (timeline != null) seekTo(timeline.skip(delta));
  }

  @override
  void selectAudio(String id) {
    final player = _player;
    final track = player?.state.tracks.audio.where((t) => t.id == id).firstOrNull;
    if (track != null) unawaited(player!.setAudioTrack(track));
  }

  @override
  void selectSubtitle(String id) {
    final choice = ssSubtitleChoiceOfMenuId(id, _embedded);
    if (choice != null) _config.onSubtitleChosen?.call(choice);
  }

  @override
  void runWaitAction(SsHoldAction action) {
    // Read before the action, which can end the wait: the film that went on
    // must not be paused by it.
    final paused = wait.value?.paused ?? false;
    final host = _host;
    final byHost = host?.holding ?? false;
    action.onPressed();
    if (!action.backToWaiting || !paused) return;
    byHost ? host!.toggleHoldPause() : _playOrPausePlayer();
  }

  List<SsSubtitleTrackInfo> get _embedded => ssSubtitleTrackInfos(_player?.state.tracks.subtitle ?? const []);

  void _tellMenus() {
    audio.value = _audioMenu();
    subtitles.value = _subtitleMenu();
  }

  SsTrackMenu _audioMenu() => SsTrackMenu(
        options: [
          for (final t in _player?.state.tracks.audio ?? const <AudioTrack>[])
            if (t.id != 'auto')
              SsTrackOption(
                id: t.id,
                label: ssAudioTrackLabel(_config.strings, id: t.id, title: t.title, language: t.language),
                subtitle: t.id == 'no'
                    ? null
                    : _config.strings.trackName(id: t.id, title: t.title, language: t.language).note,
              ),
        ],
        selectedId: _selectedAudio(),
      );

  String? _selectedAudio() {
    final inUse = _inUse;
    if (inUse != null) return inUse.audio ?? 'no';
    final asked = _player?.state.track.audio.id;
    return asked == 'auto' ? null : asked;
  }

  SsTrackMenu _subtitleMenu() {
    // A file the app offers is a track too once mpv reads it: there once.
    final embedded = [
      for (final t in _embedded)
        if (_offeredFile(t.id) == null) t,
    ];
    return SsTrackMenu(
      options: ssSubtitleMenuOptions(
        strings: _config.strings,
        embedded: embedded,
        externalFiles: _config.subtitleFiles,
        names: _config.subtitleFileNames,
        extras: _config.extraSubtitles,
        pending: _config.pendingSubtitleFiles,
      ),
      selectedId: _selectedSubtitle(embedded),
    );
  }

  String? _selectedSubtitle(List<SsSubtitleTrackInfo> embedded) {
    final extra = _config.selectedExtraSubtitleId;
    if (extra != null) return 'extra:$extra';
    final waiting = _offeredAt(_waitingSubtitle);
    if (waiting != null) return 'external:$waiting';
    final inUse = _inUse;
    final current = inUse == null ? _player?.state.track.subtitle.id ?? 'no' : inUse.subtitle ?? 'no';
    // Before anybody chooses, only the player knows what it shows.
    if (current == 'no' || current == 'auto' && embedded.isEmpty) return 'off';
    final file = _offeredFile(current);
    if (file != null) return 'external:$file';
    return embedded.any((t) => t.id == current) ? 'embedded:$current' : null;
  }

  /// The index of the file behind track [id], among those the app offers.
  int? _offeredFile(String id) => _offeredAt(_inUse?.subtitleFiles[id]);

  /// The index of the file at [address], a path or an address, as above.
  int? _offeredAt(String? address) {
    final urlOf = _config.subtitleFileUrl;
    if (address == null || urlOf == null) return null;
    final file = ssTrackFile(address);
    return _config.subtitleFiles.where((f) => ssTrackFile(urlOf(f.index)) == file).firstOrNull?.index;
  }

  // The app's own wait goes over a hold of the host, whose pause is the
  // person's alone (app DEC-1016, DEC-1056).
  void _tellWait() {
    final held = _host?.held.value;
    final hold = _config.appWait?.value ?? held;
    if (hold == null) {
      wait.value = null;
      return;
    }
    final byHost = held != null;
    final paused = byHost ? _host!.holdPaused.value : !playing.value;
    wait.value = SsPlayerWait(
      hold: hold,
      paused: paused,
      panelHidden: byHost && paused && !hold.stopped,
    );
  }
}
