#pragma once

#include <set>
#include <string>
#include <utility>
#include <vector>
#include <mutex>
#include <chrono>

#include "seekserve/types.hpp"
#include "seekserve/config.hpp"

struct sqlite3;

namespace seekserve {

struct CacheEntry {
    TorrentId torrent_id;
    FileIndex file_index;
    std::string file_path;
    std::int64_t file_size;
    float progress;
    bool offline_ready;
    std::chrono::system_clock::time_point last_access;
    std::chrono::system_clock::time_point added;
};

class OfflineCacheManager {
public:
    explicit OfflineCacheManager(const CacheConfig& config);
    ~OfflineCacheManager();

    OfflineCacheManager(const OfflineCacheManager&) = delete;
    OfflineCacheManager& operator=(const OfflineCacheManager&) = delete;

    void on_torrent_added(const TorrentId& id, const std::vector<FileInfo>& files);
    void on_progress_update(const TorrentId& id, FileIndex fi, float progress);
    void on_file_completed(const TorrentId& id, FileIndex fi);
    void on_access(const TorrentId& id, FileIndex fi);
    // The torrent's files are no longer on the disk: nor in the index.
    void on_files_deleted(const TorrentId& id);

    std::vector<CacheEntry> list_cached() const;
    bool is_offline_ready(const TorrentId& id, FileIndex fi) const;
    // Takes the files left alone the longest out of the index until it is
    // within max_storage_bytes; never those in `keep`, which are in use.
    using Files = std::set<std::pair<TorrentId, FileIndex>>;
    void enforce_quota(const Files& keep = {});
    // Whether enforce_quota() can take anything away.
    bool has_quota() const { return config_.max_storage_bytes > 0; }

    // Torrent URI persistence
    void save_torrent_uri(const TorrentId& id, const std::string& uri);
    void remove_torrent_uri(const TorrentId& id);
    // Only the URI of a torrent that has a row: its place in the start order
    // (added_at) and its resume data stay, and no row is made.
    void update_torrent_uri(const TorrentId& id, const std::string& uri);
    std::vector<std::pair<TorrentId, std::string>> list_torrent_uris() const;
    // Empty when the torrent has no row.
    std::string load_torrent_uri(const TorrentId& id) const;

    // Resume data of a saved torrent (see encode_resume_data). Kept in the
    // torrent's own row: saving needs the row, and it goes when the row goes.
    void save_resume_data(const TorrentId& id, const std::vector<char>& data);
    // Empty when the torrent has none.
    std::vector<char> load_resume_data(const TorrentId& id) const;

private:
    void init_db();

    CacheConfig config_;
    sqlite3* db_ = nullptr;
    mutable std::mutex mu_;
};

} // namespace seekserve
