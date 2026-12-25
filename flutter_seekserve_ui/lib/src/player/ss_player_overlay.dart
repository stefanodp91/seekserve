import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../atoms/ss_icon_button.dart';
import 'ss_app_wait.dart';
import 'ss_buffering_overlay.dart';
import 'ss_extra_subtitles.dart';
import 'ss_hold_overlay.dart';
import 'ss_player_bottom_bar.dart';
import 'ss_player_controls.dart';
import 'ss_player_top_bar.dart';
import 'ss_strings.dart';

/// The player's own controls, rendered via Video's `controls` parameter.
///
/// Tap anywhere to show/hide. Auto-hides after 4 seconds of inactivity.
class SsPlayerOverlay extends StatefulWidget {
  final SsPlayerControls controls;
  final bool isFullscreen;
  final VoidCallback? onFullscreenToggle;
  final String? title;
  final VoidCallback? onBack;
  final SsStrings strings;
  final List<Widget> topBarActions;
  final SsSubtitleHostController? subtitleHost;
  final ValueListenable<SsHold?>? appWait;

  const SsPlayerOverlay({
    super.key,
    required this.controls,
    this.isFullscreen = false,
    this.onFullscreenToggle,
    this.title,
    this.onBack,
    this.strings = const SsStrings(),
    this.topBarActions = const [],
    this.subtitleHost,
    this.appWait,
  });

  @override
  State<SsPlayerOverlay> createState() => _SsPlayerOverlayState();
}

class _SsPlayerOverlayState extends State<SsPlayerOverlay> {
  bool _visible = true;
  Timer? _hideTimer;

  static const _playArrow = IconData(0xe4cb, fontFamily: 'MaterialIcons');
  static const _pause = IconData(0xe47c, fontFamily: 'MaterialIcons');

  SsPlayerControls get _controls => widget.controls;

  @override
  void initState() {
    super.initState();
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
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

  void _playOrPause() {
    _controls.playOrPause();
    _scheduleHide();
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.subtitleHost;
    final wait = widget.appWait;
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
        ValueListenableBuilder<bool>(
          valueListenable: _controls.buffering,
          builder: (context, buffering, circle) => SsLoadingCircle(
            // A new one at each change: it is told here, not by a stream.
            key: ValueKey(buffering),
            buffering: const Stream.empty(),
            bufferingNow: buffering,
            playing: _controls.playing,
            appWait: wait,
            circle: circle!,
          ),
          child: _circle(),
        ),
        // The host's subtitle line, under the controls.
        if (host != null) IgnorePointer(child: SsSubtitleLine(text: host.line)),
        // The host's hold: the message and the bar while the video waits.
        if (host != null) SsHoldOverlay.host(host, strings: widget.strings),
        // The app's own wait: the video that loads, Tor away (app DEC-1016).
        if (wait != null)
          SsAppWaitOverlay(
            wait: wait,
            playing: _controls.playing,
            onPlayOrPause: _playOrPause,
            strings: widget.strings,
            host: host,
          ),
        // Controls overlay (shown/hidden with fade)
        IgnorePointer(
          ignoring: !_visible,
          child: AnimatedOpacity(
            opacity: _visible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 250),
            child: _panel(),
          ),
        ),
      ],
    );
  }

  Widget _panel() => Column(
        children: [
          SsPlayerTopBar(
            controls: _controls,
            strings: widget.strings,
            title: widget.title,
            onBack: widget.onBack,
            actions: widget.topBarActions,
            isFullscreen: widget.isFullscreen,
            onFullscreenToggle: widget.onFullscreenToggle,
            onInteraction: _scheduleHide,
          ),
          const Spacer(),
          _playButton(52, center: true),
          const Spacer(),
          SsPlayerBottomBar(
            controls: _controls,
            playButton: _playButton(32),
            isFullscreen: widget.isFullscreen,
            onInteraction: _scheduleHide,
          ),
        ],
      );

  // ▶/⏸ of the controls. During a hold of the host, or a wait of the app, it
  // is the waiting button with its ring (app DEC-988, DEC-1012, DEC-1016): a
  // real pause or back to waiting, never the video let go; in the [center]
  // it gives way to the panel's own.
  Widget _playButton(double size, {bool center = false}) => ValueListenableBuilder<bool>(
        valueListenable: _controls.playing,
        builder: (ctx, playing, _) => SsWaitPlayButton(
          plain: SsIconButton(
            icon: playing ? _pause : _playArrow,
            size: size,
            color: const Color(0xFFFFFFFF),
            onPressed: _playOrPause,
          ),
          size: size,
          center: center,
          playing: _controls.playing,
          onPlayOrPause: _playOrPause,
          strings: widget.strings,
          host: widget.subtitleHost,
          wait: widget.appWait,
          onTap: _scheduleHide,
        ),
      );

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
}
