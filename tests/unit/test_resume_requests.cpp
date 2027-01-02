#include <gtest/gtest.h>

#include "seekserve/resume_requests.hpp"

namespace seekserve {
namespace {

TEST(ResumeRequestsTest, EachAnswerIsForOne) {
    ResumeRequests requests;
    requests.asked(/*only_if_changed=*/true);
    requests.asked(/*only_if_changed=*/true);
    requests.asked(/*only_if_changed=*/false);
    requests.answered(ResumeAnswer::kData);  // maybe to the first
    requests.answered(ResumeAnswer::kNothingNew);
    EXPECT_EQ(requests.left(), 1);
    requests.answered(ResumeAnswer::kData);
    EXPECT_EQ(requests.left(), 0);
}

TEST(ResumeRequestsTest, NothingNewIsNoAnswerToWhoWantsTheDataInAnyCase) {
    ResumeRequests requests;
    requests.asked(/*only_if_changed=*/false);
    requests.answered(ResumeAnswer::kNothingNew);
    EXPECT_EQ(requests.left(), 1);
    requests.answered(ResumeAnswer::kData);
    EXPECT_EQ(requests.left(), 0);
}

// Or the engine that closes would wait for a torrent that went.
TEST(ResumeRequestsTest, ATorrentThatGoesAnswersAll) {
    ResumeRequests requests;
    requests.asked(/*only_if_changed=*/false);
    requests.asked(/*only_if_changed=*/true);
    requests.answered(ResumeAnswer::kFailed);
    requests.answered(ResumeAnswer::kFailed);
    EXPECT_EQ(requests.left(), 0);
}

TEST(ResumeRequestsTest, AnAnswerTooManyIsForNone) {
    ResumeRequests requests;
    requests.answered(ResumeAnswer::kData);
    requests.asked(/*only_if_changed=*/true);
    EXPECT_EQ(requests.left(), 1);
}

}  // namespace
}  // namespace seekserve
