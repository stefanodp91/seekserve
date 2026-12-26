#include "seekserve/piece_cache.hpp"

#include <algorithm>
#include <iterator>
#include <utility>

namespace seekserve {

PieceCache::PieceCache(std::int64_t max_bytes) : max_bytes_(max_bytes) {}

std::optional<PieceBuffer> PieceCache::get(PieceIndex piece) {
    std::lock_guard lock(mu_);
    auto it = find(piece);
    if (it == pieces_.end()) return std::nullopt;
    it->used = true;
    pieces_.splice(pieces_.begin(), pieces_, it);
    return pieces_.front().buffer;
}

void PieceCache::put(PieceIndex piece, PieceBuffer buffer) {
    std::lock_guard lock(mu_);
    if (closed_) return;
    if (auto it = find(piece); it != pieces_.end()) let_go(it);
    bytes_ += buffer.size;
    pieces_.push_front(Kept{piece, std::move(buffer)});
    make_room();
    std::for_each(std::next(pieces_.begin()), pieces_.end(), [](Kept& k) { k.used = false; });
}

void PieceCache::read_up_to(PieceIndex piece, std::int64_t end) {
    std::lock_guard lock(mu_);
    if (auto it = find(piece); it != pieces_.end()) it->read_to_the_end = end >= it->buffer.size;
}

void PieceCache::close() {
    std::lock_guard lock(mu_);
    closed_ = true;
    pieces_.clear();
    bytes_ = 0;
}

std::int64_t PieceCache::bytes() const {
    std::lock_guard lock(mu_);
    return bytes_;
}

PieceCache::Pieces::iterator PieceCache::find(PieceIndex piece) {
    return std::find_if(pieces_.begin(), pieces_.end(),
                        [piece](const Kept& k) { return k.piece == piece; });
}

PieceCache::Pieces::iterator PieceCache::let_go(Pieces::iterator it) {
    bytes_ -= it->buffer.size;
    return pieces_.erase(it);
}

// The newest is never looked at. First the pieces no reader is in, from the
// least recently used, then that one of those in use.
void PieceCache::make_room() {
    for (auto it = pieces_.end(); bytes_ > max_bytes_ && it != std::next(pieces_.begin());) {
        --it;
        if (!it->used || it->read_to_the_end) it = let_go(it);
    }
    while (bytes_ > max_bytes_ && pieces_.size() > kInUseOverTheLimit) {
        let_go(std::prev(pieces_.end()));
    }
}

} // namespace seekserve
