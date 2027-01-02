// What the engine reads again from libtorrent when alerts were lost (app
// #595). Of those the queue had no room for only the type is known, so every
// torrent is asked. One has no answer to ask for: the event of a file that was
// completed.

#include "seekserve/engine.hpp"

#include <libtorrent/alert_types.hpp>
#include <libtorrent/session.hpp>
#include <libtorrent/torrent_info.hpp>
#include <libtorrent/torrent_status.hpp>

#include "seekserve/logger.hpp"

#include <string>
#include <vector>

namespace seekserve {

namespace {

template <typename... Alerts>
bool lost(const lt::alerts_dropped_alert& a) {
    return (a.dropped_alerts[static_cast<std::size_t>(Alerts::alert_type)] || ...);
}

std::string names_of_lost(const lt::alerts_dropped_alert& a) {
    std::string names;
    for (std::size_t type = 0; type < a.dropped_alerts.size(); ++type) {
        if (!a.dropped_alerts[type]) continue;
        names += ' ';
        names += lt::alert_name(static_cast<int>(type));
    }
    return names;
}

// The pieces a torrent lacks and will not ask for: it ended with them, and
// their write failed after that. Those of a whole one, or wanted both before
// and after `status`: a choice of files may come in between.
std::vector<PieceIndex> missing_at_the_end(const lt::torrent_status& status,
                                           const std::vector<lt::download_priority_t>& before,
                                           const std::vector<lt::download_priority_t>& after) {
    const bool whole = status.state == lt::torrent_status::seeding;
    if (!whole && status.state != lt::torrent_status::finished) return {};
    const auto wanted = [](const std::vector<lt::download_priority_t>& priorities, std::size_t i) {
        return i < priorities.size() && priorities[i] != lt::dont_download;
    };
    std::vector<PieceIndex> missing;
    for (const auto piece : status.pieces.range()) {
        const auto i = static_cast<std::size_t>(static_cast<int>(piece));
        if (status.pieces[piece]) continue;
        if (whole || (wanted(before, i) && wanted(after, i))) {
            missing.push_back(static_cast<PieceIndex>(i));
        }
    }
    return missing;
}

}  // namespace

// On the alert thread, without mu_ nor written_mu_ while libtorrent answers.
void SeekServeEngine::make_up_for_lost_alerts(const lt::alerts_dropped_alert& a) {
    logger::debug("Engine: alerts lost:{}", names_of_lost(a));
    if (lost<lt::torrent_removed_alert>(a)) forget_torrents_gone();
    for (const auto& id : sessions_->list_torrents()) {
        try {
            make_up_for_lost_alerts(a, id, sessions_->get_handle(id));
        } catch (const std::exception& e) {
            logger::debug("Engine: torrent {} went while it was asked again: {}", id, e.what());
        }
    }
    if (lost<lt::save_resume_data_alert, lt::save_resume_data_failed_alert>(a)) {
        ask_again_for_resume_data();
    }
}

void SeekServeEngine::make_up_for_lost_alerts(const lt::alerts_dropped_alert& a,
                                              const TorrentId& id,
                                              const lt::torrent_handle& handle) {
    if (lost<lt::metadata_received_alert, lt::add_torrent_alert>(a)) {
        take_missed_metadata(id, handle);
    }
    // Before the doubts: it goes by the pieces known until now.
    if (lost<lt::file_error_alert>(a)) {
        look_for_lost_pieces(handle);
        forget_finished_files(handle);
    }
    if (lost<lt::file_prio_alert, lt::file_error_alert>(a)) look_at_files_in_place(handle);
    if (lost<lt::piece_finished_alert, lt::cache_flushed_alert, lt::state_changed_alert,
             lt::torrent_checked_alert>(a)) {
        const bool checked = doubt_written(handle);
        if (checked && lost<lt::torrent_checked_alert>(a)) files_looked_at(id);
    }
}

// For libtorrent what it answered is saved, and nothing is new after that: asked
// even if unchanged, and after the disk, where the last choice of files may be.
//
// The count goes to the new requests in one step, or the engine that closes
// would find it at zero in between. What was asked before has its answer once
// libtorrent answers a call made now. Not what waits for the disk: that answer
// counts for a new one only if it has the data, all of it and as it is by then
// (ResumeRequests).
void SeekServeEngine::ask_again_for_resume_data() {
    if (!config_.session.resume_data) return;
    std::vector<lt::torrent_handle> handles;
    for (const auto& id : sessions_->list_torrents()) handles.push_back(sessions_->get_handle(id));
    {
        std::lock_guard lock(resume_mu_);
        (void)sessions_->session().is_paused();
        resume_asked_again_ = lt::clock_type::now();
        resume_requests_.clear();
        for (const auto& handle : handles) {
            ask_resume_data(handle, lt::torrent_handle::save_info_dict |
                                        lt::torrent_handle::flush_disk_cache);
        }
    }
    resume_cv_.notify_all();  // no torrent, no answer
}

void SeekServeEngine::take_missed_metadata(const TorrentId& id, const lt::torrent_handle& handle) {
    const auto ti = handle.torrent_file();
    if (!ti || catalog_.has_metadata(id)) return;
    {
        std::lock_guard lock(mu_);
        if (removed_ids_.count(id)) return;
    }
    register_metadata(id, handle, ti);
    request_resume_data(handle);
}

bool SeekServeEngine::doubt_written(const lt::torrent_handle& handle) {
    const auto wanted = handle.get_piece_priorities();
    const auto status = handle.status(lt::torrent_handle::query_pieces);
    if (status.state == lt::torrent_status::checking_files ||
        status.state == lt::torrent_status::checking_resume_data) {
        tell_written(handle, &WrittenPieces::forget);
        forget_finished_files(handle);
        return false;
    }
    if (!status.has_metadata) return true;  // no files to flush
    std::vector<bool> had;
    for (const bool there : status.pieces) had.push_back(there);
    const auto pieces = written_of(handle);
    pieces->doubt(had, lt::clock_type::now());
    // With the alert of the piece lost too, nothing here knows it was there,
    // and libtorrent saves a whole torrent with all its pieces.
    const auto missing = missing_at_the_end(status, wanted, handle.get_piece_priorities());
    if (!missing.empty()) {
        pieces->lose(missing);
        if (!status.errc) check_lost_pieces(handle);
        return true;
    }
    handle.flush_cache();  // its alert settles them
    return true;
}

void SeekServeEngine::forget_torrents_gone() {
    sessions_->look_at_deletions();
    std::vector<lt::torrent_handle> gone;
    {
        std::lock_guard lock(written_mu_);
        for (auto it = written_.begin(); it != written_.end();) {
            if (it->first.is_valid()) {
                ++it;
                continue;
            }
            gone.push_back(it->first);
            it = written_.erase(it);
        }
    }
    for (const auto& handle : gone) last_flush_done(handle);
}

}  // namespace seekserve
