#pragma once

#include <chrono>
#include <mutex>
#include <optional>
#include <string_view>

namespace seekserve {

// What a client asks a stream server and what it is answered, a line each: a
// TV that never starts shows there whether it asks at all (app #630). Never
// the path, which names the stream, nor who asks.
class RequestLog {
public:
    using Clock = std::chrono::steady_clock;

    // At most so many lines a minute, and one that says there were more; 0 =
    // none.
    explicit RequestLog(int per_minute) : per_minute_(per_minute) {}

    // `range`: the Range header as it came, empty without one. `status`: of
    // the answer, 0 when the connection ends without one.
    void tell(std::string_view method, std::string_view range, unsigned status,
              Clock::time_point now = Clock::now());

private:
    const int per_minute_;
    std::mutex mu_;
    std::optional<Clock::time_point> minute_;  // when the one being counted began
    int told_ = 0;
};

}  // namespace seekserve
