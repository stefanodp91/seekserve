#include <gtest/gtest.h>

#include <chrono>
#include <condition_variable>
#include <ctime>
#include <mutex>
#include <thread>
#include <utility>

#include <libtorrent/session.hpp>
#include <libtorrent/session_params.hpp>

#include "seekserve/alert_dispatcher.hpp"

using namespace seekserve;
using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;

// libtorrent tells of its alerts only when its queue goes from none to one:
// a signal that comes while nobody waits must be remembered, or the alert
// stays in the queue (app #578).
namespace {

lt::session_params quiet_session() {
    lt::settings_pack sp;
    sp.set_str(lt::settings_pack::listen_interfaces, "");
    sp.set_bool(lt::settings_pack::enable_dht, false);
    sp.set_bool(lt::settings_pack::enable_lsd, false);
    sp.set_bool(lt::settings_pack::enable_upnp, false);
    sp.set_bool(lt::settings_pack::enable_natpmp, false);
    return lt::session_params(sp);
}

// One alert in libtorrent's queue when it returns, of a kind the slim library
// has too: that of a torrent without hashes, refused. The second call waits
// for libtorrent's thread, which has done the first by then.
void queue_an_alert(lt::session& ses) {
    lt::add_torrent_params nothing;
    nothing.save_path = ".";
    ses.async_add_torrent(std::move(nothing));
    (void)ses.get_settings();
}

class AlertDispatcherTest : public ::testing::Test {
protected:
    bool wait_for_handled(int count, std::chrono::milliseconds limit) {
        std::unique_lock lock(mu_);
        return cv_.wait_for(lock, limit, [&] { return handled_ >= count; });
    }

    int handled_one_more() {
        std::lock_guard lock(mu_);
        ++handled_;
        cv_.notify_all();
        return handled_;
    }

    std::mutex mu_;
    std::condition_variable cv_;
    int handled_ = 0;
    // The session goes first: its notification points at the dispatcher.
    AlertDispatcher dispatcher_;
    lt::session session_{quiet_session()};
};

}  // namespace

TEST_F(AlertDispatcherTest, AnAlertThatComesDuringAHandlerIsHandledAtOnce) {
    constexpr int kChain = 20;
    dispatcher_.on<lt::add_torrent_alert>([this](const lt::add_torrent_alert&) {
        if (handled_one_more() < kChain) queue_an_alert(session_);
    });
    dispatcher_.start(session_);

    const auto start = Clock::now();
    queue_an_alert(session_);
    // Half a second for each alert found late: 9.5 s or more in all.
    EXPECT_TRUE(wait_for_handled(kChain, 5s)) << handled_ << " handled in 5 s";
    const auto took = std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - start);
    RecordProperty("chain_ms", static_cast<int>(took.count()));

    dispatcher_.stop();
}

TEST_F(AlertDispatcherTest, AnAlertQueuedBeforeTheStartIsHandledAtOnce) {
    constexpr int kStarts = 10;
    dispatcher_.on<lt::add_torrent_alert>(
        [this](const lt::add_torrent_alert&) { handled_one_more(); });

    const auto start = Clock::now();
    for (int i = 1; i <= kStarts; ++i) {
        queue_an_alert(session_);
        dispatcher_.start(session_);
        ASSERT_TRUE(wait_for_handled(i, 5s));
        dispatcher_.stop();
    }
    // Half a second for each start: 5 s in all.
    EXPECT_LT(Clock::now() - start, 2500ms);
}

// With no alert to come, only the stop can wake the thread.
TEST_F(AlertDispatcherTest, AStopWakesAThreadThatHasNothingToDo) {
    constexpr int kStops = 200;
    const auto start = Clock::now();
    for (int i = 0; i < kStops; ++i) {
        dispatcher_.start(session_);
        dispatcher_.stop();
    }
    EXPECT_LT(Clock::now() - start, 5s);
}

// A signal is taken once: kept, the thread would go round for nothing, a
// core's worth of it.
TEST_F(AlertDispatcherTest, AThreadThatHasNothingToDoRests) {
    dispatcher_.on<lt::add_torrent_alert>(
        [this](const lt::add_torrent_alert&) { handled_one_more(); });
    dispatcher_.start(session_);
    queue_an_alert(session_);
    ASSERT_TRUE(wait_for_handled(1, 5s));

    constexpr auto kIdle = 500ms;
    const std::clock_t before = std::clock();
    std::this_thread::sleep_for(kIdle);
    const double cpu_seconds = static_cast<double>(std::clock() - before) / CLOCKS_PER_SEC;
    EXPECT_LT(cpu_seconds, std::chrono::duration<double>(kIdle).count() / 2);

    dispatcher_.stop();
}
