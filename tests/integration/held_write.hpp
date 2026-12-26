#pragma once

// Holds what libtorrent does with its files, for the tests of
// seekserve-disk-tests: a disk that takes its time, with nothing left to
// chance. That executable is linked with copies of libtorrent's files that
// call the functions of held_hooks.hpp (tests/CMakeLists).

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <mutex>
#include <set>
#include <thread>
#include <utility>

namespace seekserve::test {

// Holds the writes of some pieces.
class HeldWrite {
public:
    // In place of a piece: the change of the files' priorities.
    static constexpr int kPriorities = -1;

    explicit HeldWrite(int piece) : HeldWrite(std::set<int>{piece}) {}
    explicit HeldWrite(std::set<int> pieces) {
        std::lock_guard lock(gate().mu);
        gate().held = std::move(pieces);
        gate().reached.clear();
    }
    ~HeldWrite() { let_go(); }
    HeldWrite(const HeldWrite&) = delete;
    HeldWrite& operator=(const HeldWrite&) = delete;

    void let_go() {
        {
            std::lock_guard lock(gate().mu);
            gate().held.clear();
        }
        gate().cv.notify_all();
    }
    void let_go(const std::set<int>& pieces) {
        {
            std::lock_guard lock(gate().mu);
            for (int piece : pieces) gate().held.erase(piece);
        }
        gate().cv.notify_all();
    }
    // The pieces whose write has come and waits, or waited.
    std::set<int> reached_pieces() const {
        std::lock_guard lock(gate().mu);
        return gate().reached;
    }
    bool reached() const { return !reached_pieces().empty(); }

    static void before(int piece) {
        std::unique_lock lock(gate().mu);
        if (!gate().held.count(piece)) return;
        gate().reached.insert(piece);
        gate().cv.wait(lock, [&] { return !gate().held.count(piece); });
    }

private:
    struct Gate {
        std::mutex mu;
        std::condition_variable cv;
        std::set<int> held;
        std::set<int> reached;
    };
    static Gate& gate() {
        static Gate g;
        return g;
    }
};

// While it lives, the end of a job that held others back is told late: the
// others may end first.
class LateAnswers {
public:
    explicit LateAnswers(std::chrono::milliseconds late) { delay() = late; }
    ~LateAnswers() { delay() = std::chrono::milliseconds(0); }
    LateAnswers(const LateAnswers&) = delete;
    LateAnswers& operator=(const LateAnswers&) = delete;

    static void before() { std::this_thread::sleep_for(delay().load()); }

private:
    static std::atomic<std::chrono::milliseconds>& delay() {
        static std::atomic<std::chrono::milliseconds> d{std::chrono::milliseconds(0)};
        return d;
    }
};

}  // namespace seekserve::test
