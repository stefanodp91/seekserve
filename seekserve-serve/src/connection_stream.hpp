#pragma once

#include <cerrno>
#include <chrono>
#include <cstddef>
#include <functional>
#include <utility>

#include <poll.h>

#include <boost/asio/error.hpp>
#include <boost/asio/ip/tcp.hpp>
#include <boost/system/system_error.hpp>

#include "seekserve/http_range_server.hpp"

namespace seekserve {

// How long a wait for a client lasts before its limits are looked at again.
inline constexpr std::chrono::milliseconds kWaitSlice{500};

// Waits until the socket is ready for `events`, asking `keep_waiting`, with
// how long it has waited, between slices. False when it said to stop.
inline bool wait_ready(int fd, short events,
                       const std::function<bool(std::chrono::steady_clock::duration)>& keep_waiting) {
    const auto since = std::chrono::steady_clock::now();
    for (;;) {
        pollfd p{fd, events, 0};
        int r = ::poll(&p, 1, static_cast<int>(kWaitSlice.count()));
        // Ready, closed or failed: the next call on the socket says which.
        if (r > 0 || (r < 0 && errno != EINTR)) return true;
        if (!keep_waiting(std::chrono::steady_clock::now() - since)) return false;
    }
}

inline bool would_block(const boost::system::error_code& ec) {
    return ec == net::error::would_block || ec == net::error::try_again;
}

// The socket of one connection, non-blocking underneath, for Beast and Asio's
// blocking calls: each wait for the client goes through wait_ready, so it can
// end. Asio's own blocking calls wait in poll() without a limit, whatever
// SO_RCVTIMEO and SO_SNDTIMEO say (app BUG-88). The policies are also asked,
// with a zero wait, before every read and write: a client that sends or
// reads a byte at a time never makes a wait long, and must not outlive a
// limit that counts from elsewhere.
class ConnectionStream {
public:
    using Clock = std::chrono::steady_clock;
    using Policy = std::function<bool(Clock::duration)>;

    ConnectionStream(tcp::socket& socket, Policy keep_reading, Policy keep_writing)
        : socket_(socket)
        , keep_reading_(std::move(keep_reading))
        , keep_writing_(std::move(keep_writing)) {}

    template <typename Buffers>
    std::size_t read_some(const Buffers& buffers, boost::system::error_code& ec) {
        for (;;) {
            if (!keep_reading_(Clock::duration::zero())) {
                ec = net::error::timed_out;
                return 0;
            }
            auto n = socket_.read_some(buffers, ec);
            if (!would_block(ec)) return n;
            if (!wait_ready(socket_.native_handle(), POLLIN, keep_reading_)) {
                ec = net::error::timed_out;
                return 0;
            }
        }
    }

    template <typename Buffers>
    std::size_t read_some(const Buffers& buffers) {
        boost::system::error_code ec;
        auto n = read_some(buffers, ec);
        if (ec) throw boost::system::system_error(ec);
        return n;
    }

    template <typename Buffers>
    std::size_t write_some(const Buffers& buffers, boost::system::error_code& ec) {
        for (;;) {
            if (!keep_writing_(Clock::duration::zero())) {
                ec = net::error::timed_out;
                return 0;
            }
            auto n = socket_.write_some(buffers, ec);
            if (!would_block(ec)) return n;
            if (!wait_ready(socket_.native_handle(), POLLOUT, keep_writing_)) {
                ec = net::error::timed_out;
                return 0;
            }
        }
    }

    template <typename Buffers>
    std::size_t write_some(const Buffers& buffers) {
        boost::system::error_code ec;
        auto n = write_some(buffers, ec);
        if (ec) throw boost::system::system_error(ec);
        return n;
    }

private:
    tcp::socket& socket_;
    Policy keep_reading_;
    Policy keep_writing_;
};

}  // namespace seekserve
