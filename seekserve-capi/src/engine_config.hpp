#pragma once

#include <optional>

#include "seekserve/engine.hpp"

namespace seekserve {

// What ss_engine_create makes of its config_json; the defaults for a null or
// an empty one. Nothing when the text is not a JSON object, when a proxy,
// token or WebTorrent key is not of its type, or when a key begins with "proxy"
// but there is no "proxy_enabled": an engine made all the same would go to the network
// without the proxy it was asked for. Any other wrong key costs itself and
// those read after it.
std::optional<SeekServeEngine::Config> engine_config(const char* config_json);

// What ss_set_proxy makes of its proxy_json. Nothing unless it is an object
// that says "enabled": anything vaguer would switch the proxy off.
std::optional<ProxyConfig> proxy_config(const char* proxy_json);

}  // namespace seekserve
