// Mp4ChapterlessSource: an MP4 for a TV that takes the text track of the
// chapters for a subtitle and shows "Chapter 1" over the film (app #645).

#include <gtest/gtest.h>

#include <algorithm>
#include <chrono>
#include <initializer_list>
#include <memory>
#include <string>

#include "mkv_test_support.hpp"
#include "piece_source.hpp"
#include "seekserve/mp4_chapterless_source.hpp"
#include "seekserve/mp4_structure.hpp"

namespace seekserve {
namespace {

using namespace mkvtest;
using namespace std::chrono_literals;

Bytes fixture(const std::string& name) {
    auto file = read_file(std::string(SEEKSERVE_FIXTURE_DIR) + "/" + name);
    EXPECT_FALSE(file.empty()) << name;
    return file;
}

int count(const Bytes& file, const std::string& word) {
    int n = 0;
    std::string text(file.begin(), file.end());
    for (auto at = text.find(word); at != std::string::npos; at = text.find(word, at + 1)) ++n;
    return n;
}

Bytes served(Mp4ChapterlessSource& source, std::int64_t step) {
    Bytes out;
    while (static_cast<std::int64_t>(out.size()) < source.file_size()) {
        auto got = source.read(static_cast<std::int64_t>(out.size()), step, 0ms);
        if (!got || got.value().empty()) break;
        out.insert(out.end(), got.value().begin(), got.value().end());
    }
    return out;
}

TEST(Mp4ChapterlessSource, TheTrackOfTheChaptersIsFreeSpace) {
    auto file = fixture("mp4_chapters.mp4");
    Mp4ChapterlessSource source(std::make_shared<PieceSource>(file));
    ASSERT_TRUE(source.prepare(0ms));
    auto out = served(source, 65536);
    ASSERT_EQ(out.size(), file.size()) << "nothing moves";
    EXPECT_EQ(count(file, "trak"), 4);
    EXPECT_EQ(count(out, "trak"), 3) << "video, audio and the real subtitles stay";
    EXPECT_EQ(count(out, "tx3g"), count(file, "tx3g"));
    EXPECT_EQ(count(out, "chap"), 0) << "nothing names the track that is gone";
    // Only the types of the boxes change: the track's and its names'.
    std::size_t changed = 0;
    for (std::size_t i = 0; i < file.size(); ++i) changed += file[i] != out[i];
    EXPECT_LE(changed, 4u * 4u);
}

TEST(Mp4ChapterlessSource, AReadMayStartOrEndInsideAChangedType) {
    auto file = fixture("mp4_chapters.mp4");
    Mp4ChapterlessSource source(std::make_shared<PieceSource>(file));
    ASSERT_TRUE(source.prepare(0ms));
    auto whole = served(source, 1 << 20);
    for (std::int64_t step : {3, 7}) EXPECT_EQ(served(source, step), whole) << step;
}

TEST(Mp4ChapterlessSource, AFileWithoutChaptersIsServedAsItIs) {
    for (const char* name : {"mp4_avc_aac.mp4", "mp4_avc_aac_faststart.mp4", "mp4_hevc_ac3.mp4",
                             "mp4_fragmented.mp4", "subtitles_base.mkv"}) {
        auto file = fixture(name);
        Mp4ChapterlessSource source(std::make_shared<PieceSource>(file));
        ASSERT_TRUE(source.prepare(0ms)) << name;
        EXPECT_EQ(served(source, 65536), file) << name;
    }
}

TEST(Mp4ChapterlessSource, ABrokenFileIsServedAsItIs) {
    auto file = fixture("mp4_chapters.mp4");
    auto at = std::string(file.begin(), file.end()).find("moov");
    file[at - 4] = 0x7f;  // a moov longer than the file
    Mp4ChapterlessSource source(std::make_shared<PieceSource>(file));
    ASSERT_TRUE(source.prepare(0ms));
    EXPECT_EQ(served(source, 65536), file);
}

// What a TV asks first is the head: it gets it while the moov, at the end,
// is still to download, and then a moov without the chapters.
TEST(Mp4ChapterlessSource, TheBytesBeforeAMoovAtTheEndDoNotWaitForIt) {
    auto file = fixture("mp4_chapters.mp4");
    auto pieces = std::make_shared<PieceSource>(file);
    const auto end = static_cast<std::int64_t>(file.size());
    pieces->lose(PieceSource::kPiece * 3, end - 1);
    Mp4ChapterlessSource source(pieces);
    ASSERT_TRUE(source.prepare(0ms)) << "no answer waits";
    auto head = source.read(0, PieceSource::kPiece * 3, 0ms);
    ASSERT_TRUE(head);
    EXPECT_EQ(head.value(), Bytes(file.begin(), file.begin() + PieceSource::kPiece * 3));

    pieces->arrive();
    auto out = served(source, 4096);
    EXPECT_EQ(out.size(), file.size());
    EXPECT_EQ(count(out, "trak"), 3);
}

// Never slower than the file itself: with a part of the moov missing it goes
// as it is, and stays so, for a TV that asks for it in two times.
TEST(Mp4ChapterlessSource, AMoovNotAllHereIsServedAsItIs) {
    auto file = fixture("mp4_chapters.mp4");
    const auto moov = static_cast<std::int64_t>(std::string(file.begin(), file.end()).find("moov")) - 4;
    auto pieces = std::make_shared<PieceSource>(file);
    const auto last = static_cast<std::int64_t>(file.size()) - 1;
    pieces->lose(last, last);
    ASSERT_LT(moov / PieceSource::kPiece, last / PieceSource::kPiece);
    Mp4ChapterlessSource source(pieces);
    ASSERT_TRUE(source.read(moov, 64, 0ms));
    pieces->arrive();
    EXPECT_EQ(served(source, 4096), file);
}

Bytes box(const std::string& type, const Bytes& payload, bool large = false) {
    const std::uint64_t size = payload.size() + (large ? 16 : 8);
    Bytes out;
    auto put = [&](std::uint64_t v, int n) {
        while (n-- > 0) out.push_back(static_cast<std::uint8_t>(v >> (8 * n)));
    };
    put(large ? 1 : size, 4);
    out.insert(out.end(), type.begin(), type.end());
    if (large) put(size, 8);
    out.insert(out.end(), payload.begin(), payload.end());
    return out;
}

Bytes joined(std::initializer_list<Bytes> parts) {
    Bytes out;
    for (const auto& p : parts) out.insert(out.end(), p.begin(), p.end());
    return out;
}

Bytes track(std::uint8_t id, const std::string& handler, const Bytes& tref = {}) {
    Bytes tkhd(84, 0), hdlr(24, 0);
    tkhd[15] = id;
    std::copy(handler.begin(), handler.end(), hdlr.begin() + 8);
    return box("trak", joined({box("tkhd", tkhd), tref, box("mdia", box("hdlr", hdlr))}));
}

Bytes names(const std::string& type, std::initializer_list<std::uint8_t> ids) {
    Bytes payload;
    for (auto id : ids) payload.insert(payload.end(), {0, 0, 0, id});
    return box(type, payload);
}

TEST(Mp4ChapterlessSource, OnlyTheTextOfTheChaptersGoes) {
    // The film names a text and a picture for its chapters, and a timecode;
    // the sound names the text only. The other text track is of nobody.
    auto moov = joined({track(1, "vide", box("tref", joined({names("chap", {3, 4}), names("tmcd", {5})}))),
                        track(2, "soun", box("tref", names("chap", {3}))), track(3, "text"),
                        track(4, "vide"), track(5, "tmcd"), track(6, "text")});
    for (bool large : {false, true}) {
        auto file = joined({box("ftyp", Bytes(8, 0)), box("mdat", Bytes(100, 0), large), box("moov", moov, large)});
        Mp4ChapterlessSource source(std::make_shared<PieceSource>(file));
        auto out = served(source, 64);
        ASSERT_EQ(out.size(), file.size());
        EXPECT_EQ(count(out, "trak"), 5);
        EXPECT_EQ(count(out, "text"), 2) << "one of them inside the free box";
        EXPECT_EQ(count(out, "chap"), 1) << "the film still names the picture";
        EXPECT_EQ(count(out, "tmcd"), 2);
        EXPECT_EQ(count(out, "free"), 2);
    }
}

// The head of the moov is what the TV waits for: only when it is here is it
// known whether the rest is.
TEST(Mp4ChapterlessSource, WhatIsStillMissingIsNotGivenUpBeforeItsRead) {
    auto file = fixture("mp4_chapters.mp4");
    const auto moov = static_cast<std::int64_t>(std::string(file.begin(), file.end()).find("moov")) - 4;
    auto pieces = std::make_shared<PieceSource>(file);
    pieces->lose(moov, moov + 7);
    Mp4ChapterlessSource source(pieces);
    EXPECT_FALSE(source.read(moov, 64, 0ms));
    pieces->arrive();
    EXPECT_EQ(count(served(source, 4096), "trak"), 3);

    pieces->lose(0, 7);
    Mp4ChapterlessSource from_the_start(pieces);
    EXPECT_FALSE(from_the_start.read(0, 64, 0ms));
    pieces->arrive();
    EXPECT_EQ(count(served(from_the_start, 4096), "trak"), 3);
}

// Its fragments name the tracks too: without one of them it would be broken.
TEST(Mp4ChapterlessSource, AFragmentedFileIsServedAsItIs) {
    auto moov = joined({track(1, "vide", box("tref", names("chap", {3}))), track(3, "text"),
                        box("mvex", Bytes(8, 0))});
    auto file = joined({box("ftyp", Bytes(8, 0)), box("moov", moov), box("moof", Bytes(16, 0))});
    Mp4ChapterlessSource source(std::make_shared<PieceSource>(file));
    EXPECT_EQ(served(source, 64), file);
}

TEST(Mp4ChapterlessSource, CancelStopsTheSourceInside) {
    auto pieces = std::make_shared<PieceSource>(fixture("mp4_chapters.mp4"));
    Mp4ChapterlessSource source(pieces);
    source.cancel();
    EXPECT_TRUE(pieces->cancelled);
    EXPECT_EQ(source.read(0, 16, 0ms).error(), make_error_code(errc::cancelled));
}

}  // namespace
}  // namespace seekserve
