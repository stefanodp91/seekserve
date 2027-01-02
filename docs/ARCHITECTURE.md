# SeekServe Architecture

## Overview

SeekServe is a C++ SDK for torrent-based video streaming over HTTP. It downloads torrent content, serves it via an HTTP Range server on loopback, and provides intelligent piece scheduling for smooth playback. Supports both standard BitTorrent and WebTorrent (WebRTC) peers via libtorrent + libdatachannel; the mobile builds leave WebTorrent out (`SEEKSERVE_ENABLE_WEBTORRENT=OFF`), because WebRTC ignores the SOCKS5 proxy.

## Modules

```
SeekServeEngine (facade)
├── TorrentSessionManager     → owns lt::session, add/remove torrents
│   └── AlertDispatcher       → dedicated thread, pop_alerts() loop
├── MetadataCatalog           → torrent → file list, file selection
├── PieceAvailabilityIndex    → lock-free atomic bitfield per torrent
├── ByteRangeMapper           → HTTP byte ranges → piece spans
├── StreamingScheduler        → set_piece_deadline() for hot/lookahead/seek
├── StartupFocus, WaitFocus   → the first bytes of a stream first; a piece waited for too long, alone
├── ListenerNeed              → pieces for a passenger the film waits for
├── ByteSource                → read(offset, len) with piece-wait blocking
│   ├── WrittenPieces         → which pieces are in the file: written, and the file in its place
│   └── PieceReader, PieceCache → a piece just arrived read through libtorrent, before it is on disk
├── OfflineCacheManager       → SQLite index (cache_entries + torrents), LRU quota, torrent URIs and resume data
├── PeerShareBook, UploadTap  → who gave and got how much; how much the engine shares
├── HttpRangeServer           → Beast HTTP, /stream/{id}/{fileIndex}; one more for each share (a TV)
│   ├── RequestLog            → what the server is asked and what it answers, in the log
│   ├── MkvSubtitleSource, Mp4MkvFile → a shared file rebuilt with subtitles inside
│   └── Mp4ChapterlessSource → a shared MP4 without the text track of its chapters
└── ControlApiServer          → Beast HTTP, REST JSON API
```

## Libraries

| Library | Module | Purpose |
|---|---|---|
| `seekserve-core` | Static lib | Torrent engine, scheduling, availability, mapping, offline cache |
| `seekserve-serve` | Static lib | HTTP servers, engine facade |
| `seekserve-capi` | Shared lib (.so/.dylib) | C API for FFI (Flutter, etc.) |
| `seekserve-demo` | Executable | CLI demo |

## Dependencies

| Library | Source | Purpose |
|---|---|---|
| libtorrent | Git submodule (`extern/libtorrent`, a commit of RC_2_1) | Torrent protocol, piece management |
| libdatachannel | Submodule of libtorrent | WebRTC data channels for WebTorrent |
| Boost (individual) | vcpkg | Asio, Beast, utility libs |
| SQLite3 | vcpkg | Offline cache database |
| nlohmann_json | vcpkg | JSON serialization |
| BoringSSL | `vcpkg-ports/` | TLS and hashes for libtorrent |
| OpenSSL | vcpkg | In place of BoringSSL, only with WebTorrent |

## Thread Model

### 4 Thread Domains

1. **libtorrent internal** — network I/O, disk I/O. Never touched directly.
2. **AlertDispatcher thread** — Dedicated thread running `pop_alerts()` in a loop. Dispatches typed alerts to registered handlers. Handlers must not block. When libtorrent says that its queue was full, the engine asks again what the lost alerts would have said (`engine_dropped_alerts.cpp`, app #595).
3. **Boost.Asio io_context** — Runs HTTP servers (accept loops), tick timer. Thread-per-connection for long-running streams.
4. **Caller thread** — Creates engine, calls public API.

### Synchronization

| Component | Guard | Pattern |
|---|---|---|
| PieceAvailabilityIndex | `vector<atomic<bool>>` | Each piece can become complete or incomplete. The owner coordinates index reset and lifetime. |
| MetadataCatalog | `std::mutex` | Alert thread writes, user thread reads |
| StreamingScheduler | `std::mutex` | Alert + HTTP threads both access |
| ByteSource::read() | `condition_variable` | HTTP thread waits, alert thread signals |
| OfflineCacheManager | `std::mutex` | SQLite WAL mode for concurrent access |
| WrittenPieces | `std::mutex` | Alert thread writes, HTTP threads read; one for each torrent, found under `written_mu_` |
| The engine's stream server | `std::mutex` | `http_server_mu_`: replaced at each start, read as a copy of the pointer (app #686) |
| Start and stop of the servers | `std::mutex` | `lifecycle_mu_`: one at a time, taken before any other |
| The choice of files | `std::mutex` | `choice_mu_`: one at a time, and none while the servers that start give the streams again; after `lifecycle_mu_`, before the shares' and the states' (app #702) |
| Engine states/events | `std::mutex` | Separate mutexes for states_, event_cb_, the shares and the resume data |

## Data Flow

### Streaming Request

1. Player sends `GET /stream/{id}/{fi}?token=XXX` with `Range: bytes=X-Y`
2. HttpRangeServer parses range, looks up ByteSource
3. RangeCallback notifies StreamingScheduler → sets piece deadlines
4. ByteSource::read() maps bytes to pieces, waits for availability
5. PieceAvailabilityIndex checked (lock-free atomics)
6. If pieces available: read, in 64KB chunks, from disk or through libtorrent for a piece just arrived
7. If not: the response waits, in slices, for as long as the client stays connected; a passenger read (`role=listener`) gets `503` instead

### Piece Completion

1. libtorrent downloads piece, fires `piece_finished_alert`
2. AlertDispatcher calls handler on its dedicated thread
3. Handler: `WrittenPieces::on_verified()` (the piece is there, not known to be in the file until the next flush)
4. Handler: `PieceAvailabilityIndex::mark_complete()` (atomic)
5. Handler: `ByteSource::notify_piece_complete()` (cv notify)
6. Handler: `StreamingScheduler::on_piece_complete()` (update state)

### Torrent Persistence

1. `add_torrent()` saves URI to SQLite `torrents` table
2. `remove_torrent()` deletes URI from `torrents` table before session removal, and the rows of the files when they are deleted too
3. Engine constructor reads the `torrents` table and adds each torrent again: from its resume data, paused, when `resume_data` is on; else from its URI, running
4. Failed restores are cleaned up (stale entries removed from DB)

## Design Decisions

- **Thread-per-connection**: VLC sends concurrent requests during seek. Async Beast would block on ByteSource::read() anyway.
- **Piece availability**: Each flag uses atomic compare-exchange so duplicate notifications count once. When libtorrent cannot supply a piece, `ByteSource` marks it incomplete again and the reader waits. See `ByteSourcePiecesTest.APieceTheLibraryDoesNotHaveGoesBackToWaiting`.
- **Two ways to read a piece**: from the file once libtorrent has flushed it there (`WrittenPieces`: its `piece_finished_alert` before a `cache_flushed_alert`, app #582) and has the file in its place: while nobody wants a file its pieces go to the part file, and they are moved when it is wanted (`file_prio_alert`); through `read_piece()` until then (`piece_cache_bytes`).
- **Separate io_context**: Engine owns its own io_context rather than sharing with libtorrent, for clean lifecycle.
- **removed_ids_ set**: Guards alert handlers against late alerts for already-removed torrents, avoiding race with session manager.
- **libtorrent, a fixed commit of RC_2_1**: its maintenance branch, where its fixes come first; a commit and not the branch, so that a build is always the same. What 2.1 changed by default is set back in `measured_settings.cpp`, where the app was measured with other values. Needed for WebTorrent support (WebRTC via libdatachannel), which is built only with `SEEKSERVE_ENABLE_WEBTORRENT=ON`.
- **Backend-centralized persistence**: Torrent URIs persisted in C++ SQLite, not Flutter/Dart. Works for all consumers (Flutter, REST, CLI).
