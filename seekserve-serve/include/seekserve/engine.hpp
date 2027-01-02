#pragma once

#include <chrono>
#include <memory>
#include <optional>
#include <string>
#include <map>
#include <set>
#include <unordered_map>
#include <unordered_set>
#include <mutex>
#include <condition_variable>
#include <cstdint>
#include <atomic>
#include <functional>
#include <thread>

#include <boost/asio/io_context.hpp>
#include <boost/asio/steady_timer.hpp>
#include <boost/asio/executor_work_guard.hpp>

#include "seekserve/types.hpp"
#include "seekserve/error.hpp"
#include "seekserve/config.hpp"
#include "seekserve/session_manager.hpp"
#include "seekserve/metadata_catalog.hpp"
#include "seekserve/piece_availability.hpp"
#include "seekserve/byte_range_mapper.hpp"
#include "seekserve/wait_piece.hpp"
#include "seekserve/peer_share.hpp"
#include "seekserve/upload_tap.hpp"
#include "seekserve/upload_tap_watch.hpp"
#include "seekserve/startup_focus.hpp"
#include "seekserve/ends_ahead.hpp"
#include "seekserve/wait_focus.hpp"
#include "seekserve/written_pieces.hpp"
#include "seekserve/piece_reader.hpp"
#include "seekserve/resume_requests.hpp"
#include "seekserve/mkv_subtitle_source.hpp"
#include "seekserve/subtitle_track.hpp"
#include "seekserve/byte_source.hpp"
#include "seekserve/streaming_scheduler.hpp"
#include "seekserve/offline_cache.hpp"
#include "seekserve/http_range_server.hpp"
#include "seekserve/control_api_server.hpp"

namespace seekserve {

/// High-level facade that owns and wires all SeekServe modules.
/// Designed as the single entry point for the C API / Flutter FFI.
class SeekServeEngine {
public:
    struct Config {
        SessionConfig session;
        ServerConfig server;
        CacheConfig cache;
        SchedulerConfig scheduler;
        std::string auth_token;
    };

    explicit SeekServeEngine(const Config& config);
    ~SeekServeEngine();

    SeekServeEngine(const SeekServeEngine&) = delete;
    SeekServeEngine& operator=(const SeekServeEngine&) = delete;

    // Torrent management
    // `torrent_file`: the .torrent of the magnet `uri`, whose metadata is
    // then known at once (app BUG-887; AddTorrentParams).
    Result<TorrentId> add_torrent(const std::string& uri,
                                  const std::string& save_path = "",
                                  const std::string& torrent_file = "");
    Result<void> remove_torrent(const TorrentId& id, bool delete_files);
    std::vector<TorrentId> list_torrents() const;

    // Pause / resume
    Result<void> pause_torrent(const TorrentId& id);
    // Resumes into libtorrent's download queue (max_active_downloads).
    Result<void> resume_torrent(const TorrentId& id);
    // Resumes outside the queue, as add_torrent does: for streaming, which
    // must not wait for (or push out) a queued download.
    Result<void> start_torrent(const TorrentId& id);
    Result<void> force_reannounce(const TorrentId& id);
    // Checks the pieces on disk again (app BUG-202): libtorrent keeps the
    // pieces it had in memory, so a file deleted while the torrent is here
    // stays whole for it until it reads the files again. The torrent leaves
    // its peers while it checks, then downloads what is missing.
    Result<void> recheck_torrent(const TorrentId& id);
    // Takes the trackers of `urls` away from a torrent (app SEC-33, BUG-868):
    // from the torrent, from the URI the engine keeps for it and, at once,
    // from its resume data, so neither way back at the next start brings
    // them. Trackers compare as tracker_list.hpp says; the others stay.
    // errc::torrent_not_found for a torrent the engine does not have.
    Result<void> remove_trackers(const TorrentId& id, const std::vector<std::string>& urls);

    // File management
    Result<std::vector<FileInfo>> list_files(const TorrentId& id);
    Result<void> select_file(const TorrentId& id, FileIndex fi);
    // The two files a torrent may want at once (app DEC-42): `reader` is
    // the one a player reads, with the stream and the deadlines, and
    // `background` downloads behind it; -1 for none, and every other file
    // is not downloaded. The reader keeps its stream while only the file
    // behind it changes. select_file(id, fi) is a new reader alone.
    Result<void> set_wanted_files(const TorrentId& id, FileIndex reader, FileIndex background);
    // The first and the last `startup_focus_bytes` of file `fi` of `id` come
    // first while another file plays (app BUG-231, DEC-678): the next
    // episode's, which a TV reads at once, and a torrent whose wanted files
    // are all there has lost its peers by then. They stay wanted when the
    // files' priorities are set again, until `fi` is the reader's or the
    // torrent goes. Nothing for the reader's own file or without
    // `startup_focus_bytes`; errc::file_not_found for a file that is not
    // there, errc::metadata_not_ready before the files are known.
    Result<void> fetch_ends_ahead(const TorrentId& id, FileIndex fi);

    // Streaming
    Result<std::string> get_stream_url(const TorrentId& id, FileIndex fi);
    std::string get_status_json(const TorrentId& id);

    // Server lifecycle
    Result<std::uint16_t> start_server(std::uint16_t port = 0);
    // Also closes every share.
    void stop_server();

    // Shares (app WORK-37): the file a player reads, served to one other
    // device, a TV, by a server of its own on `bind_address` (the device's
    // address on that network, never a wildcard) that serves only
    // `peer_address`. Its URL has a random path and token of its own, never
    // the torrent's id, which is its info hash. The share follows its file
    // when the file is selected again; it stays until close_share or
    // stop_server, and answers 404 once the file is no longer the reader's.
    struct Share {
        std::string id;   // for close_share
        std::string url;  // for the device
    };
    // With `subtitles` the file is served with them inside, as its default
    // text track (app WORK-37 step 7, DEC-618): a Matroska file rebuilt on
    // the fly, an MP4 as a Matroska file made from it (MkvSubtitleSource),
    // or the file as it is when it cannot be;
    // share_subtitles says which. They must be checked_subtitle_track's.
    // Without, an MP4 leaves out the text track of its chapters, which a TV
    // shows as a subtitle (Mp4ChapterlessSource, app #645).
    Result<Share> open_share(const TorrentId& id, FileIndex fi,
                             const std::string& bind_address,
                             const std::string& peer_address,
                             std::shared_ptr<const SubtitleTrack> subtitles = nullptr);
    // A share of a whole file on disk, no torrent's (app WORK-37, DEC-627):
    // a download already complete, served the same way, with no torrent and
    // no peer, so also while the session cannot reach the network (the
    // app's DoH mode). Only a regular file inside the save path, links
    // resolved: anything else is errc::invalid_argument, a path with nothing
    // there errc::file_not_found. It lasts until close_share or stop_server.
    Result<Share> open_file_share(const std::string& file_path,
                                  const std::string& bind_address,
                                  const std::string& peer_address,
                                  std::shared_ptr<const SubtitleTrack> subtitles = nullptr);
    Result<void> close_share(const std::string& share_id);

    // Where the subtitles of a share are: pending while the head and the
    // index of its file are missing, then ready, or unsupported with the
    // reason. Asked while pending, it tries the file at once without
    // waiting (app WORK-37 step 7d3). errc::file_not_found for a share that is not open,
    // errc::invalid_argument for one opened without subtitles.
    struct ShareSubtitles {
        SubtitleShareState state = SubtitleShareState::pending;
        std::string reason;
    };
    Result<ShareSubtitles> share_subtitles(const std::string& share_id);

    // What a share's device has read (app #587): two answers with the same
    // number mean that it took nothing in between. A connection tells less,
    // since a device without power keeps its own. errc::file_not_found for a
    // share that is not open.
    struct ShareActivity {
        std::int64_t bytes_sent = 0;  // HttpRangeServer::body_bytes_sent
    };
    Result<ShareActivity> share_activity(const std::string& share_id);

    // Proxy configuration (runtime update via apply_settings)
    void set_proxy(const ProxyConfig& proxy);

    // How much the engine shares while it downloads (app DEC-996), as the
    // app asks when the device heats or slows down.
    void set_upload_gear(UploadGear gear);

    // Event callbacks (fired from alert thread or timer thread)
    using EventCallback = std::function<void(const std::string& event_json)>;
    void set_event_callback(EventCallback cb);

private:
    // What the file a player reads needs: where its bytes are, the stream
    // that serves them and the scheduler that asks for them in time. One
    // for each torrent with a reader; a file that only downloads has none.
    struct TorrentState {
        PieceAvailabilityIndex avail;
        std::unique_ptr<ByteRangeMapper> mapper;
        std::shared_ptr<ByteSource> source;
        // Reads the pieces that arrive during the stream through libtorrent
        // (app BUG-236, DEC-657).
        std::shared_ptr<TorrentPieceReader> pieces;
        std::unique_ptr<StreamingScheduler> scheduler;
        // The start of the stream with priority (app BUG-228, DEC-656).
        std::unique_ptr<StartupFocus> focus;
        // The pieces of the torrent's subtitle files, which come with the
        // first bytes of the start with priority (app BUG-784).
        std::vector<PieceSpan> subtitles;
        // A reader that gets no block of the piece it waits for gets that
        // piece asked first (app BUG-246, DEC-670), so many times so far.
        std::unique_ptr<WaitFocusWatch> wait_focus;
        int wait_kicks = 0;
        // A passenger waiting while the film waits got its pieces asked
        // (app BUG-831, DEC-1080), so many times so far.
        int listener_needs = 0;
        PieceIndex listener_need_logged = -1;
        // Since when the piece a reader waits for got no block (DEC-661).
        WaitPieceWatch wait_watch;
        FileIndex selected_file{-1};  // the reader's file
    };

    // The files `id` wants from now on. With `new_reader` the reader gets a
    // new state and a new stream even if it is the file a player has now,
    // which is what select_file has always done. Called with choice_mu_ held.
    Result<void> want_files(const TorrentId& id, FileIndex reader,
                            FileIndex background, bool new_reader);

    // A range request or a reader's progress on a stream of file `fi` of
    // `id`, from the engine's server or from a share.
    void on_stream_range(const ByteRange& range, const TorrentId& id, FileIndex fi);
    void on_listener_need(const ByteRange& range, const TorrentId& id, FileIndex fi);
    // A reader that starts or jumps far at byte `offset`: its first bytes
    // come first (app BUG-228, DEC-656). Called with mu_ held.
    void begin_startup_focus(TorrentState& state, lt::torrent_handle& handle,
                             std::int64_t offset);
    // The first piece missing from the reader's position on, while a reader
    // of `state` waits for a download; -1 otherwise. Called with mu_ held.
    static PieceIndex awaited_piece(const TorrentState& state);
    // Gives the book of `id` (who gave and got bytes of pieces, app DEC-995,
    // DEC-996, BUG-792) the pieces the torrent wants. Called without mu_: it
    // asks libtorrent.
    void give_wanted_pieces(const TorrentId& id);
    // Who has `piece` and where its blocks are (app BUG-238, BUG-228,
    // DEC-661); nothing when the torrent went. Called without mu_: it asks
    // libtorrent.
    // `piece` as libtorrent's peers and download queue tell it, without
    // `still_ms`; nothing when the torrent went. Takes no lock.
    static std::optional<WaitPieceStats> piece_stats(const TorrentId& id,
                                                     const lt::torrent_handle& handle,
                                                     PieceIndex piece);
    // Asks `piece` first: with its deadline the only one, libtorrent cancels
    // the peers' requests of other pieces (app BUG-246, DEC-670). Called with
    // mu_ held.
    static void ask_first(const TorrentId& id, TorrentState& state,
                          lt::torrent_handle& handle, PieceIndex piece);
    std::optional<WaitPieceStats> awaited_piece_stats(const TorrentId& id,
                                                      const lt::torrent_handle& handle,
                                                      PieceIndex piece);
    // The start with priority of `id` is over: the files' priorities again.
    // Called with mu_ held.
    void end_startup_focus(const TorrentId& id, TorrentState& state,
                           lt::torrent_handle& handle);
    // The ends ahead of `id` at the top, over the files' priorities as they
    // are. Called with mu_ held.
    void apply_ends_ahead(const TorrentId& id, lt::torrent_handle& handle);
    // Their pieces, to give with the files' priorities when these are set
    // again; none when they are the ends of `reader`, which has them anyway.
    // Called with mu_ held.
    std::vector<PieceIndex> ends_ahead_pieces(const TorrentId& id, FileIndex reader) const;
    // Stops a stream server and waits, bounded, for its connection threads,
    // which own sockets of ioc_.
    static void stop_and_drain(HttpRangeServer& server);
    // The shares of file `fi` of `id` (any file with fi = -1) get `source`,
    // or lose theirs with nullptr.
    // A share's own server, for one client, serving `source`; started and
    // listed. Called with shares_mu_ held and the servers running.
    Result<Share> start_share(std::shared_ptr<StreamSource> source,
                              const std::string& file_path,
                              const std::string& bind_address,
                              const std::string& peer_address,
                              const TorrentId& torrent, FileIndex fi,
                              std::shared_ptr<const SubtitleTrack> subtitles);
    void update_shares(const TorrentId& id, FileIndex fi,
                       const std::shared_ptr<ByteSource>& source,
                       const std::string& file_path = "");

    // stop_server, with lifecycle_mu_ held.
    void stop_servers();
    // stop_server for a request of the control API, on its own thread.
    void stop_from_control_api();
    // The files players read get a new stream on the server just made: one
    // chosen before it started had none, and stopping ended the others.
    void renew_streams();

    void wire_alerts();
    void start_tick_timer();
    void on_tick(const boost::system::error_code& ec);
    // The torrents a reader reads.
    std::vector<TorrentId> read_torrents() const;
    // The second of one of them. What asks libtorrent or writes to the
    // database goes with mu_ free: the alerts and the requests of the
    // readers do not wait for the disk (app #580).
    void tick_reader(const TorrentId& id);
    // Pieces libtorrent has but the index missed (a completion between
    // select_file's snapshot and the new state, or a dropped alert) would
    // keep a stream waiting forever. Called with mu_ held.
    static void take_missed_pieces(TorrentState& state, const lt::torrent_status& st);
    // How much of the reader's file is there, 0 to 1. Called with mu_ held.
    static float reader_progress(const TorrentState& state);
    // Asks the piece a reader waits for first, when it is time (app BUG-246,
    // DEC-670). Called without mu_: it asks libtorrent.
    void tick_wait_focus(const TorrentId& id, lt::torrent_handle& handle, PieceIndex awaited);
    TorrentState* find_state(const TorrentId& id);
    // Nothing before the first start. http_server_mu_ is not held while the
    // server is called (app #686).
    std::shared_ptr<HttpRangeServer> stream_server() const;
    void set_stream_server(std::shared_ptr<HttpRangeServer> server);
    void fire_event(const std::string& type, const std::string& data);
    // A private torrent (BEP 27) whose saved magnet has marks
    // (tracker_list.hpp) loses in the session the trackers the client added
    // and the peer exchange; whether something changed. The saved URI stays:
    // until the resume data are written it is the way back, and the marks
    // take the trackers away again at each start.
    bool keep_private(const TorrentId& id, const lt::torrent_handle& handle);
    // The URI the cache has for the torrent, empty without.
    std::string saved_uri(const TorrentId& id) const;
    // Files of a torrent whose metadata arrived: catalog, cache, event; a
    // private one is kept private first.
    void register_metadata(const TorrentId& id,
                           const lt::torrent_handle& handle,
                           std::shared_ptr<const lt::torrent_info> ti);

    // Resume data (SessionConfig::resume_data): asks libtorrent for what a
    // torrent needs to start again without its peers; the answer comes as
    // an alert and goes into the cache database. A no-op when switched off.
    // By handle where an alert has it: the session manager may not know
    // the id yet while the torrent is still being added.
    // `even_if_unchanged`: without libtorrent's only_if_modified, for a change
    // the engine wants kept whatever libtorrent thinks of it.
    // `after_the_disk`: answered once the jobs the disk has now are done.
    void request_resume_data(const lt::torrent_handle& handle, bool even_if_unchanged = false,
                             bool after_the_disk = false);
    void request_resume_data(const TorrentId& id);
    void request_all_resume_data();
    // The request itself, and its count. Called with resume_mu_ held.
    void ask_resume_data(const lt::torrent_handle& handle, lt::resume_data_flags_t flags);
    // The index of the cache under max_storage_bytes, when there is one: a
    // file in use has its row, back if the quota had taken it, and keeps it.
    void index_again(const TorrentId& id, FileIndex file);
    void index_wanted_again(const TorrentId& id, const lt::torrent_handle& handle);
    void enforce_quota(const TorrentId& id, FileIndex finished);
    // Those with a client connected, here or through a share. Nothing while the
    // shares are being opened, closed or changed.
    std::optional<OfflineCacheManager::Files> files_being_read();
    // Writes an answer in the torrent's row, unless the torrent was removed or
    // the answer counts pieces that may not be written: a whole torrent's has
    // them all, and the flush that settles them asks again (app #585).
    void save_resume_answer(const lt::torrent_handle& handle, const TorrentId& id,
                            lt::add_torrent_params answer);
    void files_looked_at(const TorrentId& id);
    // A finished file is saved again at each tick until the row has all its
    // pieces: libtorrent leaves out those still being written, and with
    // another file under way no flush of its own tells when they are.
    void save_until_whole(const TorrentId& id, FileIndex file);
    void ask_for_finished_files();
    // Of the finished files, `saved` has these pieces: whoever has all of its
    // own is done.
    void finished_files_saved(const TorrentId& id,
                              const lt::typed_bitfield<lt::piece_index_t>& saved);
    // The files are checked again, or in error: nothing is finished any more.
    void forget_finished_files(const lt::torrent_handle& handle);
    // libtorrent's error keeps a torrent paused until it is cleared, and
    // clear_error alone checks the files against the sizes libtorrent remembers
    // of them: what made the error, a file it could not open, is there again
    // (its stat cache goes only when the files are released). A recheck clears
    // the error, releases the files and reads them again. A torrent in error has
    // no peers to lose.
    void try_again_after_error(const lt::torrent_handle& handle, const TorrentId& id);
    // The pieces of a torrent known to be in its files (app #582). By handle:
    // a torrent removed and added again is another one.
    std::shared_ptr<WrittenPieces> written_of(const lt::torrent_handle& handle);
    // What the torrent's pieces answer; false for one with no such pieces.
    bool ask_written(const lt::torrent_handle& handle, bool (WrittenPieces::*what)() const);
    // After a file error: the pieces that were verified and not written.
    void look_for_lost_pieces(const lt::torrent_handle& handle);
    // A check is what makes libtorrent ask for them again.
    void check_lost_pieces(const lt::torrent_handle& handle);
    // Which files libtorrent writes to, and no longer to the part file. Asked
    // when an alert says they changed: before it the answer may be an old one.
    void look_at_files_in_place(const lt::torrent_handle& handle);
    // Nothing for a torrent with no such pieces: libtorrent still flushes one
    // already removed.
    void tell_written(const lt::torrent_handle& handle,
                      const std::function<void(WrittenPieces&)>& what);
    // The queue of the alerts was full: what those lost would have said is
    // asked again, of every torrent.
    void make_up_for_lost_alerts(const lt::alerts_dropped_alert& a);
    void make_up_for_lost_alerts(const lt::alerts_dropped_alert& a, const TorrentId& id,
                                 const lt::torrent_handle& handle);
    void take_missed_metadata(const TorrentId& id, const lt::torrent_handle& handle);
    // The pieces libtorrent has wait for a new flush before they count as
    // written. False for a torrent being checked: nothing is known of it.
    bool doubt_written(const lt::torrent_handle& handle);
    void forget_torrents_gone();
    // The resume data of every torrent, in place of the answers that were lost
    // (app #701).
    void ask_again_for_resume_data();
    // One request of a torrent was answered at `when`.
    void resume_data_answered(const lt::torrent_handle& handle, ResumeAnswer answer,
                              lt::time_point when);
    // The requests not answered yet, of every torrent. Called with resume_mu_ held.
    int resume_requests_left() const;
    // Asks for every torrent and waits for the answers, up to
    // SessionConfig::resume_flush_timeout.
    void flush_resume_data();
    // Asks for the flush of every torrent with pieces still to be written: its
    // alert saves them.
    void ask_for_last_flushes();
    void last_flush_done(const lt::torrent_handle& handle);

    Config config_;
    net::io_context ioc_;
    using work_guard_t = net::executor_work_guard<net::io_context::executor_type>;
    std::unique_ptr<work_guard_t> work_guard_;
    std::thread io_thread_;

    std::unique_ptr<TorrentSessionManager> sessions_;
    MetadataCatalog catalog_;
    std::unique_ptr<OfflineCacheManager> cache_;
    // Replaced when the servers start, read by the threads of the callers and
    // of the alerts: only through stream_server().
    std::shared_ptr<HttpRangeServer> http_server_;
    mutable std::mutex http_server_mu_;
    std::unique_ptr<ControlApiServer> api_server_;
    std::unique_ptr<net::steady_timer> tick_timer_;

    std::unordered_map<TorrentId, std::unique_ptr<TorrentState>> states_;
    // Guards alert handlers against late alerts of a removed torrent; an id
    // leaves it when the torrent is added again (app BUG-68).
    std::unordered_set<TorrentId> removed_ids_;
    // Restored from resume data, their files not looked at yet: libtorrent's
    // answers have no pieces (keep_saved_pieces). Guarded by mu_.
    std::unordered_set<TorrentId> unchecked_ids_;
    // Finished files whose pieces are not all saved yet. Guarded by mu_.
    std::unordered_map<TorrentId, std::set<FileIndex>> finished_files_;
    // The file whose ends come ahead, by torrent, and their pieces (app
    // BUG-231). Guarded by mu_.
    struct EndsAhead {
        FileIndex file;
        std::vector<PieceIndex> pieces;
        // A subtitle file: its pieces have a deadline too, so libtorrent
        // asks several peers for them at once (app DEC-811).
        bool urgent = false;
    };
    std::unordered_map<TorrentId, EndsAhead> ends_ahead_;
    mutable std::mutex mu_;
    // One choice of files at a time, from what it reads to the stream it gives,
    // and none while the servers that start give the streams again: one in
    // between was undone, or its stream stayed on the server of before (app
    // #702). Taken after lifecycle_mu_, before shares_mu_ and mu_.
    std::mutex choice_mu_;

    EventCallback event_cb_;
    mutable std::mutex event_mu_;

    // One start or stop of the servers at a time. Taken before any other.
    std::mutex lifecycle_mu_;
    std::atomic<bool> server_running_{false};
    // libtorrent's alerts_dropped_alert: alerts lost to a full queue, a read
    // answer among them maybe (app BUG-238, DEC-660).
    std::atomic<std::int64_t> alerts_dropped_{0};

    struct ShareState {
        std::shared_ptr<HttpRangeServer> server;
        TorrentId torrent;  // empty for a file share
        FileIndex file;     // -1 for a file share
        std::shared_ptr<const SubtitleTrack> subtitles;  // null without
        std::shared_ptr<MkvSubtitleSource> rebuilt;      // what serves them
    };
    // By share id, which is also the share's stream id in its URL.
    std::unordered_map<std::string, ShareState> shares_;
    std::mutex shares_mu_;

    std::map<lt::torrent_handle, std::shared_ptr<WrittenPieces>> written_;
    std::mutex written_mu_;

    // Resume data requests libtorrent has not answered yet, torrent by torrent,
    // and since when its answers are to those: the ones before were lost, some
    // of them. Guarded by resume_mu_.
    std::map<lt::torrent_handle, ResumeRequests> resume_requests_;
    lt::time_point resume_asked_again_{};
    // The flushes the closing engine waits for. Guarded by resume_mu_.
    std::set<lt::torrent_handle> last_flushes_;
    std::mutex resume_mu_;
    std::condition_variable resume_cv_;
    // Timer ticks (seconds) since the last periodic save.
    std::int64_t ticks_since_resume_save_ = 0;
    std::int64_t ticks_since_peer_share_ = 0;
    // The tap of each torrent (app DEC-995, DEC-996) and the gear asked.
    std::unique_ptr<UploadTapWatch> taps_;
    std::atomic<int> upload_gear_{static_cast<int>(UploadGear::normal)};
};

} // namespace seekserve
