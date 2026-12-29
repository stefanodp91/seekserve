// Which pieces are in the files, from the order of libtorrent's alerts (app
// #582).

#include <gtest/gtest.h>

#include "seekserve/written_pieces.hpp"

namespace seekserve {
namespace {

constexpr FileIndex kFile = 0;

// Of a torrent whose file is in its place.
class WrittenPiecesTest : public ::testing::Test {
protected:
    void SetUp() override { pieces.on_files_in_place({true, false}); }
    WrittenPieces pieces;
};

TEST_F(WrittenPiecesTest, AVerifiedPieceIsWrittenOnceTheCacheIsFlushed) {
    EXPECT_FALSE(pieces.has(3, kFile));
    pieces.on_verified(3);
    EXPECT_FALSE(pieces.has(3, kFile));
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(3, kFile));
    EXPECT_FALSE(pieces.has(2, kFile));
    EXPECT_FALSE(pieces.has(4, kFile));
    EXPECT_FALSE(pieces.has(-1, kFile));
}

TEST_F(WrittenPiecesTest, AFlushSaysNothingOfThePiecesAfterIt) {
    pieces.on_verified(0);
    pieces.on_flushed();
    pieces.on_verified(1);
    EXPECT_TRUE(pieces.has(0, kFile));
    EXPECT_FALSE(pieces.has(1, kFile));
}

// Downloaded again, its new bytes are not the ones that were written.
TEST_F(WrittenPiecesTest, APieceVerifiedAgainWaitsForTheNextFlush) {
    pieces.on_verified(0);
    pieces.on_flushed();
    pieces.on_verified(0);
    EXPECT_FALSE(pieces.has(0, kFile));
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(0, kFile));
}

TEST_F(WrittenPiecesTest, AfterAFileErrorTheFlushTellsOfThePiecesStillThere) {
    pieces.on_verified(0);
    pieces.on_flushed();
    pieces.on_verified(1);
    pieces.on_verified(2);
    EXPECT_TRUE(pieces.on_file_error({true, false, true}));
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(0, kFile));
    EXPECT_FALSE(pieces.has(1, kFile));
    EXPECT_TRUE(pieces.has(2, kFile));
}

// A read, or a piece whose hash had not passed yet.
TEST_F(WrittenPiecesTest, AFileErrorMayCostNoPieceKnownHere) {
    pieces.on_verified(0);
    EXPECT_FALSE(pieces.on_file_error({true, false}));
    EXPECT_TRUE(pieces.any_waits());
    EXPECT_TRUE(pieces.on_file_error({})) << "a torrent that has nothing any more";
}

TEST_F(WrittenPiecesTest, ALostPieceIsThereOnceItCameAgain) {
    pieces.on_verified(0);
    pieces.on_file_error({false});
    pieces.on_verified(0);
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(0, kFile));
    EXPECT_FALSE(pieces.any_in_doubt());
}

TEST_F(WrittenPiecesTest, FilesCheckedAgainStartFromNothing) {
    pieces.on_verified(0);
    pieces.on_flushed();
    pieces.on_verified(1);
    pieces.forget();
    pieces.on_flushed();
    EXPECT_FALSE(pieces.has(0, kFile));
    EXPECT_FALSE(pieces.has(1, kFile));
}

TEST_F(WrittenPiecesTest, APieceWaitsFromItsHashToTheFlushOrTheError) {
    EXPECT_FALSE(pieces.any_waits());
    pieces.on_verified(3);
    EXPECT_TRUE(pieces.any_waits());
    pieces.on_flushed();
    EXPECT_FALSE(pieces.any_waits());
    pieces.on_verified(4);
    pieces.on_file_error({false, false, false, true, false});
    EXPECT_FALSE(pieces.any_waits()) << "no flush will tell of it";
}

// Until its file is wanted a piece is in the part file.
TEST_F(WrittenPiecesTest, AWrittenPieceIsInAFileOnlyOnceThatIsInPlace) {
    constexpr FileIndex kOther = 1;
    pieces.on_verified(3);
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(3, kFile));
    EXPECT_FALSE(pieces.has(3, kOther));
    pieces.on_files_in_place({false, true});
    EXPECT_FALSE(pieces.has(3, kFile));
    EXPECT_TRUE(pieces.has(3, kOther));
    EXPECT_FALSE(pieces.has(3, 2)) << "no such file";
    EXPECT_FALSE(pieces.has(3, -1));
}

// The files stay where they are.
TEST_F(WrittenPiecesTest, FilesCheckedAgainAreStillInPlace) {
    pieces.forget();
    pieces.on_verified(0);
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(0, kFile));
}

TEST_F(WrittenPiecesTest, APieceIsInDoubtUntilAFlushOrACheckTellsOfIt) {
    EXPECT_FALSE(pieces.any_in_doubt());
    pieces.on_verified(3);
    EXPECT_TRUE(pieces.any_in_doubt());
    pieces.on_flushed();
    EXPECT_FALSE(pieces.any_in_doubt());
    pieces.on_verified(4);
    pieces.on_file_error({false, false, false, true, false});
    pieces.on_flushed();
    EXPECT_TRUE(pieces.any_in_doubt()) << "never written";
    pieces.forget();
    EXPECT_FALSE(pieces.any_in_doubt());
}

// After lost alerts (app #595).
TEST_F(WrittenPiecesTest, APieceInDoubtWaitsForAFlushAgain) {
    pieces.on_verified(0);
    pieces.on_flushed();
    pieces.doubt({true}, lt::clock_type::now());
    EXPECT_FALSE(pieces.has(0, kFile));
    EXPECT_TRUE(pieces.any_waits());
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(0, kFile));
}

TEST_F(WrittenPiecesTest, APieceNobodyToldOfIsInDoubt) {
    EXPECT_FALSE(pieces.any_in_doubt());
    pieces.doubt({false, true}, lt::clock_type::now());
    EXPECT_TRUE(pieces.any_in_doubt());
    pieces.on_flushed();
    EXPECT_FALSE(pieces.has(0, kFile));
    EXPECT_TRUE(pieces.has(1, kFile));
}

TEST_F(WrittenPiecesTest, APieceNoLongerThereIsUnknownAfterADoubt) {
    pieces.on_verified(0);
    pieces.doubt({false}, lt::clock_type::now());
    EXPECT_FALSE(pieces.any_in_doubt());
    pieces.on_flushed();
    EXPECT_FALSE(pieces.has(0, kFile));
}

TEST_F(WrittenPiecesTest, ALostPieceStaysLostAfterADoubt) {
    pieces.on_verified(0);
    ASSERT_TRUE(pieces.on_file_error({false}));
    pieces.doubt({false}, lt::clock_type::now());
    pieces.on_flushed();
    EXPECT_FALSE(pieces.has(0, kFile));
    EXPECT_TRUE(pieces.any_in_doubt());
}

TEST_F(WrittenPiecesTest, ALostPieceThatCameAgainWaitsForAFlushAfterADoubt) {
    pieces.on_verified(0);
    ASSERT_TRUE(pieces.on_file_error({false}));
    pieces.doubt({true}, lt::clock_type::now());
    EXPECT_FALSE(pieces.has(0, kFile));
    EXPECT_TRUE(pieces.any_waits());
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(0, kFile));
    EXPECT_FALSE(pieces.any_in_doubt());
}

TEST_F(WrittenPiecesTest, APieceNobodyToldOfCanBeLost) {
    pieces.doubt({true, false}, lt::clock_type::now());
    pieces.lose({1});
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(0, kFile));
    EXPECT_FALSE(pieces.has(1, kFile));
    EXPECT_TRUE(pieces.any_in_doubt());
}

// It was in the queue already, and may have ended before the piece came.
TEST_F(WrittenPiecesTest, AFlushFromBeforeTheDoubtSaysNothing) {
    const auto before = lt::clock_type::now();
    const auto then = before + std::chrono::milliseconds(1);
    pieces.doubt({true}, then);
    pieces.on_flushed(before);
    EXPECT_FALSE(pieces.has(0, kFile));
    pieces.on_flushed(then + std::chrono::milliseconds(1));
    EXPECT_TRUE(pieces.has(0, kFile));
}

}  // namespace
}  // namespace seekserve
