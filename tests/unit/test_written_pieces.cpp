// Which pieces are in the files, from the order of libtorrent's alerts (app
// #582).

#include <gtest/gtest.h>

#include "seekserve/written_pieces.hpp"

namespace seekserve {
namespace {

TEST(WrittenPiecesTest, AVerifiedPieceIsWrittenOnceTheCacheIsFlushed) {
    WrittenPieces pieces;
    EXPECT_FALSE(pieces.has(3));
    pieces.on_verified(3);
    EXPECT_FALSE(pieces.has(3));
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(3));
    EXPECT_FALSE(pieces.has(2));
    EXPECT_FALSE(pieces.has(4));
    EXPECT_FALSE(pieces.has(-1));
}

TEST(WrittenPiecesTest, AFlushSaysNothingOfThePiecesAfterIt) {
    WrittenPieces pieces;
    pieces.on_verified(0);
    pieces.on_flushed();
    pieces.on_verified(1);
    EXPECT_TRUE(pieces.has(0));
    EXPECT_FALSE(pieces.has(1));
}

// Downloaded again, its new bytes are not the ones that were written.
TEST(WrittenPiecesTest, APieceVerifiedAgainWaitsForTheNextFlush) {
    WrittenPieces pieces;
    pieces.on_verified(0);
    pieces.on_flushed();
    pieces.on_verified(0);
    EXPECT_FALSE(pieces.has(0));
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(0));
}

TEST(WrittenPiecesTest, AfterAFileErrorNoFlushTellsOfThePiecesBeforeIt) {
    WrittenPieces pieces;
    pieces.on_verified(0);
    pieces.on_flushed();
    pieces.on_verified(1);
    pieces.on_file_error();
    pieces.on_flushed();
    EXPECT_TRUE(pieces.has(0));
    EXPECT_FALSE(pieces.has(1));
}

TEST(WrittenPiecesTest, FilesCheckedAgainStartFromNothing) {
    WrittenPieces pieces;
    pieces.on_verified(0);
    pieces.on_flushed();
    pieces.on_verified(1);
    pieces.forget();
    pieces.on_flushed();
    EXPECT_FALSE(pieces.has(0));
    EXPECT_FALSE(pieces.has(1));
}

TEST(WrittenPiecesTest, APieceWaitsFromItsHashToTheFlushOrTheError) {
    WrittenPieces pieces;
    EXPECT_FALSE(pieces.any_waits());
    pieces.on_verified(3);
    EXPECT_TRUE(pieces.any_waits());
    pieces.on_flushed();
    EXPECT_FALSE(pieces.any_waits());
    pieces.on_verified(4);
    pieces.on_file_error();
    EXPECT_FALSE(pieces.any_waits()) << "no flush will tell of it";
}

}  // namespace
}  // namespace seekserve
