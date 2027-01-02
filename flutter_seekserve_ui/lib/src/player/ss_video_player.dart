import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_seekserve/seekserve.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'ss_chosen_tracks.dart';
import 'ss_extra_subtitles.dart';
import 'ss_player_controls_controller.dart';
import 'ss_player_diagnostics.dart';
import 'ss_player_frame.dart';
import 'ss_player_overlay.dart';
import 'ss_player_recovery.dart';
import 'ss_player_start.dart';
import 'ss_player_view.dart';
import 'ss_player_unstick.dart';
import 'ss_player_unstick_of.dart';
import 'ss_player_timeline.dart';
import 'ss_player_tracks.dart';
import 'ss_reopen_memory.dart';
import 'ss_reopen_queue.dart';
import 'ss_sound_over.dart';
import 'ss_position_reporter.dart';
import 'ss_strings.dart';
import 'ss_subtitle_choice.dart';
import 'ss_subtitle_put_back.dart';

/// Complete video player widget with overlay controls, seek bar,
/// buffering indicator, and fullscreen toggle.
///
/// Manages its own [Player] and [VideoController] lifecycle.
/// Controls appear on tap and auto-hide after a few seconds.
class SsVideoPlayer extends StatefulWidget {
  final String streamUrl;
  final TorrentStatus? torrentStatus;
  final bool isFullscreen;
  final VoidCallback? onFullscreenToggle;

  /// All files in the torrent. The player filters subtitles internally.
  final List<FileInfo> torrentFiles;

  /// Generates an HTTP stream URL for a file by its index.
  final String Function(int fileIndex)? streamUrlBuilder;

  /// Requests SeekServe to prioritize downloading a file.
  final void Function(int fileIndex)? onFileSelectRequested;

  /// The subtitle files of [torrentFiles] that are not on the device yet:
  /// the menu leaves them out, as choosing one would show nothing.
  final Set<int> pendingSubtitleFiles;

  /// How the menu calls the subtitle files of [torrentFiles], by index: one
  /// without a name here goes by its file's.
  final Map<int, SsSubtitleFileName> subtitleFileNames;

  /// Called after a seek. Receives the target position.
  final void Function(Duration position)? onSeek;

  /// Called after play/pause is toggled. Receives the new playing state.
  final void Function({required bool isPlaying})? onPlayPause;

  /// Optional title shown in the top-left corner of the overlay.
  final String? title;

  /// Called when the user taps the back button in the overlay.
  final VoidCallback? onBack;

  /// Where playback starts. Zero, the default, is the beginning.
  ///
  /// It is applied every time the player opens the stream, also when a
  /// format that was not recognized yet is tried again: the widget makes a
  /// new [Player] each time, and a point given once would be lost.
  final Duration initialPosition;

  /// Called with the point reached and the length of the video: every
  /// [positionInterval] while the position moves, once when the app goes to
  /// the background and once when the player is closed, if the point is one
  /// the app does not have yet. Never before the length is known, and with
  /// an [initialPosition] never with the "0:00" of a player that is still
  /// getting there ([SsPositionReporter]).
  ///
  /// The last call can come while the widget is being disposed: do not
  /// touch its context there.
  final void Function(Duration position, Duration duration)? onPosition;

  /// The least real time between two [onPosition] calls.
  final Duration positionInterval;

  /// Called when the player says the video is over.
  final VoidCallback? onCompleted;

  /// Called when the player starts waiting for data and when it stops:
  /// true while it waits.
  final void Function(bool buffering)? onBufferingChanged;

  /// Called with the words of an error the player shows: the stream that
  /// does not answer, or the player's own. Not for the errors it tries
  /// again by itself ([ssIsFormatNotReady], [ssIsDecoderAttempt]), nor for
  /// the audio that fails while the video goes on, mute, nor for a file of
  /// subtitles that does not open.
  final void Function(String message)? onError;

  /// Pauses playback when the app goes to the background, after saying the
  /// point reached ([onPosition]). Off by default: the player goes on, as
  /// before.
  final bool pauseInBackground;

  /// Opens the film paused, on its first image, until somebody plays it (app
  /// #635). A stream tried again stays so only if nobody did. Off by default:
  /// the film plays as soon as it opens.
  final bool startPaused;

  /// The words the player shows; in English by default.
  final SsStrings strings;

  /// Whether the error view also shows the address of the stream. On by
  /// default, as before; an app that does not want it on the screen turns
  /// it off, and gives [strings] whose errors do not carry it either.
  final bool showStreamUrl;

  /// Buttons of the app in the top bar, before the player's own (audio,
  /// subtitles, fullscreen).
  final List<Widget> topBarActions;

  /// Shared text subtitle size. The host owns and disposes the notifier.
  ///
  /// The player reads and writes factors from 0.75 to 2.0 in 0.05 steps.
  /// 1.0 is the default, before applying the platform text scaler.
  /// If omitted, the choice lasts for the lifetime of this player state.
  final ValueNotifier<double>? subtitleScale;

  /// The film's volume, from 0 to [SsPlayerControls.maxVolume]. The host owns
  /// and disposes the notifier, the same one as long as this player is there.
  /// If omitted, the choice lasts for the lifetime of this player state.
  final ValueNotifier<double>? volume;

  /// Subtitle choices the host adds after the tracks and the files.
  final List<SsExtraSubtitle> extraSubtitles;

  /// The host choice in use, if any: the player's own subtitles stay hidden.
  final String? selectedExtraSubtitleId;

  /// Called when a host choice is tapped, with what the host can do.
  final void Function(String id, SsSubtitleHost host)? onExtraSubtitleSelected;

  /// Called when another subtitle, or none, replaces a host choice.
  final VoidCallback? onExtraSubtitleCleared;

  /// Called with the host of each new player as soon as it exists, before
  /// any tap (app DEC-1018 step 2b.2): the app's remembered choice and a
  /// choice waiting for the file go on with it. A new player has a new host.
  final void Function(SsSubtitleHost host)? onSubtitleHost;

  /// The app's own wait over the video (app DEC-1016): the video that loads,
  /// Tor away. Drawn as a hold of the host, but the video is not paused for
  /// it. Without it, or while it is null, the player shows its own circle
  /// when it loads.
  final ValueListenable<SsHold?>? appWait;

  /// The subtitle tracks inside the video, when the player knows them.
  final void Function(List<SsSubtitleTrackInfo> tracks)? onSubtitleTracks;

  /// The audio tracks inside the video, once the file is loaded (app
  /// DEC-1007).
  final void Function(List<SsAudioTrackInfo> tracks)? onAudioTracks;

  /// Called with each subtitle chosen in the menu (app DEC-818).
  final void Function(SsSubtitleChoice choice)? onSubtitleChosen;

  /// The subtitle put back each time a player opens the stream, once it
  /// knows the file's tracks; a track or file no longer there leaves what the
  /// film starts with ([startsWithoutSubtitles]). A host choice is selected as if tapped.
  final SsSubtitleChoice? initialSubtitle;

  /// Whether the film starts with no subtitles when nobody chose any. By itself
  /// the player turns one on, whatever its language: a track of the film, or a
  /// file with its name beside a `file://` film, which then has to be listed in
  /// [torrentFiles] to be in the menu. A track the film marks as forced, for the
  /// parts in a foreign language, still starts if it is in the audio's language
  /// (app #756).
  final bool startsWithoutSubtitles;

  /// What the app wants to know of the player, for its debug log, and its
  /// choice of decoder; null, the default, for a player as before (app
  /// BUG-238, BUG-239, DEC-662).
  final SsPlayerDiagnostics? diagnostics;

  /// How long the player may stand on a seek after its first frame before
  /// it opens a local stream again ([SsPlayerUnstick], app BUG-246,
  /// DEC-669); null, the default, never.
  final Duration? unstickAfter;

  /// Draws the app's own controls in place of the player's; null, the
  /// default, for the player's own. The player then draws only the film and
  /// its subtitles: no circle, no panel of a wait, no error and no words,
  /// not even before there is a film ([SsPlayerControls.phase]). [title],
  /// [onBack], [topBarActions], [isFullscreen], [onFullscreenToggle]
  /// and [showStreamUrl] are then the app's own business. [subtitleScale]
  /// still sizes the subtitles, when the app gives one.
  final SsPlayerControlsBuilder? controlsBuilder;

  /// Makes the video of each player, for a test without mpv.
  @visibleForTesting
  final VideoController Function()? createVideo;

  const SsVideoPlayer({
    super.key,
    required this.streamUrl,
    this.torrentStatus,
    this.isFullscreen = false,
    this.onFullscreenToggle,
    this.torrentFiles = const [],
    this.subtitleFileNames = const {},
    this.streamUrlBuilder,
    this.onFileSelectRequested,
    this.pendingSubtitleFiles = const {},
    this.onSeek,
    this.onPlayPause,
    this.title,
    this.onBack,
    this.initialPosition = Duration.zero,
    this.onPosition,
    this.positionInterval = const Duration(seconds: 5),
    this.onCompleted,
    this.onBufferingChanged,
    this.onError,
    this.pauseInBackground = false,
    this.startPaused = false,
    this.startsWithoutSubtitles = false,
    this.strings = const SsStrings(),
    this.showStreamUrl = true,
    this.topBarActions = const [],
    this.subtitleScale,
    this.volume,
    this.extraSubtitles = const [],
    this.selectedExtraSubtitleId,
    this.onExtraSubtitleSelected,
    this.onExtraSubtitleCleared,
    this.appWait,
    this.onSubtitleTracks,
    this.onAudioTracks,
    this.onSubtitleChosen,
    this.initialSubtitle,
    this.onSubtitleHost,
    this.diagnostics,
    this.unstickAfter,
    this.controlsBuilder,
    @visibleForTesting this.createVideo,
  });

  @override
  State<SsVideoPlayer> createState() => _SsVideoPlayerState();
}

/// mpv's network timeout for a local SeekServe stream, in seconds; 0 = no
/// timeout.
///
/// media_kit sets it to 5 s: after a seek beyond the part already
/// downloaded, the local SeekServe server keeps the connection open while
/// the pieces arrive, but mpv gave up after 5 s of silence, retried for about
/// half a minute and then took the stream for finished, jumping to the end
/// (app BUG-83). The server ends the response itself when the stream goes
/// away, so the player can wait as long as it takes. Other URLs keep
/// media_kit's timeout.
const String _localNetworkTimeoutSeconds = '0';

class _SsVideoPlayerState extends State<SsVideoPlayer>
    with WidgetsBindingObserver {
  Player? _player;
  VideoController? _videoController;
  SsPlayerWatch? _watch;
  SsPlayerUnstick? _unstick;
  SsSubtitleHostController? _subtitleHost;
  final _localSubtitleScale = ValueNotifier<double>(1);
  StreamSubscription<Tracks>? _tracks;

  /// Whether the file of [_player] has a video, and the audio lost without
  /// one.
  SsSoundOver _sound = SsSoundOver();
  SsSubtitlePutBack? _putBack;

  /// The subtitle tracks from a file, as told to the host.
  Map<String, String> _subtitleFiles = const {};

  /// What the controls read and ask, over each player this widget opens.
  late final _controls = SsPlayerControlsController(_controlsConfig(), widget.volume);
  bool _noVideoFrames = false;

  /// Takes away an error of the current [_player] that the video got over
  /// (app BUG-279).
  SsPlayerRecovery _recovery = SsPlayerRecovery();
  SsPlayerStart? _start;

  /// Tells the app where the current [_player] is; null without
  /// [SsVideoPlayer.onPosition].
  SsPositionReporter? _positions;

  /// Where the current [_player] is, without the zeros of a stream opened
  /// again (app BUG-835, BUG-836).
  SsPlayerTimeline? _timeline;
  SsReopenQueue? _reopens;

  /// What the current [_player] keeps when it opens the stream again.
  SsReopenMemory _reopenKeeps = SsReopenMemory();

  /// Asks the current [_player] for the tracks chosen.
  SsChosenTracks? _chosen;

  /// The first `open()` of the current [_player] is back.
  bool _opened = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _probeAndPlay();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android may have taken the surface away: media_kit makes another and
    // seeks to where the film is, which can queue as any seek.
    if (state == AppLifecycleState.resumed) _unstick?.arm();
    if (state != AppLifecycleState.paused) return;
    if (widget.pauseInBackground) {
      _reopenKeeps.askedToPlay(false, _player?.pause());
    }
    // In the background the app may be killed without another word.
    _positions?.flush();
  }

  /// Shows [message] and tells the app.
  void _fail(String message) {
    setState(() => _controls.failed(message));
    widget.onError?.call(message);
  }

  /// Whether the video goes on all the same after [error]: mpv has another
  /// decoder to try, or what failed is the audio or a file of subtitles,
  /// [chosen] with the film (app #766, #767, #768).
  bool _isBesideTheVideo(String error, SsChosenTracks chosen) =>
      ssIsDecoderAttempt(error) ||
      ssIsTrackError(error) ||
      ssIsOutsideFileError(error) ||
      chosen.isOfAFile(error, film: widget.streamUrl) ||
      (ssIsSoundLost(error) && _sound.hasVideo);

  void _tellSoundOver(String? error) {
    if (error == null) return;
    _recovery.failed();
    _fail(widget.strings.playerError(error));
  }

  void _gotOver() {
    if (mounted && _controls.error.value != null) setState(_controls.recovered);
  }

  @override
  void didUpdateWidget(SsVideoPlayer old) {
    super.didUpdateWidget(old);
    _controls.configure(_controlsConfig());
    if (old.streamUrl != widget.streamUrl) {
      _probeAndPlay();
    } else {
      // Not while the tree builds: the host may be told of it.
      scheduleMicrotask(() => _putBack?.changed());
    }
  }

  Future<void> _probeAndPlay() async {
    _start?.cancel();
    _disposePlayer();
    _reopenKeeps = SsReopenMemory(paused: widget.startPaused);
    final start = _start = SsPlayerStart();
    final url = widget.streamUrl;
    _controls.opening();
    _noVideoFrames = false;

    // Local files: skip HTTP probe — media_kit handles file:// natively.
    if (url.startsWith('file://')) {
      _startPlayer(url);
      return;
    }

    try {
      final statusCode = await start.probe(
        url,
        prepare: Platform.isAndroid ? _createVideo : null,
      );
      if (!mounted || start != _start || statusCode == null) return;
      if (statusCode >= 200 && statusCode < 400) {
        _startPlayer(url);
      } else {
        _fail(widget.strings.serverError(statusCode));
      }
    } catch (e) {
      if (!mounted || start != _start) return;
      _fail(widget.strings.cannotReach(e));
    }
  }

  VideoController _createVideo() {
    final create = widget.createVideo;
    if (create != null) return create();
    final diagnostics = widget.diagnostics;
    final player = diagnostics == null
        ? Player()
        : Player(configuration: diagnostics.playerConfiguration);
    return diagnostics == null
        ? VideoController(player)
        : VideoController(player, configuration: diagnostics.videoConfiguration);
  }

  void _startPlayer(String url) {
    _disposePlayer();
    _noVideoFrames = false;
    _recovery = SsPlayerRecovery();

    final diagnostics = widget.diagnostics;
    final video = _videoController = _start?.takePrepared() ?? _createVideo();
    final player = _player = video.player;
    bool current() => mounted && identical(player, _player);
    _watch = diagnostics == null
        ? null
        : SsPlayerWatch(diagnostics, player, video);
    final timeline = _timeline = SsPlayerTimeline(
      startAt: widget.initialPosition,
    );
    final reopens = _reopens = SsReopenQueue(timeline);
    unawaited(
      video.waitUntilFirstFrameRendered.then(
        (_) {
          if (current()) _start?.recovered();
        },
        onError: (Object _) {},
      ),
    );
    final keeps = _reopenKeeps;
    // Not the subtitle: it is kept as it is asked, and the player's answer to
    // one before would take it away (app #605).
    player.stream.track.listen((t) => keeps.chosen(audio: t.audio));
    final chosen = _chosen = SsChosenTracks(player, keeps, onWaiting: (file) {
      if (current()) _controls.waitsForSubtitle(file?.id);
    });
    // Turned off by the host as «None», not as the person's choice (app DEC-1015).
    _subtitleHost = ssNewSubtitleHost(
      _PlayerSubtitlePort(player, timeline, keeps, chosen),
      onTurnedOff: () => widget.onExtraSubtitleCleared?.call(),
      onHost: widget.onSubtitleHost,
    );
    _controls.attach(player, timeline, _subtitleHost!);
    final putBack = _putBack = SsSubtitlePutBack(
      wanted: () => widget.initialSubtitle,
      restorable: _restorable,
      apply: (choice) => unawaited(_applySubtitle(choice)),
    );
    _subtitleFiles = const {};
    unawaited(ssWatchTracksInUse(player, (inUse) => _heardTracksInUse(player, inUse)));
    // Only a loaded file's tracks: opening the stream again lists none for
    // a moment (app BUG-828).
    _tracks = player.stream.tracks.listen((tracks) {
      if (!current() || reopens.superseded) return;
      _tellSoundOver(_sound.listed(tracks));
      final subtitles = ssSubtitleTracksToTell(tracks, files: _subtitleFiles);
      if (subtitles == null) return;
      widget.onSubtitleTracks?.call(subtitles);
      widget.onAudioTracks?.call(ssAudioTrackInfos(tracks.audio));
      putBack.loaded();
    });
    final watch = _watch;
    _unstick = _unstickFor(url, player, video, watch, timeline);

    // A new player starts again from the initial position: what the one
    // before said no longer counts.
    final positions = widget.onPosition == null
        ? null
        : SsPositionReporter(
            interval: widget.positionInterval,
            onPosition: (position, duration) =>
                widget.onPosition?.call(position, duration),
          );
    _positions = positions;
    player.stream.position.listen(timeline.heardPosition);
    player.stream.duration.listen(timeline.heardDuration);
    timeline.positions.listen((p) {
      positions?.update(position: p);
      if (current()) _sound.moved(p);
      // The video moved on after an error: the error was not the end of
      // it (app BUG-279).
      if (_recovery.moved(p)) _gotOver();
    });
    player.stream.videoParams.listen((params) {
      if (current() && (params.dw ?? 0) > 0 && _recovery.pictured()) _gotOver();
    });
    timeline.durations.listen((d) => positions?.update(duration: d));
    player.stream.completed.listen((completed) {
      if (completed && current() && !reopens.superseded) widget.onCompleted?.call();
    });

    player.stream.error.listen((err) {
      if (!current() || reopens.superseded) return;
      watch?.error(err);
      // "Failed to recognize file format" means the torrent hasn't buffered
      // enough data yet. Let the current opening schedule its retry.
      if (ssIsFormatNotReady(err)) {
        _start?.retry(() {
          if (current()) _startPlayer(url);
        });
        return;
      }
      if (_isBesideTheVideo(err, chosen)) return;
      if (ssIsSoundLost(err) && !_sound.tells()) return;
      _recovery.failed();
      _fail(widget.strings.playerError(err));
    });
    player.stream.log.listen((log) {
      if (!current() || reopens.superseded) return;
      _tellSoundOver(_sound.heard(log));
      if (ssIsVideoLost(log)) {
        _recovery.videoLost();
      } else if (ssIsNothingToPlay(log) && _sound.tells()) {
        _recovery.failed();
      } else {
        return;
      }
      _fail(widget.strings.playerError(log.text));
    });
    player.stream.width.listen((w) {
      if (w != null && w > 0 && _noVideoFrames && current()) {
        setState(() => _noVideoFrames = false);
      }
    });
    // iOS simulator: detect missing video frames after 4s.
    if (Platform.isIOS) {
      Future.delayed(const Duration(seconds: 4), () {
        if (!current()) return;
        final w = player.state.width;
        if (w == null || w == 0) {
          setState(() => _noVideoFrames = true);
        }
      });
    }

    unawaited(_open(player, url, watch));
    if (mounted) setState(() {});
  }

  /// The unstick of [player], for a local stream when the app wants one: it
  /// opens the stream again ([_reopenAt]) and says when the film stands.
  SsPlayerUnstick? _unstickFor(
    String url,
    Player player,
    VideoController video,
    SsPlayerWatch? watch,
    SsPlayerTimeline timeline,
  ) {
    final after = widget.unstickAfter;
    if (after == null || !ssIsLoopback(Uri.tryParse(url))) return null;
    bool isMine() => mounted && identical(player, _player);
    return ssUnstickOf(
      player,
      video,
      after: after,
      onStuck: (target) {
        if (!isMine()) return;
        // The last place asked or, for none, where the player is or goes.
        final to = _controls.takeJump() ?? target ?? timeline.position;
        watch?.unstuck(to);
        unawaited(_reopenAt(to));
      },
      onLoading: (loading) {
        if (isMine()) _controls.stands(loading);
      },
      onGoing: () {
        if (isMine()) watch?.going();
      },
    );
  }

  /// Says the last point to the app. An error of its own there would stop
  /// Flutter from taking the widgets down, and the player would go on
  /// playing, with nobody seeing it (app #644).
  void _sayLastPoint() {
    try {
      _positions?.flush();
    } on Object catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'flutter_seekserve_ui',
        context: ErrorDescription('while the player said its last point'),
      ));
    }
  }

  /// Disposes the current player, through its [SsPlayerWatch] if any.
  void _disposePlayer() {
    _controls.detach();
    _unstick?.close();
    _unstick = null;
    unawaited(_tracks?.cancel());
    _tracks = null;
    _sound = SsSoundOver();
    _putBack = null;
    _chosen = null;
    _opened = false;
    _reopenKeeps = _reopenKeeps.next();
    _subtitleHost?.dispose();
    _subtitleHost = null;
    _reopens?.dispose();
    _reopens = null;
    _timeline?.dispose();
    _timeline = null;
    final player = _player;
    _player = null;
    _videoController = null;
    _positions = null;
    final watch = _watch;
    _watch = null;
    if (player == null) return;
    unawaited(watch == null ? player.dispose() : watch.dispose(player));
  }

  Future<void> _open(Player player, String url, SsPlayerWatch? watch) async {
    final platform = player.platform;
    if (platform is NativePlayer) {
      // Read when the stream opens, so they have to be set before open().
      try {
        if (ssIsLoopback(Uri.tryParse(url))) {
          await platform.setProperty('network-timeout', _localNetworkTimeoutSeconds);
        }
        if (widget.startsWithoutSubtitles) {
          await platform.setProperty('sub-auto', 'no');
          await platform.setProperty('subs-fallback', 'no');
        }
      } on AssertionError {
        // The player was disposed meanwhile: the check below stops here.
      }
    }
    if (!mounted || !identical(player, _player)) return;
    final current = _reopens?.current;
    final chosen = _chosen;
    final start = widget.initialPosition;
    await player.open(
      Media(url, start: start > Duration.zero ? start : null),
      play: _reopenKeeps.play,
    );
    watch?.opened();
    if (!mounted || !identical(player, _player)) return;
    _opened = true;
    _unstick?.watch();
    if (current != null) await chosen?.putBack(current);
  }

  /// Whether `open()` still runs: what [_player] says of itself is not yet
  /// what it does.
  bool get _opening => !_opened || (_timeline?.isReopening ?? false);

  /// Opens the stream again at [target], keeping the chosen tracks.
  ///
  /// A seek queues behind a read that is waiting for data: with no network
  /// timeout (see [_localNetworkTimeoutSeconds]) it would run only once the
  /// awaited pieces arrive, maybe never. Opening again aborts that read, the
  /// server sees the connection close, and a new request asks for [target].
  Future<void> _reopenAt(Duration target) async {
    final player = _player;
    final timeline = _timeline;
    final reopens = _reopens;
    final chosen = _chosen;
    if (player == null || timeline == null || reopens == null || chosen == null || !mounted) {
      return;
    }
    _start?.recovered();
    final keeps = _reopenKeeps
      ..reopens(playing: player.state.playing, reopening: _opening);
    await reopens.run(
      target,
      () {
        _unstick?.reopened();
        chosen.opens();
        _sound.opens();
        return player.open(Media(widget.streamUrl, start: target), play: keeps.play);
      },
      chosen.putBack,
    );
  }

  /// [choice] as this player can take it now; null when it cannot.
  SsSubtitleChoice? _restorable(SsSubtitleChoice choice) => ssSubtitleToRestore(
        choice,
        ssSubtitleTrackInfos(_player?.state.tracks.subtitle ?? const []),
        [for (final f in widget.torrentFiles) if (f.isSubtitle) f.index],
        pending: widget.pendingSubtitleFiles,
      );

  /// What [player] uses now: the menus tick it, and the host learns which
  /// tracks come from a file outside the video.
  void _heardTracksInUse(Player player, SsTracksInUse inUse) {
    if (!mounted || !identical(player, _player)) return;
    _controls.heardTracksInUse(inUse);
    if (mapEquals(inUse.subtitleFiles, _subtitleFiles)) return;
    _subtitleFiles = inUse.subtitleFiles;
    final tracks = ssSubtitleTracksToTell(player.state.tracks, files: _subtitleFiles);
    if (tracks != null) widget.onSubtitleTracks?.call(tracks);
  }

  /// A subtitle chosen in the menu. Told to the host at once: it can be long
  /// before it is on the screen, and a host closed meanwhile would lose it.
  void _chooseSubtitle(SsSubtitleChoice choice) {
    _putBack?.chosen();
    unawaited(_applySubtitle(choice));
    widget.onSubtitleChosen?.call(choice);
  }

  Future<void> _applySubtitle(SsSubtitleChoice choice) async {
    final player = _player;
    final host = _subtitleHost;
    final chosen = _chosen;
    if (player == null || host == null || chosen == null) return;
    if (choice is SsSubtitleExtra) {
      widget.onExtraSubtitleSelected?.call(choice.id, host);
      return;
    }
    if (widget.selectedExtraSubtitleId != null) {
      host.clear();
      widget.onExtraSubtitleCleared?.call();
    }
    switch (choice) {
      case SsSubtitleNone():
        await chosen.useSubtitle(SubtitleTrack.no());
      case SsSubtitleEmbedded(:final id):
        final track = player.state.tracks.subtitle.where((t) => t.id == id).firstOrNull;
        if (track != null) await chosen.useSubtitle(track);
      case SsSubtitleFile(:final fileIndex):
        final urlOf = widget.streamUrlBuilder;
        final file = widget.torrentFiles.where((f) => f.index == fileIndex).firstOrNull;
        if (urlOf == null || file == null) return;
        // Prioritize download of the subtitle file
        widget.onFileSelectRequested?.call(fileIndex);
        await chosen.useSubtitle(SubtitleTrack.uri(urlOf(fileIndex), title: file.name));
      case SsSubtitleExtra():
        break;
    }
  }

  SsPlayerControlsConfig _controlsConfig() => SsPlayerControlsConfig(
        strings: widget.strings,
        torrentStatus: widget.torrentStatus,
        subtitleFiles: [
          // Without its address a file cannot be opened.
          if (widget.streamUrlBuilder != null)
            for (final file in widget.torrentFiles)
              if (file.isSubtitle) file,
        ],
        subtitleFileUrl: widget.streamUrlBuilder,
        subtitleFileNames: widget.subtitleFileNames,
        pendingSubtitleFiles: widget.pendingSubtitleFiles,
        extraSubtitles: widget.extraSubtitles,
        selectedExtraSubtitleId: widget.selectedExtraSubtitleId,
        appWait: widget.appWait,
        onReopenAt: widget.streamUrl.startsWith('file://') ? null : _reopenAt,
        onSought: (target) => _unstick?.sought(target),
        onBuffering: (buffering) {
          if (mounted) widget.onBufferingChanged?.call(buffering);
        },
        onSeek: widget.onSeek,
        onAskedToPlayOrPause: (done) => _reopenKeeps.askedToPlayOrPause(
          playing: _opening ? null : _player?.state.playing,
          done: done,
        ),
        onPlayPause: widget.onPlayPause,
        onSubtitleChosen: _chooseSubtitle,
      );

  Widget _buildControls(VideoState state) {
    // None only between two players, or after dispose.
    final timeline = _timeline;
    if (timeline == null) return const SizedBox.shrink();
    return SsPlayerOverlay(
      player: state.widget.controller.player,
      controls: _controls,
      timeline: timeline,
      torrentStatus: widget.torrentStatus,
      error: _controls.error.value ?? '',
      isFullscreen: widget.isFullscreen,
      onFullscreenToggle: widget.onFullscreenToggle,
      title: widget.title,
      onBack: widget.onBack,
      strings: widget.strings,
      topBarActions: widget.topBarActions,
      selectedExtraSubtitleId: widget.selectedExtraSubtitleId,
      subtitleHost: _subtitleHost,
      subtitleScale: widget.subtitleScale ?? _localSubtitleScale,
      appWait: widget.appWait,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _start?.cancel();
    // The point reached, before the player that knows it goes.
    _sayLastPoint();
    _disposePlayer();
    _controls.dispose();
    _localSubtitleScale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = _videoController;
    final builder = widget.controlsBuilder;
    if (builder != null) {
      return SsPlayerFrame(
        // A host choice draws its own line: the film's subtitles stay hidden.
        video: video == null
            ? null
            : ssPlayerPicture(
                video,
                bottomInset: _controls.bottomInset,
                subtitles: widget.selectedExtraSubtitleId == null,
                subtitleScale: widget.subtitleScale,
              ),
        controls: _controls,
        host: _subtitleHost,
        subtitleScale: widget.subtitleScale,
        builder: builder,
      );
    }
    if (video != null) return ssPlayerView(video, _buildControls);

    final error = _controls.error.value ?? '';
    return PlayerOpening(
      onBack: widget.onBack,
      error: error,
      url: widget.showStreamUrl ? widget.streamUrl : null,
      message: _noVideoFrames ? widget.strings.noVideoFrames : widget.strings.connecting,
      retry: () {
        if (error.isEmpty) return;
        unawaited(_probeAndPlay());
        setState(() {});
      },
    );
  }
}

/// [SsSubtitlePort] over a media_kit [Player].
class _PlayerSubtitlePort implements SsSubtitlePort {
  _PlayerSubtitlePort(this._player, this._timeline, this._keeps, this._chosen);

  final Player _player;
  final SsPlayerTimeline _timeline;
  final SsReopenMemory _keeps;
  final SsChosenTracks _chosen;

  /// Not the zeros of a stream opened again (app BUG-835).
  @override
  Stream<Duration> get position => _timeline.positions;

  @override
  bool get playing => _player.state.playing;

  @override
  Stream<bool> get playingChanges => _player.stream.playing;

  @override
  Future<void> play() {
    final done = _player.play();
    _keeps.askedToPlay(true, done);
    return done;
  }

  @override
  Future<void> pause() {
    final done = _player.pause();
    _keeps.askedToPlay(false, done);
    return done;
  }

  @override
  Stream<List<String>> get subtitleLines => _player.stream.subtitle;

  @override
  List<SsSubtitleTrackInfo> get tracks => ssSubtitleTrackInfos(_player.state.tracks.subtitle);

  @override
  Future<void> selectTrack(String id) async {
    final track = _player.state.tracks.subtitle.where((t) => t.id == id).firstOrNull;
    if (track != null) await _chosen.useSubtitle(track);
  }

  @override
  Future<void> selectUri(String uri, {String? title}) =>
      _chosen.useSubtitle(SubtitleTrack.uri(uri, title: title));

  @override
  Future<void> selectNone() => _chosen.useSubtitle(SubtitleTrack.no());
}
