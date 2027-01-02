#pragma once

// Holds what libtorrent does with its files, for the tests of
// seekserve-disk-tests: a disk that takes its time, with nothing left to
// chance. That executable is linked with copies of libtorrent's files that
// call the functions of held_hooks.hpp (tests/CMakeLists).

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <map>
#include <mutex>
#include <set>
#include <thread>
#include <utility>

#include <boost/system/errc.hpp>
#include <libtorrent/error_code.hpp>
#include <libtorrent/operations.hpp>

namespace seekserve::test {

// Holds the writes of some pieces.
class HeldWrite {
public:
    // In place of a piece: the change of the files' priorities.
    static constexpr int kPriorities = -1;
    // Or the deletion of the files of a torrent.
    static constexpr int kDeletion = -3;
    // Or the files of a torrent let go.
    static constexpr int kRelease = -4;

    explicit HeldWrite(int piece) : HeldWrite(std::set<int>{piece}) {}
    explicit HeldWrite(std::set<int> pieces) {
        std::lock_guard lock(gate().mu);
        gate().held = std::move(pieces);
        gate().reached.clear();
    }
    ~HeldWrite() { let_go(); }
    HeldWrite(const HeldWrite&) = delete;
    HeldWrite& operator=(const HeldWrite&) = delete;

    // From now on `piece` is held too, once it has come `passes` times.
    void hold_too(int piece, int passes) {
        std::lock_guard lock(gate().mu);
        gate().held.insert(piece);
        gate().passes[piece] = passes;
    }
    void let_go() {
        {
            std::lock_guard lock(gate().mu);
            gate().held.clear();
            gate().passes.clear();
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
        if (const auto left = gate().passes.find(piece);
            left != gate().passes.end() && left->second > 0) {
            --left->second;
            return;
        }
        gate().reached.insert(piece);
        gate().cv.wait(lock, [&] { return !gate().held.count(piece); });
    }

private:
    struct Gate {
        std::mutex mu;
        std::condition_variable cv;
        std::set<int> held;
        std::set<int> reached;
        std::map<int, int> passes;
    };
    static Gate& gate() {
        static Gate g;
        return g;
    }
};

// While it lives, the next write of a piece fails, once: the disk is full, or
// broken. Told `late`: other jobs may end first.
class FailedWrite {
public:
    FailedWrite(int piece, boost::system::errc::errc_t why,
                std::chrono::milliseconds late = std::chrono::milliseconds(0)) {
        next().why = why;
        next().late = late;
        next().piece = piece;
    }
    ~FailedWrite() { next().piece = kNone; }
    FailedWrite(const FailedWrite&) = delete;
    FailedWrite& operator=(const FailedWrite&) = delete;

    bool done() const { return next().piece == kNone; }

    // The write of `piece` fails, with its error in `error`.
    static bool now(int piece, libtorrent::storage_error& error) {
        failed_here() = next().piece.compare_exchange_strong(piece, kNone);
        if (!failed_here()) return false;
        error.ec = make_error_code(next().why.load());
        error.operation = libtorrent::operation_t::file_write;
        return true;
    }
    // Before the end of a job is told, on the thread that did it.
    static void before_answer() {
        if (std::exchange(failed_here(), false)) std::this_thread::sleep_for(next().late.load());
    }

private:
    // The last write of this thread failed.
    static bool& failed_here() {
        thread_local bool failed = false;
        return failed;
    }
    static constexpr int kNone = -2;
    struct Next {
        std::atomic<int> piece{kNone};
        std::atomic<boost::system::errc::errc_t> why{boost::system::errc::success};
        std::atomic<std::chrono::milliseconds> late{std::chrono::milliseconds(0)};
    };
    static Next& next() {
        static Next n;
        return n;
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
