#pragma once

#include <string>

#include <nlohmann/json.hpp>

namespace seekserve {

// The data of the event "error", as JSON.
inline std::string error_event_data(const std::string& message) {
    // Not always UTF-8, which dump() throws on.
    return nlohmann::json{{"message", message}}.dump(
        -1, ' ', false, nlohmann::json::error_handler_t::replace);
}

}  // namespace seekserve
