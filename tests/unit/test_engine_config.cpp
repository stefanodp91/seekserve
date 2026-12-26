// What the C API makes of its configuration. Read alone, without an engine:
// one made without its proxy would reach the network (app DEC-03).

#include <gtest/gtest.h>

#include <chrono>
#include <string>

#include "engine_config.hpp"

namespace seekserve {
namespace {

using namespace std::chrono_literals;

const std::string kProxy =
    R"("proxy_enabled":true,"proxy_hostname":"127.0.0.1","proxy_port":9)";

TEST(EngineConfig, NothingSaidIsTheDefaults) {
    for (const char* none : {static_cast<const char*>(nullptr), "", "{}"}) {
        const auto config = engine_config(none);
        ASSERT_TRUE(config);
        EXPECT_FALSE(config->session.proxy.enabled);
    }
}

// Wherever it is in the text, and whatever is wrong with the others.
TEST(EngineConfig, AWrongKeyDoesNotCostTheProxyNorTheToken) {
    for (const char* wrong : {R"("save_path":1)", R"("stream_port":"0")", R"("log_level":1)",
                              R"("extra_trackers":[1])", R"("ca_cert_file":false)",
                              R"("resume_data":"yes")"}) {
        const auto config = engine_config(
            ("{" + std::string(wrong) + R"(,"auth_token":"tok",)" + kProxy + "}").c_str());
        ASSERT_TRUE(config) << wrong;
        EXPECT_TRUE(config->session.proxy.enabled) << wrong;
        EXPECT_EQ(config->session.proxy.hostname, "127.0.0.1") << wrong;
        EXPECT_EQ(config->session.proxy.port, 9) << wrong;
        EXPECT_EQ(config->auth_token, "tok") << wrong;
    }
}

// Whether a proxy or a token was asked is not known: no engine.
TEST(EngineConfig, WithoutAReadableProxyOrTokenThereIsNoEngine) {
    for (const char* unreadable :
         {"{not valid json", R"({"proxy_enabled":true)", "[]", "null", R"("proxy")",
          R"({"proxy_enabled":"true"})", R"({"proxy_enabled":1})",
          R"({"proxy_enabled":true,"proxy_hostname":7})",
          R"({"proxy_enabled":true,"proxy_port":"9"})", R"({"auth_token":5})"}) {
        EXPECT_FALSE(engine_config(unreadable)) << unreadable;
    }
}

TEST(EngineConfig, TheOtherKeysAreRead) {
    const auto config = engine_config(
        R"({"save_path":"/films","resume_data":true,"read_timeout":7,"max_storage_bytes":5})");
    ASSERT_TRUE(config);
    EXPECT_EQ(config->session.save_path, "/films");
    EXPECT_TRUE(config->session.resume_data);
    EXPECT_EQ(config->server.read_timeout, 7s);
    EXPECT_EQ(config->cache.max_storage_bytes, 5);
}

}  // namespace
}  // namespace seekserve
