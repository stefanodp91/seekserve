#pragma once

#include <atomic>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

#include "seekserve/stream_source.hpp"

namespace seekserve {

/// The MP4 of `inner` without the text track of its chapters, for a TV that
/// takes it for a subtitle and shows "Chapter 1" over the film (app #645).
/// The file keeps its size and every byte its place: only the types of the
/// boxes of that track become `free`. They are looked for once, at the first
/// read that may touch the moov, and never waited for: with a part of the
/// moov still to download, as for a file that is no MP4, the file goes as it
/// is from then on, and the TV waits no longer than without this.
class Mp4ChapterlessSource final : public StreamSource {
public:
    explicit Mp4ChapterlessSource(std::shared_ptr<StreamSource> inner);

    Result<std::vector<std::uint8_t>> read(std::int64_t offset, std::int64_t len,
                                           std::chrono::milliseconds wait) override;
    PieceIndex piece_at(std::int64_t offset) const override;
    std::int64_t bytes_to_piece_end(std::int64_t offset) const override;
    // Cancels `inner` too: the source it wraps is the share's.
    void cancel() override;
    std::int64_t file_size() const override;
    std::int64_t ready_bytes(std::int64_t offset, std::int64_t len) const override;
    Result<void> prepare(std::chrono::milliseconds wait) override;
    std::optional<ByteRange> preparing_range() const override;
    std::int64_t file_offset(std::int64_t offset) const override;
    std::optional<std::string> content_type() const override;

private:
    // Looks for the boxes to change, unless bytes before `end` cannot be
    // among them.
    Result<void> look(std::int64_t end, std::chrono::milliseconds wait);

    const std::shared_ptr<StreamSource> inner_;

    std::mutex look_mu_;  // one look at a time
    // Where the moov cannot start before, while its place is not known yet.
    std::atomic<std::int64_t> moov_after_{0};
    // Written before looked_, never after.
    std::vector<std::int64_t> types_;
    std::atomic<bool> looked_{false};
};

}  // namespace seekserve
