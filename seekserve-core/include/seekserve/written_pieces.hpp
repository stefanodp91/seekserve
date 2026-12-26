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
//
// Written is not yet in the file: a piece that comes while nobody wants its
// file goes to libtorrent's part file, and to the file once that is wanted.
class WrittenPieces {
public:
    // piece_finished_alert: verified, maybe not written yet.
    void on_verified(PieceIndex piece);
    // cache_flushed_alert, and torrent_checked_alert: the pieces verified
    // until now are in the files.
    void on_flushed();
    // file_error_alert: a write may have failed, and libtorrent takes back the
    // piece. `had`: the pieces it has now, by index. Whether one known here is
    // not among them.
    bool on_file_error(const std::vector<bool>& had);
    // file_prio_alert: the files libtorrent now writes to and has moved the
    // pieces of the part file to, by index. The others are not in place.
    void on_files_in_place(std::vector<bool> files);
    // The files are checked again: nothing is known of them.
    void forget();

    // Whether `file` has its bytes of the piece.
    bool has(PieceIndex piece, FileIndex file) const;
    // Whether a verified piece may still have to be written.
    bool any_waits() const;
    // Whether a piece verified once may not be written: it waits, or its write
    // failed and it has not come again.
    bool any_in_doubt() const;

private:
    enum class State : std::uint8_t { unknown, verified, written, lost };

    mutable std::mutex mu_;
    std::vector<State> pieces_;
    std::vector<bool> in_place_;
};

} // namespace seekserve
