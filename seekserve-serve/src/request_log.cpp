#include "seekserve/request_log.hpp"

#include "seekserve/logger.hpp"

#include <string>

namespace seekserve {

namespace {

// The longest header told as it came: a few ranges.
constexpr std::size_t kLongestRange = 64;

// `header` if it is a range, or a few: it is the client's text.
std::string_view shown(std::string_view header) {
    if (header.empty()) return "without a range";
    constexpr std::string_view kUnit = "bytes=";
    const bool range = header.size() <= kLongestRange && header.substr(0, kUnit.size()) == kUnit &&
                       header.substr(kUnit.size()).find_first_not_of("0123456789-, ") ==
                           std::string_view::npos;
    return range ? header : "an unreadable range";
}

}  // namespace

void RequestLog::tell(std::string_view method, std::string_view range, unsigned status,
                      Clock::time_point now) {
    {
        std::lock_guard lock(mu_);
        if (!minute_ || now - *minute_ >= std::chrono::minutes(1)) {
            minute_ = now;
            told_ = 0;
        }
        if (told_ > per_minute_ || per_minute_ <= 0) return;
        ++told_;
        if (told_ > per_minute_) {
            logger::warn("HttpRangeServer: no more requests told this minute, after {}", per_minute_);
            return;
        }
    }
    // Warnings: the system log, the only one of a phone, has nothing below
    // them (app BUG-266).
    if (status == 0) {
        logger::warn("HttpRangeServer: {} {} not answered", method, shown(range));
    } else {
        logger::warn("HttpRangeServer: {} {} answered {}", method, shown(range), status);
    }
}

}  // namespace seekserve
