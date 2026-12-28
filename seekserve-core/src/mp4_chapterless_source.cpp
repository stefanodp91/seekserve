#include "seekserve/mp4_chapterless_source.hpp"

#include <algorithm>
#include <array>
#include <string>

#include "seekserve/logger.hpp"
#include "seekserve/mp4_structure.hpp"

namespace seekserve {

namespace {

// The type of a box every reader skips.
constexpr std::array<std::uint8_t, 4> kFree{'f', 'r', 'e', 'e'};
constexpr auto kTypeSize = static_cast<std::int64_t>(kFree.size());

}  // namespace

Mp4ChapterlessSource::Mp4ChapterlessSource(std::shared_ptr<StreamSource> inner) : inner_(std::move(inner)) {}

Result<void> Mp4ChapterlessSource::look(std::int64_t end, std::chrono::milliseconds wait) {
    if (looked_.load(std::memory_order_acquire) || end <= moov_after_.load()) return {};
    std::lock_guard lock(look_mu_);
    if (looked_.load(std::memory_order_acquire) || end <= moov_after_.load()) return {};

    std::optional<std::int64_t> missing;
    Mp4Read read = [&](std::int64_t offset, std::int64_t len) -> Result<std::vector<std::uint8_t>> {
        if (inner_->ready_bytes(offset, len) < len) {
            missing = offset;
            return make_error_code(errc::timeout_waiting_for_piece);
        }
        return inner_->read(offset, len, wait);
    };
    std::string why;
    auto types = read_mp4_chapter_boxes(read, inner_->file_size(), why);
    if (types) {
        types_ = std::move(types).value();
        if (!types_.empty()) logger::info("Mp4ChapterlessSource: the text track of the chapters is left out");
    } else if (missing) {
        // The boxes are read in order: the moov is not before this one.
        moov_after_.store(*missing);
        if (end <= *missing) return {};
        logger::info("Mp4ChapterlessSource: served as it is: the moov is not all here");
    } else if (types.error() != make_error_code(errc::invalid_argument)) {
        return types.error();  // here, but its answer is slow, or cancelled
    } else {
        logger::info("Mp4ChapterlessSource: served as it is: {}", why);
    }
    looked_.store(true, std::memory_order_release);
    return {};
}

Result<std::vector<std::uint8_t>> Mp4ChapterlessSource::read(std::int64_t offset, std::int64_t len,
                                                             std::chrono::milliseconds wait) {
    if (offset < 0 || len < 0) return make_error_code(errc::invalid_argument);
    // First the bytes asked for, which the device waits for anyway: a moov
    // whose head is still to come may be all here by then.
    auto got = inner_->read(offset, len, wait);
    if (!got) return got;
    auto& bytes = got.value();
    const auto end = offset + static_cast<std::int64_t>(bytes.size());
    if (auto looked = look(end, wait); !looked) return looked.error();
    if (!looked_.load(std::memory_order_acquire)) return got;
    auto type = std::upper_bound(types_.begin(), types_.end(), offset - kTypeSize);
    for (; type != types_.end() && *type < end; ++type) {
        for (std::int64_t i = std::max(*type, offset); i < std::min(*type + kTypeSize, end); ++i) {
            bytes[static_cast<std::size_t>(i - offset)] = kFree[static_cast<std::size_t>(i - *type)];
        }
    }
    return got;
}

// The rest is the inner source's.

Result<void> Mp4ChapterlessSource::prepare(std::chrono::milliseconds wait) { return inner_->prepare(wait); }

std::optional<ByteRange> Mp4ChapterlessSource::preparing_range() const { return inner_->preparing_range(); }

std::int64_t Mp4ChapterlessSource::file_offset(std::int64_t offset) const { return inner_->file_offset(offset); }

std::optional<std::string> Mp4ChapterlessSource::content_type() const { return inner_->content_type(); }

std::int64_t Mp4ChapterlessSource::ready_bytes(std::int64_t offset, std::int64_t len) const {
    return inner_->ready_bytes(offset, len);
}

PieceIndex Mp4ChapterlessSource::piece_at(std::int64_t offset) const { return inner_->piece_at(offset); }

std::int64_t Mp4ChapterlessSource::bytes_to_piece_end(std::int64_t offset) const {
    return inner_->bytes_to_piece_end(offset);
}

void Mp4ChapterlessSource::cancel() { inner_->cancel(); }

std::int64_t Mp4ChapterlessSource::file_size() const { return inner_->file_size(); }

}  // namespace seekserve
