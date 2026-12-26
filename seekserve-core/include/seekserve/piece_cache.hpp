#pragma once

#include <cstddef>
#include <cstdint>
#include <list>
#include <mutex>
#include <optional>

#include "seekserve/piece_reader.hpp"
#include "seekserve/types.hpp"

namespace seekserve {

// The pieces read through libtorrent, kept for the next chunks of the same
// piece (app BUG-236, DEC-657): the server sends a piece in 64 KB chunks.
// At most `max_bytes`, except for the pieces two readers are in: the player
// and the passenger of the subtitles in two pieces that do not fit together
// would take each other's away, and read a whole piece at every chunk (app
// #577, DEC-1252). The newest always stays, even bigger than the limit.
class PieceCache {
public:
    explicit PieceCache(std::int64_t max_bytes);

    std::optional<PieceBuffer> get(PieceIndex piece);
    void put(PieceIndex piece, PieceBuffer buffer);
    // The last read of the piece ended at this byte of it. At its end the
    // reader is done with it, unless another one is still behind.
    void read_up_to(PieceIndex piece, std::int64_t end);
    // Lets everything go, and keeps nothing from here on: a read under way
    // may still end.
    void close();
    std::int64_t bytes() const;

private:
    struct Kept {
        PieceIndex piece;
        PieceBuffer buffer;
        bool used = true;  // since the last put
        bool read_to_the_end = false;
    };
    using Pieces = std::list<Kept>;

    // How many pieces in use stay over the limit.
    static constexpr std::size_t kInUseOverTheLimit = 2;

    Pieces::iterator find(PieceIndex piece);
    Pieces::iterator let_go(Pieces::iterator it);
    void make_room();

    std::int64_t max_bytes_;
    mutable std::mutex mu_;
    Pieces pieces_;  // most recent first
    std::int64_t bytes_ = 0;
    bool closed_ = false;
};

} // namespace seekserve
