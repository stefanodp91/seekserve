// What the engine does every second for each reader (app #580): what it
// writes, it writes with its state free, so the readers and the alerts of
// libtorrent do not wait for the disk. Offline: torrents without trackers
// whose data is already in the save path, the session behind a proxy on a
// closed port (no DHT).

#include <gtest/gtest.h>

#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <future>
#include <string>
#include <thread>
#include <vector>

#include <libtorrent/create_torrent.hpp>
#include <libtorrent/torrent_status.hpp>
#include <nlohmann/json.hpp>
#include <sqlite3.h>

#include "seekserve/engine.hpp"
#include "seekserve/offline_cache.hpp"

namespace seekserve {
namespace {

namespace fs = std::filesystem;
using json = nlohmann::json;
using namespace std::chrono_literals;

constexpr int kPiece = 16 * 1024;
constexpr int kSize = kPiece * 16;

template <typename Pred>
bool wait_for(Pred done, std::chrono::seconds limit = 10s) {
    auto until = std::chrono::steady_clock::now() + limit;
    while (std::chrono::steady_clock::now() < until) {
        if (done()) return true;
        std::this_thread::sleep_for(10ms);
    }
    return done();
}

#ifndef SEEKSERVE_SMALL_SQLITE  // it has no sqlite3_trace_v2
// Stops the write of a reader's progress, in every database opened from here
// on, until it is let go: a disk that takes its time.
class HeldProgressWrite {
public:
    HeldProgressWrite() {
        held() = 0;
        hold() = false;
        sqlite3_auto_extension(on_open_entry());
    }
    ~HeldProgressWrite() {
        let_go();
        sqlite3_cancel_auto_extension(on_open_entry());
    }

    void start() { hold() = true; }
    // Back once the write goes on: a start right after holds the next one.
    void let_go() {
        hold() = false;
        while (held() > 0) std::this_thread::sleep_for(1ms);
    }
    bool wait_until_held() const {
        return wait_for([] { return held().load() > 0; });
    }

private:
    static std::atomic<int>& held() {
        static std::atomic<int> n{0};
        return n;
    }
    static std::atomic<bool>& hold() {
        static std::atomic<bool> on{false};
        return on;
    }
    static int on_statement(unsigned, void*, void*, void* sql) {
        if (!std::strstr(static_cast<const char*>(sql), "SET progress")) return 0;
        if (!hold()) return 0;
        ++held();
        while (hold()) std::this_thread::sleep_for(1ms);
        --held();
        return 0;
    }
    static int on_open(sqlite3* db, char**, const sqlite3_api_routines*) {
        return sqlite3_trace_v2(db, SQLITE_TRACE_STMT, on_statement, nullptr);
    }
    static void (*on_open_entry())() { return reinterpret_cast<void (*)()>(on_open); }
};
#endif

class EngineTickTest : public ::testing::Test {
protected:
    void SetUp() override {
        dir_ = fs::temp_directory_path() / ("seekserve_test_engine_tick_" + std::to_string(::getpid()));
        fs::remove_all(dir_);
        fs::create_directories(dir_ / "engine");

        config_.session.save_path = (dir_ / "engine").string();
        config_.session.enable_webtorrent = false;
        config_.session.proxy.enabled = true;  // DHT off; peers only via a closed port
        config_.session.proxy.hostname = "127.0.0.1";
        config_.session.proxy.port = 1;
        config_.cache.db_path = (dir_ / "cache.db").string();
        config_.auth_token = "tok";
    }

    void TearDown() override {
        std::error_code ec;
        fs::remove_all(dir_, ec);
    }

    // Adds a torrent of one file to the engine, with its first `good` bytes
    // right and the others wrong; its id, once its pieces are known.
    std::string add_torrent(SeekServeEngine& engine, const std::string& name, int seed,
                            int good) {
        std::vector<char> data(kSize);
        for (int i = 0; i < kSize; ++i) data[i] = static_cast<char>(i * 31 + seed);
        const auto file = (dir_ / "engine" / name).string();
        std::ofstream(file, std::ios::binary).write(data.data(), kSize);
        lt::create_torrent ct(lt::list_files(file), kPiece);
        lt::set_piece_hashes(ct, (dir_ / "engine").string());
        const auto buf = ct.generate_buf();
        const auto path = (dir_ / (name + ".torrent")).string();
        std::ofstream(path, std::ios::binary)
            .write(buf.data(), static_cast<std::streamsize>(buf.size()));

        std::fill(data.begin() + good, data.end(), '\0');
        std::ofstream(file, std::ios::binary).write(data.data(), kSize);

        auto id = engine.add_torrent(path);
        EXPECT_TRUE(id);
        if (!id) return "";
        EXPECT_TRUE(wait_for([&] {
            auto j = json::parse(engine.get_status_json(id.value()));
            return j.value("has_metadata", false) && j.value("state", 0) != lt::torrent_status::checking_files &&
                   j.value("progress", 0.0) >= static_cast<double>(good) / kSize;
        }));
        return id.value();
    }

    std::string add_whole(SeekServeEngine& engine, const std::string& name, int seed) {
        return add_torrent(engine, name, seed, kSize);
    }

    fs::path dir_;
    SeekServeEngine::Config config_;
};

#ifndef SEEKSERVE_SMALL_SQLITE  // it has no sqlite3_trace_v2
// The write of the progress kept the engine's state: a reader's request, the
// pieces that came and a new file to fetch waited for the disk.
TEST_F(EngineTickTest, TheStateIsFreeWhileTheProgressIsWritten) {
    // Without it no file's ends come ahead, and asking for them ends at once.
    config_.scheduler.startup_focus_bytes = 2 * kPiece;
    HeldProgressWrite write;
    SeekServeEngine engine(config_);
    ASSERT_TRUE(engine.start_server(0));
    const auto played = add_whole(engine, "a.mkv", 7);
    const auto next = add_whole(engine, "b.mkv", 11);
    ASSERT_TRUE(engine.select_file(played, 0));

    write.start();
    ASSERT_TRUE(write.wait_until_held());
    auto asked = std::async(std::launch::async, [&] { return engine.fetch_ends_ahead(next, 0); });
    const bool answered = asked.wait_for(2s) == std::future_status::ready;
    write.let_go();

    EXPECT_TRUE(answered) << "the engine's state waited for the write";
    EXPECT_TRUE(asked.get());
    engine.stop_server();
}
#endif

TEST_F(EngineTickTest, TheRowOfTheReadersFileSaysWhatItHas) {
    SeekServeEngine engine(config_);
    ASSERT_TRUE(engine.start_server(0));
    const auto id = add_torrent(engine, "a.mkv", 7, kSize / 2);
    ASSERT_TRUE(engine.select_file(id, 0));

    EXPECT_TRUE(wait_for([&] {
        const auto rows = OfflineCacheManager(config_.cache).list_cached();
        return rows.size() == 1 && rows[0].progress == 0.5f;
    }));
    engine.stop_server();
}

#ifndef SEEKSERVE_SMALL_SQLITE  // it has no sqlite3_trace_v2
// With the state free, the reader whose turn has not come may leave in the
// middle of the round, its torrent still there.
TEST_F(EngineTickTest, ReadersMayLeaveInTheMiddleOfTheRound) {
    HeldProgressWrite write;
    SeekServeEngine engine(config_);
    ASSERT_TRUE(engine.start_server(0));
    const auto a = add_whole(engine, "a.mkv", 7);
    const auto b = add_whole(engine, "b.mkv", 11);
    ASSERT_TRUE(engine.select_file(a, 0));
    ASSERT_TRUE(engine.select_file(b, 0));

    write.start();
    ASSERT_TRUE(write.wait_until_held());
    // One is being written, the other comes next: either may be first.
    auto left = std::async(std::launch::async, [&] {
        return engine.set_wanted_files(a, -1, -1) && engine.set_wanted_files(b, -1, -1);
    });
    EXPECT_EQ(left.wait_for(2s), std::future_status::ready);
    write.let_go();
    EXPECT_TRUE(left.get());

    // The next rounds go on, for a reader that comes back.
    ASSERT_TRUE(engine.select_file(a, 0));
    write.start();
    EXPECT_TRUE(write.wait_until_held()) << "no round after the readers left";
    write.let_go();
    engine.stop_server();
}

// With the state free, a torrent may go in the middle of the round: the one
// being written, and one whose turn has not come.
TEST_F(EngineTickTest, TorrentsMayGoInTheMiddleOfTheRound) {
    HeldProgressWrite write;
    SeekServeEngine engine(config_);
    ASSERT_TRUE(engine.start_server(0));
    const auto a = add_whole(engine, "a.mkv", 7);
    const auto b = add_whole(engine, "b.mkv", 11);
    ASSERT_TRUE(engine.select_file(a, 0));
    ASSERT_TRUE(engine.select_file(b, 0));

    write.start();
    ASSERT_TRUE(write.wait_until_held());
    // The removal of the row waits for the same database.
    auto gone = std::async(std::launch::async, [&] {
        return engine.remove_torrent(a, false) && engine.remove_torrent(b, false);
    });
    std::this_thread::sleep_for(100ms);
    write.let_go();
    EXPECT_TRUE(gone.get());

    // The next rounds go on, for a torrent added since.
    const auto c = add_whole(engine, "c.mkv", 13);
    ASSERT_TRUE(engine.select_file(c, 0));
    write.start();
    EXPECT_TRUE(write.wait_until_held()) << "no round after the removals";
    write.let_go();
    engine.stop_server();
}
#endif

}  // namespace
}  // namespace seekserve
