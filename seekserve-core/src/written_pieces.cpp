#include "seekserve/written_pieces.hpp"

#include <algorithm>
#include <utility>

namespace seekserve {

void WrittenPieces::on_verified(PieceIndex piece) {
    if (piece < 0) return;
    std::lock_guard lock(mu_);
    const auto i = static_cast<std::size_t>(piece);
    if (i >= pieces_.size()) pieces_.resize(i + 1, State::unknown);
    pieces_[i] = State::verified;
}

void WrittenPieces::on_flushed(lt::time_point when) {
    std::lock_guard lock(mu_);
    if (when <= doubted_) return;
    std::replace(pieces_.begin(), pieces_.end(), State::verified, State::written);
}

bool WrittenPieces::on_file_error(const std::vector<bool>& had) {
    std::lock_guard lock(mu_);
    bool any = false;
    for (std::size_t i = 0; i < pieces_.size(); ++i) {
        if (pieces_[i] == State::unknown || (i < had.size() && had[i])) continue;
        pieces_[i] = State::lost;
        any = true;
    }
    return any;
}

void WrittenPieces::on_files_in_place(std::vector<bool> files) {
    std::lock_guard lock(mu_);
    in_place_ = std::move(files);
}

void WrittenPieces::doubt(const std::vector<bool>& had, lt::time_point when) {
    std::lock_guard lock(mu_);
    if (had.size() > pieces_.size()) pieces_.resize(had.size(), State::unknown);
    for (std::size_t i = 0; i < pieces_.size(); ++i) {
        if (i < had.size() && had[i]) {
            pieces_[i] = State::verified;
        } else if (pieces_[i] != State::lost) {
            pieces_[i] = State::unknown;
        }
    }
    doubted_ = when;
}

void WrittenPieces::lose(const std::vector<PieceIndex>& pieces) {
    std::lock_guard lock(mu_);
    for (const PieceIndex piece : pieces) {
        if (piece < 0) continue;
        const auto i = static_cast<std::size_t>(piece);
        if (i >= pieces_.size()) pieces_.resize(i + 1, State::unknown);
        pieces_[i] = State::lost;
    }
}

void WrittenPieces::forget() {
    std::lock_guard lock(mu_);
    pieces_.clear();
}

bool WrittenPieces::has(PieceIndex piece, FileIndex file) const {
    std::lock_guard lock(mu_);
    if (piece < 0 || static_cast<std::size_t>(piece) >= pieces_.size()) return false;
    if (file < 0 || static_cast<std::size_t>(file) >= in_place_.size()) return false;
    return pieces_[static_cast<std::size_t>(piece)] == State::written &&
           in_place_[static_cast<std::size_t>(file)];
}

bool WrittenPieces::any_waits() const {
    std::lock_guard lock(mu_);
    return std::find(pieces_.begin(), pieces_.end(), State::verified) != pieces_.end();
}

bool WrittenPieces::any_in_doubt() const {
    std::lock_guard lock(mu_);
    return std::any_of(pieces_.begin(), pieces_.end(), [](State state) {
        return state == State::verified || state == State::lost;
    });
}

} // namespace seekserve
