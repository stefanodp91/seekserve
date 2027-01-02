# Changelog

## 0.9.1 - 2027-01-02

### Fixed

- A file chosen while the servers start again is served: its stream was undone, or stayed on the server of before, and the
  player got a `404`. And a file behind the reader's, chosen as the start with priority of the reader ends, is no longer put
  back to the one of before (app #702).
- When libtorrent's queue of alerts was full, the engine that closed waited for the lost answers about the resume data for the
  whole `resume_flush_timeout`, and what they said, such as the last choice of files, was not saved. They are asked again
  (app #701).
- A web subtitle whose server refuses the connection, or has no address, is no error of the film, unless the film is on
  the same server: ffmpeg names the server and not the file (app #770).
- A file of audio alone that stops, as no decoder opens for the track or nothing converts its sound, is an error: mpv said it
  in its log only (app #770).
- Two more errors of a video decoder are no longer told while mpv goes on to the next one (app #770).
- With `close_redundant_connections` on, the seeds let go as a torrent finishes come back as soon as it lacks something again, such
  as the next file of a pack; until another peer was known they did not come back at all (app #692, `patches/libtorrent/0021`).

## 0.9.0 - 2027-01-02

### Added — A subtitle track of the film for a device that shows only the default one (app #769)

- `ss_open_share_with_subtitles` and `ss_open_file_share_with_subtitles` take `{"shown_track": 2}` instead of `cues`: that
  subtitle track of a Matroska file, counted from one in file order, goes as the first and the only default one. No line is added
  and the video is copied as it is. Of an MP4, or when there is no such track, the file goes as it is and
  `ss_get_share_subtitles` says why.

## 0.8.3 - 2027-01-02

### Fixed

- A file of subtitles that does not open, or that has none in it, is no longer told as an error of the player: the film goes
  on without it, and a film on pause showed the error until it was started again (app #768).
- An audio device that does not open is none either while there is a video to watch; in a file of audio alone it is an error
  as before. Nor is any other fault of a decoder of the audio; a file left with nothing to play as it opens is an
  error as before (app #768).
- A video whose output does not open, with the audio going on, is now an error and stays one until a picture comes: mpv says
  it as `fatal`, and nobody told it over the black screen (app #768).

## 0.8.2 - 2027-01-01

### Fixed

- The error of a video that no decoder opens stays also when it comes with the film already playing, and the audio goes on
  alone; before, it went as soon as the film moved, over a black screen. It goes when a picture comes, as when the stream is
  opened again. When the film opens without a decoder mpv stops, and the error stayed already (app #767).
- What fails in the audio alone, a decoder that does not open or a broken piece of it, is no longer told as an error of the
  player: a film that loses its audio goes on, mute, and `SsPlayerControls.error` and `onError` say nothing of it. A file with
  nothing else to play is an error as before (app #767).

## 0.8.1 - 2027-01-01

### Fixed

- A decoder that does not open, such as the hardware one, is no longer told as an error of the player while mpv goes on to
  the next one (app #766): on a slow stream `SsPlayerControls.error` and `onError` said that the video did not open until it moved. When
  no decoder opens the error comes as before.

## 0.8.0 - 2027-01-01

### Added — A film that starts without subtitles nobody chose (app #756)

- `SsVideoPlayer.startsWithoutSubtitles`, false as before: by itself the player turns one on, whatever its language, be it a
  track of the film or a file with its name beside a `file://` film. True, none is on until somebody chooses it, except a
  track that the film marks as forced, in the audio's language. The menu then has only the files beside the film that the app lists in `torrentFiles`.

## 0.7.1 - 2027-01-01

### Changed

- `ss_add_torrent` and `ss_add_torrent_with_file` no longer cut an ID that does not fit in `out_torrent_id`, with `SS_OK`:
  the buffer is left empty (not touched, with a length of 0) and the call is `SS_ERR_INVALID_ARG`. The torrent is added all
  the same, and the same call with a longer buffer gives its ID. 65 bytes are enough for any ID; `NULL` still means that the
  ID is not wanted.

### Fixed

- The token of a request is the query parameter with that name alone. A parameter that ends the same (`mytoken=`), or a path
  with `token=` in it, was taken for it when it came first, and the right token after it was refused with `403`. In the log
  every value of this kind is masked: before, only the first one was.
- A request to the control API with a body over 1 MB is answered with `413`, and logged. The connection was closed without
  an answer. At most 16 MB more of that body are read before closing, also with `read_timeout` 0.
- The event `error` is valid JSON whatever its message holds: quotes, backslashes and control characters were not escaped.

## 0.7.0 - 2026-12-30

### Added — What a stream server is asked, in the log (app #630)

- A warning for each request, `GET bytes=0-1023 answered 206`, or `not answered`: with it an app sees whether a TV that
  stays on its loading screen asks for the file. Never the path, the ids, the token or who asks, and nothing of a passenger
  (`role=listener`). `request_log_per_minute` (new key, 60; 0 = none) is the most each server tells in a minute.

### Fixed — A film added again right after it was deleted had wrong bytes (app #594, #686)

- libtorrent deletes the files of a removed torrent later: a torrent added meanwhile on the same paths took them for its own
  and lost them. `ss_add_torrent` now waits until they are gone, for at most `delete_wait_timeout_ms` (new key, 3000).
- **For an app:** the call can take that long, so not on the thread that draws; `SS_ERR_TIMEOUT` means that this same torrent
  is still being deleted, and can be tried again. Another torrent is added all the same. The control API answers `409`.
- The rows of the deleted files leave the index before the torrent does, no longer after: they could be those of the
  torrent added again.

### Fixed — A deleted file wanted again stopped with a false "No space left on device" (app #713)

- A file deleted while the engine runs, once its torrent was checked again, could not be downloaded or streamed again until
  the engine started anew: libtorrent copied what its part file had of it into a new, still empty file. Files of at least
  `mmap_file_size_cutoff` (40 blocks, 640 KiB) alone. `patches/libtorrent/0019` gives the file its length first.

### Fixed — A minute with no peers after a pause or a check of the files (app #716, #717)

- libtorrent lets every peer go for `ss_pause_torrent` and for a check, and took none back before `min_reconnect_time`
  (60 s), as if they had left by themselves. With `patches/libtorrent/0020` they no longer wait. Those the queue lets go by
  itself, and those that had already left on their own, still do.

### Fixed — What the alerts lost to a full queue would have said (app #595)

- They were only counted. A piece the engine was not told of could be saved as there before it was written, and one whose
  write had failed too. Now the engine asks libtorrent again, for every torrent and only for the kinds of alerts that were
  lost: the pieces wait for a new flush before they count as written (`WrittenPieces::doubt`), a check, a choice of files, the
  metadata and a removal are looked at again. A piece whose write failed and that came again waits like the others.
- Not covered: the event of a file completed (`file_completed`), and an answer with resume data.

### Fixed — The stream server read while it was replaced (app #686)

- `ss_start_server` puts a new stream server in place while other threads may ask for it: a file that ends, the status, a
  choice of files, a stream's address. They now share it under a lock of its own.

### Fixed — A film that stopped for good with its data in memory (app #277)

- With `unstickAfter`, the player stopped watching a film as soon as it saw it going, even for an instant. Now it looks again
  each time the player says it stops, and opens the stream again where it is after `unstickAfter`.
- Never while it is paused or waits for data, nor with less than `unstickAfter` of the film in memory
  (`demuxer-cache-duration`); and after an opening of its own, not again until the film went that long without a stop.
- A jump that still waits behind a slow command is where the stream then opens, no longer lost.
- For an app that uses `SsPlayerUnstick` itself: give the player's `buffering` to the new `loads`, in place of `look`.
- The case seen on a phone has not been seen again: this closes the hole found in the code.

### Fixed — A subtitle or a pause asked while the film loads (app #605)

- A subtitle file chosen before the film listed its tracks took the number of one of them. It is now asked of the player
  after them, once, also through a jump; the menu ticks it meanwhile.
- **For an app:** `onSubtitleChosen` comes at the tap, no longer once the player has opened the subtitle: it says what the
  person wants, also of a file that then does not open. `SsSubtitleHost.showFile` comes back at once while the film loads.
- A pause that waits behind a slow command stays when the stream opens again, after a jump or by itself.
- After a jump, a track the film lists late goes back too.
- `initialSubtitle` with a track: when its number is of another language, or not there, the only track of its language goes
  back; with none or more than one, the film's default stays.

### Fixed — A track chosen did not come back in a player that started again by itself (app #591)

- `initialSubtitle` given after the new player is there counts until it has loaded the file, whatever it is; later only a
  file does.
- **For an app:** a choice of its own given so (`SsSubtitleExtra`) is selected too, as if tapped, without
  `onSubtitleChosen`. One that the app starts by itself in the new player should not be given as well.

### Fixed — A TV showed the names of the chapters as subtitles (app #645)

- A share of an MP4 leaves out the text track of its chapters: a TV takes it for a subtitle and shows "Chapter 1" over the
  film. `Mp4ChapterlessSource` serves the types of its boxes as `free`; the size and every other byte stay the same, and the
  real subtitles and the player's own stream are not touched. With a part of the index still to download when the device
  asks for it, the file goes as it is: the device never waits for this.

### Fixed — A player that went on playing after its widget (app #644)

- An app that fails on the last point (`onPosition` as the player closes) no longer leaves the player playing: its error is
  reported through `FlutterError`, and the player goes.

### Added — A film opened paused (app #635)

- `SsVideoPlayer.startPaused`: the film opens on its first image and waits for somebody to play it, through a jump and
  through a stream that is tried again. Off by default. For an app whose film comes back to the phone by itself.

### Added — Whether the device of a share still reads (app #587)

- `ss_get_share_activity` (`share_activity`): the bytes of the file that the device of a share took so far, over all its
  connections, counted at each write. A TV without power keeps its connection; with this an app sees that it reads no
  more. The answer has the number only: no address, name or token.

### Fixed — The last lines of a long subtitle in large letters (app #618)

- A cue taller than its room, with the letters of the phone and of the player both at 200%, lost its last lines. It is now
  drawn whole, in the largest letters that fit (`SubtitleFit`), for the film's subtitles and the host's; one that has room
  keeps its size, and a larger size asked for never draws it smaller.

### Added — An app names the tracks inside the video (app #614)

- `SsStrings.trackNameBuilder` gives an audio or subtitle track inside the video its name in the menus and what stands under
  it (`SsTrackName`), from the title and the language the file gives: only the app knows the languages' names in its own
  language. Without it nothing changes: the title, the language, or "Track 1".

### Added — Subtitle size and volume for an app's own controls (app #612)

- `subtitleScale` counts with `controlsBuilder` too: the film's subtitles and the host's line have one size, that of the
  player's own controls. An app that gives none sees no change.
- `SsPlayerControls.volume` and `setVolume`, for the player's own controls as well. The volume stays when the player opens
  a new media_kit player; `SsVideoPlayer.volume` keeps it over the player's widget.
- `SubtitleText` is exported with the steps of its size, for an app that previews the subtitles as the film shows them.

### Changed — 0.6.0 with the fixes of `dev` that it did not have

- The engine reads a piece from the file by one rule, `WrittenPieces` (app #582), in place of the check of 0.6.0 on what
  was there when the stream opened. The pieces next to each other are read together, as in 0.6.0.
- A file chosen again for a reader counts as used: with `max_storage_bytes` a whole film being watched again was the first
  to leave the index, as nothing of its progress changes.
- The slim library lets through the six alerts of libtorrent that say what is written.
- `patches/libtorrent/0017`, once 0004 here, and the new 0018 come after those of 0.6.0.
- The player is the one of 0.6.0, and draws its buttons from `SsPlayerControls`, the same an app's own controls get
  (below): one rule for the jump, the menus and the wait, whoever draws them.

### Changed — The log never says which torrent (app #602)

- The code of a torrent (its info hash) is `<id>` in every line, whatever its level: with it anybody can look the title
  up. With more torrents than one, a line no longer tells which it speaks of: ask the engine for their status.
- The player's messages too (`ssRedactPlayerLog`): a request that names the stream without its host is `<url>`, a code
  `<id>`, the name a film gives itself, its editions or its tracks `<text>`, with all else its tags say. The same when mpv
  cuts a long name, and for what a command that failed was asked: a subtitle's has the name of its file.

### Added — An app can draw the player's controls (app #553, #575)

- `SsVideoPlayer.controlsBuilder` draws the app's controls in place of the player's, from `SsPlayerControls`: where the
  film is, what it waits for, the error, the tracks and the calls that change them. The title and the
  back button are then the app's business; the subtitles stay above `setBottomInset`. [How to use it](docs/ADOPTION.md#your-own-controls).
- For who uses the parts one by one: `SsLoadingCircle.buffering` is a `ValueListenable` and `bufferingNow` is gone,
  `SsPlayerUnstick.onStuck` gets the point asked (null: where the player is), `SsPlayerMotion.goesOnScreen` is gone.
- `subtitleFileNames` says how the menu calls the subtitle files; `SsHold.tag` is the host's own, given back as it is.

### Fixed — The jump and the menus of the player (app #571, #576)

- A jump to a point already there, while mpv waits for a piece that is not, left the screen black until that piece came:
  the stream opens again there after `unstickAfter`. The film that stands says it loads, though media_kit does not.
- The menus tick the track mpv uses, also before anybody chooses; a subtitle file mpv has read is there once.
- `initialSubtitle` waits for a file that `torrentFiles` lists only later.
- Two jumps close to each other kept the default audio and subtitles in place of those chosen, when the second came
  before the file had listed its tracks: a player on an automatic track says nothing of what was chosen, nor does one at
  the end of the film (`SsReopenMemory`). They come back however long the file takes to list them: it was 15 seconds.
- What the person does while the stream opens again counts: a subtitle turned off stays off, one of a file too, and a pause
  stays through the next jump.
- A subtitle of a file goes back after the film has listed its own tracks: added before, mpv gave it the number of one of
  them, and the next choice could be another track.
- Each goes back alone: a subtitle the film no longer has kept the chosen audio from coming back, at every jump.
- With another `streamUrl` the controls say nothing of the film before while the new one opens, or does not answer.

### Fixed — No engine without the proxy it was asked for (app #596)

- `ss_engine_create` returns `NULL` when its configuration is not a JSON object, or when `proxy_enabled`,
  `proxy_hostname`, `proxy_port`, `auth_token` or `enable_webtorrent` has the wrong type. It went on with the defaults,
  which have no proxy. The same when a key that begins with `proxy` (`proxyEnabled`, `proxy_port`) is there
  without `proxy_enabled`.
- These five are read before every other key: one of the wrong type anywhere else costs none of them.
- **`ss_set_proxy` wants `"enabled"`**: `NULL`, an empty text, a JSON that is not an object or one without `"enabled"` is
  `SS_ERR_INVALID_ARG` and leaves the proxy as it is. It switched the proxy off, and the DHT on. To switch it off:
  `{"enabled": false}`. `flutter_seekserve` always says it.
- A configuration that cannot be read is no longer quoted in the log, where a piece of the token could end.

### Fixed — From the review of 0.6.0 with the fixes of `dev`

- The engine closed right after a change of files saves the last choice: besides the save at once it asks for one after the
  jobs the disk still has (`patches/libtorrent/0009` and `0016`), within `resume_flush_timeout` (app #597).
- `max_storage_bytes` never takes from the index the file just finished, those its torrent wants, subtitles included,
  those any torrent still downloads, or those a client is connected to, through a share too; a whole file of another
  torrent goes like any other, even if it was the last one chosen there. A file it had taken comes back when it is wanted
  again or finished (app #598).
- With `max_storage_bytes`, a torrent removed while another one's file ended took with it that file's `file_completed`
  (app #598).
- A torrent removed with its files leaves the index: added again, its files were `offline_ready` with nothing on the disk
  (app #598).
- The control API closes a client that does not send its whole request, or stops taking in the answer, within
  `read_timeout`. Its 30 seconds had no effect, and twenty silent clients kept every other out (app #599).
- A file or a `.torrent` that does not open is no longer named in the log: its number and the reason are there (app #600).

### Fixed — A piece is read from the file only once it is written there (app #582)

- libtorrent has a piece as soon as its hash passes, when its last blocks may still wait to be written. A stream opened in
  that moment took every piece that was there for written and read zeros or old bytes from the file, with no error: a
  film just finished, or a seek that opens the stream again. Now a piece comes from the file only after libtorrent has
  said, with a flush asked at each opening, that its writes are done; until then through libtorrent (`WrittenPieces`).
- A file nobody wants has its pieces in libtorrent's part file, and gets them when it is wanted: the start and the end of
  the next file, which come ahead, were read from the file before they were in it, as zeros. Its pieces come through
  libtorrent until its `file_prio_alert`. A piece shared by two files follows the same rule: its part in this file is read
  from it even when the other file is gone from the disk.
- The end of a flush could be told after the hash of a piece that had waited for it, and the piece passed for written:
  `patches/libtorrent/0017-…` tells it first.
- A check asked while one is under way does nothing in libtorrent, and no longer makes the engine forget the pieces that
  one has found.
- `share_subtitles` waits, up to the read timeout, for bytes that are there but come through libtorrent: it is asked
  once, and an answer too early sent an MP4 to the TV with the wrong type. It does not wait for missing pieces.
- The resume data saved when a file is finished lacked the pieces still being written, or counted them when the whole
  torrent was there. Ended before the next save (`resume_save_interval`), the engine started again with the file not
  whole or, after a kill, with wrong bytes; the alerts taken at once (app #578) made the first more likely. Now a whole
  torrent is saved once its pieces are written, after a pause too, and a finished file is saved at once and again every
  second until the row has all its pieces (app #585).
- The engine that closes saves what is written, then waits, within `resume_flush_timeout`, for the pieces that were still
  being written when it began: not for those that come after, and a slow write costs its own piece alone. Of a whole
  torrent libtorrent does not say which piece is missing: it keeps what was saved before.
- New tests, `seekserve-disk-tests`, with writes held back in libtorrent's own storage.

### Fixed — After a full or a broken disk (app #582, #585)

- One failed write put every piece still being written in doubt for good, and once the torrent was whole its resume data
  were never saved again. The engine now asks libtorrent which pieces it lost, and only those have to come again.
- A piece lost when the torrent had already ended was never asked for again: libtorrent went on as if it had it, and a
  stream got wrong bytes. The torrent is checked and the piece downloaded again.
- `resume_torrent` and `start_torrent` leave the upload mode libtorrent enters when the disk is full. It left it by
  itself after ten minutes, and only for a torrent of the download queue.
- `patches/libtorrent/0017` also tells a failed write before the flush that waited for it, when the two end on two
  threads.
- `patches/libtorrent/0018`: a piece lost to a failed write was counted twice in its file once it came again, and the
  file could be told complete with a piece missing.

### Fixed — What is saved before the files are looked at keeps the pieces (app #578)

- A torrent restored a moment ago has no pieces for libtorrent until it has looked at its files. A save in that time (a start and a pause, trackers taken away, the end) wrote it without pieces, and the next start had it at 0 %: now it keeps the pieces its row had.

### Changed — Smaller wastes (app #581)

- Every HTTP answer says `Connection: close`, as the server does after it; it said `keep-alive`.
- The answer for a stream that is not there no longer holds the lock of the streams while it is sent.
- The URI of one torrent is read alone, not with those of all the others.

### Fixed — A torrent added again right after a start keeps its resume data (app #578)

- The save asked again when a torrent is added, new in this version, took the place of good resume data with some that had
  no piece when the torrent had just been restored and libtorrent was still looking at its files. It is asked only for a
  torrent that has none.

### Fixed — The database waits for the disk once, and only when something changed (app #579, #562)

- A torrent added wrote its files to `cache_entries` one by one, each with its own wait for the disk: 300 for 300 files.
  They are one write now: all of them or, if SQLite takes it back, none.
- The progress of each file being read was written every second even when it was the same, for a paused torrent or a whole
  file too. Only a new one is written; `last_access` now moves with it.
- A torrent's URI that could not be saved is said in the log.

### Changed — The engine's state is free while the disk is written every second (app #580)

- Every second the engine asked libtorrent for the state of each torrent being read and wrote its progress to the database
  with the engine's state locked: a new request of a reader and the pieces that arrived waited for the disk. Now it asks
  before and writes after. The write still happens on the thread that accepts the connections.

### Fixed — Two readers in two big pieces no longer read them again at every chunk (app #577)

- A stream keeps the pieces it reads through libtorrent up to `piece_cache_bytes`. The player and the passenger of the
  subtitles in two pieces that did not fit together, two of 16 MB with the default, took each other's away: a whole piece
  read again for almost every chunk. The two pieces in use now stay, even over the limit; a piece read to its end goes
  first, so a reader alone still keeps one.
- A read that ended after its stream was closed left its piece in memory for as long as the source lived.

### Fixed — An alert of libtorrent no longer waits half a second (app #578)

- libtorrent signals its alerts only when its queue goes from none to one. A signal that came while the handlers of the
  alerts before were running woke nobody, and the alert, a piece read for the player too, stayed in the queue until the
  500 ms of the wait were over. `AlertDispatcher` now remembers the signal, and waits for it with no time limit: no more
  two wake-ups a second with nothing to do.
- The resume data asked for when a torrent is added could come back before the torrent had its row in the cache, and be
  written nowhere. `add_torrent` asks again once the row is there.

## 0.6.0 · 2026-12-26

### Streaming and recovery

- Prioritize the selected file on the first request. Connect known peers as soon as file demand starts and retain the useful seeder through selection.
- Bound work queued ahead of an urgent block, reuse verified partial data across file changes and retain flushed pieces on shutdown.
- Keep requests for neighboring pieces within their priority group. A background file can no longer take over a contiguous request for the active episode.
- Defer file completion until pending writes finish. A stream opened during a write reads the verified piece from libtorrent instead of a stale file.
- Save the latest queued file priorities when a shutdown flush overlaps a file switch.
- Ignore late announce requests after torrent removal, avoiding a long wait during shutdown.
- Wake blocked HTTP readers on piece completion. Cover interruption, reconnection, exact decoder seeks, corrupt input and reader replacement in [repeatable loopback tests](docs/benchmarks/recovery.md).

### Flutter and native media

- Replace the old controls with one touch-first player in both apps. The timeline supports fine seeking, and the host can change the accent through `SsThemeData.primary`.
- Size embedded and app-provided text in one Flutter layer. The subtitle sheet previews 75–200% in 5% steps. Use [`subtitleScale`](docs/ADOPTION.md#subtitle-rendering) for a shared viewer preference. The reference app stores it across restarts.
- Use the [native media fork](external/media_kit/) from the same revision as the UI. **Migration is required** for apps that resolve hosted packages with the same names. See the [consumer guide](docs/benchmarks/consumers.md#git-integration).
- Ship a smaller Android mpv build with FFmpeg and a matched JNI helper. The Android media fork targets API 28 and later.
- Release pending native event buffers during shutdown, preserve complete v2 torrent identifiers and separate decoder lifetime from Flutter surface lifetime.
- Expose the engine's next-file prefetch in Dart through `startupFocusBytes`, `fetchEndsAhead`, `endsAheadFile` and `endsAheadLeft`. See [how to enable preparation](docs/ADOPTION.md#prepare-an-episode-from-dart).

### Verification

- Add a [headless Android lab](tests/android_visible/README.md) with frame-coded synthetic media, release-mode gesture timings and repeated open, seek and dispose checks.
- Add reproducible toolchain checks, a [C++ performance guide](docs/OTTIMIZZAZIONI-CPP.md) and [before-and-after results](README.md#streaming-performance).

## 0.5.7 - 2026-12-25

### Changed — The Android library holds only what the engine uses

- **3.36 MB on arm64, from 15.9**: `SEEKSERVE_SLIM`, on in `scripts/build-android.sh`. BoringSSL in place of OpenSSL on
  every platform. The same bytes from any machine, but for the build id. See the README.

### Changed — libtorrent at 25 December 2026

- **libtorrent from `f842b09db` to `59b9c607b`** of `RC_2_1`: twenty commits, security fixes and fixes of connections
  through a proxy among them. Update for them. No default changed. `patches/libtorrent/0004` also leaves out a new
  question about the HTTP proxy.

### Fixed

- **The start and the end of the next file could be forgotten**: libtorrent gave the pieces their files' priorities when
  the disk had answered, over what was asked in between (`patches/libtorrent/0005`). The same kept the priorities of the
  start of a stream from being taken back.
- **The servers start again after a stop**, with the streams of the files selected before. The ports were open and
  nobody answered.
- **A file selected before `ss_start_server` is served.** It answered 404.
- **The engine can be destroyed while the control API answers.** A connection's thread could outlive what it used, a
  crash.
- **The control API refuses a body it cannot use** (`[]`, a `uri` that is no string) with a 400. It ended the process.
- **The control API goes through the engine**: a torrent added there is saved and one removed is forgotten, a file
  selected there has its stream.
- **The resume data of a torrent just added are kept**: they could come before the torrent's row in the database and
  were dropped, and a torrent closed soon after came back from its URI alone.
- **`max_storage_bytes` is applied** to the index of the offline cache. It counts what is downloaded and deletes no file.

## 0.5.6 - 2026-12-22

### Changed — libtorrent brought up to date

#### Native engine

- **libtorrent from January 2026 to a fixed commit of `RC_2_1`** (`f842b09db`, after 2.1.3), with eleven months of
  fixes, security ones included (app #542). Update for them. Resume data written by the versions before is read, and
  the bytes are kept.
- **What its new version does otherwise by default is set back** (`measured_settings.cpp`): files through
  `mmap_disk_io`, 1 MiB waiting for the disk, 500 requests to a peer, files written with `pwrite`.
- **`tracker_answer_timeout`**, a new key of the configuration (seconds, 30 as before): how long a tracker has to
  answer. libtorrent's own is 10 now.
- **WebTorrent is built only with `SEEKSERVE_ENABLE_WEBTORRENT=ON`**: libtorrent builds it by default now, and WebRTC
  does not go through the SOCKS proxy. A build where the two disagree stops.
- **Patches**: `0001` follows the new error of a short read; `0003-count-a-passed-piece-as-had` is gone, being
  upstream; `0003-ask-busy-peers-for-urgent-blocks` is new: since 2.1.2 a peer with 2 seconds of requests out was no
  longer asked for the blocks a reader waits for.

## 0.5.5 - 2026-12-22

0.5.1 to 0.5.4 were never published: their fixes are here, 0.5.2 did not compile for Android.

### Fixed — The trackers are really asked again

#### Native engine

- **`ss_force_reannounce` did nothing** (app BUG-900): libtorrent, asked for all the trackers at once, works on copies
  of them (fixed there in April 2026, `c3f91250f`). They are asked one by one, by address: those not reached at once,
  those that answered after their own `min interval`. One that refused, or with a request under way, is left to
  libtorrent. The log says how many of each, how many answered and how many announces failed, never which. A client that
  calls it on a timer should do so more and more rarely: now each call has its cost.

### Fixed — The last blocks of the piece a reader waits for no longer stay with a slow peer

#### Native engine

- **A stuck piece asked first is asked of a second peer too** (app BUG-898). After `wait_focus_after` with no block the
  piece got the only deadline; losing its old one it also started anew the time after which libtorrent asks another
  peer, so its last blocks stayed with the slow peer that held them. `patches/libtorrent/0002-…` adds a flag to
  `set_piece_deadline`: each block may be asked of one more peer at once. On loopback, two peers at 60 kB/s and a fast
  one that slows down to 10 as the reader jumps, the first piece comes in 16.1 s instead of 22.7 (medians of 8). In
  ten other scenes with slow, stopped or fast peers nothing changes: the piece is seldom stuck that long.
- **A torrent no longer says it is finished with a wanted piece still to come** (app BUG-899), nor stays unfinished with
  all of them: a piece wanted or left out between its hash and its last write moved the wrong counter. Old, and rare.
  `patches/libtorrent/0003-…` is libtorrent's own fix of April 2026.
- **`total_redundant`** in the status, the bytes that came twice; `TorrentStatus.totalRedundant` in `flutter_seekserve`.

### Fixed — A film downloading from slow peers is read in order

#### Native engine

- **A passenger leads while nobody watches** (app BUG-895): with no reader ever come to the file, the first
  `listener_need_pieces` pieces a passenger read with `need=1` misses are the only urgent ones, until
  `listener_lead_ms` (30 s) after its last such read or a reader comes. The window of 25 pieces a player would have was
  urgent too: from slow peers none of them got complete, and the passenger's pieces past it, their deadlines older, went
  before its first. On a phone the first piece of a film came after 16 minutes and 51 MB of others. From one peer at
  52 kB/s five pieces come in order in 35 s; before, not in 75. The download is as fast as it was.

### Fixed — A jump in a film from slow peers waits less

#### Native engine

- **Only the pieces that can come soon are urgent** (app BUG-897), with the new `urgent_horizon_ms` (default 0 = off)
  and `urgent_floor_bytes`: at most what the download brings in that long, never fewer than two pieces. libtorrent asks
  for no more urgent blocks while every peer has two seconds of them queued. With three
  peers on loopback, the fast one slowing down as the reader jumps, the first piece comes in 11.8 s instead of 14.2 and
  the fourth in 15.2 instead of 21.4 (medians of 6). A film of a high bitrate from fast peers is served as before.
- **A piece that leaves the window is urgent no more**, and gets its file's priority again: with a file behind it the
  reader's is higher than the default. One behind the playhead stays urgent until a jump, for another reader.

## 0.5.0 - 2026-12-21

### Added — A private torrent born from a magnet is kept private

#### Native engine

- **`ss_add_torrent_with_file`** (app BUG-887): a magnet together with its `.torrent`. The metadata is known at once, so
  a private torrent whose peers refuse to give it starts, and its private flag is seen before any announce. The id, the
  trackers and the saved address stay the magnet's, also for a hybrid torrent; a torrent already in the engine and still
  without metadata takes it. A file that cannot be read, or of another torrent, is not used.

- **`x.added` on a magnet** (app WORK-53, SEC-33): a client that adds trackers of its own to a source's magnet names each
  of them in an `x.added` parameter too, or writes an empty one when it added none. When the metadata says that the
  torrent is private (BEP 27) the engine takes those trackers away from it and turns its peer exchange off: libtorrent
  looks at the private flag only when it creates the torrent, so one born from a magnet kept exchanging peers. A torrent
  that is not private, or a magnet without marks, stays as it was.
- The saved URI is not changed: until the resume data are written it is the way back, and the marks take the trackers
  away again at each start. Added again without marks, a torrent keeps those it had.
- Before the metadata the added trackers have already seen the hash. Some clients, those on
  libtorrent and Transmission among them, never give a private torrent's metadata to a magnet (rTorrent does): a private
  torrent is best added from its `.torrent` file.
- The most protected case wins: a torrent of a public source added again with marks loses the trackers they name, also
  one its own magnet had.

## 0.4.0 - 2026-12-20

Out with the app's 1.7.0. The documents are brought up to the code: the C API reference (shares with subtitles, the
proxy, the upload gear, the recheck, the trackers taken away, every configuration key), the design notes on the
scheduler, the storage and the architecture, and the READMEs of the packages, until now the ones Flutter writes.

### Added — Trackers taken away from a torrent

#### Native engine

- **`remove_trackers`, `ss_remove_trackers`** (app SEC-33, BUG-868, DEC-1174): takes the trackers of a list given by the
  client away from a torrent, compared without case, spaces around them or a `/` at the end (`tracker_list.hpp`). They
  go from the torrent (`replace_trackers`), from the URI the engine keeps for it, which is the way back when the resume
  data cannot be read, and from its resume data, asked at once without `only_if_modified`; every other tracker and
  every other parameter of the magnet stays. The app adds public trackers to every magnet so that a swarm is found
  through Tor, and must not leave them on a torrent from a private source. A paused torrent announces nothing; a
  running one announces to the trackers left. `SS_ERR_INVALID_ARG` for a list that is not a JSON array of strings,
  `SS_ERR_NOT_FOUND` for a torrent the engine does not have.
- The URI is changed in place (`update_torrent_uri`): the torrent keeps its place in the start order, and one removed
  meanwhile does not come back. The resume data are written again only when something changed. The magnet keys read as
  trackers are libtorrent's: `tr`, and `tr.` followed by digits or by nothing.

### Changed — The person's pause takes the wait's panel away

#### `flutter_seekserve_ui`

- **A paused hold draws only its button** (app DEC-1056; `6021181`): a wait that goes on by itself shows its panel only
  for a film that wants to go. With the person's pause the panel of a hold of the host goes and the ▶ stays; a second
  tap brings it back. A stopped hold, which waits for the person's choice, keeps its panel, and one that stops during
  the pause shows it (`SsHoldOverlay.pauseHidesPanel`, off by default; `SsHoldOverlay.host` for the host's own hold).
  The app's own wait keeps its panel while the player is still by itself (a stream opened again at a seek): only over
  a hold of the host, where the pause is the person's, it goes with it.
- **`SsSubtitleHost.holding`**: whether a hold is on. `holdPaused` also changes as a hold starts (the player was still)
  and as it ends (forgotten); with `holding` a listener tells those from the person's pause and from back to waiting.
  **A new member of the interface: every implementation of `SsSubtitleHost` must add it.**
- **`SsHoldAction.backToWaiting`** (app DEC-1057): tapped while the wait is paused, such a way out also ends the pause,
  after its own work («Riprova»). Off by default.

### Added — A passenger the film waits for asks for its pieces

#### Native engine

- **`role=listener&need=1`** (app BUG-831, DEC-1080): a passenger read that finds the byte it asks for missing, sent
  only while the film waits for the passenger, gets its first `listener_need_pieces` missing pieces from there a
  deadline of `listener_need_deadline_ms`, outside the player's deadlines (`listener_need_pieces`,
  `StreamingScheduler::on_listener_need`), then the `503` as always. The player's position, its new place and its seek
  boost stay as they are. Each such read asks again. On the app's phone a listener waited 134 s for a piece nobody
  asked, while the film waited for it and the player's window was complete.
- **New config keys** `listener_need_pieces` (0 = never, as before) and `listener_need_deadline_ms`, read by the C API
  after the others; **`listener_needs`** in the status, how many reads asked.

Tests: `ListenerNeedTest.*` (5), four `StreamingSchedulerTest.APassengerNeed*`, four new
`HttpRangeServerPassengerTest` cases and `MultiFileTorrent.APassengerThatNeedsBytesGetsThemAskedWithoutMovingThePlayer`
(a piece about 8 s long on loopback: without the change the file's last piece had not come in 20 s), seen failing
first; `MultiFileTorrent.APassengerWithoutNeedAsksNothing`. The native library changes: rebuild it.

### Fixed — The subtitle tracks of a stream opened again

#### `flutter_seekserve_ui`

- **The host hears the subtitle tracks only for a loaded file** (app BUG-828; `6d0557d`): a player opening the stream
  again (an unstick, a seek far away) lists no track for a moment, and the host took the video for one without
  subtitles. `onSubtitleTracks` now waits, as `onAudioTracks` did, for a real video or audio track
  (`ssSubtitleTracksToTell`); a loaded file without subtitles still says so with an empty list.

### Fixed — The player's zeros while it opens the stream again

#### `flutter_seekserve_ui`

- **`SsPlayerTimeline`: where the player is, without the zeros of a stream opened again** (app BUG-835, BUG-836;
  `83b44eb`). media_kit's `open()` first stops the player, which says position 0 and length 0 before the new file is
  loaded; the subtitle host passed that 0 on as a jump to the beginning, and the ±10 s buttons counted from it (+10 s
  went to 0:00). The timeline passes on what the player says except those zeros, the late points of the old file and
  the 0:00 before a resumed film got to its starting point; meanwhile its `position` is where the player goes.
  `SsSubtitleHost.position`, the position reporter, the seek bar, the ±10 s buttons, the unstick and the error
  recovery read it. A seek while the stream opens again opens it again instead of queuing behind it.
- **`SsPositionReporter` loses `startAt` and `restartAt`** (now in the timeline): the reporter is fed what counts.
- **A reopen during another keeps what the first took** (`26a8a33`, `SsReopenMemory`): until the new file is loaded the
  stopped player says paused and automatic tracks, and a second reopen (two +10 s close together) opened paused and
  lost an external or no subtitle. The seek bar's cursor stays at the start while the length is not known.

Tests: 160 in `flutter_seekserve_ui`. Dart only: the native library is unchanged, and so is the version number.

## 0.3.0 - 2026-11-28

### Added — The player's wait, one panel for the host's holds and the app's own waits

#### `flutter_seekserve_ui`

- **A hold of the subtitle host has a button and a panel** (app DEC-988, DEC-1012; `2d0fe33`): during a hold the
  player's button is a pause inside a turning ring, as for a video that loads; a tap is a real pause, a second one goes
  back to waiting, and the video never goes on before the host lets it (the person's play no longer lets a hold go, app
  DEC-945 replaced). A play from elsewhere during a hold stops the video again; at the end the video goes on unless the
  person paused it. The panel says what to expect and offers the host's ways out; labels for the screen reader on the
  button and a live region on the message (`SsHoldButton`, `SsHoldOverlay`).
- **A stopped hold** (app DEC-1015; `dcfbd8b`): a hold the host marks stopped waits only for the person's choice, with
  no ring, no bar and no time left. The host can turn the subtitles off as the menu's «None» does
  (`SsSubtitleHost.turnOff`), without telling it as the person's choice of the film.
- **The app's own wait** (app DEC-1016; `5cb1b9e`): `SsVideoPlayer.appWait` draws the same panel for a wait the app
  names (the video that loads, Tor away) without pausing the video for it: the player goes on by itself when the data
  come. The ▶/⏸ of the controls has the ring during it (`SsWaitPlayButton`); the panel scrolls within the screen and its
  text grows at most 130 %.
- **`SsSubtitleHost.goOn`** (app DEC-1017; `c6135d9`): a way out that ends the hold and plays the video even when the
  person paused it.
- **`onSubtitleHost`** (app DEC-1018; `eefa540`): the host of each new player is handed to the app at once, before any
  tap, so a remembered subtitle choice goes on with the live host.
- **The video's audio tracks** are told to the host once the video is loaded (app DEC-1007; `97bdaff`).

### Fixed — The loading circle only for a film that wants to go

#### `flutter_seekserve_ui`

- A film the person paused while the player still loads no longer shows the loading circle (app BUG-806, DEC-1023;
  `85ab1b7`, `SsLoadingCircle`). Tests: 134 in `flutter_seekserve_ui`.

### Fixed — What each kind of peer gave and got, counted per connection

#### `seekserve-core`, `seekserve-serve`

- **One reader per connection** (app BUG-792; `85cd3fc`): the tally of a torrent's peers told connections apart by
  their remote address; behind a SOCKS5 proxy with proxy hostnames two web seeds on one port were taken for one peer
  connected again, and the bytes a connection gave after its last reading were lost when it closed. A session plugin
  (`peer_share_plugin`) now gives each torrent a `PeerShareBook` and each connection a reader, through libtorrent's
  public plugin API only; the book keeps no address. The sum of the groups is the torrent's `all_time_download` and
  `all_time_upload` (`UploadTap` on a local swarm).
- **A connection counts from where it stood when established** (`5c827d2`): libtorrent starts a connection to a peer
  it knew at that peer's earlier totals, which were counted again at each connection.
- **A status is a tick old at most** (`4bcaec1`): the engine's status asks the book, and each open connection is read
  at its next tick, not every `peer_share_interval` only. The diagnosis entry added meanwhile (`e0ebb5e`) is out again.

### Added — A passenger read that never leads the download

#### `seekserve-core`, `seekserve-serve`

- **`role=listener`** (app WORK-47, DEC-925): a GET of a stream with `&role=listener` gets only the bytes already here
  from where it asks (`206`, cut short where the first missing piece starts), or a `503` at once when the first byte is
  missing; it never waits for a download, never owns the stream's position and never reports to the scheduler, so a
  subtitle listener minutes ahead of the player does not pull the download away from it. `StreamSource::ready_bytes`
  says how many bytes in a row a read would return now (`ByteSource` from the pieces it has, `MkvSubtitleSource` through
  the file it rebuilds, a whole file up to its end). Tests: `HttpRangeServerPassengerTest` (5),
  `MkvSubtitleSource.ItSaysHowManyBytesAreReadyInARow`.

### Changed — The closes with no answer say why

#### `seekserve-serve`

- **Warnings** (app BUG-266, DEC-766): a connection closed before a whole request arrived, with nothing of it read, is a
  warning with the reason, whether the server was running and how many connections were active
  ("closed before a request: …"); a connection from an address other than the one a share serves is a warning too.
  Before, both were debug lines, which the app's system log does not show, while the client found its connection shut
  with no answer ("Broken pipe" in the app's first-data check).

### Changed — A subtitle not on the phone yet says so

#### `flutter_seekserve_ui`

- **Dimmed in the menu** (app BUG-278, DEC-763): a subtitle file of the torrent not on the phone yet (`pending`) is in
  the subtitle menu, dimmed and not choosable, with `SsStrings.subtitlePending` under its name ("Not available yet");
  before, it was left out until it arrived, and nobody knew it was coming. Test: `extra_subtitles_test.dart`.

### Fixed — A torrent's subtitles arrive with the start of a stream

#### `seekserve-core`, `seekserve-serve`

- **Subtitle files first** (app BUG-784, DEC-806; the file priorities taken back by DEC-810): `wanted_file_priorities`
  gave the torrent's subtitle files the top priority whatever else was wanted, which with forty of them brought the
  one the app waited for last; they are back at the reader's priority, and the app asks first for the one it waits
  for with `fetch_ends_ahead`, right after the file is chosen. `StartupFocus::begin` takes their pieces (`along`, kept by the engine in
  `TorrentState::subtitles`) to the top with the first bytes instead of the lowest priority with the rest; they do not
  keep the start with priority on. Before, a stream through one slow peer had none of them a minute after it began,
  while the player offered them from the start. The resume data stores them at the top; a restore takes them back to
  a download's priority, as before. Tests: `WantedFilePriorities.AReaderAloneIsWantedAsADownloadIsWithTheSubtitlesFirst`,
  `.ADownloadAloneIsWantedTheSameWay`, `StartupFocusTest.TheSubtitlesComeWithTheFirstBytes` (seen failing first),
  `.TheSubtitlesDoNotKeepItOn`, `.ASubtitleNobodyWantsStaysUnwanted`; `MultiFileTorrent.ResumeDataKeepsTheFilePrioritiesNotTheSelection`
  expects the stored priority at the top.

#### `seekserve-serve`, `flutter_seekserve`

- **A subtitle asked ahead has a deadline** (app DEC-811): `fetch_ends_ahead` of a subtitle file also sets a deadline on
  its missing pieces, so libtorrent asks several peers for them at once and drops the requests that are not urgent;
  a video asked ahead, the next episode, is as before. The status says `ends_ahead_urgent`. Test:
  `MultiFileTorrent.ASubtitleAskedAheadHasADeadline`.
- **The bytes of the pieces a file is in** (app DEC-811): each file not whole has `span_downloaded` and `span_size`
  (`span_bytes`), so a bar moves for a small file inside a big piece; `WantedFile.spanDownloaded`, `spanSize`. Tests:
  `SpanBytesTest.*`, more checks in `MultiFileTorrent.TheStatusSaysWhoHoldsAFileNotWhole`, which now sets the bytes
  `fetch_ends_ahead` asks for (with none it asked nothing there, and had passed by luck).
- **libtorrent's download queue copied at once**: its blocks point into storage of the whole session that the next
  queue, of any torrent, writes again; every `get_download_queue` takes one lock and copies what it needs
  (`blocks_there`), for the status and for `piece_stats` alike. Found by a review of the change above.
- **Who could send a file** (app BUG-784, DEC-809): in the status, each file not whole has `holders`, the connected
  peers that have every piece it still misses (`file_holders`, choking peers included); `WantedFile.holders` reads it.
  The app stops waiting for a subtitle file nobody has. Tests: `FileHoldersTest.*`,
  `MultiFileTorrent.TheStatusSaysWhoHoldsAFileNotWhole` (seen failing first), `models_test.dart`.

#### `flutter_seekserve_ui`

- **`SsVideoPlayer.pendingSubtitleFiles`**: the subtitle files the host knows are not on the device yet are left out
  of the menu, as choosing one would show nothing (app DEC-808). An "Arriving…" note with the file opening by itself
  when it came, tried first, was dropped (app DEC-807). Test in `test/extra_subtitles_test.dart`.

### Fixed — The subtitles button after a host choice

#### `flutter_seekserve_ui`

- **The tracks' `StreamBuilder` starts from `player.state.tracks`** (app BUG-785): selecting a host choice changes the
  subtitle configuration of the `Video` widget, which builds the controls again, and the subtitles button was gone
  until the video listed its tracks again, as `33e5b4b` fixed for the buffering, playing, position and duration.
  `ssHasSubtitleChoices` decides the button, counting the host's choices too. Test in `test/extra_subtitles_test.dart`.

### Added — Subtitles put into the file a TV share serves

#### `seekserve-core`, `seekserve-serve`, `seekserve-capi`

- **A TV share with subtitles** (C API `ss_open_share_with_subtitles`, `ss_open_file_share_with_subtitles`,
  `ss_get_share_subtitles`; app WORK-37 step 7, DEC-618, DEC-700): the app gives the lines of a subtitle file it has
  read (`SubtitleTrack`, checked by `checked_subtitle_track`), and a Matroska file is served rebuilt on the fly with
  them as its default `S_TEXT/UTF8` track, for a TV that shows only the subtitles inside the file. `MkvSubtitleSource`
  reads only the head of the file and its Cues (`read_mkv_structure`), lays out the rebuilt file
  (`build_mkv_subtitle_layout`): a small Cluster of lines before each Cluster the Cues name, timed no later than its
  cue (a TCL TV that finds a later one drops the Cues and reads from the start at every jump), the Tracks, SeekHead,
  Cues and Segment size rewritten, every Cluster of the original copied byte for byte. Its size and the place of
  every byte are known before any Cluster is read, so a TV can ask for any range and jump. Any other file, or one
  that cannot be rebuilt (no Cues, Clusters after the Cues, an unknown size…), is served as it is, and the share
  says why. `StreamSource` gets `prepare`, `preparing_range` and `file_offset`: the server waits for a source to be
  prepared as for a piece, tells the scheduler what it waits for, and reports a reader's place in the underlying file.

### Added — The next episode's start and end, fetched ahead

#### `seekserve-core`, `seekserve-serve`, `seekserve-capi`

- **`SeekServeEngine::fetch_ends_ahead`** (C API `ss_fetch_ends_ahead`; app BUG-231, DEC-678): the first and the last
  `startup_focus_bytes` of another file of the torrent go to the top priority while the reader's file plays, and stay
  wanted when the files' priorities are set again (`apply_ends_ahead` after `set_wanted_files` and after a start with
  priority), until that file is the reader's or the torrent goes. The status says `ends_ahead_file` and
  `ends_ahead_left`, its pieces not there yet. libtorrent keeps them in its part file and moves them into the file
  when the file is wanted. On the app's Pixel 4 a TV asked for the end of the next episode's MP4 right after its
  first bytes, and the torrent, its previous file whole, had lost its peers: the end came in 14.2 s, after the TV gave
  up. `file_end_pieces` and `with_pieces_first` (`seekserve-core`, `ends_ahead.hpp`) say which pieces and set them.

### Changed — The start of an MP4 asks for its end too

#### `seekserve-core`, `seekserve-serve`

- **`StartupFocus`** (app BUG-231): for a file that may keep its index at the end, MP4 or QuickTime by its extension
  (`keeps_index_at_end`: `.mp4`, `.m4v`, `.mov`), the file's last `startup_focus_bytes` go to the top priority with the
  first ones, and the start is over only when both are there. On the app's Pixel 4 a TV asked for the last piece of an
  MP4 right after its first bytes and waited 10.6 s for it before it played; another time it gave up after 15 s. The
  engine gives the focus the file's kind when the file is selected.

### Added — The piece a stuck reader waits for, asked first

#### `seekserve-core`, `seekserve-serve` and `seekserve-capi`

- **`SchedulerConfig::wait_focus_after`** (0 by default: as before; C API key `"wait_focus_after"`, seconds): a reader
  that waits for the same piece and gets no block of it that long, with a connected peer that has it and sends us blocks, gets that piece
  asked first: the engine clears the deadlines and sets only that piece's, so libtorrent cancels the peers' requests of
  other pieces; again after each such while (`WaitFocusWatch`). The status says `wait_kicks`. libtorrent asks a peer
  for a piece with a deadline only while the peer's queue is short, and through Tor the queue of pieces not due kept a
  piece a peer had from being asked for 75 s on the app's phone (app BUG-246, DEC-670). In `413484e` the key began the
  start with priority again from that piece (app DEC-669), which did not help on the phone: a piece with a deadline
  has the top priority already. A peer that has the piece counts only when it sends us blocks
  (`someone_sends_it`, `WaitPieceStats::peers_open`): with the only peer choking us, the piece was asked first every
  5 s for nothing on the app's phone, 9 times in 45 s (app BUG-247).

#### `flutter_seekserve`

- **`TorrentStatus.waitKicks`** reads the engine's `wait_kicks` (null from an older library), for the app's debug log
  (app BUG-246, DEC-671).

### Fixed — The player that stands on a seek after its first frame

#### `flutter_seekserve_ui`

- **`SsVideoPlayer.unstickAfter`** (null by default: as before) opens a local stream again, once, when the player has
  stood on a seek for that long after its first frame (`SsPlayerUnstick`, read from `SsPlayerMotion`,
  `ssReadPlayerMotion`). On Android media_kit switches the video output after the first frame and seeks; when mpv is
  reading ahead into a missing piece, the seeks queue behind that read and the screen stays black with the data on the
  phone (app BUG-246, DEC-669). The diagnostics get the stages `visible` and `unstuck` (`ssIsVisibleOutput`).

### Added — The video player's diagnostics

#### `flutter_seekserve_ui`

- **`SsVideoPlayer.diagnostics`** (`SsPlayerDiagnostics`, null by default) gives an app, for its debug log, mpv's
  messages and the player's errors with no address (`ssRedactPlayerLog`), the stages of each player with their times
  and a word when one is late (`SsPlayerLife`, `SsPlayerStage`), the player's state on request (`SsPlayerProbe`,
  `SsPlayerState`) and software decoding; `SsCappedLog` caps the lines (app BUG-238, BUG-239, DEC-662).

### Added — The piece a reader waits for, in the status

#### `seekserve-core` and `seekserve-serve`

- **`get_status_json`** (and `ss_get_status`), while a reader waits for a download, says the first piece missing from
  its position (app BUG-238, BUG-228, DEC-661): `wait_piece`, `wait_piece_peers`, `wait_piece_peers_open`,
  `wait_piece_blocks`, `wait_piece_done`, `wait_piece_asked`, `wait_piece_free`, `wait_piece_askers`,
  `wait_piece_slowest_kbs`, `wait_piece_fastest_kbs`, `wait_piece_still_ms` (`wait_piece_stats()`,
  `WaitPieceWatch`). No address goes out.

#### `flutter_seekserve`

- **`WaitPiece`**, from `TorrentStatus.waitPiece`: the same numbers, null when no reader waits.

### Added — What the piece reads did, in the status

#### `seekserve-core` and `seekserve-serve`

- **`get_status_json`** (and `ss_get_status`) says what the reads of a stream did, for the app's debug log (app
  BUG-238, DEC-660): `piece_asks`, `piece_repeats`, `piece_answers`, `piece_errors`, `piece_last_error`,
  `piece_late`, `piece_waiting`, `piece_oldest_wait_ms` (`TorrentPieceReader::stats()`); `disk_reads`,
  `read_timeouts`, `readers_waiting_download`, `readers_waiting_answer` (`ByteSource::stats()`); `range_requests`
  (`HttpRangeServer::requests()`); `alerts_dropped` (libtorrent's `alerts_dropped_alert`). No address, no file name.

#### `flutter_seekserve`

- **`StreamReads`**, from `TorrentStatus.reads`: the same numbers, null from an older library.

### Fixed — A piece read that never answers no longer stops the stream

#### `seekserve-core`

- **`TorrentPieceReader`** kept a request to `read_piece` on its way until it was answered (since the fix of the late
  answers): an answer that never came stopped the stream for good, and on the app's Pixel 4 a player waited with the
  whole file on disk (app BUG-238, DEC-659). A read that finds the piece still unanswered, with nobody else waiting
  for it, now asks again; a late answer is still the next read's.
- Tests: `TorrentPieceReaderTest.AReadOfAPieceWithNoAnswerAsksAgain`, `.AReadWhileAnotherWaitsAsksNoMore`,
  `.TheSecondAnswerOfAPieceAskedTwiceIsHarmless`.

### Added — The piece length and the start with priority in the status

#### `seekserve-serve`

- **`get_status_json`** (and `ss_get_status`) says `piece_length`, the bytes of each piece of the torrent (once it has
  its metadata), and `startup_focus`, whether the start of a stream with priority still holds the other pieces back
  (with a reader only): the app's debug log tells why the first bytes of a stream take long (app BUG-228).
- Test: `MultiFileTorrent.TheStatusSaysThePieceLengthAndTheStartWithPriority`.

#### `flutter_seekserve`

- **`TorrentStatus`** reads `pieceLength`, `startupFocus`, `pieceReads` and `pieceCacheHits`, null from an older
  library.

### Fixed — A piece read through libtorrent that takes longer than a wait

#### `seekserve-core`

- **`TorrentPieceReader`** forgot a request when a read stopped waiting, threw away the answer that came later and
  asked again at the next read: the stream server waits in slices of half a second, and a big piece (up to 16 MB in a
  pack) can take longer to read, so the read never ended and the player never started (seen on the app's Pixel 4
  with a pack of ten 1.9 GB episodes, app BUG-236, DEC-657). Now a request stays on its way and a late answer is the
  next read's, with no second request; an error nobody waits for is not kept (a later read, once the piece is there
  again, asks again); at most `kMaxIdlePieces` (8) pieces with nobody waiting are kept; `cancel()` lets them all go.
- Tests: `TorrentPieceReaderTest.ALateAnswerIsTheNextReadsWithOneRequest`, `.AReadWhileARequestIsOnItsWayAsksNoMore`,
  `.OnlyAFewAnswersNobodyTookAreKept`, seen failing first, and `.AnErrorNobodyWaitsForIsNotKept`.

### Fixed — A piece that arrives during a stream is read through libtorrent

#### `seekserve-core`, `seekserve-serve`, `seekserve-capi`

- **`ByteSource`** read a piece from the file as soon as libtorrent said it complete, but libtorrent checks a piece's
  hash from its store buffer (`mmap_disk_io`), before the piece is written to the file: read at that moment, the
  start of a file of a pack (the part of the piece shared with an unwanted file before it, which also goes to the part
  file) came back as zeros (app BUG-236, DEC-657; in the test pack 11,308 wrong bytes, right one second later).
  Now the pieces that arrive during the stream are read through libtorrent (`TorrentPieceReader`,
  `torrent_handle::read_piece` and its `read_piece_alert`, which also looks in the store buffer); the pieces that were
  there when the stream started are read from the file as before. A piece read is kept for the next chunks
  (`PieceCache`, up to `ServerConfig::piece_cache_bytes`, 16 MB by default, always at least one piece); a piece
  libtorrent says it does not have goes back to waiting (`PieceAvailabilityIndex::mark_incomplete`).
- The status of a torrent with a stream gets `piece_reads` and `piece_cache_hits`. The C API reads
  `"piece_cache_bytes"`, last.
- Tests: `PieceCacheTest.*` (4), `TorrentPieceReaderTest.*` (5), `ByteSourcePiecesTest.*` (5), seen failing against
  empty implementations first (but for the ones true before too); `MultiFileTorrent.TheStartOfAFileOfAPackIsRightWhileItDownloads`,
  seen failing first, two runs in two; `MultiFileTorrent.AStartWithPriorityGivesTheRightBytesAndTheWholeFile` reads
  from the start again.

### Added — The start of a stream with priority

#### `seekserve-core`, `seekserve-serve`, `seekserve-capi`

- **`StartupFocus`** (app BUG-228, DEC-656): when a reader starts or jumps farther than the hot window
  (`StreamingScheduler::on_range_request` now says so), the pieces of its first `startup_focus_bytes` go to the top
  priority and every other wanted piece to the lowest, never to zero (with nothing else wanted libtorrent would call
  the torrent finished, and the app's queue a download complete). It ends when those bytes are there or
  `startup_focus_timeout` passed (the tick checks), and the files' priorities are set again. Through Tor the peers'
  queues fill with pieces of the file that are not due, and the pieces a player waits for came one at a time behind
  them: on the app's phone 1.5 MB in 60 s with 13–14 peers and up to 334 kB/s.
- `SchedulerConfig::startup_focus_bytes` (default 0 = off, as before) and `startup_focus_timeout` (default 30 s); in
  the C API the keys `"startup_focus_bytes"` and `"startup_focus_timeout"` (seconds), read after every other key.
- Tests: `StartupFocusTest.*` (8) and `StreamingSchedulerTest.TheFirstRequestAndAFarJumpAreANewPlace`, seen failing
  against empty implementations first; `MultiFileTorrent.AStartWithPriorityGivesTheRightBytesAndTheWholeFile`.
- Found on the way: app BUG-236, fixed above.

### Fixed — Closing a share no longer stops the player's stream

#### `seekserve-serve`

- **`close_share`** of a torrent's share left the player of the phone without data for ever: the share borrows the
  stream (`ByteSource`) of the file a player reads, and stopping the share's server cancelled it for the player too,
  who then got no byte and retried in a loop (app WORK-37, seen on a Pixel 9 Pro taking the film back from the TV).
  The share's server now lets the stream go without cancelling it (`HttpRangeServer::detach_byte_source`); a file
  share still cancels its own `FileSource`.
- Tests: `EngineShareTest.ClosingAShareLeavesThePlayersStream`. Not run here (no toolchain in the session that
  wrote it): to run on the Mac.

### Added — Shares of a file on disk

#### `seekserve-core`, `seekserve-serve`, `seekserve-capi`

- **`open_file_share`** (`ss_open_file_share`): a share of a whole file on disk that is no torrent's, a download
  already complete, for the app's TV (app WORK-37, DEC-627): the same server and protections as `open_share`, with
  no torrent and no peer, so it also works while the session cannot reach the network (the app's DoH mode). Only a
  regular file inside the save path, once every link and `..` is resolved; the file is opened by its resolved path
  without following a last link, and held open (`FileSource`, `pread`), so what is read is the file that was
  checked. Closed with `close_share`.
- **`StreamSource`**: what a stream server reads a file through, now an interface: `ByteSource` (a torrent's file)
  and `FileSource` (a whole file) implement it.
- Tests: `FileSourceTest.*` (5), `EngineFileShareTest.*` (3), `CApiTest.FileShareNullArgs`,
  `.AFileShareOpensAFileOfTheSavePathOnly`. Written with the code, not seen failing first: two deliberate faults
  (no save path check; a cancel that does nothing) were each caught, then removed.

### Added — Shares: a file served to one device of the home network

#### `seekserve-serve`, `seekserve-capi`

- **`open_share` / `close_share`** (`ss_open_share`, `ss_close_share`): the file a player reads, served to one
  other device, a TV (app WORK-37, DEC-613), by a stream server of its own. It listens on the one address it is
  given (never a wildcard) and closes, without an answer, every connection that does not come from the one client
  address it is given (`ServerConfig::allowed_peer`). Its URL has a random share id and token (16 bytes each from
  `std::random_device`), never the torrent's info hash, which tells anyone what the video is, nor the engine's
  token. Its reads move the file's scheduler; it follows the file when it is selected again, answers 404 once the
  file is no longer the reader's, and lasts until `close_share` or `stop_server`. The control API stays on
  127.0.0.1. A stream URL on an IPv6 address has it in brackets.
- Tests: `EngineShareTest.*` (7), `HttpRangeServerLimitsTest.OnlyTheAllowedPeerIsServed`, `.TheAllowedPeerIsServed`,
  `.AnIpv6StreamUrlHasItsAddressInBrackets`, `CApiTest.ShareNullArgs`, `.ShareNotFound`,
  `.AShareOpensClosesAndTakesTheReadTimeoutKey`. Two deliberate faults (no address check; a share that does not
  follow its file) were each caught, then removed.
- `open_share` holds the shares' lock from its check that the servers run until the share is listed, so a
  `stop_server` or a new stream for the file at that moment cannot leave a share open after the stop or on the old
  stream (from an automated security review of the first version; not covered by a test).

### Fixed — Connections that hold a stream slot without moving

#### `seekserve-serve`, `seekserve-capi`

- **Stream server** (app BUG-88): `read_timeout` and `connection_timeout` never applied, because Asio's blocking
  calls wait in `poll()` whatever `SO_RCVTIMEO` and `SO_SNDTIMEO` say. A connection that sent no request, or a
  reader its client stopped reading, kept one of the `max_concurrent_streams` slots for good. Each connection's
  socket is now non-blocking underneath, and every wait for the client is a `poll()` in 500 ms slices that can
  end: the whole request has `read_timeout` to arrive, counted from the connection even if it comes a byte at a
  time; a write to the newest reader of a stream may wait `connection_timeout` (now 0 by default = no limit,
  which is what it was in fact, so a paused player keeps its connection); a reader that a newer request of its
  stream left behind is closed `stale_reader_timeout` (new, 0 = no limit) after the newer request took over,
  whatever its client reads meanwhile. A connection over the limit takes the
  place of the oldest reader left behind instead of being turned away: when the app's TV seeks it keeps up to four
  connections to the file (app WORK-37, DEC-609).
- C API keys `read_timeout`, `connection_timeout`, `stale_reader_timeout` (seconds), read after every other key.
- Tests: `HttpRangeServerLimitsTest.*` (9 for this, 7 seen failing first; the other 2 check that what was right
  stays so). Two of them (a request a byte at a time, a reader left behind that reads a little at a time) came
  from an automated security review of the first version, which measured each limit from the last byte.

### Fixed — What a player that leaves asked for

#### `seekserve-serve`

- **`want_files`** (`select_file`, `set_wanted_files`, `ss_set_wanted_files`): when the reader leaves, the requests it
  made and that have not come yet are cancelled (`cancel_requests`: a deadline set and taken away at once on a piece
  still wanted, which makes libtorrent cancel every request that is not time critical; the file priorities are set
  again afterwards). libtorrent kept them when the deadlines went or the file's priority dropped, and the peers went
  on sending: on the app's phone the file left kept coming for 5 to 10 seconds after the player closed, 3 with this
  (app BUG-201, P5-09, DEC-330).
- Test: `MultiFileTorrent.WhenThePlayerLeavesWhatItAskedForIsCancelled`, counting the cancels the seeder gets for the
  reader's pieces (none before the fix).

### Fixed — A torrent libtorrent put into error

#### `seekserve-serve`

- **Status** (`get_status_json`, `ss_get_status`): `torrent_error`, with `message` and `file` (libtorrent's index,
  or one of its negative values), when libtorrent put the torrent into error. libtorrent pauses such a torrent, and
  the status only said `paused` (app BUG-202, P6-04; app DEC-323). `error` still means a torrent the engine does
  not have.
- **`resume_torrent` / `start_torrent`** (`ss_resume_torrent`, `ss_start_torrent`): a torrent in error is checked
  again first (`force_recheck`), which clears the error and reads the files again. A plain resume left it in error,
  and `clear_error` alone checked the files against libtorrent's stat cache, which still held what made the error.
  The check lets the peers go; they come back after `min_reconnect_time`.
- Tests: `MultiFileTorrent.TheStatusSaysLibtorrentsError`, `.StartingATorrentInErrorTriesAgain`,
  `.ResumingATorrentInErrorTriesAgain` (a folder in a file's place puts the torrent into error).

## 0.2.0 - 2026-10-15

The first numbered release after 0.1.0: every change recorded below, up to `ac3c1a0`. The version is in `CMakeLists.txt`, `vcpkg.json`, `flutter_seekserve/pubspec.yaml` and `flutter_seekserve_ui/pubspec.yaml`.

### Added — Two wanted files per torrent

#### `seekserve-core` / `seekserve-serve`

- **`engine.hpp` / `engine.cpp`**: `set_wanted_files(id, reader, background)` asks for the file a player reads
  and the file that downloads behind it (`-1` for none). With both, the reader's file and the subtitles get
  libtorrent's top priority and the other the default one, so the video comes first and the file behind goes
  on by itself once the reader's is whole. The reader keeps its stream while only the file behind it changes;
  when it leaves, its stream ends, its deadlines are cleared and its file stops. `select_file(id, fi)` is still
  that file alone, with a new stream at every call.
- **Status** (`get_status_json`, `ss_get_status`): `files`, one entry for each file the torrent downloads, with
  `index`, `size`, `downloaded`, `complete` and, for the files asked for, `role` (`reader` or `background`).
  `selected_file` is the reader's file, or the background one when no player reads. `progress` still counts the
  wanted pieces of the whole torrent.
- **Resume data**: a torrent restored from its resume data comes back without the file a player was reading
  ahead of a download, and without the piece priorities deadlines left (`drop_reader_priorities`).

#### `seekserve-capi`

- **`seekserve_c.h` / `seekserve_c.cpp`**: new function `ss_set_wanted_files(engine, torrent_id, reader_file,
  background_file)` (19 functions).

#### Flutter FFI (`flutter_seekserve`)

- **`torrent_status.dart`**: `TorrentStatus.files` (`WantedFile`, `WantedFileRole`).
- **`seekserve_client.dart`**: `setWantedFiles(torrentId, readerFile:, backgroundFile:)`.
- **`bindings_generated.dart`**: manual FFI binding for `ss_set_wanted_files`; `native_header/seekserve_c.h`
  is the C header again.

### Fixed — Calls on a torrent that is being removed

- **`seekserve_c.cpp`**: no call lets a C++ exception out of the library. libtorrent throws on a handle whose
  torrent another thread removed between the engine's validity check and its call; a caller across the C
  boundary (the app's JNI, Dart FFI) cannot catch that, and the process would end. Such a torrent is now
  `SS_ERR_NOT_FOUND`; any other failure inside a call is `SS_ERR_IO`.
- **`engine.cpp`**: `get_status_json` answers `torrent not found` for a torrent removed while it asked, and
  choosing files (`select_file`, `set_wanted_files`) returns `torrent_not_found`.

---

### Added — Torrent Force Reannounce

#### `seekserve-serve`

- **`engine.hpp` / `engine.cpp`**: nuovo metodo `force_reannounce(const TorrentId& id)` che chiama
  `lt::torrent_handle::force_reannounce()` bypassando il backoff esponenziale di libtorrent verso i tracker.
  Utile quando SOCKS5/Tor è attivo e DHT è disabilitato: alla prima connessione i circuiti Tor non sono
  ancora cached; un reannounce periodico garantisce che il tracker announce avvenga non appena i circuiti
  sono disponibili.

#### `seekserve-capi`

- **`seekserve_c.h` / `seekserve_c.cpp`**: nuova funzione C API `ss_force_reannounce(engine, torrent_id)`.

#### Flutter FFI (`flutter_seekserve`)

- **`seekserve_client.dart`**: metodo `forceReannounce(String torrentId)`.
- **`bindings_generated.dart`**: binding FFI manuale per `ss_force_reannounce`.

---

### Added — Video Player: Local File Playback

#### Flutter UI (`flutter_seekserve_ui`)

- `SsVideoPlayer`: skip HTTP probe for `file://` URLs — `media_kit` handles
  local files natively, so the stream-availability check is unnecessary and
  would fail on non-HTTP schemes.

---

### Added — Video Player: Title and Back Button

#### Flutter UI (`flutter_seekserve_ui`)

- `SsVideoPlayer` / `_PlayerOverlay`:
  - `title` parameter — optional title displayed in the top-left corner of the
    overlay, with ellipsis overflow for long text.
  - `onBack` parameter — optional callback that renders a back arrow button in
    the top-left corner; triggers `_onInteraction()` to reset the auto-hide timer.
  - Top bar layout changed: back arrow + title on the left, track selector
    buttons on the right (with `Spacer` when no title is provided).

---

### Fix — use-after-free in HttpRangeServer (arm64/Android 16 crash)

#### `seekserve-serve`

- **`http_range_server.hpp`:** `HttpRangeServer` now inherits from
  `std::enable_shared_from_this<HttpRangeServer>` to allow safe capture in
  detached threads.
- **`http_range_server.cpp` — `do_accept()`:** the async-accept lambda and the
  detached `handle_connection` thread now capture a `shared_ptr<HttpRangeServer>`
  via `shared_from_this()` instead of a raw `this` pointer. This prevents a
  use-after-free (Data Abort, ISS 0x06) on arm64 when `stop_server()` destroys
  the `HttpRangeServer` while an active connection thread still holds references
  to `sources_mu_`, `sources_`, `range_callback_`, and `auth_token_`.

#### `seekserve-serve` (engine)

- **`engine.hpp` / `engine.cpp`:** `http_server_` changed from
  `unique_ptr<HttpRangeServer>` to `shared_ptr<HttpRangeServer>` so that
  `shared_from_this()` is valid at construction time.

**Impact:** real use-after-free bug eliminated. Android 16 ships with MTE (Memory
Tagging Extensions) enabled on Pixel 9 Pro which reliably detects dangling pointer
accesses that silently succeeded on older devices. Note: the "Connection refused"
symptom observed on Pixel 9 Pro (Android 16, arm64-v8a) during testing was
ultimately traced to a separate Android 16 bug in `libfuse_jni.so`
(`NodeTracker::CheckTracked()`) triggered when the `:torrent_service` process opened
files on the FUSE-backed external storage path — fixed on the app side by switching
`save_path` to internal storage (`filesDir`).

---

### Security — libtorrent session hardening and shared auth utilities

#### `seekserve-core`

- **0.0.0.0 listen interface restored:** `listen_interfaces` reverted to
  `0.0.0.0:port,[::0]:port` — loopback-only binding broke DHT and outbound
  peer connections. LAN exposure is mitigated by separately disabling UPnP/NAT-PMP/LSD.
- **LAN discovery disabled:** UPnP, NAT-PMP, and LSD are explicitly disabled to
  prevent broadcasting the engine's presence on the local network.
- **Peer encryption: `pe_enabled` (not forced):** both inbound and outbound policies
  set to `pe_enabled` with `pe_rc4` preferred; plaintext accepted as fallback.
  `pe_forced` was rejecting ~15–25% of peers (old clients, seedboxes without MSE)
  causing very low download speeds. Privacy guaranteed by `anonymous_mode`,
  spoofed `user_agent`/`peer_fingerprint`, and DoH/Tor at the transport layer.
- **Anonymous mode:** `anonymous_mode = true` suppresses the client version in the
  BEP-10 extension handshake, uses a generic user-agent toward HTTP trackers, and
  omits private IPs from announces.
- **User-agent spoofing:** `user_agent` overridden to `"Mozilla/5.0"` to prevent
  client fingerprinting at the tracker layer.
- **BEP-10 version suppression:** `handshake_client_version` set to `""` — the
  version field is omitted entirely from the extension handshake.
- **Peer ID spoofing:** `peer_fingerprint` set to `"-UT3600-"` (µTorrent 3.6.0.0),
  replacing the default `-lt{ver}-` prefix that identifies libtorrent.

#### `seekserve-serve`

- **`auth_utils.hpp` (new):** shared header in `include/seekserve/` exposing
  `constant_time_compare()` and `extract_token()` as `inline` functions in the
  `seekserve` namespace, removing duplication between `control_api_server.cpp`
  and `http_range_server.cpp`.
- **`control_api_server.cpp`:** removed local `constant_time_compare` and
  `extract_token` implementations; now includes `auth_utils.hpp`.
- **`http_range_server.cpp`:** same deduplication; auth check updated to use
  `extract_token(req)` from the shared header.

---

### Changed — Android build: configurable ABI list

The Android build scripts (`build-android.sh`, `build-flutter-natives.sh`) now
read the target ABIs from the `SEEKSERVE_ANDROID_ABIS` environment variable
(space-separated). Default is `arm64-v8a armeabi-v7a`, dropping x86_64 (emulator
only, ~208 MB unstripped) from the default set.

To include x86_64:
```
SEEKSERVE_ANDROID_ABIS="arm64-v8a armeabi-v7a x86_64" ./scripts/build-flutter-natives.sh android
```

### Fixed — Android build script: cross-platform NDK detection

`scripts/build-flutter-natives.sh` hardcoded a macOS-only path
(`$HOME/Library/Android/sdk/ndk/`) and a `darwin-x86_64` prebuilt directory
for `llvm-strip`. On Linux the `ls` glob returned exit code 1, causing the
script to abort (due to `set -euo pipefail`) after a successful compilation,
before the `.so` files were copied to the output directory.

The NDK detection now follows the same priority order used by
`build-android.sh`: `ANDROID_NDK_HOME` env var → `ANDROID_HOME/ndk/` →
macOS SDK fallback. The `llvm-strip` prebuilt directory is selected based on
the host OS (`linux-x86_64` or `darwin-x86_64`), and stripping is silently
skipped when the tool is not found.

### Added — Video Player: Audio & Subtitle Track Selector

In-player track selection for audio streams and subtitles (both embedded and
external sidecar files from the torrent).

#### Flutter UI (`flutter_seekserve_ui`)

- `SsTrackSelector` — bottom-sheet modal listing audio/subtitle tracks with
  the currently active one highlighted; exported from the package.
- `SsVideoPlayer` / `SsVideoControls`:
  - Audio-track button (top-right overlay) — visible when ≥ 2 audio tracks
    exist; opens `SsTrackSelector` and calls `player.setAudioTrack()`.
  - Subtitle button (top-right overlay) — visible when embedded subtitle
    tracks or external subtitle files are present; supports:
    - "Off" option (sets `SubtitleTrack.no()`).
    - Embedded tracks (by container ID).
    - External `.srt`/`.vtt`/`.ass`/`.ssa` files streamed over HTTP.
  - `torrentFiles`, `streamUrlBuilder`, `onFileSelectRequested` parameters
    added to `SsVideoPlayer` and `SsVideoControls` to supply file metadata
    and URL generation for external subtitle loading.
  - Format-retry: on "failed to recognize file format" / "invalid data"
    errors (torrent not yet buffered), the player silently retries after
    4 seconds instead of showing an error.

#### Flutter Plugin (`flutter_seekserve`)

- `FileInfo.isSubtitle` — true for `.srt`, `.vtt`, `.ass`, `.ssa`.
- `FileInfo.isAudio` — true for `.mp3`, `.flac`, `.ogg`, `.wav`, `.aac`.

---

### Added — Torrent Pause/Resume

Full-stack pause/resume support across the entire SDK, from the C++ engine to the Flutter UI.

#### C++ Engine (`seekserve-serve`)

- `SeekServeEngine::pause_torrent(id)` / `resume_torrent(id)` — delegates to
  `lt::torrent_handle::pause()` / `resume()` and fires SSE events
  (`torrent_paused`, `torrent_resumed`).
- `"paused"` boolean field added to status JSON output (`get_status_json()`)
  using `lt::torrent_flags::paused`.

#### Control API (`seekserve-serve`)

- `POST /api/torrents/{id}/pause` — pauses a torrent.
- `POST /api/torrents/{id}/resume` — resumes a paused torrent.
- `GET /api/torrents/{id}/status` response now includes `"paused": true|false`.

#### C API (`seekserve-capi`)

- `ss_pause_torrent(engine, torrent_id)` — pauses a torrent's download and upload.
- `ss_resume_torrent(engine, torrent_id)` — resumes a previously paused torrent.

#### Flutter Plugin (`flutter_seekserve`)

- `SeekServeClient.pauseTorrent(String)` / `resumeTorrent(String)` via FFI.
- `TorrentStatus.isPaused` field (parsed from `json['paused']`, defaults to `false`).
- `TorrentPaused` / `TorrentResumed` event classes in `SeekServeEvent`.

#### Flutter UI (`flutter_seekserve_ui`)

- `SsTorrentManager.pauseTorrent()` / `resumeTorrent()` / `togglePause()`.
- Play/pause icon button on `SsTorrentTile` (torrent list).
- Pause/Resume button on `SsTorrentDetail` (detail view).
- Badge shows `"PAUSED"` with dedicated color when torrent is paused.

#### Flutter App (`flutter_seekserve_app`)

- `onTogglePause` callback wired in `HomeScreen` and `TorrentDetailScreen`.

#### Tests

- 6 new C API tests: null engine, null id, not found, and full
  pause→verify→resume→verify lifecycle.
- 4 new Dart model tests: `isPaused` parsing and `TorrentPaused`/`TorrentResumed`
  event parsing.

### Fixed — Use-After-Free Crash (SIGSEGV in `is_span_complete`)

Crash on Android (Pixel 4, API 33) inside
`PieceAvailabilityIndex::is_span_complete()`, called from `ByteSource::read()`
on an HTTP connection thread during active streaming.

**Root cause:** `ByteSource` holds non-owning references (`&`) to
`PieceAvailabilityIndex` and `ByteRangeMapper`, which are owned by
`TorrentState`. When `remove_torrent()` destroyed the `TorrentState`, the
`shared_ptr<ByteSource>` still held by `HttpRangeServer` kept the `ByteSource`
alive with dangling references. An HTTP thread calling `read()` would then
dereference destroyed objects.

**Fix:**

- **`HttpRangeServer`**: added `remove_byte_source(torrent_id, file_index)` and
  `remove_byte_sources_for_torrent(torrent_id)` to safely cancel and remove
  sources before their backing state is destroyed. `stop()` now clears the
  sources map after cancelling.
- **`SeekServeEngine::remove_torrent()`**: removes ByteSources from
  `HttpRangeServer` *before* erasing the `TorrentState`, ensuring no HTTP thread
  can access destroyed `avail_` or `mapper_` references.
- **`SeekServeEngine::select_file()`**: cleans up the previous file selection's
  ByteSource from `HttpRangeServer` before replacing the `TorrentState`.
- **`ByteSource::read()`**: reordered the condition-variable predicate to check
  `cancelled_` *before* `avail_.is_span_complete()`, closing a race window where
  a waking thread could access a dangling `avail_` reference before seeing the
  cancellation flag.

#### Files changed

| File | Change |
|------|--------|
| `seekserve-serve/include/seekserve/http_range_server.hpp` | Added `remove_byte_source()`, `remove_byte_sources_for_torrent()` |
| `seekserve-serve/src/http_range_server.cpp` | Implemented removal methods; `sources_.clear()` in `stop()` |
| `seekserve-serve/src/engine.cpp` | Reordered `remove_torrent()`; added old-source cleanup in `select_file()` |
| `seekserve-core/src/byte_source.cpp` | Predicate reorder: check `cancelled_` before `avail_` |
