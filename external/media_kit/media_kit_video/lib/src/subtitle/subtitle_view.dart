/// This file is a part of media_kit (https://github.com/media-kit/media-kit).
///
/// Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
/// All rights reserved.
/// Use of this source code is governed by MIT license that can be found in the LICENSE file.
import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../video_controller/video_controller.dart';

/// Empty cues have no text layout or animation cost.
class SubtitleView extends StatelessWidget {
  final VideoController controller;
  final SubtitleViewConfiguration configuration;

  const SubtitleView({
    super.key,
    required this.controller,
    required this.configuration,
  });

  @override
  Widget build(BuildContext context) {
    final player = controller.player;
    return StreamBuilder<List<String>>(
      key: ObjectKey(controller),
      stream: player.stream.subtitle,
      initialData: player.state.subtitle,
      builder: (context, snapshot) {
        final content = (snapshot.data ?? const <String>[])
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .join('\n');
        if (content.isEmpty) return const SizedBox.shrink();
        return LayoutBuilder(builder: (_, constraints) {
          final scale = sqrt(
              (constraints.maxWidth * constraints.maxHeight / (1920 * 1080))
                  .clamp(0, 1));
          return Padding(
            padding: configuration.padding,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: SubtitleFit(
                child: Text(
                  content,
                  style: configuration.style.copyWith(inherit: false),
                  textAlign: configuration.textAlign,
                  textScaler:
                      configuration.textScaler ?? TextScaler.linear(scale),
                ),
              ),
            ),
          );
        });
      },
    );
  }
}

/// A cue as it is where there is room for it; where there is not, as with a
/// long one in large letters, all of it in the largest letters that fit, in
/// place of its last lines cut.
class SubtitleFit extends StatelessWidget {
  final Widget child;

  const SubtitleFit({super.key, required this.child});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, room) => FittedBox(
          fit: BoxFit.scaleDown,
          child: _Rewrapped(room: room.biggest, child: child),
        ),
      );
}

/// Breaks the lines of [child] as in the letters it will be drawn in: those
/// of the whole size, only drawn smaller, would leave the sides empty.
class _Rewrapped extends SingleChildRenderObjectWidget {
  final Size room;

  const _Rewrapped({required this.room, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderRewrapped(room);

  @override
  void updateRenderObject(BuildContext context, _RenderRewrapped renderObject) =>
      renderObject.room = room;
}

class _RenderRewrapped extends RenderProxyBox {
  _RenderRewrapped(this._room);

  /// Halvings of the scale: to a thousandth of the letters.
  static const int _steps = 10;

  Size _room;
  set room(Size value) {
    if (value == _room) return;
    _room = value;
    markNeedsLayout();
  }

  BoxConstraints _at(double scale) =>
      BoxConstraints(maxWidth: _room.width / scale);

  bool _fits(RenderBox cue, double scale) =>
      cue.getDryLayout(_at(scale)).height * scale <= _room.height;

  double _scaleOf(RenderBox cue) {
    if (_room.height <= 0 || _fits(cue, 1)) return 1;
    var fits = 0.0;
    var over = 1.0;
    for (var step = 0; step < _steps; step++) {
      final half = (fits + over) / 2;
      _fits(cue, half) ? fits = half : over = half;
    }
    return fits > 0 ? fits : over;
  }

  @override
  void performLayout() {
    final cue = child!;
    cue.layout(_at(_scaleOf(cue)), parentUsesSize: true);
    size = cue.size;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final cue = child!;
    return cue.getDryLayout(_at(_scaleOf(cue)));
  }
}

/// {@template subtitle_view_configuration}
/// SubtitleViewConfiguration
/// -------------------------
///
/// Configurable options for customizing the [SubtitleView] behaviour.
/// {@endtemplate}
class SubtitleViewConfiguration {
  /// Whether the subtitles should be visible or not.
  final bool visible;

  /// The text style to be used for the subtitles.
  final TextStyle style;

  /// The text alignment to be used for the subtitles.
  final TextAlign textAlign;

  /// The text scaler to be used for the subtitles.
  final TextScaler? textScaler;

  /// The padding to be used for the subtitles.
  final EdgeInsets padding;

  /// {@macro subtitle_view_configuration}
  const SubtitleViewConfiguration({
    this.visible = true,
    this.style = const TextStyle(
      height: 1.4,
      fontSize: 32.0,
      letterSpacing: 0.0,
      wordSpacing: 0.0,
      color: Color(0xffffffff),
      fontWeight: FontWeight.normal,
      backgroundColor: Color(0xaa000000),
    ),
    this.textAlign = TextAlign.center,
    this.textScaler,
    this.padding = const EdgeInsets.fromLTRB(
      16.0,
      0.0,
      16.0,
      24.0,
    ),
  });
}
