#pragma once

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <set>
#include <utility>
#include <vector>

#include "mkv_test_support.hpp"
#include "seekserve/stream_source.hpp"

namespace seekserve::mkvtest {

// A file in memory whose pieces arrive when the test says so.
class PieceSource final : public StreamSource {
public:
    static constexpr std::int64_t kPiece = 16384;

    explicit PieceSource(Bytes data) : data_(std::move(data)) {}

    void lose(std::int64_t from, std::int64_t to) {
        for (auto p = from / kPiece; p <= to / kPiece; ++p) missing_.insert(p);
    }
    void arrive() { missing_.clear(); }
    // Its bytes come only to who waits this long for them.
    void answer_after(std::chrono::milliseconds wait) { answer_after_ = wait; }

    Result<std::vector<std::uint8_t>> read(std::int64_t offset, std::int64_t len,
                                           std::chrono::milliseconds wait) override {
        if (cancelled) return make_error_code(errc::cancelled);
        longest_wait = std::max(longest_wait, wait);
        auto end = std::min<std::int64_t>(offset + len, static_cast<std::int64_t>(data_.size()));
        for (auto p = offset / kPiece; p <= (end - 1) / kPiece; ++p) {
            if (!missing_.count(p)) continue;
            longest_wait_for_missing = std::max(longest_wait_for_missing, wait);
            return make_error_code(errc::timeout_waiting_for_piece);
        }
        if (wait < answer_after_) return make_error_code(errc::timeout_waiting_for_piece);
        return Bytes(data_.begin() + offset, data_.begin() + end);
    }
    std::int64_t ready_bytes(std::int64_t offset, std::int64_t len) const override {
        auto end = std::min<std::int64_t>(offset + len, static_cast<std::int64_t>(data_.size()));
        auto at = offset;
        while (at < end && !missing_.count(at / kPiece)) at = std::min(end, (at / kPiece + 1) * kPiece);
        return std::max<std::int64_t>(0, at - offset);
    }
    PieceIndex piece_at(std::int64_t offset) const override { return static_cast<PieceIndex>(offset / kPiece); }
    std::int64_t bytes_to_piece_end(std::int64_t offset) const override { return kPiece - offset % kPiece; }
    void cancel() override { cancelled = true; }
    std::int64_t file_size() const override { return static_cast<std::int64_t>(data_.size()); }

    bool cancelled = false;
    std::chrono::milliseconds longest_wait{0};
    std::chrono::milliseconds longest_wait_for_missing{0};

private:
    std::chrono::milliseconds answer_after_{0};
    Bytes data_;
    std::set<std::int64_t> missing_;
};

}  // namespace seekserve::mkvtest
