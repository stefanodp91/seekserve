#include <gtest/gtest.h>

#include "seekserve/piece_cache.hpp"

using namespace seekserve;

// The pieces read through libtorrent, kept up to a number of bytes (app
// BUG-236, DEC-657).
namespace {

PieceBuffer piece_of(int size, char fill) {
    PieceBuffer b;
    b.data.reset(new char[static_cast<std::size_t>(size)]);
    std::fill(b.data.get(), b.data.get() + size, fill);
    b.size = size;
    return b;
}

}  // namespace

TEST(PieceCacheTest, APieceKeptComesBackShared) {
    PieceCache cache(1000);
    auto piece = piece_of(100, 'a');
    cache.put(3, piece);

    auto got = cache.get(3);
    ASSERT_TRUE(got.has_value());
    EXPECT_EQ(got->data.get(), piece.data.get());
    EXPECT_EQ(got->size, 100);
    EXPECT_FALSE(cache.get(4).has_value());
}

TEST(PieceCacheTest, OverTheLimitTheLeastRecentlyUsedGoes) {
    PieceCache cache(250);
    cache.put(1, piece_of(100, 'a'));
    cache.put(2, piece_of(100, 'b'));
    ASSERT_TRUE(cache.get(1).has_value());  // 1 used after 2
    cache.put(3, piece_of(100, 'c'));

    EXPECT_TRUE(cache.get(1).has_value());
    EXPECT_FALSE(cache.get(2).has_value());
    EXPECT_TRUE(cache.get(3).has_value());
    EXPECT_EQ(cache.bytes(), 200);
}

// Two readers in two pieces that do not fit together must not take each
// other's away at every chunk (app #577, DEC-1251).
TEST(PieceCacheTest, TwoPiecesInUseStayOverTheLimit) {
    PieceCache cache(100);
    cache.put(1, piece_of(100, 'a'));
    cache.put(2, piece_of(100, 'b'));

    for (int i = 0; i < 3; ++i) {
        EXPECT_TRUE(cache.get(1).has_value());
        EXPECT_TRUE(cache.get(2).has_value());
    }
    EXPECT_EQ(cache.bytes(), 200);
}

TEST(PieceCacheTest, NoMoreThanTwoStayOverTheLimit) {
    PieceCache cache(100);
    cache.put(1, piece_of(100, 'a'));
    cache.put(2, piece_of(100, 'b'));
    ASSERT_TRUE(cache.get(1).has_value());
    ASSERT_TRUE(cache.get(2).has_value());
    cache.put(3, piece_of(100, 'c'));

    EXPECT_FALSE(cache.get(1).has_value());
    EXPECT_TRUE(cache.get(2).has_value());
    EXPECT_TRUE(cache.get(3).has_value());
    EXPECT_EQ(cache.bytes(), 200);
}

// A reader alone keeps the piece it is in, not the one before too.
TEST(PieceCacheTest, OverTheLimitAPieceReadToItsEndGoes) {
    PieceCache cache(100);
    cache.put(1, piece_of(100, 'a'));
    cache.read_up_to(1, 100);
    cache.put(2, piece_of(100, 'b'));

    EXPECT_FALSE(cache.get(1).has_value());
    EXPECT_TRUE(cache.get(2).has_value());
    EXPECT_EQ(cache.bytes(), 100);
}

// The passenger, ahead, ends a piece the player is still in.
TEST(PieceCacheTest, APieceReadToItsEndAndThenBeforeItStays) {
    PieceCache cache(100);
    cache.put(1, piece_of(100, 'a'));
    cache.read_up_to(1, 100);
    ASSERT_TRUE(cache.get(1).has_value());
    cache.read_up_to(1, 40);
    cache.put(2, piece_of(100, 'b'));

    EXPECT_TRUE(cache.get(1).has_value());
    EXPECT_TRUE(cache.get(2).has_value());
}

// Left by a jump, a piece stays for one more, not for the rest of the film.
TEST(PieceCacheTest, OverTheLimitAPieceNobodyReadsAnyMoreGoes) {
    PieceCache cache(100);
    cache.put(1, piece_of(100, 'a'));
    cache.read_up_to(1, 40);
    cache.put(7, piece_of(100, 'b'));  // the jump
    cache.read_up_to(7, 100);
    cache.put(8, piece_of(100, 'c'));

    EXPECT_FALSE(cache.get(1).has_value());
    EXPECT_FALSE(cache.get(7).has_value());
    EXPECT_TRUE(cache.get(8).has_value());
    EXPECT_EQ(cache.bytes(), 100);
}

TEST(PieceCacheTest, APieceBiggerThanTheLimitStillFits) {
    PieceCache cache(100);
    cache.put(2, piece_of(400, 'b'));

    EXPECT_TRUE(cache.get(2).has_value());
    EXPECT_EQ(cache.bytes(), 400);
}

// A read that ends after the stream was closed leaves nothing behind.
TEST(PieceCacheTest, ClosedItHoldsNothingAndTakesNothing) {
    PieceCache cache(1000);
    cache.put(1, piece_of(100, 'a'));
    cache.close();
    cache.put(2, piece_of(100, 'b'));

    EXPECT_FALSE(cache.get(1).has_value());
    EXPECT_FALSE(cache.get(2).has_value());
    EXPECT_EQ(cache.bytes(), 0);
}
