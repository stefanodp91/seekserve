# Security

## Loopback Binding

Both HTTP servers bind to `127.0.0.1` by default. This prevents remote access to the streaming and control endpoints.

## Token Authentication

### Stream Server
- Token passed as query parameter, `?token=<value>`, or as `Authorization: Bearer <token>`, which comes first
- Validated using constant-time comparison to prevent timing attacks
- Missing or invalid token returns `403 Forbidden`

### Control API
- Token accepted via `Authorization: Bearer <token>` header or `?token=` query param
- With a token configured, all endpoints require it (except CORS preflight OPTIONS)

### Where the token comes from
- The host gives it, `auth_token` in the engine config JSON: a random one, new at each start. The engine makes none by itself
- **Without it, or with an empty one, no request is checked**: any program of the device can read the streams and use the control API
- Only the shares have a token of their own, made by the engine (below)

## Connection Limits

- **Stream server**: `max_concurrent_streams` (default: 4) — an excess connection takes the
  place of the oldest reader a newer request of its stream left behind, or is rejected
- **Control API**: Hard limit of 20 concurrent connections; a client that does not send its whole request, or stops
  taking in the answer, is closed within `read_timeout` (app #599)
- Stream server waits (app BUG-88): a request must arrive within `read_timeout` (30 s); a
  reader left behind is closed after `stale_reader_timeout`, the newest reader after
  `connection_timeout` (both 0 = no limit by default). `SO_RCVTIMEO` and `SO_SNDTIMEO`,
  set before, had no effect on Asio's blocking calls

## Shares (app WORK-37)

- A share is a stream server for one device of a network (a TV): it listens on the one
  address it is given (never `0.0.0.0` or `::`) and closes, without an answer, any
  connection that does not come from the one client address it is given
- Its URL carries neither the torrent's info hash nor the engine's token: a random share
  id and token (16 bytes each, `std::random_device`, a fresh value each time)
- A file share (`ss_open_file_share`) serves only a regular file inside the save path, links
  and `..` resolved first; anything else is refused. The file is held open from the check on
- The client address check is no authentication (an address can be forged on the same
  network): the token is. Over plain HTTP, whoever can read the network sees the URL and
  the video

## Request Size Limits

- Control API does not take a request body over 1 MB: the answer is `413`, and the connection is
  closed. Up to 16 MB more of that body are read and thrown away, so that the client gets the answer

## Proxy

- `ss_engine_create` gives no engine when the configuration cannot be read, when a proxy key has the wrong type, or when a
  key that begins with `proxy` is there without `proxy_enabled`: it would go on the network without its proxy (app #596)
- `ss_set_proxy` leaves the proxy as it is unless it is told `"enabled"`
- WebRTC does not go through the SOCKS5 proxy: leave WebTorrent out of the build when every connection must

## Logging Safety

- Auth tokens are never logged
- URLs containing `?token=` are sanitized in log output to `?token=***`
- The code of a torrent (its info hash) is `<id>` in every line, whatever the level (app #602); a file that does not open is
  not named (app #600)
- A configuration that cannot be read is not quoted
- The requests of a stream server are told without their path, ids, token or the client's address (app #630)
- Log levels configurable: debug, info, warn, error

## Memory Safety

- C API uses `new char[]` / `delete[]` for library-owned strings
- Callers must use `ss_free_string()` to deallocate
- Null checks on all C API entry points (return `SS_ERR_INVALID_ARG`)
- `ss_add_torrent()` never writes past its output buffer: an ID that does not fit is not given, the buffer is left empty
  and the call is `SS_ERR_INVALID_ARG`. 65 bytes are enough for any; with a length of 0 the buffer is not touched

## Thread Safety

- Lock-free atomics for piece availability; a piece can go back to missing (files checked again, a failed write)
- Mutex-protected state maps with minimal critical sections
- `removed_ids_` set prevents use-after-free from late alert callbacks
- Alert dispatcher stopped before member destruction in engine destructor
