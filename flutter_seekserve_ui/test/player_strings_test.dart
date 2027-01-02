import 'package:flutter_seekserve_ui/flutter_seekserve_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

/// The words of the player (app WORK-29, wave P2): an app gives its own, in
/// its language; without them the player says what it always said.
void main() {
  test('without words of its own the player says what it said before', () {
    const strings = SsStrings();
    expect(strings.connecting, 'Connecting...');
    expect(strings.buffering, 'Buffering...');
    expect(strings.audio, 'Audio');
    expect(strings.subtitles, 'Subtitles');
    expect(strings.subtitlesOff, 'Off');
    expect(strings.serverError(503), 'Stream server returned HTTP 503');
    expect(strings.cannotReach('refused'), 'Cannot reach stream: refused');
    expect(strings.track('3'), 'Track 3');
    expect(strings.noVideoFrames, contains('iOS Simulator'));
    expect(strings.playerError('Failed to open x'), 'Failed to open x');
  });

  test('the entry that turns the audio off has a name, not the player\'s '
      'inner word for it ("Track no")', () {
    expect(const SsStrings().audioOff, 'Off');
    expect(const SsStrings(audioOff: 'Nessuno').audioOff, 'Nessuno');
    // The names of the tracks in the selector.
    expect(ssAudioTrackLabel(const SsStrings(), id: 'no'), 'Off');
    expect(ssAudioTrackLabel(const SsStrings(), id: '1'), 'Track 1');
    expect(
      ssAudioTrackLabel(const SsStrings(), id: '1', language: 'ita'),
      'ita',
    );
    expect(
      ssAudioTrackLabel(
        const SsStrings(),
        id: '2',
        title: 'Commento',
        language: 'ita',
      ),
      'Commento',
    );
    // "No audio" stays "Off" whatever the file calls it.
    expect(
      ssAudioTrackLabel(const SsStrings(), id: 'no', title: 'x'),
      'Off',
    );
  });

  test('an app names the tracks inside the video (app #614); without it they '
      'are called by their title, else their language', () {
    expect(
      const SsStrings().trackName(id: '1', title: 'Commento', language: 'ita'),
      (label: 'Commento', note: 'ita'),
    );
    expect(const SsStrings().trackName(id: '1'), (label: 'Track 1', note: null));

    final strings = SsStrings(
      trackNameBuilder: ({required id, title, language}) => (label: 'Italiano', note: '$id $title $language'),
    );
    const named = (label: 'Italiano', note: '2 Commento ita');
    expect(strings.trackName(id: '2', title: 'Commento', language: 'ita'), named);
    expect(ssAudioTrackLabel(strings, id: '2', title: 'Commento', language: 'ita'), 'Italiano');
    expect(ssAudioTrackLabel(strings, id: 'no'), 'Off');
  });

  test('the player\'s own error, which can name the stream\'s address, is '
      'worded by the app too', () {
    final strings = SsStrings(
      playerErrorBuilder: (message) => 'Il video non si apre.',
    );
    expect(
      strings.playerError('Failed to open http://127.0.0.1:41234/stream/0'),
      'Il video non si apre.',
    );
  });

  test('an app gives its own words, also for what carries a detail: it '
      'chooses whether to say the detail', () {
    final strings = SsStrings(
      connecting: 'Mi collego…',
      buffering: 'Carico…',
      audio: 'Audio',
      subtitles: 'Sottotitoli',
      subtitlesOff: 'Nessuno',
      noVideoFrames: 'Il video non si vede su questo dispositivo.',
      serverErrorBuilder: (status) => 'Il video non è disponibile.',
      cannotReachBuilder: (error) => 'Il video non risponde.',
      trackBuilder: (id) => 'Traccia $id',
    );
    expect(strings.connecting, 'Mi collego…');
    expect(strings.buffering, 'Carico…');
    expect(strings.subtitles, 'Sottotitoli');
    expect(strings.subtitlesOff, 'Nessuno');
    expect(strings.serverError(503), 'Il video non è disponibile.');
    // No address, no port, no text of the exception.
    expect(
      strings.cannotReach('SocketException: 127.0.0.1:41234'),
      'Il video non risponde.',
    );
    expect(strings.track('3'), 'Traccia 3');
  });

  test('the errors the player tries again by itself are not errors to tell',
      () {
    expect(ssIsFormatNotReady('Failed to recognize file format.'), isTrue);
    expect(
      ssIsFormatNotReady('Invalid data found when processing input'),
      isTrue,
    );
    expect(ssIsFormatNotReady('Failed to open http://127.0.0.1/x'), isFalse);
    expect(ssIsFormatNotReady(''), isFalse);
  });

  test('the video is lost when no decoder opens for it, not for the audio', () {
    PlayerLog log(String prefix, String text, {String level = 'error'}) =>
        PlayerLog(prefix: prefix, level: level, text: text);
    const none = "Failed to initialize a decoder for codec 'hevc'.";
    expect(ssIsVideoLost(log('vd', none)), isTrue);
    expect(ssIsVideoLost(log('ad', none)), isFalse);
    expect(ssIsVideoLost(log('vd', none, level: 'v')), isFalse);
    expect(ssIsVideoLost(log('vd', 'Could not open codec.')), isFalse);
    const nothing = 'No video or audio streams selected.';
    expect(ssIsNothingToPlay(log('cplayer', nothing, level: 'fatal')), isTrue);
    expect(ssIsNothingToPlay(log('cplayer', 'Exiting', level: 'fatal')), isFalse);
    expect(ssIsTrackError(none), isTrue);
    expect(ssIsTrackError('Error decoding audio.'), isTrue);
    expect(ssIsTrackError('Failed to open http://127.0.0.1/x'), isFalse);
  });

  test('the video is lost when its output does not open too (app #768)', () {
    PlayerLog log(String text, {String level = 'fatal'}) =>
        PlayerLog(prefix: 'cplayer', level: level, text: text);
    const output = 'Error opening/initializing the selected video_out (--vo) device.';
    const chain = 'Could not initialize video chain.';
    expect(ssIsVideoLost(log(output)), isTrue);
    expect(ssIsVideoLost(log(chain)), isTrue);
    expect(ssIsVideoLost(log(chain, level: 'v')), isFalse);
    // The window mpv opens with no film in it.
    expect(ssIsVideoLost(log('Error opening/initializing the VO window.')), isFalse);
  });

  test('what fails in the audio alone is an error of one track (app #768)', () {
    for (final error in [
      'Could not set decoder parameters.',
      "Cannot find codec 'truehd' in libavcodec...",
      'Converting libavcodec frame to mpv frame failed.',
      'Passthrough format unsupported.',
    ]) {
      expect(ssIsTrackError(error), isTrue, reason: error);
    }
    expect(ssIsTrackError('Could not set codec parameters.'), isFalse, reason: 'of the video');
  });

  test('the sound is lost when its output or its filters do not open (app #768)', () {
    for (final error in [
      'Could not open/initialize audio device -> no sound.',
      'Audio filter initialized failed!',
      'Error reinitializing audio.',
    ]) {
      expect(ssIsSoundLost(error), isTrue, reason: error);
      expect(ssIsTrackError(error), isFalse, reason: error);
    }
    expect(ssIsSoundLost('Error decoding audio.'), isFalse, reason: 'one piece of it');
  });

  test('a file beside the film that does not open (app #768)', () {
    const web = 'http://127.0.0.1:1/stream/film/3';
    const disk = 'file:///films/Il%20film.srt';
    expect(ssIsOutsideFileError('Can not open external file $web.'), isTrue);
    expect(ssIsOutsideFileError('No sub streams in file /films/Il film.srt.'), isTrue);
    expect(ssIsOutsideFileError('Failed to open $web.'), isFalse, reason: 'it may be the film');
    expect(ssSaysNotOpened('Failed to open $web.', web), isTrue);
    expect(ssSaysNotOpened('Failed to open $disk.', disk), isTrue);
    expect(ssSaysNotOpened("Cannot open file '/films/Il film.srt': No such file or directory", disk), isTrue);
    expect(ssSaysNotOpened("Cannot open file '/films/a.srt': Permission denied", '/films/a.srt'), isTrue);
    for (final name in ['a#1.srt', 'a?.srt', '100%.srt', '%ff.srt']) {
      expect(ssSaysNotOpened("Cannot open file '/films/$name': Permission denied", 'file:///films/$name'), isTrue,
          reason: name);
    }
    // The film is the file 30, the subtitle the 3.
    expect(ssSaysNotOpened('Failed to open ${web}0.', web), isFalse);
    expect(ssSaysNotOpened("Cannot open file '/films/a.srt.mkv': Permission denied", '/films/a.srt'), isFalse);
    expect(ssSaysNotOpened('tcp: Connection reset', web), isFalse);
  });

  test('ffmpeg says which server is not reached, and not which file (app #770)', () {
    String refused(String server) => 'tcp: Connection to tcp://$server failed: Connection refused';
    expect(ssSaysNotReached(refused('192.0.2.7:8080'), 'http://192.0.2.7:8080/a.srt'), isTrue);
    expect(ssSaysNotReached(refused('192.0.2.7:8080'), 'http://192.0.2.7:80/a.srt'), isFalse);
    expect(ssSaysNotReached(refused('192.0.2.7:80'), 'http://192.0.2.7:8080/a.srt'), isFalse);
    // The port an address leaves out is said all the same.
    expect(ssSaysNotReached(refused('subs.example:80'), 'http://Subs.example/a.srt'), isTrue);
    expect(ssSaysNotReached(refused('subs.example:443'), 'https://subs.example/a.srt'), isTrue);
    expect(ssSaysNotReached(refused('subs.example:80'), 'https://subs.example/a.srt'), isFalse);
    expect(ssSaysNotReached(refused('[2001:db8::7]:80'), 'http://[2001:db8::7]/a.srt'), isTrue);
    expect(ssSaysNotReached(refused('[2001:db8::8]:80'), 'http://[2001:db8::7]/a.srt'), isFalse);
    // Without an address it has no port to say.
    const unknown = 'tcp: Failed to resolve hostname subs.example: Name or service not known';
    expect(ssSaysNotReached(unknown, 'https://subs.example:8443/a.srt'), isTrue);
    expect(ssSaysNotReached(unknown, 'https://other.example/a.srt'), isFalse);
    expect(ssSaysNotReached(refused('192.0.2.7:80'), 'file:///films/a.srt'), isFalse);
    expect(ssSaysNotReached('tcp: Connection reset', 'http://192.0.2.7/a.srt'), isFalse);
  });

  test('a decoder that does not open is an attempt, not the last word', () {
    expect(ssIsDecoderAttempt('Could not open codec.'), isTrue);
    expect(
      ssIsDecoderAttempt("Failed to initialize a decoder for codec 'hevc'."),
      isFalse,
    );
  });
}
