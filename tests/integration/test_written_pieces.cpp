// A stream opened while a piece is still being written (app #582): libtorrent
// says it has a piece once its hash passes, which it checks from memory, and
// the file may not have its bytes yet. One write is held for as long as the
// test wants (held_write.hpp). Offline: a second session seeds the torrent on
// 127.0.0.1 and the engine reaches it only through LoopbackSocks5.

#include <gtest/gtest.h>

#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <functional>
#include <future>
#include <iostream>
#include <memory>
#include <mutex>
#include <optional>
#include <set>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

#include <libtorrent/add_torrent_params.hpp>
#include <libtorrent/alert_types.hpp>
#include <libtorrent/create_torrent.hpp>
#include <libtorrent/hex.hpp>
#include <libtorrent/load_torrent.hpp>
#include <libtorrent/read_resume_data.hpp>
#include <libtorrent/session.hpp>
#include <libtorrent/session_params.hpp>
#include <libtorrent/settings_pack.hpp>
#include <libtorrent/torrent_info.hpp>
#include <libtorrent/torrent_status.hpp>
#include <nlohmann/json.hpp>

#include "seekserve/engine.hpp"
#include "seekserve/logger.hpp"

#include "held_hooks.hpp"
#include "held_write.hpp"
#include "http_range_client.hpp"
#include "loopback_socks5.hpp"

bool seekserve_test_before_write(int piece, libtorrent::storage_error& error) {
    seekserve::test::HeldWrite::before(piece);
    return !seekserve::test::FailedWrite::now(piece, error);
}
void seekserve_test_before_priorities() {
    seekserve::test::HeldWrite::before(seekserve::test::HeldWrite::kPriorities);
}
void seekserve_test_before_deletion() {
    seekserve::test::HeldWrite::before(seekserve::test::HeldWrite::kDeletion);
}
void seekserve_test_before_release() {
    seekserve::test::HeldWrite::before(seekserve::test::HeldWrite::kRelease);
}
void seekserve_test_before_answer(bool held_others_back) {
    seekserve::test::FailedWrite::before_answer();
    if (held_others_back) seekserve::test::LateAnswers::before();
}

namespace seekserve {
namespace {

namespace fs = std::filesystem;
using json = nlohmann::json;
using namespace std::chrono_literals;
using test::FailedWrite;
using test::HeldWrite;
using test::http_get_body;
using test::LateAnswers;
using test::LoopbackSocks5;

constexpr int kPiece = 16 * 1024;  // one block: a piece is one write
constexpr int kFilePieces = 8;
constexpr int kHeldPiece = 5;
const char* const kFolder = "Film";
const char* const kFilm = "a.mkv";
const char* const kOther = "b.mkv";

template <typename Pred>
bool wait_for(Pred done, std::chrono::seconds limit = 20s) {
    auto until = std::chrono::steady_clock::now() + limit;
    while (std::chrono::steady_clock::now() < until) {
        if (done()) return true;
        std::this_thread::sleep_for(10ms);
    }
    return done();
}

std::string content_of(int size, std::uint32_t seed) {
    std::string data(static_cast<std::size_t>(size), '\0');
    std::uint32_t x = seed * 2654435761u + 1;
    for (auto& c : data) {
        x = x * 1664525u + 1013904223u;
        c = static_cast<char>(x >> 24);
    }
    return data;
}

class WrittenPiecesTest : public ::testing::Test {
protected:
    // Whole pieces: the two files share none.
    virtual int film_size() const { return kPiece * kFilePieces; }
    virtual int other_size() const { return kPiece * kFilePieces; }
    virtual void configure(SeekServeEngine::Config&) const {}

    void SetUp() override {
        dir_ = fs::temp_directory_path() / ("seekserve_written_" + std::to_string(::getpid()));
        fs::remove_all(dir_);
        fs::create_directories(dir_ / "seed" / kFolder);
        fs::create_directories(dir_ / "engine");
        film_ = content_of(film_size(), 1);
        other_ = content_of(other_size(), 2);
        write(kFilm, film_);
        write(other_name_, other_);
        ti_ = torrent_of(kFolder);

        lt::settings_pack sp;
        sp.set_str(lt::settings_pack::listen_interfaces, "127.0.0.1:0");
        sp.set_bool(lt::settings_pack::enable_dht, false);
        sp.set_bool(lt::settings_pack::enable_lsd, false);
        sp.set_bool(lt::settings_pack::enable_upnp, false);
        sp.set_bool(lt::settings_pack::enable_natpmp, false);
        seeder_ = std::make_unique<lt::session>(lt::session_params{sp});
        seed(ti_);

        ASSERT_NE(proxy_.port(), 0);
        SeekServeEngine::Config config;
        config.session.save_path = (dir_ / "engine").string();
        config.session.enable_webtorrent = false;
        config.session.resume_data = true;
        config.session.proxy.enabled = true;
        config.session.proxy.hostname = "127.0.0.1";
        config.session.proxy.port = proxy_.port();
        config.cache.db_path = (dir_ / "cache.db").string();
        config.auth_token = "tok";
        configure(config);
        cache_ = config.cache;
        config_ = config;
        start_engine();
    }

    void start_engine() {
        engine_ = std::make_unique<SeekServeEngine>(config_);
        const auto started = engine_->start_server(0);
        ASSERT_TRUE(started);
        control_port_ = started.value();
    }

    void TearDown() override {
        engine_.reset();
        seeder_.reset();
        std::error_code ec;
        fs::remove_all(dir_, ec);
    }

    void write(const char* name, const std::string& data, const char* folder = kFolder) {
        fs::create_directories(dir_ / "seed" / folder);
        std::ofstream((dir_ / "seed" / folder / name).string(), std::ios::binary)
            .write(data.data(), static_cast<std::streamsize>(data.size()));
    }

    // The torrent of what write() put in a folder.
    std::shared_ptr<lt::torrent_info const> torrent_of(const char* folder, int piece = kPiece) {
        auto files = lt::list_files((dir_ / "seed" / folder).string());
        std::sort(files.begin(), files.end(),
                  [](const auto& a, const auto& b) { return a.filename < b.filename; });
        lt::create_torrent ct(std::move(files), piece, lt::create_torrent::v1_only);
        lt::set_piece_hashes(ct, (dir_ / "seed").string());
        return lt::load_torrent_buffer(ct.generate_buf()).ti;
    }

    void seed(std::shared_ptr<lt::torrent_info const> torrent) {
        lt::add_torrent_params atp;
        atp.ti = std::move(torrent);
        atp.save_path = (dir_ / "seed").string();
        atp.flags &= ~(lt::torrent_flags::auto_managed | lt::torrent_flags::paused);
        auto handle = seeder_->add_torrent(std::move(atp));
        ASSERT_TRUE(wait_for([&] { return handle.status().state == lt::torrent_status::seeding; }));
    }

    std::string magnet_of(const lt::torrent_info& torrent) const {
        auto const& v1 = torrent.info_hashes().v1;
        return "magnet:?xt=urn:btih:" +
               lt::aux::to_hex({v1.data(), static_cast<std::ptrdiff_t>(v1.size())}) +
               "&x.pe=127.0.0.1:" + std::to_string(seeder_->listen_port());
    }

    void add() { id_ = add(*ti_); }

    TorrentId add(const lt::torrent_info& torrent) {
        auto added = engine_->add_torrent(magnet_of(torrent));
        EXPECT_TRUE(added);
        if (!added) return {};
        const auto id = added.value();
        EXPECT_TRUE(wait_for([&] {
            return json::parse(engine_->get_status_json(id)).value("has_metadata", false);
        }));
        return id;
    }

    json status() { return json::parse(engine_->get_status_json(id_)); }

    // Every piece the torrent wants has passed its hash.
    bool verified() {
        const auto s = status();
        const auto state = s.value("state", 0);
        return s.value("progress", 0.0) >= 1.0 && (state == lt::torrent_status::finished ||
                                                   state == lt::torrent_status::seeding);
    }

    std::string read(int piece, FileIndex file = 0) {
        const auto from = piece * kPiece;
        return http_get_body(engine_->get_stream_url(id_, file).value(),
                             "bytes=" + std::to_string(from) + "-" + std::to_string(from + kPiece - 1));
    }

    // The pieces the resume data in the database say are there.
    lt::typed_bitfield<lt::piece_index_t> saved_row() {
        lt::error_code ec;
        return lt::read_resume_data(OfflineCacheManager(cache_).load_resume_data(id_), ec)
            .have_pieces;
    }
    // Those of the film: some of the other file may come before the files are
    // chosen.
    std::set<int> saved() {
        const auto row = saved_row();
        std::set<int> pieces;
        for (int p = 0; p < std::min(kFilePieces, row.size()); ++p) {
            if (row[lt::piece_index_t{p}]) pieces.insert(p);
        }
        return pieces;
    }
    int saved_pieces() { return static_cast<int>(saved().size()); }

    // The engine closed, from another thread.
    std::future<void> close() {
        return std::async(std::launch::async, [&] { engine_.reset(); });
    }

    std::string right(int piece, FileIndex file = 0) const {
        return (file == 0 ? film_ : other_).substr(static_cast<std::size_t>(piece) * kPiece, kPiece);
    }

    std::string on_disk(int piece, FileIndex file = 0) {
        std::string bytes(static_cast<std::size_t>(kPiece), '\0');
        std::ifstream in(dir_ / "engine" / kFolder / (file == 0 ? kFilm : kOther), std::ios::binary);
        in.seekg(static_cast<std::streamoff>(piece) * kPiece);
        in.read(bytes.data(), kPiece);
        return bytes;
    }

    // The film as the seeder has it, in its file: a stream may still read one
    // that was deleted.
    void expect_the_film_on_disk() {
        for (int p = 0; p < kFilePieces; ++p) EXPECT_TRUE(on_disk(p) == right(p)) << p;
    }

    // The file opened again until every piece of it asked is read from the
    // file, right each time.
    void expect_read_from_the_file(FileIndex file, const std::vector<int>& pieces) {
        EXPECT_TRUE(wait_for([&] {
            EXPECT_TRUE(engine_->select_file(id_, file));
            std::this_thread::sleep_for(20ms);
            for (int p : pieces) EXPECT_EQ(read(p, file), right(p, file)) << p;
            return status().value("piece_reads", -1) == 0;
        }, 3s)) << engine_->get_status_json(id_);
    }

    // The film and the file behind it chosen, then `bytes_per_second`. Slow
    // until then, or the pieces of the files nobody chose come too, and a
    // write held before the choice would hold the choice.
    void add_and_choose(FileIndex behind, int bytes_per_second = 0) {
        proxy_.limit_download(kPiece / 2);
        add();
        ASSERT_TRUE(engine_->set_wanted_files(id_, 0, behind));
        std::this_thread::sleep_for(100ms);
        proxy_.limit_download(bytes_per_second);
    }

    // The torrent with every wanted piece verified and the write of the held
    // one waiting.
    void download_with_a_held_write(const HeldWrite& write, FileIndex behind) {
        add_and_choose(behind);
        EXPECT_TRUE(wait_for([&] { return write.reached() && verified(); }))
            << engine_->get_status_json(id_);
    }

    // The stream opened again with the write of kHeldPiece held: what it
    // gives of that piece, let go once the stream has had time to answer.
    std::string read_while_written(FileIndex behind) {
        HeldWrite write(kHeldPiece);
        download_with_a_held_write(write, behind);
        EXPECT_TRUE(engine_->select_file(id_, 0));
        auto answer = std::async(std::launch::async, [&] { return read(kHeldPiece); });
        answer.wait_for(500ms);
        write.let_go();
        return answer.get();
    }

    // One file, seeded too.
    void write_second_torrent(int pieces = kFilePieces) {
        write(kFilm, content_of(kPiece * pieces, 3), "Second");
        second_ = torrent_of("Second");
        seed(second_);
    }

    // The seeder's part of close_redundant_connections off.
    void keep_the_seeder() {
        lt::settings_pack sp;
        sp.set_bool(lt::settings_pack::close_redundant_connections, false);
        seeder_->apply_settings(sp);
    }

    fs::path dir_;
    std::string film_;
    std::string other_;
    const char* other_name_ = kOther;
    std::shared_ptr<lt::torrent_info const> ti_;
    std::shared_ptr<lt::torrent_info const> second_;
    std::unique_ptr<lt::session> seeder_;
    LoopbackSocks5 proxy_;
    CacheConfig cache_;
    SeekServeEngine::Config config_;
    std::unique_ptr<SeekServeEngine> engine_;
    int control_port_ = 0;
    TorrentId id_;
};

// The other file not wanted: libtorrent still has its picker.
TEST_F(WrittenPiecesTest, AnUnfinishedTorrentGivesTheRightBytes) {
    EXPECT_EQ(read_while_written(/*behind=*/-1), right(kHeldPiece));
}

// Every piece there: libtorrent keeps no count of the writes.
TEST_F(WrittenPiecesTest, AFinishedTorrentGivesTheRightBytes) {
    EXPECT_EQ(read_while_written(/*behind=*/1), right(kHeldPiece));
}

// Once written the pieces are read from the file, chunk by chunk: only those
// still in memory are worth a whole piece through libtorrent.
TEST_F(WrittenPiecesTest, AFileAlreadyWrittenIsReadFromTheFile) {
    add();
    ASSERT_TRUE(engine_->set_wanted_files(id_, 0, 1));
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);

    EXPECT_TRUE(wait_for([&] {
        EXPECT_TRUE(engine_->select_file(id_, 0));
        std::this_thread::sleep_for(20ms);
        for (int p = 0; p < kFilePieces; ++p) EXPECT_EQ(read(p), right(p)) << p;
        return status().value("piece_reads", -1) == 0;
    })) << engine_->get_status_json(id_);
}

// A download under way: nothing but the stream's opening asks for the flush.
TEST_F(WrittenPiecesTest, AnUnfinishedFileIsReadFromTheFileWhereItIsWritten) {
    proxy_.limit_download(kPiece);
    add();
    ASSERT_TRUE(engine_->select_file(id_, 0));
    EXPECT_EQ(read(0), right(0));

    EXPECT_TRUE(wait_for([&] {
        EXPECT_TRUE(engine_->select_file(id_, 0));
        std::this_thread::sleep_for(20ms);
        EXPECT_EQ(read(0), right(0));
        return status().value("piece_reads", -1) == 0;
    }, 2s)) << engine_->get_status_json(id_);
    EXPECT_FALSE(verified());
}

// The app asks once what becomes of a share: bytes that are there but not
// written yet are no reason to say it is not known.
TEST_F(WrittenPiecesTest, AShareIsKnownWhileItsFileIsWritten) {
    SubtitleTrack lines;
    lines.language = "ita";
    lines.cues = {{500, 2000, "Riga"}};
    HeldWrite write(kHeldPiece);
    download_with_a_held_write(write, /*behind=*/1);
    auto share = engine_->open_share(
        id_, 0, "127.0.0.1", "127.0.0.1",
        std::make_shared<const SubtitleTrack>(checked_subtitle_track(lines).value()));
    ASSERT_TRUE(share);
    auto state = std::async(std::launch::async, [&, id = share.value().id] {
        return engine_->share_subtitles(id).value().state;
    });
    state.wait_for(500ms);
    write.let_go();
    EXPECT_EQ(state.get(), SubtitleShareState::unsupported);
}

// libtorrent saves only the pieces that are written: closed on a file just
// finished, the engine waits for them, or the film starts again at 87 %.
TEST_F(WrittenPiecesTest, TheEngineClosedOnAFileJustFinishedKeepsAllItsPieces) {
    HeldWrite write(kHeldPiece);
    download_with_a_held_write(write, /*behind=*/-1);
    auto closing = close();
    closing.wait_for(500ms);
    write.let_go();
    closing.get();

    EXPECT_EQ(saved_pieces(), kFilePieces);
}

// With no save every now and then (resume_save_interval): the flush saves it.
TEST_F(WrittenPiecesTest, AFinishedFileIsSavedWholeWhileTheEngineRuns) {
    HeldWrite write(kHeldPiece);
    download_with_a_held_write(write, /*behind=*/-1);
    write.let_go();
    EXPECT_TRUE(wait_for([&] { return saved_pieces() == kFilePieces; }, 3s)) << saved_pieces();
}

// A process killed there must not start again with a piece it does not have.
TEST_F(WrittenPiecesTest, APieceNotWrittenYetIsNotSavedAsThere) {
    HeldWrite write(kHeldPiece);
    download_with_a_held_write(write, /*behind=*/1);
    std::this_thread::sleep_for(300ms);
    EXPECT_LT(saved_pieces(), kFilePieces);
    write.let_go();
    EXPECT_TRUE(wait_for([&] { return saved_pieces() == kFilePieces; }, 3s)) << saved_pieces();
}

// libtorrent tells the end of a flush after it let the jobs behind it go: a
// hash among them may be told first, and its piece is not written.
TEST_F(WrittenPiecesTest, AFlushSaysNothingOfThePiecesThatCameBehindIt) {
    HeldWrite write(std::set<int>{0, 1, 2, 3, 4, 5, 6, 7});
    proxy_.limit_download(kPiece / 2);
    add();
    ASSERT_TRUE(engine_->set_wanted_files(id_, 0, -1));
    ASSERT_TRUE(wait_for([&] { return write.reached(); }));
    const auto before = write.reached_pieces();
    ASSERT_TRUE(engine_->select_file(id_, 0));  // its flush waits for them
    proxy_.limit_download(0);
    std::this_thread::sleep_for(500ms);  // the others wait for the flush

    LateAnswers late(200ms);
    write.let_go(before);
    ASSERT_TRUE(wait_for([&] { return write.reached_pieces().size() > before.size() && verified(); }))
        << engine_->get_status_json(id_);
    std::this_thread::sleep_for(500ms);
    std::vector<std::pair<int, std::future<std::string>>> answers;
    for (int p : write.reached_pieces()) {
        if (before.count(p) || answers.size() == 2) continue;  // the server takes four readers
        answers.emplace_back(p, std::async(std::launch::async, [this, p] { return read(p); }));
    }
    std::this_thread::sleep_for(500ms);
    write.let_go();
    for (auto& [piece, answer] : answers) EXPECT_EQ(answer.get(), right(piece)) << piece;
}

// A pause has no flush of libtorrent's own to tell of the writes, and a whole
// torrent's answer counts every piece.
TEST_F(WrittenPiecesTest, APauseDoesNotSaveAPieceNotWrittenYet) {
    HeldWrite write(kHeldPiece);
    download_with_a_held_write(write, /*behind=*/1);
    ASSERT_TRUE(engine_->pause_torrent(id_));
    std::this_thread::sleep_for(300ms);
    EXPECT_FALSE(saved().count(kHeldPiece));
    write.let_go();
    EXPECT_TRUE(wait_for([&] { return saved_pieces() == kFilePieces; }, 3s)) << saved_pieces();
}

TEST_F(WrittenPiecesTest, APieceWrittenAfterThePauseIsSaved) {
    HeldWrite write(std::set<int>{0, 1, 2, 3, 4, 5, 6, 7});
    add_and_choose(/*behind=*/1, kPiece);
    ASSERT_TRUE(wait_for([&] { return write.reached(); }));
    const int piece = *write.reached_pieces().begin();
    std::this_thread::sleep_for(200ms);  // its hash
    ASSERT_TRUE(engine_->pause_torrent(id_));
    std::this_thread::sleep_for(300ms);
    EXPECT_FALSE(saved().count(piece));
    write.let_go();
    EXPECT_TRUE(wait_for([&] { return saved().count(piece) > 0; }, 3s)) << piece;
}

// The choice of files is a job of the disk too, and one asked during another
// waits for it: the last one is saved, not the one under way when it closed.
TEST_F(WrittenPiecesTest, TheEngineClosedRightAfterAChoiceOfFilesSavesTheLast) {
    proxy_.limit_download(kPiece / 2);
    add();
    std::future<void> closed;
    {
        HeldWrite choice(HeldWrite::kPriorities);
        ASSERT_TRUE(engine_->set_wanted_files(id_, 0, -1));
        ASSERT_TRUE(wait_for([&] { return choice.reached(); }));
        ASSERT_TRUE(engine_->set_wanted_files(id_, 1, -1));
        closed = close();
        std::this_thread::sleep_for(200ms);
    }
    closed.get();

    lt::error_code ec;
    const auto row = lt::read_resume_data(OfflineCacheManager(cache_).load_resume_data(id_), ec);
    ASSERT_FALSE(ec) << ec.message();
    ASSERT_EQ(row.file_priorities.size(), 2u);
    EXPECT_EQ(row.file_priorities[0], lt::dont_download);
    EXPECT_NE(row.file_priorities[1], lt::dont_download);
}

// Room in the index for one film and a half.
class WrittenPiecesQuotaTest : public WrittenPiecesTest {
protected:
    void configure(SeekServeEngine::Config& config) const override {
        config.cache.max_storage_bytes = film_size() + film_size() / 2;
        config.session.close_redundant_connections = false;
    }
    // The connection stays when a file is finished: the next one needs it.
    void SetUp() override {
        WrittenPiecesTest::SetUp();
        keep_the_seeder();
    }
    std::set<FileIndex> whole() const {
        std::set<FileIndex> files;
        for (const auto& entry : OfflineCacheManager(cache_).list_cached()) {
            if (entry.offline_ready) files.insert(entry.file_index);
        }
        return files;
    }
};

TEST_F(WrittenPiecesQuotaTest, TheWantedFilesStayInTheIndexOverTheQuota) {
    add_and_choose(/*behind=*/1);
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);

    EXPECT_TRUE(wait_for([&] { return whole() == std::set<FileIndex>{0, 1}; }, 3s));
}

TEST_F(WrittenPiecesQuotaTest, AFileThatLeftTheIndexComesBackWhenItIsChosenAgain) {
    add_and_choose(/*behind=*/-1);
    ASSERT_TRUE(wait_for([&] { return whole() == std::set<FileIndex>{0}; }));
    ASSERT_TRUE(engine_->select_file(id_, 1));
    ASSERT_TRUE(wait_for([&] { return whole() == std::set<FileIndex>{1}; }))
        << engine_->get_status_json(id_);

    ASSERT_TRUE(engine_->select_file(id_, 0));
    EXPECT_TRUE(wait_for([&] { return whole().count(0) == 1; }, 3s));
}

// The last choice of a torrent stays when its film is over: whole, it leaves
// its room to those of the others.
TEST_F(WrittenPiecesQuotaTest, AWholeFilmMakesRoomForTheOneOfAnotherTorrent) {
    write_second_torrent();
    add_and_choose(/*behind=*/-1);
    ASSERT_TRUE(wait_for([&] { return whole() == std::set<FileIndex>{0}; }));
    const auto first = id_;
    std::this_thread::sleep_for(1100ms);  // the index counts in seconds

    id_ = add(*second_);
    ASSERT_TRUE(engine_->select_file(id_, 0));
    ASSERT_TRUE(wait_for([&] { return OfflineCacheManager(cache_).is_offline_ready(id_, 0); }))
        << engine_->get_status_json(id_);
    EXPECT_TRUE(wait_for([&] { return !OfflineCacheManager(cache_).is_offline_ready(first, 0); }, 3s));
}

// The stream server is another one at each start, and a finished file and the
// app's own calls look for it meanwhile (app #686). It is for the build
// `tsan`: elsewhere it can pass with the race.
TEST_F(WrittenPiecesQuotaTest, TheServersStartAgainWhileFilesEnd) {
    add_and_choose(/*behind=*/1, kPiece * kFilePieces);
    std::atomic<bool> over{false};
    auto asking = std::async(std::launch::async, [&] {
        while (!over) {
            (void)engine_->get_stream_url(id_, 0);
            (void)engine_->get_status_json(id_);
        }
    });
    const bool both = wait_for([&] {
        engine_->stop_server();
        EXPECT_TRUE(engine_->start_server(0));
        return whole() == std::set<FileIndex>{0, 1};
    });
    over = true;
    asking.get();
    ASSERT_TRUE(both) << engine_->get_status_json(id_);
    for (int p = 0; p < kFilePieces; ++p) EXPECT_EQ(read(p), right(p)) << p;
}

// Gone while it was half there, by the quota of an engine before this one.
TEST_F(WrittenPiecesQuotaTest, AFileThatLeftTheIndexComesBackWhenItIsFinished) {
    add_and_choose(/*behind=*/-1, kPiece * 2);
    ASSERT_TRUE(wait_for([&] {
        const double there = status().value("progress", 0.0);
        return there > 0.0 && there < 0.8;
    }));
    CacheConfig nothing = cache_;
    nothing.max_storage_bytes = 1;
    ASSERT_TRUE(wait_for([&] {
        OfflineCacheManager(nothing).enforce_quota();
        for (const auto& entry : OfflineCacheManager(cache_).list_cached()) {
            if (entry.file_index == 0) return false;
        }
        return true;
    }));
    ASSERT_LT(status().value("progress", 1.0), 1.0);
    proxy_.limit_download(0);
    EXPECT_TRUE(wait_for([&] { return whole().count(0) == 1; }));
}

// Room for no file: what stays in the index is what is in use.
class WrittenPiecesNoRoomTest : public WrittenPiecesQuotaTest {
protected:
    void configure(SeekServeEngine::Config& config) const override {
        WrittenPiecesQuotaTest::configure(config);
        config.cache.max_storage_bytes = 1;
    }
    std::optional<CacheEntry> row(const TorrentId& id) const {
        for (const auto& entry : OfflineCacheManager(cache_).list_cached()) {
            if (entry.torrent_id == id && entry.file_index == 0) return entry;
        }
        return std::nullopt;
    }
    // The film paused with some of it there, and the index told.
    void download_some() {
        add_and_choose(/*behind=*/-1, kPiece * 2);
        ASSERT_TRUE(wait_for([&] {
            const auto film = row(id_);
            return film && film->progress > 0.1;
        }));
        ASSERT_TRUE(engine_->pause_torrent(id_));
        ASSERT_LT(status().value("progress", 1.0), 1.0);
        proxy_.limit_download(0);
    }
    // Another torrent's film ends, and has the index brought within the quota.
    void finish_another() {
        const auto other = add(*second_);
        ASSERT_TRUE(engine_->select_file(other, 0));
        ASSERT_TRUE(wait_for([&] {
            const auto film = row(other);
            return film && film->offline_ready;
        })) << engine_->get_status_json(other);
        std::this_thread::sleep_for(300ms);  // the quota comes right after
    }
};

// Far longer than the sockets hold: its answer ends when it is read.
class WrittenPiecesReadFilmTest : public WrittenPiecesNoRoomTest {
protected:
    int film_size() const override { return kPiece * 512; }

    // A client that has read little of `url` while the other film ends.
    void finish_another_with_a_reader(const std::string& url) {
        const int reader = test::http_ask(url, "bytes=0-");
        ASSERT_GE(reader, 0);
        char byte;
        ASSERT_EQ(::recv(reader, &byte, 1, 0), 1);
        finish_another();
        EXPECT_TRUE(row(id_));
        ::close(reader);
    }
};

TEST_F(WrittenPiecesReadFilmTest, AFilmBeingReadStaysInTheIndex) {
    write_second_torrent();
    add_and_choose(/*behind=*/-1);
    ASSERT_TRUE(wait_for([&] { return whole() == std::set<FileIndex>{0}; }));
    finish_another_with_a_reader(engine_->get_stream_url(id_, 0).value());
}

TEST_F(WrittenPiecesReadFilmTest, AFilmReadThroughAShareStaysInTheIndex) {
    write_second_torrent();
    add_and_choose(/*behind=*/-1);
    ASSERT_TRUE(wait_for([&] { return whole() == std::set<FileIndex>{0}; }));
    const auto share = engine_->open_share(id_, 0, "127.0.0.1", "127.0.0.1");
    ASSERT_TRUE(share);
    finish_another_with_a_reader(share.value().url);
}

TEST_F(WrittenPiecesNoRoomTest, AFilmHalfThereStaysWhenAnotherTorrentEndsItsOwn) {
    write_second_torrent();
    download_some();
    finish_another();
    EXPECT_TRUE(row(id_));
}

// Restored paused: libtorrent knows which files it wants, no reader chose.
TEST_F(WrittenPiecesNoRoomTest, AFilmHalfThereBeforeARestartStaysToo) {
    write_second_torrent();
    download_some();
    engine_.reset();
    start_engine();
    ASSERT_TRUE(row(id_));
    finish_another();
    EXPECT_TRUE(row(id_));
}

// Its files deleted, a torrent added again starts from nothing.
TEST_F(WrittenPiecesNoRoomTest, AFilmDeletedAndAddedAgainIsNotReady) {
    write_second_torrent();
    add_and_choose(/*behind=*/-1);
    ASSERT_TRUE(wait_for([&] { return whole() == std::set<FileIndex>{0}; }));
    ASSERT_TRUE(engine_->remove_torrent(id_, /*delete_files=*/true));
    EXPECT_FALSE(row(id_));

    download_some();
    EXPECT_FALSE(status().value("offline_ready", true));
    finish_another();
    EXPECT_TRUE(row(id_));
}

// A film added again right after it was removed with its files, which
// libtorrent deletes in its own time (app #594).
class WrittenPiecesDeletionTest : public WrittenPiecesTest {
protected:
    // Over the time a deletion is held below.
    void configure(SeekServeEngine::Config& config) const override {
        config.session.delete_wait_timeout = 20s;
    }

    // The whole film, then removed with its files, whose deletion waits.
    void remove_the_film(const HeldWrite& deletion) {
        add_and_choose(/*behind=*/1);
        ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
        ASSERT_TRUE(engine_->remove_torrent(id_, /*delete_files=*/true));
        ASSERT_TRUE(wait_for([&] { return deletion.reached(); }));
    }
};

// Before, the new torrent took the old files for its own, and lost them.
TEST_F(WrittenPiecesDeletionTest, AFilmDeletedAndAddedAgainHasItsBytes) {
    HeldWrite deletion(HeldWrite::kDeletion);
    ASSERT_NO_FATAL_FAILURE(remove_the_film(deletion));
    auto again = std::async(std::launch::async, [&] { add_and_choose(/*behind=*/1); });
    EXPECT_EQ(again.wait_for(2s), std::future_status::timeout) << "added over the old files";
    deletion.let_go();
    again.get();
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
    EXPECT_TRUE(wait_for([&] { return saved_pieces() == kFilePieces; }, 3s)) << saved_pieces();
    expect_the_film_on_disk();
}

class WrittenPiecesStuckDeletionTest : public WrittenPiecesDeletionTest {
protected:
    static constexpr auto kLimit = 1s;
    void configure(SeekServeEngine::Config& config) const override {
        config.session.delete_wait_timeout = kLimit;
    }
};

// A disk that never ends: an error in place of wrong bytes, for that film alone.
TEST_F(WrittenPiecesStuckDeletionTest, OnlyTheFilmStillBeingDeletedIsRefused) {
    write_second_torrent();
    HeldWrite deletion(HeldWrite::kDeletion);
    ASSERT_NO_FATAL_FAILURE(remove_the_film(deletion));

    const auto timed_add = [&](const lt::torrent_info& torrent) {
        const auto from = std::chrono::steady_clock::now();
        auto added = engine_->add_torrent(magnet_of(torrent));
        return std::make_pair(added, std::chrono::steady_clock::now() - from);
    };
    const auto [refused, waited] = timed_add(*ti_);
    ASSERT_FALSE(refused);
    EXPECT_EQ(refused.error(), make_error_code(errc::files_being_deleted));
    EXPECT_LT(waited, 10 * kLimit);

    const auto second = timed_add(*second_).first;
    ASSERT_TRUE(second) << second.error().message();
    ASSERT_TRUE(engine_->remove_torrent(second.value(), /*delete_files=*/false));
    const auto [again, waited_again] = timed_add(*second_);
    EXPECT_TRUE(again);
    EXPECT_LT(waited_again, kLimit) << "waited once more for a deletion given up";
    EXPECT_FALSE(engine_->add_torrent(magnet_of(*ti_))) << "never given up for the film itself";

    deletion.let_go();
    ASSERT_TRUE(wait_for([&] { return !fs::exists(dir_ / "engine" / kFolder / kFilm); }));
    add_and_choose(/*behind=*/1);
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
    EXPECT_TRUE(wait_for([&] { return saved_pieces() == kFilePieces; }, 3s)) << saved_pieces();
    expect_the_film_on_disk();
}

// Nothing is wrong with the request: it can be sent again as it is.
TEST_F(WrittenPiecesStuckDeletionTest, TheControlApiSaysTheFilmIsStillBeingDeleted) {
    HeldWrite deletion(HeldWrite::kDeletion);
    ASSERT_NO_FATAL_FAILURE(remove_the_film(deletion));
    const auto add_by_api = [&](const std::string& uri) {
        return test::http_post_status(control_port_, "/api/torrents", "tok",
                                      json{{"uri", uri}}.dump());
    };
    EXPECT_EQ(add_by_api(magnet_of(*ti_)), 409);
    EXPECT_EQ(add_by_api("magnet:?nothing"), 400);
    deletion.let_go();
    EXPECT_EQ(add_by_api(magnet_of(*ti_)), 201);
}

// Subtitles come with the video, wanted as much.
class WrittenPiecesSubtitlesQuotaTest : public WrittenPiecesNoRoomTest {
protected:
    void SetUp() override {
        other_name_ = "b.srt";
        WrittenPiecesNoRoomTest::SetUp();
    }
};

TEST_F(WrittenPiecesSubtitlesQuotaTest, TheSubtitlesComeBackWithTheirVideo) {
    add_and_choose(/*behind=*/-1);
    ASSERT_TRUE(wait_for([&] { return whole() == std::set<FileIndex>{0, 1}; }));
    ASSERT_TRUE(engine_->set_wanted_files(id_, -1, -1));
    // A second connection: refused while the engine's own is writing.
    ASSERT_TRUE(wait_for([&] {
        OfflineCacheManager(cache_).enforce_quota();
        return whole().empty();
    }));
    ASSERT_TRUE(engine_->select_file(id_, 0));
    EXPECT_TRUE(wait_for([&] { return whole() == std::set<FileIndex>{0, 1}; }, 3s));
}

TEST_F(WrittenPiecesSubtitlesQuotaTest, TheSubtitlesStayInTheIndexWithTheirVideo) {
    {
        HeldWrite film(kHeldPiece);
        add_and_choose(/*behind=*/-1);
        ASSERT_TRUE(wait_for([&] { return whole() == std::set<FileIndex>{1}; }));
    }
    // The film ends last, and has the index brought within the quota.
    ASSERT_TRUE(wait_for([&] { return whole().count(0) == 1; }));
    EXPECT_TRUE(wait_for([&] { return whole() == std::set<FileIndex>{0, 1}; }, 1s));
}

// Nobody chose a file: every one downloads, and none is a reader's.
TEST_F(WrittenPiecesSubtitlesQuotaTest, TheFileJustFinishedStaysInTheIndex) {
    add();
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
    EXPECT_TRUE(wait_for([&] { return !whole().empty(); }, 3s));
}

class WrittenPiecesLongOtherTest : public WrittenPiecesTest {
protected:
    // Too long to be there before the film: some of its pieces may be asked
    // for before the files are chosen.
    int other_size() const override { return kPiece * 128; }
};

// Another file goes on: libtorrent flushes at the end of all of them. The file
// is finished for the engine, and saved, once its last write is done
// (patches/libtorrent/0015).
TEST_F(WrittenPiecesLongOtherTest, AFinishedFileIsSavedWholeWhileAnotherDownloads) {
    HeldWrite write(kHeldPiece);
    add_and_choose(/*behind=*/1, 4 * kPiece);
    ASSERT_TRUE(wait_for([&] { return write.reached() && status()["files"][0].value("complete", false); }))
        << engine_->get_status_json(id_);
    proxy_.limit_download(kPiece / 4);
    std::this_thread::sleep_for(1500ms);  // over a tick of the engine
    EXPECT_FALSE(saved().count(kHeldPiece));
    EXPECT_FALSE(status().value("offline_ready", true));
    write.let_go();
    EXPECT_TRUE(wait_for([&] { return saved_pieces() == kFilePieces; }, 3s)) << saved_pieces();
    EXPECT_FALSE(verified());
}

// What another torrent gets after the engine began to close is not waited
// for: with a few downloads there is always something being written.
TEST_F(WrittenPiecesTest, TheEngineClosedDuringADownloadDoesNotWaitForWhatComesNext) {
    // Pieces of the other file only: the second torrent has none so high.
    HeldWrite write(std::set<int>{8, 9, 10, 11, 12, 13, 14, 15});
    write_second_torrent();
    proxy_.limit_download(kPiece / 2);
    add();
    ASSERT_TRUE(engine_->set_wanted_files(id_, 1, -1));
    const auto second = add(*second_);
    ASSERT_TRUE(engine_->set_wanted_files(second, 0, -1));
    proxy_.limit_download(2 * kPiece);
    ASSERT_TRUE(wait_for([&] { return write.reached(); }));
    std::this_thread::sleep_for(200ms);  // its hash
    auto closing = close();
    std::this_thread::sleep_for(1500ms);
    write.let_go();
    const auto let_go = std::chrono::steady_clock::now();
    closing.get();
    EXPECT_LT(std::chrono::steady_clock::now() - let_go, 1s);
}

class WrittenPiecesShortEndTest : public WrittenPiecesTest {
protected:
    void configure(SeekServeEngine::Config& config) const override {
        config.session.resume_flush_timeout = 500ms;
    }
};

// A write longer than the engine may take to close loses its piece alone.
TEST_F(WrittenPiecesShortEndTest, AWriteThatTakesTooLongLosesOnlyItsPiece) {
    HeldWrite write(kHeldPiece);
    add_and_choose(/*behind=*/1, 4 * kPiece);
    ASSERT_TRUE(wait_for([&] {
        return write.reached() && status()["files"][0].value("downloaded", 0) >= 4 * kPiece;
    })) << engine_->get_status_json(id_);
    const auto there = engine_->get_status_json(id_);
    auto closing = close();
    std::this_thread::sleep_for(1500ms);
    write.let_go();
    closing.get();

    EXPECT_GT(saved_pieces(), 0) << there;
    EXPECT_FALSE(saved().count(kHeldPiece));
}

class WrittenPiecesEndsAheadTest : public WrittenPiecesTest {
protected:
    void configure(SeekServeEngine::Config& config) const override {
        config.scheduler.startup_focus_bytes = 2 * kPiece;
    }

    // The film there, and the ends of the other file, that nobody wants yet:
    // in libtorrent's part file. Flushed.
    void download_with_the_ends_ahead() {
        // Asked during the download: a finished torrent leaves the seeder.
        add_and_choose(/*behind=*/-1, 2 * kPiece);
        ASSERT_TRUE(engine_->fetch_ends_ahead(id_, 1));
        proxy_.limit_download(0);
        ASSERT_TRUE(wait_for([&] { return status().value("ends_ahead_left", -1) == 0 && verified(); }))
            << engine_->get_status_json(id_);
        ASSERT_TRUE(engine_->select_file(id_, 0));
        std::this_thread::sleep_for(200ms);
    }
};

// Chosen, the file takes its pieces out of the part file: until it has them
// they are not read from it.
TEST_F(WrittenPiecesEndsAheadTest, APieceThatCameAheadIsReadRightWhileItsFileIsMade) {
    download_with_the_ends_ahead();
    HeldWrite priorities(HeldWrite::kPriorities);
    ASSERT_TRUE(engine_->select_file(id_, 1));
    ASSERT_TRUE(wait_for([&] { return priorities.reached(); }));
    auto answer = std::async(std::launch::async, [&] { return read(kFilePieces - 1, 1); });
    answer.wait_for(500ms);
    priorities.let_go();
    EXPECT_EQ(answer.get(), right(kFilePieces - 1, 1));
}

TEST_F(WrittenPiecesEndsAheadTest, OnceItsFileIsMadeItIsReadFromTheFile) {
    download_with_the_ends_ahead();
    expect_read_from_the_file(1, {0, kFilePieces - 1});
}

class WrittenPiecesSharedTest : public WrittenPiecesTest {
protected:
    // The last piece has the start of the other file too.
    int film_size() const override { return kPiece * kFilePieces - 100; }
};

// The other file's part of it is no matter of who reads the film: gone from
// the disk, libtorrent could not read the piece any more.
TEST_F(WrittenPiecesSharedTest, APieceOfTwoFilesIsReadWithoutTheOther) {
    add();
    ASSERT_TRUE(engine_->set_wanted_files(id_, 0, 1));
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
    expect_read_from_the_file(0, {0, kFilePieces - 1});
    fs::remove(dir_ / "engine" / kFolder / kOther);

    ASSERT_TRUE(engine_->select_file(id_, 0));
    std::this_thread::sleep_for(100ms);
    EXPECT_EQ(read(kFilePieces - 1), right(kFilePieces - 1));
    EXPECT_EQ(status().value("piece_reads", -1), 0) << engine_->get_status_json(id_);
}

class WrittenPiecesLongFilmTest : public WrittenPiecesTest {
protected:
    int film_size() const override { return kPiece * kPieces; }
    static constexpr int kPieces = 2048;
};

// Asked again during a check, libtorrent does nothing: what that check has
// already found is still there.
TEST_F(WrittenPiecesLongFilmTest, ACheckAskedTwiceForgetsNothing) {
    add();
    ASSERT_TRUE(engine_->set_wanted_files(id_, 0, 1));
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);

    for (int i = 0; i < 10; ++i) {
        ASSERT_TRUE(engine_->recheck_torrent(id_));
        std::this_thread::sleep_for(1ms);
    }
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
    ASSERT_TRUE(engine_->select_file(id_, 0));
    std::this_thread::sleep_for(200ms);
    for (int p = 0; p < kPieces; p += 8) ASSERT_EQ(read(p), right(p)) << p;
    EXPECT_EQ(status().value("piece_reads", -1), 0) << engine_->get_status_json(id_);
}

class WrittenPiecesFailedTest : public WrittenPiecesTest {
protected:
    void configure(SeekServeEngine::Config& config) const override {
        // The seeder comes back soon to a torrent that lacks a piece again.
        config.session.min_reconnect_time = 1s;
    }

    // Every piece verified, and the write of the held one failed after that.
    void fail_the_last_write(boost::system::errc::errc_t why) {
        HeldWrite write(kHeldPiece);
        FailedWrite failure(kHeldPiece, why);
        download_with_a_held_write(write, /*behind=*/1);
        write.let_go();
        ASSERT_TRUE(wait_for([&] { return failure.done(); }));
    }
};

// Full for a while, then with room again: the pieces that were written are
// there, and once the torrent is whole its resume data are saved.
TEST_F(WrittenPiecesFailedTest, AfterAFullDiskTheWholeTorrentIsSaved) {
    HeldWrite write(std::set<int>{kHeldPiece, kHeldPiece + 1});
    FailedWrite full(kHeldPiece, boost::system::errc::no_space_on_device);
    add_and_choose(/*behind=*/1, 4 * kPiece);
    ASSERT_TRUE(wait_for([&] { return write.reached_pieces().size() == 2; }))
        << engine_->get_status_json(id_);
    std::this_thread::sleep_for(200ms);  // their hashes
    write.let_go({kHeldPiece});
    ASSERT_TRUE(wait_for([&] { return full.done(); }));
    std::this_thread::sleep_for(200ms);  // its error, with the other still waiting
    ASSERT_FALSE(verified());
    write.let_go();
    proxy_.limit_download(0);
    ASSERT_TRUE(engine_->resume_torrent(id_));

    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
    EXPECT_TRUE(wait_for([&] { return saved_row().all_set(); }, 5s)) << saved_row().count();
    expect_read_from_the_file(0, {0, kHeldPiece, kFilePieces - 1});
}

// libtorrent goes on as if it had the piece: whoever reads it gets it right.
TEST_F(WrittenPiecesFailedTest, APieceLostAtTheEndToAFullDiskComesAgain) {
    fail_the_last_write(boost::system::errc::no_space_on_device);
    EXPECT_FALSE(saved().count(kHeldPiece));

    std::this_thread::sleep_for(500ms);
    ASSERT_TRUE(engine_->resume_torrent(id_));  // room again
    EXPECT_TRUE(wait_for([&] { return on_disk(kHeldPiece) == right(kHeldPiece); }))
        << engine_->get_status_json(id_);
    EXPECT_TRUE(wait_for([&] { return saved_pieces() == kFilePieces; }, 5s)) << saved_pieces();
    EXPECT_EQ(read(kHeldPiece), right(kHeldPiece));
}

// Any other error stops the torrent until it is started again, which checks it.
TEST_F(WrittenPiecesFailedTest, APieceLostAtTheEndToABrokenDiskIsNotSavedAsThere) {
    fail_the_last_write(boost::system::errc::io_error);
    ASSERT_TRUE(engine_->pause_torrent(id_));
    std::this_thread::sleep_for(1500ms);  // over a tick of the engine
    EXPECT_FALSE(saved().count(kHeldPiece));

    ASSERT_TRUE(engine_->resume_torrent(id_));
    EXPECT_TRUE(wait_for([&] { return saved_pieces() == kFilePieces; })) << saved_pieces();
    EXPECT_EQ(on_disk(kHeldPiece), right(kHeldPiece));
}

// Two writes end together on two threads, and a flush waits for both: the one
// that failed is told before it.
TEST_F(WrittenPiecesFailedTest, AFailedWriteIsToldBeforeTheFlushThatWaitedForIt) {
    HeldWrite write(std::set<int>{kHeldPiece, kHeldPiece + 1});
    FailedWrite failure(kHeldPiece, boost::system::errc::io_error, /*late=*/600ms);
    add_and_choose(/*behind=*/1);
    ASSERT_TRUE(wait_for([&] { return write.reached_pieces().size() == 2 && verified(); }))
        << engine_->get_status_json(id_);
    write.let_go({kHeldPiece});
    std::this_thread::sleep_for(100ms);
    write.let_go();
    const auto until = std::chrono::steady_clock::now() + 1500ms;
    while (std::chrono::steady_clock::now() < until) {
        ASSERT_FALSE(saved().count(kHeldPiece));
        std::this_thread::sleep_for(10ms);
    }
}

// With the min_reconnect_time there is without a word, a minute: the seeder that
// was let go does not wait for it, and wait_for() waits less.
class WrittenPiecesSeederLetGoTest : public WrittenPiecesFailedTest {
protected:
    void configure(SeekServeEngine::Config&) const override {}
};

// The seeder is let go at the end, and the session has looked for others since:
// it is asked again all the same once the torrent lacks something (app #692).
TEST_F(WrittenPiecesSeederLetGoTest, APieceLostLongAfterTheEndComesAgain) {
    HeldWrite write(kHeldPiece);
    FailedWrite failure(kHeldPiece, boost::system::errc::no_space_on_device);
    download_with_a_held_write(write, /*behind=*/1);
    std::this_thread::sleep_for(3s);  // some ticks of libtorrent
    write.let_go();
    ASSERT_TRUE(wait_for([&] { return failure.done(); }));
    std::this_thread::sleep_for(500ms);
    ASSERT_TRUE(engine_->resume_torrent(id_));  // room again
    EXPECT_TRUE(wait_for([&] { return on_disk(kHeldPiece) == right(kHeldPiece); }))
        << engine_->get_status_json(id_);
}

// The same with no write that fails: the next file of a pack, chosen a while
// after the one before ended.
TEST_F(WrittenPiecesSeederLetGoTest, AFileChosenLongAfterTheEndComes) {
    add_and_choose(/*behind=*/-1);
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
    std::this_thread::sleep_for(3s);
    ASSERT_TRUE(engine_->set_wanted_files(id_, 1, -1));
    EXPECT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
}

// The queue of the alerts full, during an event of the engine that takes its
// time: what the alerts dropped would have said is read again (app #595).
class WrittenPiecesDroppedAlertsTest : public WrittenPiecesFailedTest {
protected:
    static constexpr int kQueue = 50;  // two and three times as long for those of a higher priority

    void configure(SeekServeEngine::Config& config) const override {
        WrittenPiecesFailedTest::configure(config);
        config.session.alert_queue_size = kQueue;
        // Gone at the end of the film, it does not come back in time.
        config.session.close_redundant_connections = false;
        config.session.delete_wait_timeout = 20s;
    }

    void SetUp() override {
        logger::set_level(logger::level::debug);  // it names the alerts lost
        WrittenPiecesFailedTest::SetUp();
        keep_the_seeder();
        write_second_torrent(kHeldPiece);  // the held piece is the film's alone
    }

    void TearDown() override {
        let_alerts_go();
        WrittenPiecesFailedTest::TearDown();
        logger::set_level(logger::level::info);
    }

    // From here on no alert is taken, and the queue is full for every
    // priority. No event of the engine may be fired meanwhile, as it would
    // wait too: a pause has one, a choice of files does not. The torrent already
    // there is slow, or one of its files would be the event.
    void hold_alerts() {
        ASSERT_NO_FATAL_FAILURE(hold_the_alert_thread());
        // A choice has a normal alert and a high one, an add a critical one.
        for (int i = 0; i < 3 * kQueue; ++i) ASSERT_TRUE(engine_->select_file(held_with_, 0));
        std::this_thread::sleep_for(200ms);
        for (int i = 0; i < 2 * kQueue; ++i) ASSERT_TRUE(engine_->add_torrent(magnet_of(*second_)));
    }

    // That alone: the queue still has room.
    void hold_the_alert_thread() {
        ASSERT_EQ(status().value("alerts_dropped", -1), 0) << "the queue is too short";
        engine_->set_event_callback([this](const std::string&) {
            std::unique_lock lock(alerts_mu_);
            alerts_held_ = true;
            alerts_cv_.wait(lock, [this] { return alerts_let_go_; });
        });
        held_with_ = add(*second_);  // its metadata is an event
        ASSERT_TRUE(wait_for([&] {
            std::lock_guard lock(alerts_mu_);
            return alerts_held_;
        }));
    }

    // The torrent added to hold them.
    const TorrentId& held_with() const { return held_with_; }

    void let_alerts_go() {
        {
            std::lock_guard lock(alerts_mu_);
            alerts_let_go_ = true;
        }
        alerts_cv_.notify_all();
    }

    // The same, and the alerts the engine says it lost.
    std::set<std::string> let_alerts_go_and_tell() {
        std::this_thread::sleep_for(300ms);  // what libtorrent still has to say
        ::testing::internal::CaptureStdout();
        let_alerts_go();
        // Of a torrent that is there, whatever became of the film.
        EXPECT_TRUE(wait_for([&] {
            return json::parse(engine_->get_status_json(held_with_)).value("alerts_dropped", 0) > 0;
        }));
        std::this_thread::sleep_for(200ms);
        return lost_names();
    }

    // Of the output captured, the alerts the engine says it lost.
    static std::set<std::string> lost_names() {
        const auto log = ::testing::internal::GetCapturedStdout();
        std::cout << log;
        const std::string said = "alerts lost:";
        std::set<std::string> names;
        for (auto at = log.find(said); at != std::string::npos; at = log.find(said, at)) {
            at += said.size();
            std::istringstream line(log.substr(at, log.find('\n', at) - at));
            for (std::string name; line >> name;) names.insert(name);
        }
        return names;
    }

    // The held piece was not written: not saved as there, and right in the
    // file once there is room again.
    void expect_the_held_piece_again() {
        ASSERT_TRUE(engine_->pause_torrent(id_));  // a flush, and a save
        std::this_thread::sleep_for(1s);
        EXPECT_FALSE(saved().count(kHeldPiece));
        ASSERT_TRUE(engine_->resume_torrent(id_));
        EXPECT_TRUE(wait_for([&] { return on_disk(kHeldPiece) == right(kHeldPiece); }))
            << engine_->get_status_json(id_);
        EXPECT_TRUE(wait_for([&] { return saved_pieces() == kFilePieces; }, 5s)) << saved_pieces();
    }

    // The name in it.
    template <typename Alert>
    static std::string name() { return lt::alert_name(Alert::alert_type); }

private:
    std::mutex alerts_mu_;
    std::condition_variable alerts_cv_;
    bool alerts_held_ = false;
    bool alerts_let_go_ = false;
    TorrentId held_with_;
};

class WrittenPiecesDroppedLongOtherTest : public WrittenPiecesDroppedAlertsTest {
protected:
    // Long enough for the held piece not to be asked before the alerts wait.
    int other_size() const override { return kPiece * 512; }
};

// Nobody told the engine of the piece: a whole torrent counts it all the same.
TEST_F(WrittenPiecesDroppedLongOtherTest, APieceNobodyToldOfIsNotSavedBeforeItIsWritten) {
    HeldWrite write(kHeldPiece);
    proxy_.limit_download(kPiece / 2);
    add();
    ASSERT_NO_FATAL_FAILURE(hold_alerts());
    ASSERT_FALSE(write.reached());
    ASSERT_TRUE(engine_->set_wanted_files(id_, 0, 1));
    proxy_.limit_download(0);
    ASSERT_TRUE(wait_for([&] { return write.reached() && verified(); }))
        << engine_->get_status_json(id_);
    ASSERT_TRUE(let_alerts_go_and_tell().count(name<lt::piece_finished_alert>()));

    ASSERT_TRUE(engine_->pause_torrent(id_));  // which saves
    std::this_thread::sleep_for(1s);
    EXPECT_FALSE(saved().count(kHeldPiece));
    write.let_go();
    EXPECT_TRUE(wait_for([&] { return saved_pieces() == kFilePieces; }, 5s)) << saved_pieces();
}

// Nor of its failure: for libtorrent a torrent that ended is whole, whatever
// it lacks.
TEST_F(WrittenPiecesDroppedLongOtherTest, APieceNobodyToldOfAndNotWrittenComesAgain) {
    HeldWrite write(kHeldPiece);
    FailedWrite full(kHeldPiece, boost::system::errc::no_space_on_device);
    proxy_.limit_download(kPiece / 2);
    add();
    ASSERT_NO_FATAL_FAILURE(hold_alerts());
    ASSERT_FALSE(write.reached());
    ASSERT_TRUE(engine_->set_wanted_files(id_, 0, 1));
    proxy_.limit_download(0);
    ASSERT_TRUE(wait_for([&] { return write.reached() && verified(); }))
        << engine_->get_status_json(id_);
    write.let_go();
    ASSERT_TRUE(wait_for([&] { return full.done(); }));
    const auto lost = let_alerts_go_and_tell();
    ASSERT_TRUE(lost.count(name<lt::piece_finished_alert>()));
    ASSERT_TRUE(lost.count(name<lt::file_error_alert>()));
    expect_the_held_piece_again();
}

// The error and a change of state, both lost: the piece is not saved as there,
// and comes again.
TEST_F(WrittenPiecesDroppedAlertsTest, APieceNobodySaidWasLostComesAgain) {
    HeldWrite write(kHeldPiece);
    FailedWrite full(kHeldPiece, boost::system::errc::no_space_on_device);
    download_with_a_held_write(write, /*behind=*/1);
    std::this_thread::sleep_for(200ms);
    proxy_.limit_download(kPiece / 2);
    ASSERT_NO_FATAL_FAILURE(hold_alerts());
    proxy_.limit_download(0);  // the second torrent ends: its state changes
    std::this_thread::sleep_for(1s);
    write.let_go();
    ASSERT_TRUE(wait_for([&] { return full.done(); }));
    const auto lost = let_alerts_go_and_tell();
    ASSERT_TRUE(lost.count(name<lt::file_error_alert>()));
    ASSERT_TRUE(lost.count(name<lt::state_changed_alert>()));
    expect_the_held_piece_again();
}

TEST_F(WrittenPiecesDroppedAlertsTest, AFileChosenMeanwhileIsReadFromTheFile) {
    add_and_choose(/*behind=*/-1, kPiece / 2);
    ASSERT_NO_FATAL_FAILURE(hold_alerts());
    ASSERT_TRUE(engine_->set_wanted_files(id_, 1, 0));
    proxy_.limit_download(0);
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
    ASSERT_TRUE(let_alerts_go_and_tell().count(name<lt::file_prio_alert>()));

    // The same stream: another choice would tell of the files by itself.
    EXPECT_TRUE(wait_for([&] {
        const int before = status().value("disk_reads", -1);
        for (int p = 0; p < kFilePieces; ++p) EXPECT_EQ(read(p, 1), right(p, 1)) << p;
        return status().value("disk_reads", -1) > before;
    }, 3s)) << engine_->get_status_json(id_);
}

TEST_F(WrittenPiecesDroppedAlertsTest, ATorrentWhoseMetadataCameMeanwhileHasItsFiles) {
    write(kFilm, content_of(kPiece * kFilePieces, 4), "Third");
    const auto third = torrent_of("Third");
    seed(third);
    proxy_.limit_download(kPiece / 2);
    add();
    ASSERT_NO_FATAL_FAILURE(hold_alerts());
    proxy_.limit_download(0);
    const auto added = engine_->add_torrent(magnet_of(*third));
    ASSERT_TRUE(added);
    std::this_thread::sleep_for(1500ms);  // its metadata
    ASSERT_TRUE(let_alerts_go_and_tell().count(name<lt::metadata_received_alert>()));

    EXPECT_TRUE(wait_for([&] {
        return json::parse(engine_->get_status_json(added.value())).value("has_metadata", false);
    }, 3s));
}

// Who waits for the end of a deletion does not wait for the whole limit.
TEST_F(WrittenPiecesDroppedAlertsTest, AFilmDeletedMeanwhileIsAddedAgain) {
    add_and_choose(/*behind=*/1);
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
    std::this_thread::sleep_for(200ms);
    ASSERT_NO_FATAL_FAILURE(hold_alerts());
    HeldWrite deletion(HeldWrite::kDeletion);
    ASSERT_TRUE(engine_->remove_torrent(id_, /*delete_files=*/true));
    ASSERT_TRUE(wait_for([&] { return deletion.reached(); }));
    auto again = std::async(std::launch::async,
                            [&] { return engine_->add_torrent(magnet_of(*ti_)).ok(); });
    std::this_thread::sleep_for(300ms);
    deletion.let_go();
    ASSERT_TRUE(let_alerts_go_and_tell().count(name<lt::torrent_removed_alert>()));

    ASSERT_EQ(again.wait_for(5s), std::future_status::ready);
    EXPECT_TRUE(again.get());
}

// The answers to what was asked of the resume data, lost (app #701).
class WrittenPiecesDroppedResumeDataTest : public WrittenPiecesDroppedAlertsTest {
protected:
    void configure(SeekServeEngine::Config& config) const override {
        WrittenPiecesDroppedAlertsTest::configure(config);
        config.session.resume_save_interval = 1s;
        config.session.resume_flush_timeout = 20s;  // not to be taken for a slow close
    }

    // The film chosen and saved, with no piece there and nobody to give one.
    void choose_with_no_piece() {
        proxy_.limit_download(kPiece / 2);
        add();
        proxy_.limit_download(kPiece / 16);  // no piece asked already comes in time
        seeder_->remove_torrent(seeder_->find_torrent(ti_->info_hashes().v1));
        ASSERT_TRUE(engine_->set_wanted_files(id_, 0, -1));
        ASSERT_TRUE(wait_for([&] { return saved_choice() == std::vector<bool>{true, false}; }));
    }

    // Alerts held while every torrent is saved, and the answers lost.
    void lose_the_answers(const std::function<void()>& meanwhile = [] {}) {
        ASSERT_NO_FATAL_FAILURE(hold_alerts());
        meanwhile();
        std::this_thread::sleep_for(2500ms);  // two ticks of the engine
        ASSERT_TRUE(let_alerts_go_and_tell().count(name<lt::save_resume_data_alert>()));
    }

    void expect_a_quick_close() {
        auto closed = close();
        EXPECT_EQ(closed.wait_for(5s), std::future_status::ready);
        closed.get();
    }

    std::vector<std::string> saved_trackers() {
        lt::error_code ec;
        return lt::read_resume_data(OfflineCacheManager(cache_).load_resume_data(id_), ec).trackers;
    }

    // Of each file, whether the resume data in the database want it.
    std::vector<bool> saved_choice() { return saved_choice(id_); }
    std::vector<bool> saved_choice(const TorrentId& id) {
        lt::error_code ec;
        const auto row =
            lt::read_resume_data(OfflineCacheManager(cache_).load_resume_data(id), ec);
        std::vector<bool> wanted;
        for (const auto priority : row.file_priorities) wanted.push_back(priority != lt::dont_download);
        wanted.resize(2, true);  // libtorrent leaves out the last ones at their default
        return wanted;
    }
};

TEST_F(WrittenPiecesDroppedResumeDataTest, TheEngineDoesNotWaitForThemAsItCloses) {
    add_and_choose(/*behind=*/1);
    ASSERT_TRUE(wait_for([&] { return verified(); })) << engine_->get_status_json(id_);
    ASSERT_NO_FATAL_FAILURE(lose_the_answers());
    expect_a_quick_close();
    EXPECT_EQ(saved_pieces(), kFilePieces);
}

// For libtorrent what it answered is saved, and nothing is new after that. With
// no piece there no flush asks again.
TEST_F(WrittenPiecesDroppedResumeDataTest, WhatTheySaidIsSavedAllTheSame) {
    ASSERT_NO_FATAL_FAILURE(choose_with_no_piece());
    ASSERT_NO_FATAL_FAILURE(
        lose_the_answers([&] { ASSERT_TRUE(engine_->set_wanted_files(id_, -1, 1)); }));
    ASSERT_TRUE(saved().empty());
    expect_a_quick_close();
    EXPECT_EQ(saved_choice(), (std::vector<bool>{false, true}));
}

// Lost while the engine waits for them, with the last choice of files still on
// its way to the disk: it closes as soon as that is there, and saved.
TEST_F(WrittenPiecesDroppedResumeDataTest, LostAsItClosesTheyAreAskedAgainAfterTheDisk) {
    ASSERT_NO_FATAL_FAILURE(choose_with_no_piece());
    ASSERT_NO_FATAL_FAILURE(hold_alerts());
    HeldWrite choice(HeldWrite::kPriorities);
    ASSERT_TRUE(engine_->set_wanted_files(id_, -1, 1));
    ASSERT_TRUE(wait_for([&] { return choice.reached(); }));
    auto closed = close();
    std::this_thread::sleep_for(500ms);  // asked, and the answers that need no disk lost
    ::testing::internal::CaptureStdout();
    let_alerts_go();
    EXPECT_EQ(closed.wait_for(1s), std::future_status::timeout);
    EXPECT_TRUE(lost_names().count(name<lt::save_resume_data_alert>()));
    choice.let_go();
    EXPECT_EQ(closed.wait_for(5s), std::future_status::ready);
    closed.get();
    EXPECT_EQ(saved_choice(), (std::vector<bool>{false, true}));
}

// What the engine that closes asks after the disk may come back with nothing new,
// as the answer that was lost took it: that is no answer to what is asked in its
// place. On pause, or libtorrent has new counters to save at each second.
TEST_F(WrittenPiecesDroppedResumeDataTest, NothingNewIsNoAnswerToWhatIsAskedAgain) {
    // Pieces of two blocks: one is being written, and the piece is not whole.
    const std::string tracker = "http://127.0.0.1:1/announce";
    write(kFilm, content_of(kPiece * 32, 4), "Blocks");
    const auto blocks = torrent_of("Blocks", 2 * kPiece);
    seed(blocks);
    proxy_.limit_download(kPiece / 2);
    HeldWrite disk([] {
        std::set<int> pieces;
        for (int p = 0; p < 16; ++p) pieces.insert(p);
        return pieces;
    }());
    const auto added = engine_->add_torrent(magnet_of(*blocks) + "&tr=" + tracker);
    ASSERT_TRUE(added);
    id_ = added.value();
    ASSERT_TRUE(wait_for([&] { return disk.reached(); }));
    ASSERT_TRUE(engine_->pause_torrent(id_));
    proxy_.limit_download(kPiece / 16);
    ASSERT_TRUE(wait_for([&] { return saved_trackers() == std::vector<std::string>{tracker}; }));

    ASSERT_NO_FATAL_FAILURE(hold_alerts());
    ASSERT_TRUE(engine_->remove_trackers(id_, {tracker}));
    auto closed = close();
    std::this_thread::sleep_for(500ms);
    ::testing::internal::CaptureStdout();
    let_alerts_go();
    EXPECT_EQ(closed.wait_for(1s), std::future_status::timeout);
    EXPECT_TRUE(lost_names().count(name<lt::save_resume_data_alert>()));
    // The flush of the pause and what was asked before come back, the rest not yet.
    disk.hold_too(HeldWrite::kRelease, /*passes=*/2);
    disk.let_go(disk.reached_pieces());
    EXPECT_EQ(closed.wait_for(1s), std::future_status::timeout);
    disk.let_go();
    EXPECT_EQ(closed.wait_for(5s), std::future_status::ready);
    closed.get();
    EXPECT_EQ(saved_trackers(), std::vector<std::string>{});
}

TEST_F(WrittenPiecesDroppedResumeDataTest, LostAsItClosesEveryTorrentIsSaved) {
    ASSERT_NO_FATAL_FAILURE(choose_with_no_piece());
    std::vector<TorrentId> ids{id_};
    for (const char* const folder : {"Third", "Fourth", "Fifth"}) {
        write(kFilm, content_of(kPiece * 4, static_cast<std::uint32_t>(10 + ids.size())), folder);
        write(kOther, content_of(kPiece * 4, static_cast<std::uint32_t>(20 + ids.size())), folder);
        const auto torrent = torrent_of(folder);
        seed(torrent);
        ids.push_back(add(*torrent));
        ASSERT_TRUE(engine_->set_wanted_files(ids.back(), 0, -1));
        ASSERT_TRUE(engine_->pause_torrent(ids.back()));
    }
    for (const auto& id : ids) {
        ASSERT_TRUE(wait_for([&] { return saved_choice(id) == std::vector<bool>{true, false}; }));
    }
    ASSERT_NO_FATAL_FAILURE(hold_alerts());
    for (const auto& id : ids) ASSERT_TRUE(engine_->set_wanted_files(id, -1, 1));
    auto closed = close();
    std::this_thread::sleep_for(500ms);
    ::testing::internal::CaptureStdout();
    let_alerts_go();
    EXPECT_EQ(closed.wait_for(5s), std::future_status::ready);
    closed.get();
    EXPECT_TRUE(lost_names().count(name<lt::save_resume_data_alert>()));
    for (const auto& id : ids) EXPECT_EQ(saved_choice(id), (std::vector<bool>{false, true})) << id;
}

// Torrents on pause: libtorrent has nothing new to save, and only that is lost.
TEST_F(WrittenPiecesDroppedResumeDataTest, TheEngineDoesNotWaitForWhatHadNothingNew) {
    ASSERT_NO_FATAL_FAILURE(choose_with_no_piece());
    ASSERT_NO_FATAL_FAILURE(hold_the_alert_thread());
    // Each has an event, which waits with the alerts once it is on pause.
    std::vector<std::future<Result<void>>> paused;
    for (const auto& id : {id_, held_with()}) {
        paused.push_back(
            std::async(std::launch::async, [this, id] { return engine_->pause_torrent(id); }));
    }
    std::this_thread::sleep_for(2500ms);  // two ticks: what was new has room for its answer
    for (int i = 0; i < 4 * kQueue; ++i) ASSERT_TRUE(engine_->add_torrent(magnet_of(*ti_)));
    std::this_thread::sleep_for(2500ms);
    const auto lost = let_alerts_go_and_tell();
    EXPECT_TRUE(lost.count(name<lt::save_resume_data_failed_alert>()));
    EXPECT_FALSE(lost.count(name<lt::save_resume_data_alert>()));
    for (auto& pause : paused) EXPECT_TRUE(pause.get());
    expect_a_quick_close();
}

}  // namespace
}  // namespace seekserve
