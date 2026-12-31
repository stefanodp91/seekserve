#include <gtest/gtest.h>

#include <string>

#include "seekserve/auth_utils.hpp"

using namespace seekserve;

namespace {

std::string token_of(const std::string& target) {
    return extract_token(http::request<http::string_body>{http::verb::get, target, 11});
}

}  // namespace

TEST(AuthUtils, TheTokenIsTheParameterWithThatName) {
    EXPECT_EQ(token_of("/stream/abc/0?token=right"), "right");
    EXPECT_EQ(token_of("/stream/abc/0?token=right&role=listener"), "right");
    EXPECT_EQ(token_of("/stream/abc/0?role=listener&token=right"), "right");
    EXPECT_EQ(token_of("/stream/abc/0?token="), "");
    EXPECT_EQ(token_of("/stream/abc/0?role=listener"), "");
    EXPECT_EQ(token_of("/stream/abc/0"), "");
}

TEST(AuthUtils, AnotherParameterThatEndsTheSameIsNotTheToken) {
    EXPECT_EQ(token_of("/stream/abc/0?mytoken=other&token=right"), "right");
    EXPECT_EQ(token_of("/stream/abc/0?mytoken=other"), "");
}

TEST(AuthUtils, ThePathDoesNotHoldTheToken) {
    EXPECT_EQ(token_of("/token=other/0?token=right"), "right");
    EXPECT_EQ(token_of("/token=other/0"), "");
}

TEST(AuthUtils, TheHeaderComesFirst) {
    http::request<http::string_body> req{http::verb::get, "/stream/abc/0?token=query", 11};
    req.set(http::field::authorization, "Bearer header");
    EXPECT_EQ(extract_token(req), "header");
}

TEST(AuthUtils, NoTokenIsLeftInAnAddressForTheLog) {
    EXPECT_EQ(mask_token("/api/cache"), "/api/cache");
    EXPECT_EQ(mask_token("/stream/abc/0?token=secret"), "/stream/abc/0?token=***");
    EXPECT_EQ(mask_token("/stream/abc/0?token=secret&role=listener"),
              "/stream/abc/0?token=***&role=listener");
    EXPECT_EQ(mask_token("/stream/abc/0?mytoken=other&token=secret"),
              "/stream/abc/0?mytoken=***&token=***");
}
