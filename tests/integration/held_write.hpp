#pragma once

// Holds libtorrent's writes of one piece to its file, for the tests of
// seekserve-disk-tests: a disk that takes its time, with nothing left to
// chance. That executable is linked with a copy of libtorrent's
// mmap_storage.cpp that calls seekserve_test_before_write (tests/CMakeLists).

#include <condition_variable>
#include <mutex>

namespace seekserve::test {

class HeldWrite {
public:
    explicit HeldWrite(int piece) {
        std::lock_guard lock(gate().mu);
        gate().piece = piece;
        gate().reached = false;
    }
    ~HeldWrite() { let_go(); }
    HeldWrite(const HeldWrite&) = delete;
    HeldWrite& operator=(const HeldWrite&) = delete;

    void let_go() {
        {
            std::lock_guard lock(gate().mu);
            gate().piece = kNone;
        }
        gate().cv.notify_all();
    }
    // Whether the write has come and waits.
    bool reached() const {
        std::lock_guard lock(gate().mu);
        return gate().reached;
    }

    static void before_write(int piece) {
        std::unique_lock lock(gate().mu);
        if (gate().piece != piece) return;
        gate().reached = true;
        gate().cv.wait(lock, [&] { return gate().piece != piece; });
    }

private:
    static constexpr int kNone = -1;
    struct Gate {
        std::mutex mu;
        std::condition_variable cv;
        int piece = kNone;
        bool reached = false;
    };
    static Gate& gate() {
        static Gate g;
        return g;
    }
};

}  // namespace seekserve::test
