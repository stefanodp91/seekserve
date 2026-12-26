import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_seekserve/seekserve.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../theme/ss_theme.dart';
import 'ss_extra_subtitles.dart';
import 'ss_player_controls_controller.dart';
import 'ss_player_diagnostics.dart';
import 'ss_player_frame.dart';
import 'ss_player_overlay.dart';
import 'ss_player_recovery.dart';
import 'ss_player_unstick.dart';
import 'ss_player_unstick_of.dart';
import 'ss_player_timeline.dart';
import 'ss_player_tracks.dart';
import 'ss_reopen_memory.dart';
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
  /// again by itself ([ssIsFormatNotReady]).
  final void Function(String message)? onError;

  /// Pauses playback when the app goes to the background, after saying the
  /// point reached ([onPosition]). Off by default: the player goes on, as
  /// before.
  final bool pauseInBackground;

  /// The words the player shows; in English by default.
  final SsStrings strings;

  /// Whether the error view also shows the address of the stream. On by
  /// default, as before; an app that does not want it on the screen turns
  /// it off, and gives [strings] whose errors do not carry it either.
  final bool showStreamUrl;

  /// Buttons of the app in the top bar, before the player's own (audio,
  /// subtitles, fullscreen).
  final List<Widget> topBarActions;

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
  /// knows the file's tracks; a track or file no longer there leaves the
  /// file's default. A host choice is selected as if tapped.
  final SsSubtitleChoice? initialSubtitle;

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
  /// [onBack], [topBarActions], [isFullscreen], [onFullscreenToggle] and
  /// [showStreamUrl] are then the app's own business.
  final SsPlayerControlsBuilder? controlsBuilder;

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
    this.strings = const SsStrings(),
    this.showStreamUrl = true,
    this.topBarActions = const [],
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

bool _isLocalStream(String url) {
  final host = Uri.tryParse(url)?.host;
  return host == '127.0.0.1' || host == 'localhost' || host == '::1';
}

class _SsVideoPlayerState extends State<SsVideoPlayer>
    with WidgetsBindingObserver {
  Player? _player;
  VideoController? _videoController;
  SsPlayerWatch? _watch;
  SsPlayerUnstick? _unstick;
  SsSubtitleHostController? _subtitleHost;
  StreamSubscription<Tracks>? _tracks;
  SsSubtitlePutBack? _putBack;

  /// The subtitle tracks from a file, as told to the host.
  Map<String, String> _subtitleFiles = const {};

  /// What the controls read and ask, over each player this widget opens.
  late final SsPlayerControlsController _controls = SsPlayerControlsController(_controlsConfig());

  /// The film's picture, for the margin of its subtitles.
  final _video = GlobalKey<VideoState>();
  bool _noVideoFrames = false;

  /// Takes away an error of the current [_player] that the video got over
  /// (app BUG-279).
  SsPlayerRecovery _recovery = SsPlayerRecovery();
  Timer? _formatRetryTimer;

  /// Tells the app where the current [_player] is; null without
  /// [SsVideoPlayer.onPosition].
  SsPositionReporter? _positions;

  /// Where the current [_player] is, without the zeros of a stream opened
  /// again (app BUG-835, BUG-836).
  SsPlayerTimeline? _timeline;

  /// What a stream opened again keeps of the player before it.
  final _reopenKeeps = SsReopenMemory<({AudioTrack audio, SubtitleTrack subtitle, bool play})>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controls.bottomInset.addListener(_moveSubtitles);
    _probeAndPlay();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android may have taken the surface away: media_kit makes another and
    // seeks to where the film is, which can queue as any seek.
    if (state == AppLifecycleState.resumed) _unstick?.arm();
    if (state != AppLifecycleState.paused) return;
    if (widget.pauseInBackground) _player?.pause();
    // In the background the app may be killed without another word.
    _positions?.flush();
  }

  /// Shows [message] and tells the app.
  void _fail(String message) {
    setState(() => _controls.failed(message));
    widget.onError?.call(message);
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
    setState(_controls.opening);

    // Local files: skip HTTP probe — media_kit handles file:// natively.
    if (widget.streamUrl.startsWith('file://')) {
      if (mounted) _startPlayer(widget.streamUrl);
      return;
    }

    try {
      final uri = Uri.parse(widget.streamUrl);
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 5);
      final request = await client.openUrl('HEAD', uri);
      final response = await request.close();
      final statusCode = response.statusCode;
      client.close();

      if (!mounted) return;

      if (statusCode >= 200 && statusCode < 400) {
        _startPlayer(widget.streamUrl);
      } else {
        _fail(widget.strings.serverError(statusCode));
      }
    } catch (e) {
      if (!mounted) return;
      _fail(widget.strings.cannotReach(e));
    }
  }

  void _startPlayer(String url) {
    _disposePlayer();
    _noVideoFrames = false;
    _recovery = SsPlayerRecovery();

    final diagnostics = widget.diagnostics;
    _player = diagnostics == null
        ? Player()
        : Player(configuration: diagnostics.playerConfiguration);
    _videoController = diagnostics == null
        ? VideoController(_player!)
        : VideoController(_player!, configuration: diagnostics.videoConfiguration);
    _watch = diagnostics == null
        ? null
        : SsPlayerWatch(diagnostics, _player!, _videoController!);
    final timeline = _timeline = SsPlayerTimeline(
      startAt: widget.initialPosition,
    );
    // Turned off by the host as «None», not as the person's choice (app DEC-1015).
    _subtitleHost = ssNewSubtitleHost(
      _PlayerSubtitlePort(_player!, timeline),
      onTurnedOff: () => widget.onExtraSubtitleCleared?.call(),
      onHost: widget.onSubtitleHost,
    );
    _controls.attach(_player!, timeline, _subtitleHost!);
    // Only a loaded file's tracks: opening the stream again lists none for
    // a moment (app BUG-828).
    final putBack = _putBack = SsSubtitlePutBack(
      wanted: () => widget.initialSubtitle,
      restorable: _restorable,
      apply: (choice) => unawaited(_applySubtitle(choice)),
    );
    _subtitleFiles = const {};
    final opened = _player!;
    unawaited(ssWatchTracksInUse(opened, (inUse) => _heardTracksInUse(opened, inUse)));
    _tracks = _player!.stream.tracks.listen((tracks) {
      final subtitles = ssSubtitleTracksToTell(tracks, files: _subtitleFiles);
      if (subtitles == null) return;
      widget.onSubtitleTracks?.call(subtitles);
      widget.onAudioTracks?.call(ssAudioTrackInfos(tracks.audio));
      putBack.loaded();
    });
    final watch = _watch;
    _unstick = _unstickFor(url, _player!, _videoController!, watch, timeline);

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
    _player!.stream.position.listen(timeline.heardPosition);
    _player!.stream.duration.listen(timeline.heardDuration);
    timeline.positions.listen((p) {
      positions?.update(position: p);
      // The video moved on after an error: the error was not the end of
      // it, such as a hardware decoder that did not open (app BUG-279).
      if (_recovery.moved(p) && mounted && _controls.error.value != null) {
        setState(_controls.recovered);
      }
    });
    timeline.durations.listen((d) => positions?.update(duration: d));
    _player!.stream.completed.listen((completed) {
      if (completed && mounted) widget.onCompleted?.call();
    });

    _player!.stream.error.listen((err) {
      watch?.error(err);
      if (!mounted) return;
      // "Failed to recognize file format" means the torrent hasn't buffered
      // enough data yet. Retry silently after 4 seconds.
      if (ssIsFormatNotReady(err)) {
        _formatRetryTimer?.cancel();
        _formatRetryTimer = Timer(const Duration(seconds: 4), () {
          if (mounted) _startPlayer(url);
        });
        return;
      }
      _recovery.failed();
      _fail(widget.strings.playerError(err));
    });
    _player!.stream.width.listen((w) {
      if (w != null && w > 0 && _noVideoFrames && mounted) {
        setState(() => _noVideoFrames = false);
      }
    });
    // iOS simulator: detect missing video frames after 4s.
    if (Platform.isIOS) {
      Future.delayed(const Duration(seconds: 4), () {
        if (!mounted || _player == null) return;
        final w = _player!.state.width;
        if (w == null || w == 0) {
          setState(() => _noVideoFrames = true);
        }
      });
    }

    unawaited(_open(_player!, url, watch));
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
    if (after == null || !_isLocalStream(url)) return null;
    bool isMine() => mounted && identical(player, _player);
    return ssUnstickOf(
      player,
      video,
      after: after,
      onStuck: (target) {
        if (!isMine()) return;
        // Where it was asked or, for none, where the player is or goes.
        final to = target ?? timeline.position;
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

  /// Disposes the current player, through its [SsPlayerWatch] if any.
  void _disposePlayer() {
    _controls.detach();
    _unstick?.close();
    _unstick = null;
    unawaited(_tracks?.cancel());
    _tracks = null;
    _putBack = null;
    _subtitleHost?.dispose();
    _subtitleHost = null;
    _timeline?.dispose();
    _timeline = null;
    final player = _player;
    final watch = _watch;
    _watch = null;
    if (player == null) return;
    unawaited(watch == null ? player.dispose() : watch.dispose(player));
  }

  Future<void> _open(Player player, String url, SsPlayerWatch? watch) async {
    final platform = player.platform;
    if (platform is NativePlayer && _isLocalStream(url)) {
      // Read when the stream opens, so it has to be set before open().
      try {
        await platform.setProperty(
          'network-timeout',
          _localNetworkTimeoutSeconds,
        );
      } on AssertionError {
        // The player was disposed meanwhile: the check below stops here.
      }
    }
    if (!mounted || !identical(player, _player)) return;
    final start = widget.initialPosition;
    await player.open(Media(url, start: start > Duration.zero ? start : null));
    watch?.opened();
    if (mounted && identical(player, _player)) _unstick?.watch();
  }

  /// Opens the stream again at [target], keeping the chosen tracks.
  ///
  /// A seek queues behind a read that is waiting for data: with no network
  /// timeout (see [_localNetworkTimeoutSeconds]) it would run only once the
  /// awaited pieces arrive, maybe never. Opening again aborts that read, the
  /// server sees the connection close, and a new request asks for [target].
  Future<void> _reopenAt(Duration target) async {
    final player = _player;
    final timeline = _timeline;
    if (player == null || timeline == null || !mounted) return;
    // During another reopen the player is stopped: what that one took.
    final (:audio, :subtitle, :play) = _reopenKeeps.take((
      audio: player.state.track.audio,
      subtitle: player.state.track.subtitle,
      play: player.state.playing,
    ), reopening: timeline.isReopening);
    // open() stops the player first: its zeros are not a point it was at.
    final reopen = timeline.reopen(target);
    _unstick?.reopened();
    try {
      await player.open(Media(widget.streamUrl, start: target), play: play);
    } on AssertionError {
      return; // disposed meanwhile
    } finally {
      timeline.opened(reopen);
    }
    if (!mounted || !identical(player, _player)) return;
    await _restoreTracks(player, audio, subtitle);
  }

  /// How long a player waits for the file's tracks before keeping its
  /// default ones.
  static const _tracksTimeout = Duration(seconds: 15);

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

  /// A subtitle chosen in the menu: on screen, then told to the host.
  Future<void> _chooseSubtitle(SsSubtitleChoice choice) async {
    _putBack?.chosen();
    await _applySubtitle(choice);
    widget.onSubtitleChosen?.call(choice);
  }

  Future<void> _applySubtitle(SsSubtitleChoice choice) async {
    final player = _player;
    final host = _subtitleHost;
    if (player == null || host == null) return;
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
        await player.setSubtitleTrack(SubtitleTrack.no());
      case SsSubtitleEmbedded(:final id):
        final track = player.state.tracks.subtitle.where((t) => t.id == id).firstOrNull;
        if (track != null) await player.setSubtitleTrack(track);
      case SsSubtitleFile(:final fileIndex):
        final urlOf = widget.streamUrlBuilder;
        final file = widget.torrentFiles.where((f) => f.index == fileIndex).firstOrNull;
        if (urlOf == null || file == null) return;
        // Prioritize download of the subtitle file
        widget.onFileSelectRequested?.call(fileIndex);
        await player.setSubtitleTrack(SubtitleTrack.uri(urlOf(fileIndex), title: file.name));
      case SsSubtitleExtra():
        break;
    }
  }

  Future<void> _restoreTracks(
    Player player,
    AudioTrack audio,
    SubtitleTrack subtitle,
  ) async {
    final keepAudio = audio.id != 'auto';
    final keepSubtitle = subtitle.id != 'auto';
    if (!keepAudio && !keepSubtitle) return;
    if (keepSubtitle && (subtitle.id == 'no' || subtitle.uri)) {
      await player.setSubtitleTrack(subtitle);
    }
    final embeddedSubtitle = keepSubtitle && subtitle.id != 'no' && !subtitle.uri;
    if (!keepAudio && !embeddedSubtitle) return;
    try {
      // The reopened file lists its tracks again once it is loaded.
      final tracks = await player.stream.tracks
          .firstWhere(
            (t) =>
                (!keepAudio || t.audio.any((a) => a.id == audio.id)) &&
                (!embeddedSubtitle ||
                    t.subtitle.any((s) => s.id == subtitle.id)),
          )
          .timeout(_tracksTimeout);
      if (!mounted || !identical(player, _player)) return;
      if (keepAudio) {
        await player.setAudioTrack(
          tracks.audio.firstWhere((a) => a.id == audio.id),
        );
      }
      if (embeddedSubtitle) {
        await player.setSubtitleTrack(
          tracks.subtitle.firstWhere((s) => s.id == subtitle.id),
        );
      }
    } on TimeoutException {
      // The file did not load in time: its default tracks stay.
    } on StateError {
      // The player was disposed while waiting.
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
        onPlayPause: widget.onPlayPause,
        onSubtitleChosen: (choice) => unawaited(_chooseSubtitle(choice)),
      );

  Widget _buildControls(VideoState state) => SsPlayerOverlay(
        controls: _controls,
        isFullscreen: widget.isFullscreen,
        onFullscreenToggle: widget.onFullscreenToggle,
        title: widget.title,
        onBack: widget.onBack,
        strings: widget.strings,
        topBarActions: widget.topBarActions,
        subtitleHost: _subtitleHost,
        appWait: widget.appWait,
      );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _formatRetryTimer?.cancel();
    // The point reached, before the player that knows it goes.
    _positions?.flush();
    _disposePlayer();
    _controls.dispose();
    super.dispose();
  }

  /// Where the film's own subtitles stand, above what covers the bottom.
  EdgeInsets get _subtitlePadding => EdgeInsets.fromLTRB(
        SsSubtitleLine.sideMargin,
        0,
        SsSubtitleLine.sideMargin,
        SsSubtitleLine.bottomMargin + _controls.bottomInset.value,
      );

  // After the frame: media_kit builds its subtitles again for it. A picture
  // that comes later takes the margin from its configuration.
  void _moveSubtitles() => WidgetsBinding.instance
    ..addPostFrameCallback((_) => _video.currentState?.setSubtitleViewPadding(_subtitlePadding))
    ..ensureVisualUpdate();

  Widget? _picture(VideoControlsBuilder? controls) => _videoController == null
      ? null
      : Video(
          key: _video,
          controller: _videoController!,
          controls: controls,
          // A host choice draws its own line: the player's subtitles stay hidden.
          subtitleViewConfiguration: SubtitleViewConfiguration(
            visible: widget.selectedExtraSubtitleId == null,
            padding: _subtitlePadding,
          ),
        );

  @override
  Widget build(BuildContext context) {
    final builder = widget.controlsBuilder;
    if (builder == null) return _picture(_buildControls) ?? _withoutFilm(context);
    return SsPlayerFrame(
      video: _picture(NoVideoControls),
      controls: _controls,
      host: _subtitleHost,
      builder: builder,
    );
  }

  /// Before there is a film: the player asks for it, or could not have it.
  Widget _withoutFilm(BuildContext context) {
    final theme = SsTheme.of(context);
    final error = _controls.error.value;
    return ColoredBox(
      color: theme.background,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (error != null) ...[
                Text(
                  error,
                  style: theme.bodyStyle.copyWith(color: theme.error),
                  textAlign: TextAlign.center,
                ),
                if (widget.showStreamUrl) ...[
                  const SizedBox(height: 8),
                  Text(
                    widget.streamUrl,
                    style: theme.monoStyle.copyWith(fontSize: 10),
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ] else if (_noVideoFrames)
                Text(
                  widget.strings.noVideoFrames,
                  style: theme.captionStyle,
                  textAlign: TextAlign.center,
                )
              else
                Text(widget.strings.connecting, style: theme.captionStyle),
            ],
          ),
        ),
      ),
    );
  }
}

/// [SsSubtitlePort] over a media_kit [Player].
class _PlayerSubtitlePort implements SsSubtitlePort {
  _PlayerSubtitlePort(this._player, this._timeline);

  final Player _player;
  final SsPlayerTimeline _timeline;

  /// Not the zeros of a stream opened again (app BUG-835).
  @override
  Stream<Duration> get position => _timeline.positions;

  @override
  bool get playing => _player.state.playing;

  @override
  Stream<bool> get playingChanges => _player.stream.playing;

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Stream<List<String>> get subtitleLines => _player.stream.subtitle;

  @override
  List<SsSubtitleTrackInfo> get tracks => ssSubtitleTrackInfos(_player.state.tracks.subtitle);

  @override
  Future<void> selectTrack(String id) async {
    final track = _player.state.tracks.subtitle.where((t) => t.id == id).firstOrNull;
    if (track != null) await _player.setSubtitleTrack(track);
  }

  @override
  Future<void> selectUri(String uri, {String? title}) => _player.setSubtitleTrack(SubtitleTrack.uri(uri, title: title));

  @override
  Future<void> selectNone() => _player.setSubtitleTrack(SubtitleTrack.no());
}
