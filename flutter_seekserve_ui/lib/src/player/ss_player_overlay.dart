import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_seekserve/seekserve.dart';
import 'package:media_kit/media_kit.dart';

import '../atoms/ss_icon_button.dart';
import '../atoms/ss_slider.dart';
import '../theme/ss_theme.dart';
import '../utils/format.dart';
import 'ss_extra_subtitles.dart';
import 'ss_hold_overlay.dart';
import 'ss_app_wait.dart';
import 'ss_buffering_overlay.dart';
import 'ss_player_status_bar.dart';
import 'ss_player_timeline.dart';
import 'ss_strings.dart';
import 'ss_subtitle_choice.dart';
import 'ss_track_selector.dart';

/// Full-screen overlay rendered via Video's `controls` parameter.
///
/// Tap anywhere to show/hide. Auto-hides after 4 seconds of inactivity.
class SsPlayerOverlay extends StatefulWidget {
  final Player player;

  /// Where [player] is, for the seek bar and the ±10 s buttons.
  final SsPlayerTimeline timeline;
  final TorrentStatus? torrentStatus;
  final String error;
  final bool isFullscreen;
  final VoidCallback? onFullscreenToggle;
  final List<FileInfo> torrentFiles;
  final String Function(int fileIndex)? streamUrlBuilder;
  final void Function(int fileIndex)? onFileSelectRequested;
  final Set<int> pendingSubtitleFiles;
  final void Function(Duration position)? onSeek;
  final void Function({required bool isPlaying})? onPlayPause;
  final String? title;
  final VoidCallback? onBack;

  /// Opens the stream again at a position: used for seeks while playback
  /// waits for data, which a plain seek could not interrupt.
  final Future<void> Function(Duration target)? onReopenAt;

  final SsStrings strings;
  final List<Widget> topBarActions;
  final List<SsExtraSubtitle> extraSubtitles;
  final String? selectedExtraSubtitleId;
  final SsSubtitleHostController? subtitleHost;
  final ValueListenable<SsHold?>? appWait;

  /// Puts on screen a subtitle chosen in the menu and tells the host.
  final Future<void> Function(SsSubtitleChoice choice) onSubtitleChosen;

  const SsPlayerOverlay({
    super.key,
    required this.player,
    required this.timeline,
    this.torrentStatus,
    this.error = '',
    this.isFullscreen = false,
    this.onFullscreenToggle,
    this.torrentFiles = const [],
    this.streamUrlBuilder,
    this.onFileSelectRequested,
    this.pendingSubtitleFiles = const {},
    this.onSeek,
    this.onPlayPause,
    this.title,
    this.onBack,
    this.onReopenAt,
    this.strings = const SsStrings(),
    this.topBarActions = const [],
    this.extraSubtitles = const [],
    this.selectedExtraSubtitleId,
    this.subtitleHost,
    this.appWait,
    required this.onSubtitleChosen,
  });

  @override
  State<SsPlayerOverlay> createState() => _SsPlayerOverlayState();
}

class _SsPlayerOverlayState extends State<SsPlayerOverlay> {
  bool _visible = true;
  Timer? _hideTimer;

  /// Where the seek bar points while it is dragged, and briefly after the
  /// release until the player reports the new position.
  Duration? _scrubTarget;
  Timer? _scrubTimer;

  static const _arrowBack = IconData(0xe092, fontFamily: 'MaterialIcons');
  static const _fullscreen = IconData(0xe2cb, fontFamily: 'MaterialIcons');
  static const _fullscreenExit = IconData(0xe2cc, fontFamily: 'MaterialIcons');
  static const _playArrow = IconData(0xe4cb, fontFamily: 'MaterialIcons');
  static const _pause = IconData(0xe47c, fontFamily: 'MaterialIcons');
  static const _replay10 = IconData(0xe524, fontFamily: 'MaterialIcons');
  static const _forward10 = IconData(0xe2c5, fontFamily: 'MaterialIcons');

  /// What the ±10 s buttons jump.
  static const _skipStep = Duration(seconds: 10);
  static const _audiotrack = IconData(0xe0b6, fontFamily: 'MaterialIcons');
  static const _subtitles = IconData(0xe619, fontFamily: 'MaterialIcons');

  /// Whether the video plays, for the waiting buttons.
  late final ValueNotifier<bool> _playing = ValueNotifier(widget.player.state.playing);
  late final StreamSubscription<bool> _playingChanges =
      widget.player.stream.playing.listen((playing) => _playing.value = playing);

  @override
  void initState() {
    super.initState();
    _playingChanges;
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _scrubTimer?.cancel();
    unawaited(_playingChanges.cancel());
    _playing.dispose();
    super.dispose();
  }

  void _seekTo(Duration target) {
    final reopen = widget.onReopenAt;
    // A stream being opened again is not buffering for media_kit, but a
    // seek would queue behind it.
    final waits = widget.player.state.buffering || widget.timeline.isReopening;
    if (reopen != null && waits) {
      unawaited(reopen(target));
    } else {
      widget.player.seek(target);
    }
    widget.onSeek?.call(target);
    _onInteraction();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  void _toggle() {
    setState(() {
      _visible = !_visible;
      if (_visible) _scheduleHide();
    });
  }

  void _onInteraction() => _scheduleHide();

  List<FileInfo> get _subtitleFiles =>
      widget.torrentFiles.where((f) => f.isSubtitle).toList();

  bool get _hasExternalSubtitles =>
      _subtitleFiles.isNotEmpty && widget.streamUrlBuilder != null;

  Future<void> _showAudioTrackSelector() async {
    final tracks = widget.player.state.tracks.audio;
    final current = widget.player.state.track.audio;

    final options = tracks
        .where((t) => t.id != 'auto')
        .map((t) => SsTrackOption(
              id: t.id,
              label: ssAudioTrackLabel(
                widget.strings,
                id: t.id,
                title: t.title,
                language: t.language,
              ),
              subtitle: t.language,
            ))
        .toList();

    if (options.isEmpty) return;

    final selected = await SsTrackSelector.show(
      context,
      title: widget.strings.audio,
      options: options,
      selectedId: current.id,
    );

    if (selected != null && mounted) {
      final track = tracks.firstWhere((t) => t.id == selected);
      widget.player.setAudioTrack(track);
    }
    _onInteraction();
  }

  Future<void> _showSubtitleSelector() async {
    final embeddedTracks = widget.player.state.tracks.subtitle
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    final current = widget.player.state.track.subtitle;
    final options = ssSubtitleMenuOptions(
      strings: widget.strings,
      embedded: ssSubtitleTrackInfos(embeddedTracks),
      externalFiles: _subtitleFiles,
      extras: widget.extraSubtitles,
      pending: widget.pendingSubtitleFiles,
    );

    // Determine current selection ID. External tracks have no stable
    // "current" ID from media_kit, so they are not highlighted.
    String? selectedId;
    final extra = widget.selectedExtraSubtitleId;
    if (extra != null) {
      selectedId = 'extra:$extra';
    } else if (current.id == 'no' || current.id == 'auto') {
      selectedId = 'off';
    } else if (embeddedTracks.any((t) => t.id == current.id)) {
      selectedId = 'embedded:${current.id}';
    }

    final selected = await SsTrackSelector.show(
      context,
      title: widget.strings.subtitles,
      options: options,
      selectedId: selectedId,
    );

    if (selected == null || !mounted) return;

    final choice = ssSubtitleChoiceOfMenuId(selected, ssSubtitleTrackInfos(embeddedTracks));
    if (choice != null) unawaited(widget.onSubtitleChosen(choice));
    _onInteraction();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Background tap area — catches taps not handled by controls
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
        ),
        // Buffering indicator for a film that wants to go, unless the app
        // says the wait itself (app DEC-1016, DEC-1023).
        SsLoadingCircle(
          buffering: widget.player.stream.buffering,
          bufferingNow: widget.player.state.buffering,
          playing: _playing,
          appWait: widget.appWait,
          circle: _circle(),
        ),
        // The host's subtitle line, under the controls.
        if (widget.subtitleHost != null)
          IgnorePointer(child: SsSubtitleLine(text: widget.subtitleHost!.line)),
        // The host's hold: the message and the bar while the video waits.
        if (widget.subtitleHost != null)
          SsHoldOverlay.host(widget.subtitleHost!, strings: widget.strings),
        // The app's own wait: the video that loads, Tor away (app DEC-1016).
        if (widget.appWait != null)
          SsAppWaitOverlay(
            wait: widget.appWait!,
            playing: _playing,
            onPlayOrPause: _playOrPause,
            strings: widget.strings,
            host: widget.subtitleHost,
          ),
        // Controls overlay (shown/hidden with fade)
        IgnorePointer(
          ignoring: !_visible,
          child: AnimatedOpacity(
            opacity: _visible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 250),
            child: _buildControlsPanel(),
          ),
        ),
      ],
    );
  }

  // ▶/⏸ of the controls. During a hold of the host, or a wait of the app, it
  // is the waiting button with its ring (app DEC-988, DEC-1012, DEC-1016): a
  // real pause or back to waiting, never the video let go; in the [center]
  // it gives way to the panel's own.
  Widget _playButton(double size, {bool center = false}) => ValueListenableBuilder<bool>(
        valueListenable: _playing,
        builder: (ctx, playing, _) => SsWaitPlayButton(
          plain: SsIconButton(
            icon: playing ? _pause : _playArrow,
            size: size,
            color: const Color(0xFFFFFFFF),
            onPressed: _playOrPause,
          ),
          size: size,
          center: center,
          playing: _playing,
          onPlayOrPause: _playOrPause,
          strings: widget.strings,
          host: widget.subtitleHost,
          wait: widget.appWait,
          onTap: _onInteraction,
        ),
      );

  void _playOrPause() {
    final playing = _playing.value;
    widget.player.playOrPause();
    widget.onPlayPause?.call(isPlaying: !playing);
    _onInteraction();
  }

  // The player's own circle while it loads, with its words.
  Widget _circle() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SsSpinner(),
            const SizedBox(height: 8),
            Text(
              widget.strings.buffering,
              style: const TextStyle(fontSize: 13, color: Color(0xCCFFFFFF)),
            ),
          ],
        ),
      );

  Widget _buildControlsPanel() {
    final theme = SsTheme.of(context);

    return Column(
      children: [
        // -- Top gradient: track selectors + fullscreen --
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xCC000000), Color(0x00000000)],
            ),
          ),
          padding: EdgeInsets.only(
            top: widget.isFullscreen ? 16.0 : 4.0,
            left: 4,
            right: 4,
          ),
          child: StreamBuilder<Tracks>(
            stream: widget.player.stream.tracks,
            // The controls are built again when a host choice changes the
            // subtitle configuration: start from the tracks the player knows,
            // or the buttons go until the video lists them again (app BUG-785).
            initialData: widget.player.state.tracks,
            builder: (ctx, tracksSnap) {
              final tracks = tracksSnap.data;
              final hasMultipleAudio =
                  (tracks?.audio.where((t) => t.id != 'auto').length ?? 0) > 1;
              final showAudio = hasMultipleAudio;
              final showSubs = ssHasSubtitleChoices(
                tracks?.subtitle ?? const [],
                hasExternalFiles: _hasExternalSubtitles,
                extras: widget.extraSubtitles,
              );

              return Row(
                children: [
                  if (widget.onBack != null)
                    SsIconButton(
                      icon: _arrowBack,
                      color: const Color(0xFFFFFFFF),
                      onPressed: () {
                        widget.onBack?.call();
                        _onInteraction();
                      },
                    ),
                  if (widget.title != null)
                    Expanded(
                      child: Text(
                        widget.title!,
                        style: const TextStyle(
                          color: Color(0xFFFFFFFF),
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    )
                  else
                    const Spacer(),
                  ...widget.topBarActions,
                  if (showAudio)
                    SsIconButton(
                      icon: _audiotrack,
                      color: const Color(0xFFFFFFFF),
                      onPressed: () {
                        _showAudioTrackSelector();
                        _onInteraction();
                      },
                    ),
                  if (showSubs)
                    SsIconButton(
                      icon: _subtitles,
                      color: const Color(0xFFFFFFFF),
                      onPressed: () {
                        _showSubtitleSelector();
                        _onInteraction();
                      },
                    ),
                  SsIconButton(
                    icon: widget.isFullscreen ? _fullscreenExit : _fullscreen,
                    color: const Color(0xFFFFFFFF),
                    onPressed: () {
                      widget.onFullscreenToggle?.call();
                      _onInteraction();
                    },
                  ),
                ],
              );
            },
          ),
        ),

        // -- Center: play/pause --
        const Spacer(),
        _playButton(52, center: true),
        const Spacer(),

        // -- Bottom gradient: seek + transport + status --
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [Color(0xCC000000), Color(0x00000000)],
            ),
          ),
          padding: EdgeInsets.only(
            bottom: widget.isFullscreen ? 16.0 : 0.0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Seek bar
              _buildSeekBar(theme),
              // Transport buttons
              _buildTransportRow(),
              // Error
              if (widget.error.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  color: theme.error.withValues(alpha: 0.15),
                  child: Text(
                    widget.error,
                    style: theme.captionStyle.copyWith(color: theme.error),
                  ),
                ),
              // Torrent status bar
              if (widget.torrentStatus != null)
                SsPlayerStatusBar(status: widget.torrentStatus!),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSeekBar(SsThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: StreamBuilder<Duration>(
        stream: widget.timeline.positions,
        initialData: widget.timeline.position,
        builder: (ctx, posSnap) {
          return StreamBuilder<Duration>(
            stream: widget.timeline.durations,
            initialData: widget.timeline.duration,
            builder: (ctx, durSnap) {
              final duration = durSnap.data ?? Duration.zero;
              final position = _scrubTarget ?? posSnap.data ?? Duration.zero;
              final maxMs = duration.inMilliseconds.toDouble();
              // At the start while the length is not known, even for a
              // film resumed further on.
              final posMs = maxMs > 0
                  ? position.inMilliseconds.toDouble().clamp(0.0, maxMs)
                  : 0.0;

              return Row(
                children: [
                  Text(
                    formatDuration(position),
                    style: const TextStyle(
                      color: Color(0xCCFFFFFF),
                      fontSize: 12,
                    ),
                  ),
                  Expanded(
                    child: SsSlider(
                      value: posMs,
                      max: maxMs > 0 ? maxMs : 1.0,
                      activeColor: theme.primary,
                      trackColor: const Color(0x40FFFFFF),
                      onChanged: (v) {
                        _scrubTimer?.cancel();
                        setState(
                          () => _scrubTarget =
                              Duration(milliseconds: v.toInt()),
                        );
                        _onInteraction();
                      },
                      // One seek where the drag ends: seeking on every drag
                      // update opened a stream request each time, and the
                      // server takes at most four at once.
                      onChangeEnd: (v) {
                        _seekTo(Duration(milliseconds: v.toInt()));
                        _scrubTimer = Timer(const Duration(seconds: 1), () {
                          if (mounted) setState(() => _scrubTarget = null);
                        });
                      },
                    ),
                  ),
                  Text(
                    formatDuration(duration),
                    style: const TextStyle(
                      color: Color(0xCCFFFFFF),
                      fontSize: 12,
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildTransportRow() {
    return StreamBuilder<bool>(
      stream: widget.player.stream.playing,
      initialData: widget.player.state.playing,
      builder: (ctx, snap) {
        // Counted from where the player is, or goes while it gets there
        // (app BUG-836): two taps are two.
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SsIconButton(
              icon: _replay10,
              color: const Color(0xFFFFFFFF),
              onPressed: () => _seekTo(widget.timeline.skip(-_skipStep)),
            ),
            _playButton(32),
            SsIconButton(
              icon: _forward10,
              color: const Color(0xFFFFFFFF),
              onPressed: () => _seekTo(widget.timeline.skip(_skipStep)),
            ),
          ],
        );
      },
    );
  }
}
