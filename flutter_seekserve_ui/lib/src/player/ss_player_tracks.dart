import 'dart:convert';

import 'package:media_kit/media_kit.dart';

/// The tracks a player uses now, as mpv says them: media_kit only knows
/// what was asked of it, `auto` until somebody chooses (app #576).
class SsTracksInUse {
  const SsTracksInUse({this.audio, this.subtitle, this.subtitleFiles = const {}});

  /// The id of the audio track heard; null for none.
  final String? audio;

  /// The id of the subtitle track shown; null for none.
  final String? subtitle;

  /// The subtitle tracks read from a file outside the video, by id, with
  /// the path or address of that file ([ssTrackFile]).
  final Map<String, String> subtitleFiles;
}

/// What mpv's `track-list`, a JSON text, says is in use; null when it is
/// not one.
SsTracksInUse? ssTracksInUseOf(String trackList) {
  final Object? list;
  try {
    list = jsonDecode(trackList);
  } on FormatException {
    return null;
  }
  if (list is! List) return null;
  final tracks = list.whereType<Map<String, Object?>>();
  String? used(String type) => tracks
      .where((t) => t['type'] == type && t['selected'] == true)
      .map(_idOf)
      .firstOrNull;
  return SsTracksInUse(
    audio: used('audio'),
    subtitle: used('sub'),
    subtitleFiles: {
      for (final t in tracks)
        if ((t['type'], _idOf(t), t['external-filename']) case ('sub', final String id, final String name))
          id: ssTrackFile(name),
    },
  );
}

String? _idOf(Map<String, Object?> track) => track['id']?.toString();

/// The file behind [name], a path or an address: a path for a file of the
/// phone, however it was given to mpv.
String ssTrackFile(String name) {
  if (!name.startsWith('file://')) return name;
  try {
    return Uri.parse(name).toFilePath();
  } on FormatException {
    return name;
  } on ArgumentError {
    return name;
  } on UnsupportedError {
    return name;
  }
}

/// Tells [heard] the tracks [player] uses, each time they change, until the
/// player goes. Nothing for a player that is not mpv.
Future<void> ssWatchTracksInUse(Player player, void Function(SsTracksInUse inUse) heard) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  try {
    // Never unobserved: media_kit observes it too, under the same number.
    await platform.observeProperty('track-list', (list) async {
      final inUse = ssTracksInUseOf(list);
      if (inUse != null) heard(inUse);
    });
  } on AssertionError {
    // The player was disposed meanwhile.
  }
}
