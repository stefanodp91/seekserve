#include <gtest/gtest.h>

#include <string>

#include <nlohmann/json.hpp>

#include "../../seekserve-serve/src/error_event.hpp"

using namespace seekserve;

// The message comes from outside the engine: whatever is in it, a host must be
// able to parse the event.
TEST(ErrorEvent, AnyMessageIsValidJson) {
    for (const std::string message :
         {"no metadata", R"(cannot open "a file")", R"(C:\folder\new)", "two\nlines\tand a tab", ""}) {
        const auto data = nlohmann::json::parse(error_event_data(message), nullptr, false);
        ASSERT_FALSE(data.is_discarded()) << message;
        EXPECT_EQ(data, (nlohmann::json{{"message", message}}));
    }
}

TEST(ErrorEvent, AMessageThatIsNotUtf8IsToldAllTheSame) {
    std::string data;
    ASSERT_NO_THROW(data = error_event_data("caf\xe9"));
    EXPECT_EQ(nlohmann::json::parse(data, nullptr, false),
              (nlohmann::json{{"message", "caf\xef\xbf\xbd"}}));
}
