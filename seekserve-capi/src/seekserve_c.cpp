#include "seekserve_c.h"
#include "engine_config.hpp"
#include "seekserve/engine.hpp"
#include "seekserve/logger.hpp"

#include <libtorrent/error_code.hpp>
#include <nlohmann/json.hpp>

#include <cstring>
#include <limits>
#include <string>
#include <utility>

using json = nlohmann::json;
namespace logger = seekserve::logger;

// The opaque handle is just a SeekServeEngine pointer.
struct SeekServeEngine : public seekserve::SeekServeEngine {
    using seekserve::SeekServeEngine::SeekServeEngine;
};

static ss_error_t map_error(const std::error_code& ec) {
    if (!ec) return SS_OK;

    using seekserve::errc;
    auto val = static_cast<errc>(ec.value());
    switch (val) {
        case errc::success:                return SS_OK;
        case errc::invalid_argument:       return SS_ERR_INVALID_ARG;
        case errc::torrent_not_found:
        case errc::file_not_found:         return SS_ERR_NOT_FOUND;
        case errc::metadata_not_ready:     return SS_ERR_METADATA_PENDING;
        case errc::timeout_waiting_for_piece: return SS_ERR_TIMEOUT;
        case errc::files_being_deleted:    return SS_ERR_TIMEOUT;
        case errc::io_error:               return SS_ERR_IO;
        case errc::server_already_running: return SS_ERR_ALREADY_RUNNING;
        case errc::cancelled:              return SS_ERR_CANCELLED;
        default:                           return SS_ERR_IO;
    }
}

// No exception leaves the library: nothing beyond it can catch one (the
// app's JNI, Dart's FFI), and the process would end. libtorrent throws on a
// handle whose torrent another thread removed between the engine's check
// and its call (app BUG-199, BUG-200): to the caller that torrent is not
// there. Anything else is an error of the call.
template <typename Call>
static ss_error_t guarded(const char* name, Call&& call) noexcept {
    try {
        return std::forward<Call>(call)();
    } catch (const lt::system_error& e) {
        if (e.code() == lt::errors::invalid_torrent_handle) return SS_ERR_NOT_FOUND;
        logger::error("C API: {} failed: {}", name, e.what());
    } catch (const std::exception& e) {
        logger::error("C API: {} failed: {}", name, e.what());
    } catch (...) {
        logger::error("C API: {} failed", name);
    }
    return SS_ERR_IO;
}

static char* alloc_string(const std::string& s) {
    char* buf = new (std::nothrow) char[s.size() + 1];
    if (buf) {
        std::memcpy(buf, s.c_str(), s.size() + 1);
    }
    return buf;
}

extern "C" {

SeekServeEngine* ss_engine_create(const char* config_json) {
    try {
        auto config = seekserve::engine_config(config_json);
        if (!config) return nullptr;
        return new (std::nothrow) SeekServeEngine(*config);
    } catch (const std::exception& e) {
        logger::error("C API: ss_engine_create failed: {}", e.what());
        return nullptr;
    } catch (...) {
        logger::error("C API: ss_engine_create failed");
        return nullptr;
    }
}

void ss_engine_destroy(SeekServeEngine* engine) {
    delete engine;
}

// An ID cut short would name no torrent: without the room for it and its null
// `out` is left empty. No `out`: the caller does not want the ID.
static ss_error_t copy_id(const std::string& id, char* out, int32_t out_len) {
    if (!out) return SS_OK;
    if (out_len <= 0) return SS_ERR_INVALID_ARG;
    if (id.size() >= static_cast<std::size_t>(out_len)) {
        out[0] = '\0';
        return SS_ERR_INVALID_ARG;
    }
    std::memcpy(out, id.c_str(), id.size() + 1);
    return SS_OK;
}

ss_error_t ss_add_torrent(SeekServeEngine* engine, const char* uri,
                          char* out_torrent_id, int32_t out_torrent_id_len) {
    if (!engine || !uri) return SS_ERR_INVALID_ARG;

    return guarded("ss_add_torrent", [&]() -> ss_error_t {
        auto result = engine->add_torrent(uri);
        if (!result) return map_error(result.error());
        return copy_id(result.value(), out_torrent_id, out_torrent_id_len);
    });
}

ss_error_t ss_add_torrent_with_file(SeekServeEngine* engine, const char* magnet,
                                    const char* torrent_path, char* out_torrent_id,
                                    int32_t out_torrent_id_len) {
    if (!engine || !magnet || !torrent_path) return SS_ERR_INVALID_ARG;

    return guarded("ss_add_torrent_with_file", [&]() -> ss_error_t {
        auto result = engine->add_torrent(magnet, "", torrent_path);
        if (!result) return map_error(result.error());
        return copy_id(result.value(), out_torrent_id, out_torrent_id_len);
    });
}

ss_error_t ss_remove_torrent(SeekServeEngine* engine, const char* torrent_id,
                             bool delete_files) {
    if (!engine || !torrent_id) return SS_ERR_INVALID_ARG;

    return guarded("ss_remove_torrent", [&]() -> ss_error_t {
        auto result = engine->remove_torrent(torrent_id, delete_files);
        return result ? SS_OK : map_error(result.error());
    });
}

ss_error_t ss_pause_torrent(SeekServeEngine* engine, const char* torrent_id) {
    if (!engine || !torrent_id) return SS_ERR_INVALID_ARG;

    return guarded("ss_pause_torrent", [&]() -> ss_error_t {
        auto result = engine->pause_torrent(torrent_id);
        return result ? SS_OK : map_error(result.error());
    });
}

ss_error_t ss_resume_torrent(SeekServeEngine* engine, const char* torrent_id) {
    if (!engine || !torrent_id) return SS_ERR_INVALID_ARG;

    return guarded("ss_resume_torrent", [&]() -> ss_error_t {
        auto result = engine->resume_torrent(torrent_id);
        return result ? SS_OK : map_error(result.error());
    });
}

ss_error_t ss_start_torrent(SeekServeEngine* engine, const char* torrent_id) {
    if (!engine || !torrent_id) return SS_ERR_INVALID_ARG;

    return guarded("ss_start_torrent", [&]() -> ss_error_t {
        auto result = engine->start_torrent(torrent_id);
        return result ? SS_OK : map_error(result.error());
    });
}

ss_error_t ss_force_reannounce(SeekServeEngine* engine, const char* torrent_id) {
    if (!engine || !torrent_id) return SS_ERR_INVALID_ARG;

    return guarded("ss_force_reannounce", [&]() -> ss_error_t {
        auto result = engine->force_reannounce(torrent_id);
        return result ? SS_OK : map_error(result.error());
    });
}

ss_error_t ss_recheck_torrent(SeekServeEngine* engine, const char* torrent_id) {
    if (!engine || !torrent_id) return SS_ERR_INVALID_ARG;

    return guarded("ss_recheck_torrent", [&]() -> ss_error_t {
        auto result = engine->recheck_torrent(torrent_id);
        return result ? SS_OK : map_error(result.error());
    });
}

ss_error_t ss_remove_trackers(SeekServeEngine* engine, const char* torrent_id,
                              const char* trackers_json) {
    if (!engine || !torrent_id || !trackers_json) return SS_ERR_INVALID_ARG;

    auto list = json::parse(trackers_json, nullptr, /*allow_exceptions=*/false);
    if (!list.is_array()) return SS_ERR_INVALID_ARG;
    std::vector<std::string> urls;
    for (const auto& item : list) {
        if (!item.is_string()) return SS_ERR_INVALID_ARG;
        urls.push_back(item.get<std::string>());
    }

    return guarded("ss_remove_trackers", [&]() -> ss_error_t {
        auto result = engine->remove_trackers(torrent_id, urls);
        return result ? SS_OK : map_error(result.error());
    });
}

ss_error_t ss_list_torrents(SeekServeEngine* engine, char** out_json) {
    if (!engine || !out_json) return SS_ERR_INVALID_ARG;

    return guarded("ss_list_torrents", [&]() -> ss_error_t {
        auto ids = engine->list_torrents();
        json arr = json::array();
        for (const auto& id : ids) {
            arr.push_back(id);
        }

        *out_json = alloc_string(arr.dump());
        return *out_json ? SS_OK : SS_ERR_IO;
    });
}

ss_error_t ss_list_files(SeekServeEngine* engine, const char* torrent_id,
                         char** out_json) {
    if (!engine || !torrent_id || !out_json) return SS_ERR_INVALID_ARG;

    return guarded("ss_list_files", [&]() -> ss_error_t {
        auto result = engine->list_files(torrent_id);
        if (!result) return map_error(result.error());

        json arr = json::array();
        for (const auto& f : result.value()) {
            arr.push_back(json{
                {"index", f.index},
                {"path", f.path},
                {"size", f.size},
                {"first_piece", f.first_piece},
                {"end_piece", f.end_piece}
            });
        }

        json response = {{"files", arr}};
        *out_json = alloc_string(response.dump());
        return *out_json ? SS_OK : SS_ERR_IO;
    });
}

ss_error_t ss_select_file(SeekServeEngine* engine, const char* torrent_id,
                          int32_t file_index) {
    if (!engine || !torrent_id) return SS_ERR_INVALID_ARG;

    return guarded("ss_select_file", [&]() -> ss_error_t {
        auto result = engine->select_file(torrent_id, file_index);
        return result ? SS_OK : map_error(result.error());
    });
}

ss_error_t ss_set_wanted_files(SeekServeEngine* engine, const char* torrent_id,
                               int32_t reader_file, int32_t background_file) {
    if (!engine || !torrent_id) return SS_ERR_INVALID_ARG;

    return guarded("ss_set_wanted_files", [&]() -> ss_error_t {
        auto result = engine->set_wanted_files(torrent_id, reader_file, background_file);
        return result ? SS_OK : map_error(result.error());
    });
}

ss_error_t ss_fetch_ends_ahead(SeekServeEngine* engine, const char* torrent_id,
                               int32_t file_index) {
    if (!engine || !torrent_id) return SS_ERR_INVALID_ARG;

    return guarded("ss_fetch_ends_ahead", [&]() -> ss_error_t {
        auto result = engine->fetch_ends_ahead(torrent_id, file_index);
        return result ? SS_OK : map_error(result.error());
    });
}

ss_error_t ss_get_stream_url(SeekServeEngine* engine, const char* torrent_id,
                             int32_t file_index, char** out_url) {
    if (!engine || !torrent_id || !out_url) return SS_ERR_INVALID_ARG;

    return guarded("ss_get_stream_url", [&]() -> ss_error_t {
        auto result = engine->get_stream_url(torrent_id, file_index);
        if (!result) return map_error(result.error());

        *out_url = alloc_string(result.value());
        return *out_url ? SS_OK : SS_ERR_IO;
    });
}

ss_error_t ss_open_share(SeekServeEngine* engine, const char* torrent_id,
                         int32_t file_index, const char* bind_address,
                         const char* peer_address, char** out_json) {
    if (!engine || !torrent_id || !bind_address || !peer_address || !out_json) {
        return SS_ERR_INVALID_ARG;
    }

    return guarded("ss_open_share", [&]() -> ss_error_t {
        auto result = engine->open_share(torrent_id, file_index, bind_address, peer_address);
        if (!result) return map_error(result.error());

        json out = {{"share_id", result.value().id}, {"url", result.value().url}};
        *out_json = alloc_string(out.dump());
        return *out_json ? SS_OK : SS_ERR_IO;
    });
}

ss_error_t ss_open_file_share(SeekServeEngine* engine, const char* file_path,
                              const char* bind_address, const char* peer_address,
                              char** out_json) {
    if (!engine || !file_path || !bind_address || !peer_address || !out_json) {
        return SS_ERR_INVALID_ARG;
    }

    return guarded("ss_open_file_share", [&]() -> ss_error_t {
        auto result = engine->open_file_share(file_path, bind_address, peer_address);
        if (!result) return map_error(result.error());

        json out = {{"share_id", result.value().id}, {"url", result.value().url}};
        *out_json = alloc_string(out.dump());
        return *out_json ? SS_OK : SS_ERR_IO;
    });
}

// The subtitle lines of subtitles_json, checked; null when they are not
// what ss_open_share_with_subtitles takes.
static std::shared_ptr<const seekserve::SubtitleTrack> parse_subtitles(const char* subtitles_json) {
    auto j = json::parse(subtitles_json, nullptr, false);
    if (j.is_discarded() || !j.is_object()) return nullptr;
    seekserve::SubtitleTrack track;
    if (j.contains("language")) {
        if (!j["language"].is_string()) return nullptr;
        track.language = j["language"].get<std::string>();
    }
    if (j.contains("name")) {
        if (!j["name"].is_string()) return nullptr;
        track.name = j["name"].get<std::string>();
    }
    if (j.contains("shown_track")) {
        const auto& shown = j["shown_track"];
        if (!shown.is_number_integer()) return nullptr;
        auto number = shown.get<std::int64_t>();
        if (number < 1 || number > std::numeric_limits<int>::max()) return nullptr;
        track.shown_track = static_cast<int>(number);
    }
    if (!j.contains("cues") && track.shown_track == 0) return nullptr;
    const auto cues = j.value("cues", json::array());
    if (!cues.is_array()) return nullptr;
    for (const auto& cue : cues) {
        if (!cue.is_object() || !cue.contains("start_ms") || !cue.contains("end_ms") ||
            !cue.contains("text") || !cue["start_ms"].is_number_integer() ||
            !cue["end_ms"].is_number_integer() || !cue["text"].is_string()) {
            return nullptr;
        }
        track.cues.push_back({cue["start_ms"].get<std::int64_t>(), cue["end_ms"].get<std::int64_t>(),
                              cue["text"].get<std::string>()});
    }
    auto checked = seekserve::checked_subtitle_track(std::move(track));
    if (!checked) return nullptr;
    return std::make_shared<const seekserve::SubtitleTrack>(std::move(checked).value());
}

static ss_error_t share_out(const seekserve::Result<seekserve::SeekServeEngine::Share>& result,
                            char** out_json) {
    if (!result) return map_error(result.error());
    json out = {{"share_id", result.value().id}, {"url", result.value().url}};
    *out_json = alloc_string(out.dump());
    return *out_json ? SS_OK : SS_ERR_IO;
}

ss_error_t ss_open_share_with_subtitles(SeekServeEngine* engine, const char* torrent_id,
                                        int32_t file_index, const char* bind_address,
                                        const char* peer_address, const char* subtitles_json,
                                        char** out_json) {
    if (!engine || !torrent_id || !bind_address || !peer_address || !subtitles_json || !out_json) {
        return SS_ERR_INVALID_ARG;
    }
    return guarded("ss_open_share_with_subtitles", [&]() -> ss_error_t {
        auto subtitles = parse_subtitles(subtitles_json);
        if (!subtitles) return SS_ERR_INVALID_ARG;
        return share_out(engine->open_share(torrent_id, file_index, bind_address, peer_address,
                                            std::move(subtitles)), out_json);
    });
}

ss_error_t ss_open_file_share_with_subtitles(SeekServeEngine* engine, const char* file_path,
                                             const char* bind_address, const char* peer_address,
                                             const char* subtitles_json, char** out_json) {
    if (!engine || !file_path || !bind_address || !peer_address || !subtitles_json || !out_json) {
        return SS_ERR_INVALID_ARG;
    }
    return guarded("ss_open_file_share_with_subtitles", [&]() -> ss_error_t {
        auto subtitles = parse_subtitles(subtitles_json);
        if (!subtitles) return SS_ERR_INVALID_ARG;
        return share_out(engine->open_file_share(file_path, bind_address, peer_address,
                                                 std::move(subtitles)), out_json);
    });
}

ss_error_t ss_get_share_subtitles(SeekServeEngine* engine, const char* share_id, char** out_json) {
    if (!engine || !share_id || !out_json) return SS_ERR_INVALID_ARG;
    return guarded("ss_get_share_subtitles", [&]() -> ss_error_t {
        auto result = engine->share_subtitles(share_id);
        if (!result) return map_error(result.error());
        static constexpr const char* kStates[] = {"pending", "ready", "unsupported"};
        json out = {{"state", kStates[static_cast<int>(result.value().state)]},
                    {"reason", result.value().reason}};
        *out_json = alloc_string(out.dump());
        return *out_json ? SS_OK : SS_ERR_IO;
    });
}

ss_error_t ss_get_share_activity(SeekServeEngine* engine, const char* share_id, char** out_json) {
    if (!engine || !share_id || !out_json) return SS_ERR_INVALID_ARG;
    return guarded("ss_get_share_activity", [&]() -> ss_error_t {
        auto result = engine->share_activity(share_id);
        if (!result) return map_error(result.error());
        json out = {{"bytes_sent", result.value().bytes_sent}};
        *out_json = alloc_string(out.dump());
        return *out_json ? SS_OK : SS_ERR_IO;
    });
}

ss_error_t ss_close_share(SeekServeEngine* engine, const char* share_id) {
    if (!engine || !share_id) return SS_ERR_INVALID_ARG;

    return guarded("ss_close_share", [&]() -> ss_error_t {
        auto result = engine->close_share(share_id);
        return result ? SS_OK : map_error(result.error());
    });
}

ss_error_t ss_get_status(SeekServeEngine* engine, const char* torrent_id,
                         char** out_json) {
    if (!engine || !torrent_id || !out_json) return SS_ERR_INVALID_ARG;

    return guarded("ss_get_status", [&]() -> ss_error_t {
        auto status_str = engine->get_status_json(torrent_id);
        *out_json = alloc_string(status_str);
        return *out_json ? SS_OK : SS_ERR_IO;
    });
}

ss_error_t ss_set_event_callback(SeekServeEngine* engine,
                                 ss_event_callback_t callback, void* user_data) {
    if (!engine) return SS_ERR_INVALID_ARG;

    return guarded("ss_set_event_callback", [&]() -> ss_error_t {
        if (!callback) {
            engine->set_event_callback(nullptr);
            return SS_OK;
        }

        // Heap-allocate the event string so it survives until the Dart side
        // processes it (NativeCallable.listener dispatches asynchronously).
        // The callee frees via ss_free_string().
        engine->set_event_callback([callback, user_data](const std::string& event_json) {
            char* buf = alloc_string(event_json);
            if (buf) {
                callback(buf, user_data);
            }
        });

        return SS_OK;
    });
}

ss_error_t ss_start_server(SeekServeEngine* engine, uint16_t port,
                           uint16_t* out_port) {
    if (!engine) return SS_ERR_INVALID_ARG;

    return guarded("ss_start_server", [&]() -> ss_error_t {
        auto result = engine->start_server(port);
        if (!result) return map_error(result.error());

        if (out_port) *out_port = result.value();
        return SS_OK;
    });
}

ss_error_t ss_stop_server(SeekServeEngine* engine) {
    if (!engine) return SS_ERR_INVALID_ARG;

    return guarded("ss_stop_server", [&]() -> ss_error_t {
        engine->stop_server();
        return SS_OK;
    });
}

ss_error_t ss_set_proxy(SeekServeEngine* engine, const char* proxy_json) {
    if (!engine) return SS_ERR_INVALID_ARG;

    const auto proxy = seekserve::proxy_config(proxy_json);
    if (!proxy) return SS_ERR_INVALID_ARG;
    return guarded("ss_set_proxy", [&]() -> ss_error_t {
        engine->set_proxy(*proxy);
        return SS_OK;
    });
}

ss_error_t ss_set_upload_gear(SeekServeEngine* engine, int gear) {
    if (!engine) return SS_ERR_INVALID_ARG;
    const auto chosen = seekserve::upload_gear_from(gear);
    if (!chosen) return SS_ERR_INVALID_ARG;
    return guarded("ss_set_upload_gear", [&]() -> ss_error_t {
        engine->set_upload_gear(*chosen);
        return SS_OK;
    });
}

void ss_free_string(char* str) {
    delete[] str;
}

} // extern "C"
