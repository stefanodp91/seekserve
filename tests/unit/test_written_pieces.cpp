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

TEST_F(WrittenPiecesTest, AfterAFileErrorNoFlushTellsOfThePiecesBeforeIt) {
    pieces.on_verified(0);
    pieces.on_flushed();
    pieces.on_verified(1);
    pieces.on_file_error();
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(0, kFile));
    EXPECT_FALSE(pieces.has(1, kFile));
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
    pieces.on_file_error();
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
    pieces.on_file_error();
    pieces.on_flushed();
    EXPECT_TRUE(pieces.any_in_doubt()) << "maybe never written";
    pieces.forget();
    EXPECT_FALSE(pieces.any_in_doubt());
}

}  // namespace
}  // namespace seekserve
