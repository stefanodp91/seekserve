import 'package:media_kit/media_kit.dart';

/// How a track inside the video is called, and what stands under it.
typedef SsTrackName = ({String label, String? note});

/// The words the player shows. An app gives its own, in its language;
/// without them the player says what it always said, in English.
///
/// The ones with a detail (an HTTP status, the text of an exception, the
/// player's own error, the id of a track) are builders, so the app chooses
/// whether to say the detail: the text of an exception and the player's own
/// error can carry the address of the stream.
class SsStrings {
  const SsStrings({
    this.connecting = 'Connecting...',
    this.buffering = 'Buffering...',
    this.audio = 'Audio',
    this.audioOff = 'Off',
    this.subtitles = 'Subtitles',
    this.subtitlesOff = 'Off',
    this.subtitlePending = 'Not available yet',
    this.noVideoFrames =
        'Video rendering not available on iOS Simulator.\n'
        'Audio and seek work — test on a real device.',
    this.serverErrorBuilder,
    this.holdRemainingBuilder,
    this.holdWaitingLabel = 'Waiting, tap to pause',
    this.holdPausedLabel = 'Paused, tap to wait again',
    this.holdStoppedLabel = 'Stopped, choose how to go on',
    this.cannotReachBuilder,
    this.playerErrorBuilder,
    this.trackBuilder,
    this.trackNameBuilder,
  });

  /// Before the stream answers.
  final String connecting;

  /// Under the spinner, while the player waits for data.
  final String buffering;

  /// The title of the audio track selector.
  final String audio;

  /// The entry of the audio track selector that turns the audio off.
  final String audioOff;

  /// The title of the subtitle selector.
  final String subtitles;

  /// The entry of the subtitle selector that turns them off.
  final String subtitlesOff;

  /// Under a subtitle file of the torrent not on the phone yet: shown
  /// dimmed, it cannot be chosen until it arrives (app BUG-278).
  final String subtitlePending;

  /// When the player gets no video frames.
  final String noVideoFrames;

  final String Function(int statusCode)? serverErrorBuilder;

  /// For the screen reader, on the player's button while the host holds the
  /// video and the video waits (app DEC-1012).
  final String holdWaitingLabel;

  /// For the screen reader, on the same button once the person paused.
  final String holdPausedLabel;

  /// The button's label for the screen reader while a stopped hold waits for
  /// the person's choice (app DEC-1015).
  final String holdStoppedLabel;

  /// The time left of a hold of the host, in the user's language.
  final String Function(Duration remaining)? holdRemainingBuilder;

  String holdRemaining(Duration remaining) =>
      holdRemainingBuilder?.call(remaining) ?? 'About ${remaining.inSeconds} seconds';
  final String Function(Object error)? cannotReachBuilder;
  final String Function(String message)? playerErrorBuilder;
  final String Function(String id)? trackBuilder;

  /// The name of an audio or subtitle track inside the video, from what the
  /// file says of it: only the app knows the languages' names in its own
  /// (app #614).
  final SsTrackName Function({required String id, String? title, String? language})? trackNameBuilder;

  /// The stream server answered with an error status.
  String serverError(int statusCode) =>
      serverErrorBuilder?.call(statusCode) ??
      'Stream server returned HTTP $statusCode';

  /// The stream server did not answer.
  String cannotReach(Object error) =>
      cannotReachBuilder?.call(error) ?? 'Cannot reach stream: $error';

  /// The player's own error, as it words it: in English, and sometimes with
  /// the address it could not open.
  String playerError(String message) =>
      playerErrorBuilder?.call(message) ?? message;

  /// The name of a track that has neither a title nor a language.
  String track(String id) => trackBuilder?.call(id) ?? 'Track $id';

  /// As the app says; without it, the track's title, its language, or
  /// [track], with the language under it.
  SsTrackName trackName({required String id, String? title, String? language}) =>
      trackNameBuilder?.call(id: id, title: title, language: language) ??
      (label: title ?? language ?? track(id), note: language);
}

/// True for the errors the player retries by itself: the torrent has not
/// buffered enough data yet for the format to be recognized.
bool ssIsFormatNotReady(String error) =>
    error.contains('recognize file format') ||
    error.contains('Invalid data found');

/// True for one decoder that does not open, or stops, while mpv goes on to
/// the next one, the hardware before the software: when a track opens and none
/// is left, mpv says «Failed to initialize a decoder» too (app #766, #770).
bool ssIsDecoderAttempt(String error) => _decoderAttempts.any(error.contains);

const _decoderAttempts = [
  'Could not open codec',
  'Could not set codec parameters',
  'Could not copy back hardware decoded frame',
];

const _noDecoder = 'Failed to initialize a decoder';

/// True for the errors of one track, the video or the audio. Without a
/// decoder the text does not say which of the two: [ssIsVideoLost] tells
/// from the log the one that matters (app #767). The others are of the
/// audio alone: a decoder of it, one piece, or a first try of its output
/// (app #768).
bool ssIsTrackError(String error) => _trackErrors.any(error.contains);

const _trackErrors = [
  _noDecoder,
  'Error decoding audio',
  'Could not set decoder parameters',
  'Cannot find codec',
  'Converting libavcodec frame',
  'Passthrough format unsupported',
];

/// True when mpv gives the audio up: its output or its filters do not open.
/// A film goes on mute; a file with no video has nothing left (app #768).
bool ssIsSoundLost(String error) => _soundLost.any(error.contains);

const _soundLost = [
  'Could not open/initialize audio device',
  'Audio filter initialized failed',
  'Error reinitializing audio',
];

/// True for a file beside the film, such as one of subtitles, that does not
/// open or has nothing of its kind in it (app #768).
bool ssIsOutsideFileError(String error) => _outsideFile.hasMatch(error);

final _outsideFile = RegExp('^(Can not open external file |No (sub|audio) streams in file )');

/// True when [error] says that [address] does not open. mpv says it with the
/// same words for the film and for a file beside it (app #768).
bool ssSaysNotOpened(String error, String address) =>
    error == 'Failed to open $address.' || error.startsWith("Cannot open file '${_pathOf(address)}': ");

/// True when [error] says that the server of [address] is not reached.
/// ffmpeg's words name the server alone: one that refuses with its port, one
/// without an address by its name (app #770). After a redirect it is another
/// server, which nothing here knows.
bool ssSaysNotReached(String error, String address) {
  final asked = Uri.tryParse(address);
  if (asked == null || asked.host.isEmpty) return false;
  final unknown = _unknownServer.firstMatch(error)?.group(1);
  if (unknown != null) return unknown.toLowerCase() == asked.host;
  final refused = Uri.tryParse(_refusedServer.firstMatch(error)?.group(1) ?? '');
  return refused != null && refused.host == asked.host && refused.port == asked.port;
}

final _refusedServer = RegExp(r'Connection to (tcp://\S+) failed: ');
final _unknownServer = RegExp(r'Failed to resolve hostname (\S+): ');

const _fileScheme = 'file://';

/// The path mpv makes of [address]: it takes `#` and `?` as part of the name.
String _pathOf(String address) {
  if (!address.startsWith(_fileScheme)) return address;
  final path = address.substring(_fileScheme.length);
  try {
    return Uri.decodeComponent(path);
  } on ArgumentError {
    return path; // A `%` that is only a `%`.
  } on FormatException {
    return path; // Bytes that are no text.
  }
}

/// True when the video is lost: no decoder opens for it, or its output does
/// not (app #768). As the film opens mpv then stops; with the audio already
/// playing it goes on with that alone. A film that loses the audio goes on
/// too, mute, and that is not told here.
bool ssIsVideoLost(PlayerLog log) => switch (log.level) {
      'error' => log.prefix == 'vd' && log.text.contains(_noDecoder),
      // media_kit makes no error of these.
      'fatal' => _noVideoOutput.any(log.text.contains),
      _ => false,
    };

const _noVideoOutput = ['the selected video_out', 'Could not initialize video chain'];

/// True when mpv gives the audio up: no decoder opens for it, or nothing
/// converts its sound. Only the prefix says that it is the audio's: of a video
/// (`vf`) the same words may be an attempt (app #770).
bool ssIsSoundOver(PlayerLog log) => switch ((log.prefix, log.level)) {
      ('ad', 'error') => log.text.contains(_noDecoder),
      ('af', 'fatal') => log.text.contains(_noConversion),
      _ => false,
    };

const _noConversion = 'Cannot convert decoder/filter output';

/// True when mpv stops because no track of the file can be played, such as
/// one of audio alone that no decoder opens. Only the log says it: it is
/// `fatal`, and media_kit makes an error of the level `error` alone.
bool ssIsNothingToPlay(PlayerLog log) =>
    log.level == 'fatal' && log.text.contains('No video or audio streams');

/// The name of an audio track in the selector: "no audio" is
/// [SsStrings.audioOff], whatever the file calls it (it used to show as
/// "Track no", the player's inner id); then [SsStrings.trackName].
String ssAudioTrackLabel(
  SsStrings strings, {
  required String id,
  String? title,
  String? language,
}) => id == 'no'
    ? strings.audioOff
    : strings.trackName(id: id, title: title, language: language).label;
