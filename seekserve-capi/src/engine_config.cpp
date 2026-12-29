#include "engine_config.hpp"

#include <strings.h>

#include <chrono>
#include <cstdint>
#include <exception>
#include <stdexcept>
#include <string>

#include <nlohmann/json.hpp>

#include "seekserve/logger.hpp"

namespace seekserve {

using json = nlohmann::json;

namespace {

// The object `text` holds, or nothing. The parser's own message is not for the
// log: it quotes what it was reading, a token or a folder.
std::optional<json> object_in(const char* text) {
    auto j = json::parse(text, nullptr, /*allow_exceptions=*/false);
    if (!j.is_object()) return std::nullopt;
    return j;
}

// Any key that begins with "proxy", "proxyEnabled" too, without the one that
// says whether it is wanted.
bool proxy_half_said(const json& j) {
    if (j.contains("proxy_enabled")) return false;
    for (const auto& item : j.items()) {
        if (::strncasecmp(item.key().c_str(), "proxy", 5) == 0) return true;
    }
    return false;
}

// What keeps the user private: the way out to the network, with WebRTC that
// goes around the proxy, and who may ask the servers. Throws when one of them
// is not of its type.
void read_privacy_keys(const json& j, SeekServeEngine::Config& config) {
    if (proxy_half_said(j)) throw std::invalid_argument("proxy_enabled is missing");
    if (j.contains("proxy_enabled"))
        config.session.proxy.enabled = j["proxy_enabled"].get<bool>();
    if (j.contains("proxy_hostname"))
        config.session.proxy.hostname = j["proxy_hostname"].get<std::string>();
    if (j.contains("proxy_port"))
        config.session.proxy.port = j["proxy_port"].get<int>();
    if (j.contains("auth_token"))
        config.auth_token = j["auth_token"].get<std::string>();
    if (j.contains("enable_webtorrent"))
        config.session.enable_webtorrent = j["enable_webtorrent"].get<bool>();
}

}  // namespace

std::optional<SeekServeEngine::Config> engine_config(const char* config_json) {
    SeekServeEngine::Config config;

    if (!config_json || config_json[0] == '\0') {
        return config;
    }

    const auto parsed = object_in(config_json);
    if (!parsed) {
        logger::error("C API: no engine, its configuration is not a JSON object");
        return std::nullopt;
    }
    const json& j = *parsed;
    try {
        read_privacy_keys(j, config);
    } catch (const std::exception& e) {
        logger::error("C API: no engine, a key it stays private with is wrong: {}", e.what());
        return std::nullopt;
    }

    try {
        if (j.contains("save_path"))
            config.session.save_path = j["save_path"].get<std::string>();
        if (j.contains("stream_port"))
            config.server.stream_port = j["stream_port"].get<std::uint16_t>();
        if (j.contains("control_port"))
            config.server.control_port = j["control_port"].get<std::uint16_t>();
        if (j.contains("max_storage_bytes"))
            config.cache.max_storage_bytes = j["max_storage_bytes"].get<std::int64_t>();
        if (j.contains("cache_db_path"))
            config.cache.db_path = j["cache_db_path"].get<std::string>();
        if (j.contains("log_level")) {
            auto level = j["log_level"].get<std::string>();
            if (level == "debug") logger::set_level(logger::level::debug);
            else if (level == "warn") logger::set_level(logger::level::warn);
            else if (level == "error") logger::set_level(logger::level::error);
            else logger::set_level(logger::level::info);
        }
        if (j.contains("extra_trackers")) {
            config.session.extra_trackers.clear();
            for (const auto& t : j["extra_trackers"]) {
                config.session.extra_trackers.push_back(t.get<std::string>());
            }
        }
        if (j.contains("max_concurrent_torrents"))
            config.session.max_active_downloads = j["max_concurrent_torrents"].get<int>();
        if (j.contains("ca_cert_file"))
            config.session.ca_cert_file = j["ca_cert_file"].get<std::string>();
        // A value of the wrong type stops the reading there: what comes later
        // must not cost the settings above.
        if (j.contains("resume_data"))
            config.session.resume_data = j["resume_data"].get<bool>();
        if (j.contains("resume_save_interval"))
            config.session.resume_save_interval =
                std::chrono::seconds(j["resume_save_interval"].get<int>());
        // After the resume keys too, for the same reason (app BUG-198).
        if (j.contains("close_redundant_connections"))
            config.session.close_redundant_connections =
                j["close_redundant_connections"].get<bool>();
        if (j.contains("min_reconnect_time"))
            config.session.min_reconnect_time =
                std::chrono::seconds(j["min_reconnect_time"].get<int>());
        if (j.contains("tracker_answer_timeout"))
            config.session.tracker_answer_timeout =
                std::chrono::seconds(j["tracker_answer_timeout"].get<int>());
        if (j.contains("peer_share_interval"))
            config.session.peer_share_interval =
                std::chrono::seconds(j["peer_share_interval"].get<int>());
        if (j.contains("share_when_finished"))
            config.session.share_when_finished = j["share_when_finished"].get<bool>();
        if (j.contains("tap_reopen_grace_ticks"))
            config.session.tap_reopen_grace_ticks = j["tap_reopen_grace_ticks"].get<int>();
        if (j.contains("reduced_upload_slots"))
            config.session.reduced_upload_slots = j["reduced_upload_slots"].get<int>();
        // After every other key too (app BUG-88, WORK-37).
        if (j.contains("read_timeout"))
            config.server.read_timeout = std::chrono::seconds(j["read_timeout"].get<int>());
        if (j.contains("connection_timeout"))
            config.server.connection_timeout =
                std::chrono::seconds(j["connection_timeout"].get<int>());
        if (j.contains("stale_reader_timeout"))
            config.server.stale_reader_timeout =
                std::chrono::seconds(j["stale_reader_timeout"].get<int>());
        // After every other key too (app BUG-228, DEC-656).
        if (j.contains("startup_focus_bytes"))
            config.scheduler.startup_focus_bytes =
                j["startup_focus_bytes"].get<std::int64_t>();
        if (j.contains("startup_focus_timeout"))
            config.scheduler.startup_focus_timeout =
                std::chrono::seconds(j["startup_focus_timeout"].get<int>());
        // After every other key too (app BUG-246, DEC-669).
        if (j.contains("wait_focus_after"))
            config.scheduler.wait_focus_after =
                std::chrono::seconds(j["wait_focus_after"].get<int>());
        // After every other key too (app BUG-236, DEC-657).
        if (j.contains("piece_cache_bytes"))
            config.server.piece_cache_bytes = j["piece_cache_bytes"].get<std::int64_t>();
        // After every other key too (app BUG-831, DEC-1080).
        if (j.contains("listener_need_pieces"))
            config.scheduler.listener_need_pieces = j["listener_need_pieces"].get<int>();
        if (j.contains("listener_need_deadline_ms"))
            config.scheduler.listener_need_deadline =
                std::chrono::milliseconds(j["listener_need_deadline_ms"].get<int>());
        // After every other key too (app BUG-895).
        if (j.contains("listener_lead_ms"))
            config.scheduler.listener_lead =
                std::chrono::milliseconds(j["listener_lead_ms"].get<int>());
        // After every other key too (app BUG-897).
        if (j.contains("urgent_horizon_ms"))
            config.scheduler.urgent_horizon =
                std::chrono::milliseconds(j["urgent_horizon_ms"].get<int>());
        if (j.contains("urgent_floor_bytes"))
            config.scheduler.urgent_floor_bytes = j["urgent_floor_bytes"].get<std::int64_t>();
        // After every other key too (app #594).
        if (j.contains("delete_wait_timeout_ms"))
            config.session.delete_wait_timeout =
                std::chrono::milliseconds(j["delete_wait_timeout_ms"].get<int>());
        // After every other key too (app #630).
        if (j.contains("request_log_per_minute"))
            config.server.request_log_per_minute = j["request_log_per_minute"].get<int>();
        // The last: a wrong value costs no other key.
        if (j.contains("log_to_system") && j["log_to_system"].get<bool>()) {
            // Only when the app asks, in its debug builds: a release keeps the
            // system log free of what the user does (app BUG-266, WORK-16).
            logger::warnings_to_system_log();
        }
    } catch (const std::exception& e) {
        logger::warn("C API: failed to parse config JSON: {}", e.what());
    }

    return config;
}

std::optional<ProxyConfig> proxy_config(const char* proxy_json) {
    const auto j = object_in(proxy_json ? proxy_json : "");
    if (!j || !j->contains("enabled")) {
        logger::warn("C API: proxy unchanged, \"enabled\" is not said");
        return std::nullopt;
    }
    ProxyConfig proxy;
    try {
        proxy.enabled = (*j)["enabled"].get<bool>();
        if (j->contains("hostname")) proxy.hostname = (*j)["hostname"].get<std::string>();
        if (j->contains("port")) proxy.port = (*j)["port"].get<int>();
    } catch (const std::exception& e) {
        logger::warn("C API: proxy unchanged: {}", e.what());
        return std::nullopt;
    }
    return proxy;
}

}  // namespace seekserve
