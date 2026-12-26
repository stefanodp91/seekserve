#include <gtest/gtest.h>
#include <filesystem>
#include <thread>
#include <chrono>

#include "seekserve/offline_cache.hpp"
#include "seekserve/types.hpp"
#include "seekserve/config.hpp"

#include <sqlite3.h>

namespace fs = std::filesystem;

class OfflineCacheTest : public ::testing::Test {
protected:
    void SetUp() override {
        const auto name = "seekserve_test_cache_" + std::to_string(
            std::chrono::steady_clock::now().time_since_epoch().count()) + ".db";
        db_path_ = (fs::temp_directory_path() / name).string();
    }

    void TearDown() override {
        fs::remove(db_path_);
        fs::remove(db_path_ + "-wal");
        fs::remove(db_path_ + "-shm");
    }

    seekserve::CacheConfig make_config() {
        seekserve::CacheConfig cfg;
        cfg.db_path = db_path_;
        return cfg;
    }

    std::vector<seekserve::FileInfo> make_test_files() {
        return {
            {0, "Sintel/sintel-2048-stereo.mp4", 300'000'000, 0, 0, 600},
            {1, "Sintel/sintel-2048-stereo_512kb.mp4", 77'410'288, 300'000'000, 600, 750},
            {2, "Sintel/poster.jpg", 50'000, 380'000'000, 750, 751},
        };
    }

    std::string db_path_;
};

TEST_F(OfflineCacheTest, InitCreatesDatabase) {
    auto cfg = make_config();
    seekserve::OfflineCacheManager cache(cfg);

    EXPECT_TRUE(fs::exists(db_path_));
}

TEST_F(OfflineCacheTest, OnTorrentAddedInsertsEntries) {
    auto cfg = make_config();
    seekserve::OfflineCacheManager cache(cfg);

    auto files = make_test_files();
    cache.on_torrent_added("abc123", files);

    auto entries = cache.list_cached();
    ASSERT_EQ(entries.size(), 3u);

    bool found_mp4 = false, found_512kb = false, found_poster = false;
    for (const auto& e : entries) {
        EXPECT_EQ(e.torrent_id, "abc123");
        EXPECT_FLOAT_EQ(e.progress, 0.0f);
        EXPECT_FALSE(e.offline_ready);

        if (e.file_index == 0) found_mp4 = true;
        if (e.file_index == 1) found_512kb = true;
        if (e.file_index == 2) found_poster = true;
    }
    EXPECT_TRUE(found_mp4);
    EXPECT_TRUE(found_512kb);
    EXPECT_TRUE(found_poster);
}

TEST_F(OfflineCacheTest, OnTorrentAddedIdempotent) {
    auto cfg = make_config();
    seekserve::OfflineCacheManager cache(cfg);

    auto files = make_test_files();
    cache.on_torrent_added("abc123", files);
    cache.on_torrent_added("abc123", files);  // duplicate call

    auto entries = cache.list_cached();
    EXPECT_EQ(entries.size(), 3u);
}

TEST_F(OfflineCacheTest, OnProgressUpdate) {
    auto cfg = make_config();
    seekserve::OfflineCacheManager cache(cfg);

    auto files = make_test_files();
    cache.on_torrent_added("abc123", files);

    cache.on_progress_update("abc123", 1, 0.5f);

    auto entries = cache.list_cached();
    for (const auto& e : entries) {
        if (e.file_index == 1) {
            EXPECT_NEAR(e.progress, 0.5f, 0.01f);
        } else {
            EXPECT_FLOAT_EQ(e.progress, 0.0f);
        }
    }
}

TEST_F(OfflineCacheTest, OnFileCompleted) {
    auto cfg = make_config();
    seekserve::OfflineCacheManager cache(cfg);

    auto files = make_test_files();
    cache.on_torrent_added("abc123", files);

    EXPECT_FALSE(cache.is_offline_ready("abc123", 1));

    cache.on_file_completed("abc123", 1);

    EXPECT_TRUE(cache.is_offline_ready("abc123", 1));
    EXPECT_FALSE(cache.is_offline_ready("abc123", 0));

    auto entries = cache.list_cached();
    for (const auto& e : entries) {
        if (e.file_index == 1) {
            EXPECT_FLOAT_EQ(e.progress, 1.0f);
            EXPECT_TRUE(e.offline_ready);
        }
    }
}

TEST_F(OfflineCacheTest, IsOfflineReadyNonexistent) {
    auto cfg = make_config();
    seekserve::OfflineCacheManager cache(cfg);

    EXPECT_FALSE(cache.is_offline_ready("nonexistent", 0));
}

TEST_F(OfflineCacheTest, OnAccessUpdatesTimestamp) {
    auto cfg = make_config();
    seekserve::OfflineCacheManager cache(cfg);

    auto files = make_test_files();
    cache.on_torrent_added("abc123", files);

    // Sleep to get a different epoch second
    std::this_thread::sleep_for(std::chrono::milliseconds(1100));
    cache.on_access("abc123", 2);

    auto entries = cache.list_cached();
    // Entries ordered by last_access DESC; file 2 (just accessed) should be first
    ASSERT_GE(entries.size(), 1u);
    EXPECT_EQ(entries[0].file_index, 2);
}

TEST_F(OfflineCacheTest, ListCachedReturnsAllFields) {
    auto cfg = make_config();
    seekserve::OfflineCacheManager cache(cfg);

    auto files = make_test_files();
    cache.on_torrent_added("abc123", files);

    auto entries = cache.list_cached();
    ASSERT_EQ(entries.size(), 3u);

    for (const auto& e : entries) {
        EXPECT_EQ(e.torrent_id, "abc123");
        EXPECT_FALSE(e.file_path.empty());
        EXPECT_GT(e.file_size, 0);
        EXPECT_GT(e.last_access.time_since_epoch().count(), 0);
        EXPECT_GT(e.added.time_since_epoch().count(), 0);
    }
}

TEST_F(OfflineCacheTest, MultipleTorrents) {
    auto cfg = make_config();
    seekserve::OfflineCacheManager cache(cfg);

    auto files1 = make_test_files();
    cache.on_torrent_added("torrent1", files1);

    std::vector<seekserve::FileInfo> files2 = {
        {0, "Other/video.mp4", 100'000'000, 0, 0, 200},
    };
    cache.on_torrent_added("torrent2", files2);

    auto entries = cache.list_cached();
    EXPECT_EQ(entries.size(), 4u);

    cache.on_file_completed("torrent2", 0);
    EXPECT_TRUE(cache.is_offline_ready("torrent2", 0));
    EXPECT_FALSE(cache.is_offline_ready("torrent1", 0));
}

TEST_F(OfflineCacheTest, EnforceQuotaUnlimited) {
    auto cfg = make_config();
    cfg.max_storage_bytes = 0;  // unlimited
    seekserve::OfflineCacheManager cache(cfg);

    auto files = make_test_files();
    cache.on_torrent_added("abc123", files);

    cache.enforce_quota();

    auto entries = cache.list_cached();
    EXPECT_EQ(entries.size(), 3u);  // nothing evicted
}

TEST_F(OfflineCacheTest, EnforceQuotaEvictsLRU) {
    auto cfg = make_config();
    cfg.max_storage_bytes = 100'000'000;  // 100 MB
    seekserve::OfflineCacheManager cache(cfg);

    auto files = make_test_files();
    cache.on_torrent_added("abc123", files);

    for (const auto& f : files) cache.on_file_completed("abc123", f.index);

    // Access file 1 to make it more recent
    std::this_thread::sleep_for(std::chrono::milliseconds(1100));
    cache.on_access("abc123", 1);

    cache.enforce_quota();

    auto entries = cache.list_cached();
    // Total was ~377MB, quota is 100MB. File 0 (300MB, oldest) should be evicted.
    // After evicting file 0: remaining = 77MB + 50KB < 100MB.
    EXPECT_LT(entries.size(), 3u);

    // File 1 (most recently accessed) should survive
    bool found_file1 = false;
    for (const auto& e : entries) {
        if (e.file_index == 1) found_file1 = true;
    }
    EXPECT_TRUE(found_file1);
}

// Most files of a pack are never downloaded: they take no room.
TEST_F(OfflineCacheTest, EnforceQuotaCountsOnlyWhatWasDownloaded) {
    auto cfg = make_config();
    cfg.max_storage_bytes = 100'000'000;
    seekserve::OfflineCacheManager cache(cfg);

    cache.on_torrent_added("abc123", make_test_files());  // ~377 MB in all
    cache.on_file_completed("abc123", 1);                 // under the quota
    cache.enforce_quota();

    EXPECT_EQ(cache.list_cached().size(), 3u);
    EXPECT_TRUE(cache.is_offline_ready("abc123", 1));
}

TEST_F(OfflineCacheTest, PersistenceAcrossInstances) {
    auto cfg = make_config();

    {
        seekserve::OfflineCacheManager cache(cfg);
        auto files = make_test_files();
        cache.on_torrent_added("abc123", files);
        cache.on_file_completed("abc123", 1);
    }

    // Reopen database
    {
        seekserve::OfflineCacheManager cache(cfg);
        EXPECT_TRUE(cache.is_offline_ready("abc123", 1));
        EXPECT_FALSE(cache.is_offline_ready("abc123", 0));

        auto entries = cache.list_cached();
        EXPECT_EQ(entries.size(), 3u);
    }
}

// --- Sintel fixture test ---
TEST_F(OfflineCacheTest, SintelTorrentFiles) {
    std::vector<seekserve::FileInfo> sintel_files = {
        {0, "Sintel/Sintel.de.srt", 1652, 0, 0, 1},
        {1, "Sintel/Sintel.en.srt", 1514, 0, 0, 1},
        {2, "Sintel/Sintel.es.srt", 1554, 0, 0, 1},
        {3, "Sintel/Sintel.fr.srt", 1618, 0, 0, 1},
        {4, "Sintel/Sintel.it.srt", 1546, 0, 0, 1},
        {5, "Sintel/Sintel.nl.srt", 1537, 0, 0, 1},
        {6, "Sintel/Sintel.pl.srt", 1525, 0, 0, 1},
        {7, "Sintel/Sintel.pt.srt", 1504, 0, 0, 1},
        {8, "Sintel/sintel-2048-stereo_512kb.mp4", 77410288, 0, 1253, 1328},
        {9, "Sintel/sintel-2048-stereo.mp4", 311430449, 0, 0, 600},
        {10, "Sintel/sintel-2048-surround.mp4", 311587641, 0, 600, 1200},
        {11, "Sintel/sintel-2048-surround_512kb.mp4", 77416539, 0, 1328, 1403},
    };

    auto cfg = make_config();
    seekserve::OfflineCacheManager cache(cfg);

    cache.on_torrent_added("e4d37e62d14ba96d29b9e760148803b458aee5b6", sintel_files);

    auto entries = cache.list_cached();
    EXPECT_EQ(entries.size(), 12u);

    // Mark test target as completed
    cache.on_file_completed("e4d37e62d14ba96d29b9e760148803b458aee5b6", 8);
    EXPECT_TRUE(cache.is_offline_ready("e4d37e62d14ba96d29b9e760148803b458aee5b6", 8));

    // Other files not ready
    EXPECT_FALSE(cache.is_offline_ready("e4d37e62d14ba96d29b9e760148803b458aee5b6", 9));

    // Progress update
    cache.on_progress_update("e4d37e62d14ba96d29b9e760148803b458aee5b6", 9, 0.3f);
    entries = cache.list_cached();
    for (const auto& e : entries) {
        if (e.file_index == 9) {
            EXPECT_NEAR(e.progress, 0.3f, 0.01f);
        }
    }
}

TEST_F(OfflineCacheTest, ATorrentsUriIsFoundByItsId) {
    seekserve::OfflineCacheManager cache(make_config());
    cache.save_torrent_uri("abc123", "magnet:?xt=urn:btih:abc123");
    cache.save_torrent_uri("def456", "magnet:?xt=urn:btih:def456");

    EXPECT_EQ(cache.load_torrent_uri("def456"), "magnet:?xt=urn:btih:def456");
    EXPECT_EQ(cache.load_torrent_uri("gone"), "");
}

// --- What it costs to write (app #579, #562) ---

namespace {

// Runs a statement over a connection of its own.
void run_sql(const std::string& db_path, const char* sql) {
    sqlite3* db = nullptr;
    ASSERT_EQ(sqlite3_open(db_path.c_str(), &db), SQLITE_OK);
    char* err = nullptr;
    EXPECT_EQ(sqlite3_exec(db, sql, nullptr, nullptr, &err), SQLITE_OK) << (err ? err : "");
    sqlite3_free(err);
    sqlite3_close(db);
}

// While it lives, every database opened counts its commits and checks its
// foreign keys (off by default, and no table of the cache has any).
class WatchedDatabases {
public:
    WatchedDatabases() {
        commits() = 0;
        sqlite3_auto_extension(on_open_entry());
    }
    ~WatchedDatabases() { sqlite3_cancel_auto_extension(on_open_entry()); }

    static int& commits() {
        static int n = 0;
        return n;
    }

private:
    static int on_commit(void*) {
        ++commits();
        return 0;
    }
    static int on_open(sqlite3* db, char**, const sqlite3_api_routines*) {
        sqlite3_commit_hook(db, on_commit, nullptr);
        return sqlite3_exec(db, "PRAGMA foreign_keys=ON;", nullptr, nullptr, nullptr);
    }
    static void (*on_open_entry())() { return reinterpret_cast<void (*)()>(on_open); }
};

constexpr int kManyFiles = 300;

std::vector<seekserve::FileInfo> many_files() {
    std::vector<seekserve::FileInfo> files;
    for (int i = 0; i < kManyFiles; ++i) {
        files.push_back({i, "Season/" + std::to_string(i) + ".mkv", 1000, i * 1000, i, i + 1});
    }
    return files;
}

}  // namespace

// Each commit waits for the disk: a torrent of 300 files waited 300 times.
TEST_F(OfflineCacheTest, TheFilesOfATorrentAreOneWrite) {
    WatchedDatabases watched;
    seekserve::OfflineCacheManager cache(make_config());
    watched.commits() = 0;

    cache.on_torrent_added("abc123", many_files());

    EXPECT_EQ(watched.commits(), 1);
    EXPECT_EQ(cache.list_cached().size(), static_cast<std::size_t>(kManyFiles));
}

#ifndef SEEKSERVE_SMALL_SQLITE  // it has no triggers and no foreign keys
TEST_F(OfflineCacheTest, AFileRefusedLeavesTheOthers) {
    seekserve::OfflineCacheManager cache(make_config());
    run_sql(db_path_, "CREATE TRIGGER t BEFORE INSERT ON cache_entries WHEN NEW.file_index = 150 "
                      "BEGIN SELECT RAISE(ABORT, 'no'); END;");

    cache.on_torrent_added("abc123", many_files());

    EXPECT_EQ(cache.list_cached().size(), static_cast<std::size_t>(kManyFiles - 1));
}

// On a full disk SQLite may take the whole write back by itself: what comes
// after must not go in file by file, and the next add writes it all.
TEST_F(OfflineCacheTest, AWriteTakenBackLeavesNoneOfTheFiles) {
    seekserve::OfflineCacheManager cache(make_config());
    run_sql(db_path_, "CREATE TRIGGER t BEFORE INSERT ON cache_entries WHEN NEW.file_index = 150 "
                      "BEGIN SELECT RAISE(ROLLBACK, 'disk full'); END;");

    cache.on_torrent_added("abc123", many_files());
    EXPECT_TRUE(cache.list_cached().empty());

    run_sql(db_path_, "DROP TRIGGER t;");
    cache.on_torrent_added("abc123", many_files());
    EXPECT_EQ(cache.list_cached().size(), static_cast<std::size_t>(kManyFiles));
}

// A commit that fails leaves the write open: whatever was saved after it
// would never reach the file.
TEST_F(OfflineCacheTest, AfterACommitThatFailsTheNextWritesAreKept) {
    WatchedDatabases watched;
    // A row whose torrent is missing is refused only by the commit.
    run_sql(db_path_, "CREATE TABLE parents (id TEXT PRIMARY KEY);"
                      "CREATE TABLE cache_entries (torrent_id TEXT NOT NULL REFERENCES parents(id) "
                      "DEFERRABLE INITIALLY DEFERRED, file_index INTEGER NOT NULL, file_path TEXT, "
                      "file_size INTEGER, progress REAL, offline_ready INTEGER, last_access INTEGER, "
                      "added_at INTEGER, PRIMARY KEY (torrent_id, file_index));");
    seekserve::OfflineCacheManager cache(make_config());

    cache.on_torrent_added("abc123", make_test_files());
    cache.save_torrent_uri("def456", "magnet:?xt=urn:btih:def456");

    seekserve::OfflineCacheManager next_start(make_config());
    EXPECT_EQ(next_start.list_torrent_uris().size(), 1u);
    EXPECT_TRUE(next_start.list_cached().empty());
}
#endif

// The engine tells the progress every second, the same for a paused torrent
// or a whole file: only a new one is written.
TEST_F(OfflineCacheTest, TheSameProgressIsNotWrittenAgain) {
    seekserve::OfflineCacheManager cache(make_config());
    cache.on_torrent_added("abc123", make_test_files());
    cache.on_progress_update("abc123", 1, 0.3f);
    run_sql(db_path_, "UPDATE cache_entries SET last_access = 1;");
    auto last_access = [&] {
        for (const auto& e : cache.list_cached()) {
            if (e.file_index == 1) return std::chrono::system_clock::to_time_t(e.last_access);
        }
        return std::time_t{0};
    };

    cache.on_progress_update("abc123", 1, 0.3f);
    EXPECT_EQ(last_access(), 1);

    cache.on_progress_update("abc123", 1, 0.4f);
    EXPECT_GT(last_access(), 1);
}

// --- Resume data (app WORK-29, wave P2b) ---

namespace {
// Bytes as resume data has them: not text, with zeros inside.
std::vector<char> blob(std::initializer_list<int> bytes) {
    std::vector<char> out;
    for (int b : bytes) out.push_back(static_cast<char>(b));
    return out;
}
} // namespace

TEST_F(OfflineCacheTest, ResumeDataRoundTrip) {
    seekserve::OfflineCacheManager cache(make_config());
    cache.save_torrent_uri("abc123", "magnet:?xt=urn:btih:abc123");

    auto data = blob({'d', 0, 1, 2, 0, 255, 'e'});
    cache.save_resume_data("abc123", data);

    EXPECT_EQ(cache.load_resume_data("abc123"), data);
}

TEST_F(OfflineCacheTest, ResumeDataEmptyWhenNeverSaved) {
    seekserve::OfflineCacheManager cache(make_config());
    cache.save_torrent_uri("abc123", "magnet:?xt=urn:btih:abc123");

    EXPECT_TRUE(cache.load_resume_data("abc123").empty());
    EXPECT_TRUE(cache.load_resume_data("unknown").empty());
}

// A late save for a torrent already removed must not bring its row back.
TEST_F(OfflineCacheTest, ResumeDataNeedsTheTorrentRow) {
    seekserve::OfflineCacheManager cache(make_config());

    cache.save_resume_data("gone", blob({'d', 'e'}));

    EXPECT_TRUE(cache.load_resume_data("gone").empty());
    EXPECT_TRUE(cache.list_torrent_uris().empty());
}

// add_torrent saves the URI every time the same torrent is added again.
TEST_F(OfflineCacheTest, ResumeDataSurvivesSavingTheUriAgain) {
    seekserve::OfflineCacheManager cache(make_config());
    cache.save_torrent_uri("abc123", "magnet:?xt=urn:btih:abc123");
    auto data = blob({'d', 1, 0, 2, 'e'});
    cache.save_resume_data("abc123", data);

    cache.save_torrent_uri("abc123", "magnet:?xt=urn:btih:abc123&dn=again");

    EXPECT_EQ(cache.load_resume_data("abc123"), data);
    auto uris = cache.list_torrent_uris();
    ASSERT_EQ(uris.size(), 1u);
    EXPECT_EQ(uris[0].second, "magnet:?xt=urn:btih:abc123&dn=again");
}

// The URI of a torrent whose trackers went (app SEC-33): only the URI
// changes, its place in the start order stays, and a torrent removed
// meanwhile does not come back.
TEST_F(OfflineCacheTest, UpdatingTheUriKeepsTheOrder) {
    seekserve::OfflineCacheManager cache(make_config());
    cache.save_torrent_uri("first", "magnet:?xt=urn:btih:first&tr=a");
    std::this_thread::sleep_for(std::chrono::milliseconds(1100));  // added_at is in seconds
    cache.save_torrent_uri("second", "magnet:?xt=urn:btih:second");
    auto data = blob({'d', 'e'});
    cache.save_resume_data("first", data);

    cache.update_torrent_uri("first", "magnet:?xt=urn:btih:first");

    auto uris = cache.list_torrent_uris();
    ASSERT_EQ(uris.size(), 2u);
    EXPECT_EQ(uris[0].first, "first");
    EXPECT_EQ(uris[0].second, "magnet:?xt=urn:btih:first");
    EXPECT_EQ(uris[1].first, "second");
    EXPECT_EQ(cache.load_resume_data("first"), data);
}

TEST_F(OfflineCacheTest, UpdatingTheUriOfATorrentNotThereMakesNoRow) {
    seekserve::OfflineCacheManager cache(make_config());

    cache.update_torrent_uri("gone", "magnet:?xt=urn:btih:gone");

    EXPECT_TRUE(cache.list_torrent_uris().empty());
}

TEST_F(OfflineCacheTest, ResumeDataGoesWithTheTorrent) {
    seekserve::OfflineCacheManager cache(make_config());
    cache.save_torrent_uri("abc123", "magnet:?xt=urn:btih:abc123");
    cache.save_resume_data("abc123", blob({'d', 'e'}));

    cache.remove_torrent_uri("abc123");
    EXPECT_TRUE(cache.load_resume_data("abc123").empty());

    // Added again later: it starts without the old resume data.
    cache.save_torrent_uri("abc123", "magnet:?xt=urn:btih:abc123");
    EXPECT_TRUE(cache.load_resume_data("abc123").empty());
}

TEST_F(OfflineCacheTest, ResumeDataPersistsAcrossInstances) {
    auto cfg = make_config();
    auto data = blob({'d', 0, 0, 7, 'e'});
    {
        seekserve::OfflineCacheManager cache(cfg);
        cache.save_torrent_uri("abc123", "magnet:?xt=urn:btih:abc123");
        cache.save_resume_data("abc123", data);
    }
    {
        seekserve::OfflineCacheManager cache(cfg);
        EXPECT_EQ(cache.load_resume_data("abc123"), data);
    }
}

// A database written before resume data existed: its torrents stay, and
// they can get resume data.
TEST_F(OfflineCacheTest, ResumeDataOnADatabaseFromBefore) {
    {
        sqlite3* db = nullptr;
        ASSERT_EQ(sqlite3_open(db_path_.c_str(), &db), SQLITE_OK);
        const char* old_schema =
            "CREATE TABLE torrents (torrent_id TEXT PRIMARY KEY, uri TEXT NOT NULL,"
            " added_at INTEGER NOT NULL);"
            "INSERT INTO torrents VALUES ('old1', 'magnet:?xt=urn:btih:old1', 100);";
        ASSERT_EQ(sqlite3_exec(db, old_schema, nullptr, nullptr, nullptr), SQLITE_OK);
        sqlite3_close(db);
    }

    seekserve::OfflineCacheManager cache(make_config());

    auto uris = cache.list_torrent_uris();
    ASSERT_EQ(uris.size(), 1u);
    EXPECT_EQ(uris[0].first, "old1");
    EXPECT_TRUE(cache.load_resume_data("old1").empty());

    auto data = blob({'d', 3, 0, 'e'});
    cache.save_resume_data("old1", data);
    EXPECT_EQ(cache.load_resume_data("old1"), data);
}
