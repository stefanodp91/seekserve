// Clients that hold a connection of the control API without moving. Before,
// the server waited for each of them without limit, and twenty of them kept
// every request out. Offline: no torrent, and a session behind a proxy on a
// closed port.

#include <gtest/gtest.h>

#include <unistd.h>

#include <chrono>
#include <filesystem>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include <boost/asio/connect.hpp>
#include <boost/asio/io_context.hpp>
#include <boost/asio/ip/tcp.hpp>
#include <boost/asio/write.hpp>

#include "seekserve/control_api_server.hpp"

namespace seekserve {
namespace {

namespace net = boost::asio;
using tcp = net::ip::tcp;
using namespace std::chrono_literals;

constexpr int kSlots = 20;  // the connections it serves at once
constexpr std::size_t kMaxBody = 1024 * 1024;  // of a request

class ControlApiLimitsTest : public ::testing::Test {
protected:
    void SetUp() override {
        dir_ = std::filesystem::temp_directory_path() /
               ("seekserve_control_limits_" + std::to_string(::getpid()));
        std::filesystem::create_directories(dir_);
        SessionConfig session;
        session.save_path = dir_.string();
        session.enable_webtorrent = false;
        session.proxy.enabled = true;
        session.proxy.hostname = "127.0.0.1";
        session.proxy.port = 1;
        sessions_ = std::make_unique<TorrentSessionManager>(session);
        CacheConfig cache;
        cache.db_path = (dir_ / "cache.db").string();
        cache_ = std::make_unique<OfflineCacheManager>(cache);
        range_server_ = std::make_shared<HttpRangeServer>(ioc_, ServerConfig{});
        api_ = std::make_unique<ControlApiServer>(ioc_, *sessions_, catalog_, *range_server_,
                                                  *cache_, "tok", 1s);
        auto started = api_->start(0);
        ASSERT_TRUE(started.ok());
        port_ = started.value();
        io_thread_ = std::thread([this] { ioc_.run(); });
    }

    void TearDown() override {
        api_->stop();
        ioc_.stop();
        if (io_thread_.joinable()) io_thread_.join();
        api_.reset();
        std::filesystem::remove_all(dir_);
    }

    // A connection that has sent `text` and waits.
    tcp::socket client(const std::string& text = "") {
        tcp::socket socket(clients_);
        socket.open(tcp::v4());
        socket.set_option(net::socket_base::receive_buffer_size(16 * 1024));
        socket.connect(tcp::endpoint(net::ip::make_address("127.0.0.1"), port_));
        if (!text.empty()) net::write(socket, net::buffer(text));
        return socket;
    }

    // Whether the server closes the connection, or answers, within `limit`.
    static bool moves(tcp::socket& socket, std::chrono::milliseconds limit) {
        socket.non_blocking(true);
        const auto until = std::chrono::steady_clock::now() + limit;
        while (std::chrono::steady_clock::now() < until) {
            char byte;
            boost::system::error_code ec;
            socket.read_some(net::buffer(&byte, 1), ec);
            if (ec != net::error::would_block) return true;
            std::this_thread::sleep_for(20ms);
        }
        return false;
    }

    static std::string request(const std::string& path) {
        return "GET " + path + " HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer tok\r\n\r\n";
    }

    // Some 5 MB of file names, in the answer to /api/cache.
    void fill_the_index() {
        std::vector<FileInfo> files(15'000);
        for (std::size_t i = 0; i < files.size(); ++i) {
            files[i].index = static_cast<FileIndex>(i);
            files[i].path = std::to_string(i) + std::string(180, 'x');
            files[i].size = 1;
        }
        cache_->on_torrent_added("large", files);
    }

    // The status line; empty when the server closed the connection.
    std::string answer(const std::string& path = "/api/torrents") {
        return status_line(client(request(path)));
    }

    // The same to a POST with a body of `size` bytes, all of them sent as
    // long as the server takes them.
    std::string answer_to_body(std::size_t size) {
        auto socket = client("POST /api/torrents HTTP/1.1\r\nHost: 127.0.0.1\r\n"
                             "Authorization: Bearer tok\r\nContent-Length: " +
                             std::to_string(size) + "\r\n\r\n");
        boost::system::error_code ec;
        net::write(socket, net::buffer(std::string(size, 'x')), ec);
        return status_line(std::move(socket));
    }

    static std::string status_line(tcp::socket socket) {
        std::string text;
        char some[512];
        boost::system::error_code ec;
        while (!ec) text.append(some, socket.read_some(net::buffer(some), ec));
        return text.substr(0, text.find("\r\n"));
    }

    std::filesystem::path dir_;
    net::io_context ioc_;
    net::io_context clients_;
    std::unique_ptr<TorrentSessionManager> sessions_;
    MetadataCatalog catalog_;
    std::unique_ptr<OfflineCacheManager> cache_;
    std::shared_ptr<HttpRangeServer> range_server_;
    std::unique_ptr<ControlApiServer> api_;
    std::uint16_t port_ = 0;
    std::thread io_thread_;
};

TEST_F(ControlApiLimitsTest, SilentClientsDoNotKeepTheOthersOut) {
    std::vector<tcp::socket> silent;
    for (int i = 0; i < kSlots; ++i) silent.push_back(client());
    for (auto& socket : silent) ASSERT_TRUE(moves(socket, 5s));

    EXPECT_EQ(answer(), "HTTP/1.1 200 OK");
}

// The whole request has the time, not each byte of it.
TEST_F(ControlApiLimitsTest, ARequestInDribsIsClosedToo) {
    auto slow = client("GET /api/torrents HTTP/1.1\r\n");
    bool closed = false;
    for (int i = 0; i < 25 && !closed; ++i) {
        boost::system::error_code ec;
        net::write(slow, net::buffer("X", 1), ec);
        closed = ec || moves(slow, 200ms);
    }
    EXPECT_TRUE(closed);
}

// It asks for an answer far larger than the sockets hold, and never reads.
TEST_F(ControlApiLimitsTest, AClientThatDoesNotReadIsClosedToo) {
    fill_the_index();
    ASSERT_EQ(answer("/api/cache"), "HTTP/1.1 200 OK");
    std::vector<tcp::socket> stuck;
    for (int i = 0; i < kSlots; ++i) stuck.push_back(client(request("/api/cache")));
    const auto until = std::chrono::steady_clock::now() + 20s;
    std::string line;
    while (line.empty() && std::chrono::steady_clock::now() < until) {
        std::this_thread::sleep_for(200ms);
        line = answer();
    }
    EXPECT_EQ(line, "HTTP/1.1 200 OK");
}

// The answer must reach a client that is still sending what is refused.
TEST_F(ControlApiLimitsTest, ABodyTooLargeIsAnswered) {
    EXPECT_EQ(answer_to_body(kMaxBody + 1), "HTTP/1.1 413 Payload Too Large");
    EXPECT_EQ(answer_to_body(8 * kMaxBody), "HTTP/1.1 413 Payload Too Large");
    EXPECT_EQ(answer(), "HTTP/1.1 200 OK");
}

TEST_F(ControlApiLimitsTest, TheLargestBodyIsRead) {
    EXPECT_EQ(answer_to_body(kMaxBody), "HTTP/1.1 400 Bad Request");  // it is not JSON
}

TEST_F(ControlApiLimitsTest, ARequestInTimeIsAnswered) {
    EXPECT_EQ(answer(), "HTTP/1.1 200 OK");
}

}  // namespace
}  // namespace seekserve
