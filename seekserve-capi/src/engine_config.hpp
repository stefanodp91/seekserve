#pragma once

#include <optional>

#include "seekserve/engine.hpp"

namespace seekserve {

// What ss_engine_create makes of its config_json; the defaults for a null or
// an empty one. Nothing when the text is not a JSON object, or its proxy or
// token keys are not of their type: an engine made all the same would go to
// the network without the proxy it was asked for. Any other wrong key costs
// itself and those read after it.
std::optional<SeekServeEngine::Config> engine_config(const char* config_json);

}  // namespace seekserve
