#pragma once

#include <cstdint>
#include <mutex>
#include <vector>

#include "seekserve/types.hpp"

namespace seekserve {

// Which pieces of a torrent are in its files (app #582). libtorrent has a
// piece once its hash passes, and its blocks may still wait to be written; of
// a whole torrent it does not say which. What tells is the order of its
// alerts: a flush of the torrent's cache waits for every write asked before
// it and holds back the hashes after it, so a piece whose
// piece_finished_alert comes before a cache_flushed_alert is written.
// A lost alert only leaves a piece out: it is then read through libtorrent.
class WrittenPieces {
public:
    // piece_finished_alert: verified, maybe not written yet.
    void on_verified(PieceIndex piece);
    // cache_flushed_alert, and torrent_checked_alert: the pieces verified
    // until now are in the files.
    void on_flushed();
    // file_error_alert: a write may have failed, no flush tells whose.
    void on_file_error();
    // The files are checked again: nothing is known of them.
    void forget();

    bool has(PieceIndex piece) const;
    // Whether a verified piece may still have to be written.
    bool any_waits() const;

private:
    enum class State : std::uint8_t { unknown, verified, written };

    // Every piece in `from` goes to `to`.
    void move_all(State from, State to);

    mutable std::mutex mu_;
    std::vector<State> pieces_;
};

} // namespace seekserve
