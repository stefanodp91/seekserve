import 'dart:async';

import 'package:flutter/widgets.dart';

import '../atoms/ss_icon_button.dart';
import '../atoms/ss_slider.dart';
import '../theme/ss_theme.dart';
import '../utils/format.dart';
import 'ss_player_controls.dart';
import 'ss_player_status_bar.dart';

/// The bottom of the player's own controls: the seek bar, −10, ▶/⏸, +10, the
/// error and the engine's line.
class SsPlayerBottomBar extends StatelessWidget {
  const SsPlayerBottomBar({
    super.key,
    required this.controls,
    required this.playButton,
    required this.onInteraction,
    this.isFullscreen = false,
  });

  final SsPlayerControls controls;
  final Widget playButton;

  /// Called at each touch: the controls stay a while longer.
  final VoidCallback onInteraction;
  final bool isFullscreen;

  static const _replay10 = IconData(0xe524, fontFamily: 'MaterialIcons');
  static const _forward10 = IconData(0xe2c5, fontFamily: 'MaterialIcons');

  /// What the ±10 s buttons jump.
  static const _skipStep = Duration(seconds: 10);

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Color(0xCC000000), Color(0x00000000)],
          ),
        ),
        padding: EdgeInsets.only(bottom: isFullscreen ? 16.0 : 0.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SeekBar(controls: controls, onInteraction: onInteraction),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _skipButton(_replay10, -_skipStep),
                playButton,
                _skipButton(_forward10, _skipStep),
              ],
            ),
            ValueListenableBuilder<String?>(
              valueListenable: controls.error,
              builder: (context, error, _) => error == null ? const SizedBox.shrink() : _error(context, error),
            ),
            ValueListenableBuilder(
              valueListenable: controls.torrentStatus,
              builder: (context, status, _) =>
                  status == null ? const SizedBox.shrink() : SsPlayerStatusBar(status: status),
            ),
          ],
        ),
      );

  Widget _skipButton(IconData icon, Duration by) => SsIconButton(
        icon: icon,
        color: const Color(0xFFFFFFFF),
        onPressed: () {
          controls.skip(by);
          onInteraction();
        },
      );

  Widget _error(BuildContext context, String message) {
    final theme = SsTheme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      color: theme.error.withValues(alpha: 0.15),
      child: Text(message, style: theme.captionStyle.copyWith(color: theme.error)),
    );
  }
}

/// The seek bar with the point of the film and its length.
class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.controls, required this.onInteraction});

  final SsPlayerControls controls;
  final VoidCallback onInteraction;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  /// Where the bar points while it is dragged, and briefly after the release
  /// until the player reports the new position.
  Duration? _scrubTarget;
  Timer? _scrubTimer;

  static const _times = TextStyle(color: Color(0xCCFFFFFF), fontSize: 12);

  @override
  void dispose() {
    _scrubTimer?.cancel();
    super.dispose();
  }

  void _drag(double at) {
    _scrubTimer?.cancel();
    setState(() => _scrubTarget = Duration(milliseconds: at.toInt()));
    widget.onInteraction();
  }

  // One seek where the drag ends: seeking on every drag update opened a
  // stream request each time, and the server takes at most four at once.
  void _release(double at) {
    widget.controls.seekTo(Duration(milliseconds: at.toInt()));
    widget.onInteraction();
    _scrubTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _scrubTarget = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = SsTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ListenableBuilder(
        listenable: Listenable.merge([widget.controls.position, widget.controls.duration]),
        builder: (context, _) {
          final duration = widget.controls.duration.value ?? Duration.zero;
          final position = _scrubTarget ?? widget.controls.position.value;
          final max = duration.inMilliseconds.toDouble();
          return Row(
            children: [
              Text(formatDuration(position), style: _times),
              Expanded(
                child: SsSlider(
                  // At the start while the length is not known, even for a
                  // film resumed further on.
                  value: max > 0 ? position.inMilliseconds.toDouble().clamp(0.0, max) : 0.0,
                  max: max > 0 ? max : 1.0,
                  activeColor: theme.primary,
                  trackColor: const Color(0x40FFFFFF),
                  onChanged: _drag,
                  onChangeEnd: _release,
                ),
              ),
              Text(formatDuration(duration), style: _times),
            ],
          );
        },
      ),
    );
  }
}
