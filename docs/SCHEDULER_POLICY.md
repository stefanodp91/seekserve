# Streaming Scheduler Policy

## Overview

The StreamingScheduler controls piece download priority using libtorrent's `set_piece_deadline()` API. It optimizes for low-latency streaming and fast seek response.

With startup focus enabled, a new reader primes the initial deadlines at file selection. The first HTTP request still determines the requested position. MP4, MOV and M4V files longer than two pieces reserve one deadline for the final piece when the budget allows. At 125 ms it falls between the first two hot deadlines. Completion, leaving the first piece or a passenger taking the lead retires that reservation.

During regular refills the picker receives up to 32 imminent deadlines as suggestions. It still checks peer availability, allowed-fast pieces and partial downloads. See the [streaming measurements](../README.md#streaming-performance).

## Piece Priority Zones

When a Range request arrives, pieces are categorized into zones:

```
[--- hot window ---][--- lookahead ---][--- background ---]
     100-300ms           2000ms+       the file's priority
```

### Hot Window
- **Size**: `hot_window_pieces` (default: 5) pieces from the current playhead on
- **Deadline**: Short, 100 ms for the first and 50 ms more for each after it
- **Purpose**: Ensure data is available for immediate playback

### Lookahead
- **Size**: `lookahead_pieces` (default: 20) pieces beyond the hot window
- **Deadline**: Longer, 2000 ms for the first and 200 ms more for each after it
- **When**: only while a piece of the hot window is missing, a seek boost is on or earlier deadlines are pending: with none, a new deadline makes libtorrent cancel every request under way
- **Purpose**: Pre-fetch upcoming data to prevent stalls

### Background
- Remaining file pieces have no deadline and keep their file's priority: 4 for a file alone, 7 for the reader's file with another one behind it, 4 for that one
- During a startup focus they go to priority 1, and back when it ends
- Downloaded opportunistically for offline availability

## Seek Boost

When the playhead jumps by more than `hot_window_pieces`:

1. All existing deadlines are cleared
2. Hot window is temporarily expanded by `seek_boost_pieces` (default: 10)
3. Boost duration: `seek_boost_duration_ms` (default: 3000ms)
4. After boost expires, window returns to normal size

## The start of a stream

Off by default, set by the host (app BUG-228, BUG-231, BUG-246):

- **Startup focus** (`startup_focus_bytes`, `startup_focus_timeout`): when a reader starts or jumps far, the pieces of its first so many bytes come first and every other wanted piece last, until they are there or the time passed. For an MP4 the last so many bytes come first too, where its index may be.
- **Wait focus** (`wait_focus_after`): a reader that gets no block of the piece it waits for, for this long, gets that piece asked alone, again after each such while, as long as a connected peer that has it sends us blocks.

## A passenger

A read with `role=listener` (something that follows the film, as a subtitle generator) never moves the playhead nor its deadlines. With `need=1`, sent only while the film waits for it, its first `listener_need_pieces` missing pieces get `listener_need_deadline`, outside the player's budget (app BUG-831). While no reader ever came, the passenger leads: its pieces are the only ones with a deadline, for `listener_lead` after its last such read (app BUG-895).

## Two wanted files

With `ss_set_wanted_files` the reader's file has the deadlines and a higher priority; the file behind it downloads at a lower one and takes over when the first is whole.

## Deadline Budget

Maximum concurrent deadline pieces: `deadline_budget` (default: 30). This prevents libtorrent from thrashing when too many pieces have deadlines.

Set by the host (app BUG-897), `urgent_horizon` keeps it lower on a slow download: only the pieces it brings in that long are urgent, at least `urgent_floor_bytes` of them and never fewer than two. libtorrent asks for no block of the first urgent piece while its peers' queues hold more than two seconds of the others, so from slow peers thirty at once complete none; a fast download, or a film of a high bitrate, needs them all. The speed is the torrent's at the last tick, so the limit comes down a few seconds after a collapse. The seek boost has only the room this limit leaves it.

A piece past the end of the window loses its deadline and gets its file's priority again; one behind the playhead keeps it until a jump, as another reader may wait for it. A piece of the startup focus released so waits behind the rest of the focus until that ends.

## Stream Modes

The scheduler operates in three modes with automatic switching:

The deadlines are set again at each Range request and at each tick, in every mode. What changes is how many pieces have one, always within the budget. No mode holds a response back.

### Streaming-First (default)
- The hot window and the lookahead as configured

### Download-Assist
- The lookahead is twice as long

### Download-First
- The hot window is half as long, never under three pieces, and the lookahead as long as it

## Mode Switching Criteria

Evaluated every 1 second via `tick()`. A tick with the playhead's piece missing adds one to `stall_count`; one with it there, or a change of mode, takes it back to zero.

| From | To | Condition |
|------|----|-----------|
| streaming-first | download-assist | `stall_count >= stall_count_threshold` (3) |
| download-assist | download-first | download rate < `min_sustained_rate` (500 KB/s) and `stall_count >= 2 × stall_count_threshold` |
| download-assist | streaming-first | contiguous bytes from the playhead >= `min_contiguous_bytes` (2 MB) and `stall_count == 0` |
| download-first | download-assist | contiguous bytes from the playhead >= `min_contiguous_bytes` |

## Configuration

All parameters are in `SchedulerConfig`:

```cpp
struct SchedulerConfig {
    int hot_window_pieces = 5;
    int lookahead_pieces = 20;
    int seek_boost_pieces = 10;
    int deadline_budget = 30;
    std::chrono::milliseconds urgent_horizon{0};  // 0 = always deadline_budget
    int64_t urgent_floor_bytes = 2'621'440;
    int seek_boost_duration_ms = 3000;
    int64_t min_contiguous_bytes = 2 * 1024 * 1024;
    int stall_count_threshold = 3;
    double min_sustained_rate = 500'000;

    std::int64_t startup_focus_bytes = 0;            // 0 = off
    std::chrono::milliseconds startup_focus_timeout{30000};
    std::chrono::milliseconds wait_focus_after{0};   // 0 = never
    int listener_need_pieces = 0;                    // 0 = never
    std::chrono::milliseconds listener_need_deadline{0};
    std::chrono::milliseconds listener_lead{30000};
};
```
