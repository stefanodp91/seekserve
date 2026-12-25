import 'package:flutter/widgets.dart';

import '../atoms/ss_icon_button.dart';
import 'ss_player_controls.dart';
import 'ss_strings.dart';
import 'ss_track_selector.dart';

/// The top of the player's own controls: back, the title, the app's buttons,
/// the audio and the subtitles when there is something to choose, fullscreen.
class SsPlayerTopBar extends StatefulWidget {
  const SsPlayerTopBar({
    super.key,
    required this.controls,
    required this.strings,
    required this.onInteraction,
    this.title,
    this.onBack,
    this.actions = const [],
    this.isFullscreen = false,
    this.onFullscreenToggle,
  });

  final SsPlayerControls controls;
  final SsStrings strings;

  /// Called at each touch: the controls stay a while longer.
  final VoidCallback onInteraction;
  final String? title;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final bool isFullscreen;
  final VoidCallback? onFullscreenToggle;

  @override
  State<SsPlayerTopBar> createState() => _SsPlayerTopBarState();
}

class _SsPlayerTopBarState extends State<SsPlayerTopBar> {
  static const _arrowBack = IconData(0xe092, fontFamily: 'MaterialIcons');
  static const _fullscreen = IconData(0xe2cb, fontFamily: 'MaterialIcons');
  static const _fullscreenExit = IconData(0xe2cc, fontFamily: 'MaterialIcons');
  static const _audiotrack = IconData(0xe0b6, fontFamily: 'MaterialIcons');
  static const _subtitles = IconData(0xe619, fontFamily: 'MaterialIcons');

  SsPlayerControls get _controls => widget.controls;

  Future<void> _choose(String title, SsTrackMenu menu, void Function(String id) select) async {
    if (menu.options.isEmpty) return;
    final chosen = await SsTrackSelector.show(
      context,
      title: title,
      options: menu.options,
      selectedId: menu.selectedId,
    );
    if (!mounted) return;
    if (chosen != null) select(chosen);
    widget.onInteraction();
  }

  Widget _button(IconData icon, VoidCallback onPressed) => SsIconButton(
        icon: icon,
        color: const Color(0xFFFFFFFF),
        onPressed: () {
          onPressed();
          widget.onInteraction();
        },
      );

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final onBack = widget.onBack;
    return Container(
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
      child: ListenableBuilder(
        listenable: Listenable.merge([_controls.audio, _controls.subtitles]),
        builder: (context, _) => Row(
          children: [
            if (onBack != null) _button(_arrowBack, onBack),
            if (title != null)
              Expanded(
                child: Text(
                  title,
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
            ...widget.actions,
            if (_controls.audio.value.hasChoices)
              _button(
                _audiotrack,
                () => _choose(widget.strings.audio, _controls.audio.value, _controls.selectAudio),
              ),
            if (_controls.subtitles.value.hasChoices)
              _button(
                _subtitles,
                () => _choose(widget.strings.subtitles, _controls.subtitles.value, _controls.selectSubtitle),
              ),
            _button(
              widget.isFullscreen ? _fullscreenExit : _fullscreen,
              () => widget.onFullscreenToggle?.call(),
            ),
          ],
        ),
      ),
    );
  }
}
