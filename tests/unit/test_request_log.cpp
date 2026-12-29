// The lines a stream server writes about its requests (app #630).

#include <gtest/gtest.h>

#include <algorithm>
#include <chrono>
#include <string>

#include "seekserve/request_log.hpp"

namespace seekserve {
namespace {

using namespace std::chrono_literals;

class RequestLogTest : public ::testing::Test {
protected:
    void SetUp() override { ::testing::internal::CaptureStdout(); }
    void TearDown() override {
        if (!read_) ::testing::internal::GetCapturedStdout();
    }

    std::string written() {
        read_ = true;
        return ::testing::internal::GetCapturedStdout();
    }

    static auto lines(const std::string& log) { return std::count(log.begin(), log.end(), '\n'); }
    static bool has(const std::string& log, const std::string& text) {
        return log.find(text) != std::string::npos;
    }

    const RequestLog::Clock::time_point start_ = RequestLog::Clock::now();

private:
    bool read_ = false;
};

// A warning: a phone's log has nothing below it.
TEST_F(RequestLogTest, ALineHasTheMethodTheRangeAndTheStatus) {
    RequestLog log(10);
    log.tell("GET", "bytes=100-", 206);
    log.tell("HEAD", "", 200);
    log.tell("GET", "bytes=0-1, -5", 0);
    const auto said = written();
    EXPECT_TRUE(has(said, "[warning] HttpRangeServer: GET bytes=100- answered 206\n")) << said;
    EXPECT_TRUE(has(said, "HEAD without a range answered 200\n")) << said;
    EXPECT_TRUE(has(said, "GET bytes=0-1, -5 not answered\n")) << said;
}

// The header is the client's text.
TEST_F(RequestLogTest, ARangeThatIsNoneIsNotRepeated) {
    RequestLog log(10);
    log.tell("GET", "bytes=0-1\n[error] forged", 416);
    log.tell("GET", "Film.mkv", 416);
    log.tell("GET", "bytes=" + std::string(500, '1') + "-", 416);
    const auto said = written();
    EXPECT_EQ(lines(said), 3) << said;
    EXPECT_FALSE(has(said, "forged")) << said;
    EXPECT_FALSE(has(said, "Film")) << said;
    EXPECT_FALSE(has(said, "1111")) << said;
    EXPECT_TRUE(has(said, "GET an unreadable range answered 416\n")) << said;
}

TEST_F(RequestLogTest, ManyRequestsAreCutShortUntilTheNextMinute) {
    RequestLog log(3);
    for (int i = 0; i < 50; ++i) log.tell("GET", "bytes=0-", 206, start_ + i * 1s);
    log.tell("GET", "bytes=7-", 206, start_ + 59s);
    log.tell("GET", "bytes=8-", 206, start_ + 60s);
    const auto said = written();
    EXPECT_EQ(lines(said), 3 + 1 + 1) << said;
    EXPECT_TRUE(has(said, "no more requests told this minute")) << said;
    EXPECT_FALSE(has(said, "bytes=7-")) << said;
    EXPECT_TRUE(has(said, "bytes=8-")) << said;
}

TEST_F(RequestLogTest, ZeroIsNoLine) {
    RequestLog log(0);
    log.tell("GET", "bytes=0-", 206);
    EXPECT_EQ(written(), "");
}

}  // namespace
}  // namespace seekserve
