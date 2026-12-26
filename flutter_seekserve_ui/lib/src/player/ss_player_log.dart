/// The video player's messages for an app's debug log (app BUG-238, BUG-239,
/// DEC-662): no address of a stream, of a file on the device or of a peer,
/// no code of a torrent and no name of a film leaves the player, and at most
/// so many lines are written.
library;

final _url = RegExp(r'\b[a-zA-Z][a-zA-Z0-9+.-]*://\S+');
// A request names the stream without its host (app #602).
final _stream = RegExp(r'/stream/\S+');
final _torrent = RegExp(r'[0-9a-fA-F]{40,}');
// The names a film gives itself and its tracks, as mpv lists them.
final _title = RegExp(r'^(\s*|.*[\s-])(title\s*[:=]\s*)\S.*$', caseSensitive: false, multiLine: true);
// A long one loses its end, and the closing quote with it: a quote ends the
// name only before the " (...)" that follows it, or at the end of the line.
final _trackTitle = RegExp(r"(--(?:[vas]id|edition)=\d+.*?)'(?:.*'(?= \(| \[|\s*$)|.*)", multiLine: true);
// media_kit quotes a command that failed: a subtitle's has its file's name.
final _command = RegExp(r'(_command\([\w-]+).*');
// What a file says of itself, whichever the word: the comment of a film is
// often its name too. mpv writes it all under this prefix.
final _tags = RegExp(r'^(\S+ display-tags:\s*)\S[^\n]*', multiLine: true);
// A path runs to the end of the line: a file's name may hold spaces, and
// mpv does not say where it ends (app BUG-271, DEC-746).
final _file = RegExp(r'(?<![\w/])/(?:data|storage|sdcard|mnt)/[^\n]*');
final _address = RegExp(r'\b\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?\b');

/// [text] with every address in it replaced: a URL (the stream's carries a
/// token) by `<url>`, a path on the device by `<file>` together with the rest
/// of its line, a network address by `<address>`; the code of a torrent by
/// `<id>`, and the name of a film or of its tracks by `<text>`.
String ssRedactPlayerLog(String text) => text
    .replaceAllMapped(_command, (m) => '${m[1]} <text>)')
    .replaceAll(_url, '<url>')
    .replaceAll(_stream, '<url>')
    .replaceAll(_file, '<file>')
    .replaceAll(_torrent, '<id>')
    .replaceAllMapped(_tags, (m) => '${m[1]}<text>')
    .replaceAllMapped(_title, (m) => '${m[1]}${m[2]}<text>')
    .replaceAllMapped(_trackTitle, (m) => '${m[1]}<text>')
    .replaceAll(_address, '<address>');

/// Writes at most [max] lines, then one that says the rest is left out, then
/// nothing: a player that repeats itself does not fill the log.
class SsCappedLog {
  SsCappedLog({required this.max, required void Function(String line) write})
    : _write = write;

  /// The most lines written.
  final int max;
  final void Function(String line) _write;
  int _written = 0;
  bool _full = false;

  void add(String line) {
    if (_written < max) {
      _written++;
      _write(line);
      return;
    }
    if (_full) return;
    _full = true;
    _write('more lines left out (at most $max)');
  }
}
