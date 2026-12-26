#include "seekserve/written_pieces.hpp"

#include <algorithm>

namespace seekserve {

void WrittenPieces::on_verified(PieceIndex piece) {
    if (piece < 0) return;
    std::lock_guard lock(mu_);
    const auto i = static_cast<std::size_t>(piece);
    if (i >= pieces_.size()) pieces_.resize(i + 1, State::unknown);
    pieces_[i] = State::verified;
}

void WrittenPieces::on_flushed() { move_all(State::verified, State::written); }

void WrittenPieces::on_file_error() { move_all(State::verified, State::unknown); }

void WrittenPieces::forget() {
    std::lock_guard lock(mu_);
    pieces_.clear();
}

bool WrittenPieces::has(PieceIndex piece) const {
    std::lock_guard lock(mu_);
    return piece >= 0 && static_cast<std::size_t>(piece) < pieces_.size() &&
           pieces_[static_cast<std::size_t>(piece)] == State::written;
}

bool WrittenPieces::any_waits() const {
    std::lock_guard lock(mu_);
    return std::find(pieces_.begin(), pieces_.end(), State::verified) != pieces_.end();
}

void WrittenPieces::move_all(State from, State to) {
    std::lock_guard lock(mu_);
    std::replace(pieces_.begin(), pieces_.end(), from, to);
}

} // namespace seekserve
