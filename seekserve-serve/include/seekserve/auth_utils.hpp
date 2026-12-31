#pragma once

#include <boost/beast/http.hpp>
#include <string>
#include <string_view>

namespace beast = boost::beast;
namespace http = beast::http;

namespace seekserve {

/// Constant-time string comparison to prevent timing attacks.
/// Returns true iff a == b, in O(n) time regardless of content.
inline bool constant_time_compare(const std::string& a, const std::string& b) {
    if (a.size() != b.size()) return false;
    volatile int result = 0;
    for (std::size_t i = 0; i < a.size(); ++i) {
        result |= (a[i] ^ b[i]);
    }
    return result == 0;
}

/// `bytes` bytes from the system's secure random source, as lowercase hex.
std::string random_hex(std::size_t bytes);

/// The query parameter that carries the token.
inline constexpr std::string_view kTokenParameter = "token=";

/// Extracts the Bearer token from an HTTP request.
/// Checks Authorization header first, then ?token= query parameter.
/// Returns empty string if no token is found.
inline std::string extract_token(const http::request<http::string_body>& req) {
    // 1. Authorization: Bearer <token>
    auto auth_it = req.find(http::field::authorization);
    if (auth_it != req.end()) {
        auto val = std::string(auth_it->value());
        if (val.size() > 7 && val.substr(0, 7) == "Bearer ") {
            return val.substr(7);
        }
    }

    // 2. ?token=<token> query parameter: by its whole name, so neither the
    // path nor another parameter that ends the same is taken for it.
    const auto target = std::string(req.target());
    for (auto from = target.find('?'); from != std::string::npos;) {
        ++from;
        const auto to = target.find('&', from);
        if (target.compare(from, kTokenParameter.size(), kTokenParameter) == 0) {
            const auto value = from + kTokenParameter.size();
            return target.substr(value, to == std::string::npos ? to : to - value);
        }
        from = to;
    }

    return {};
}

/// An address for the log, without the value of its token. Broader than
/// extract_token: whatever ends with that name is masked too.
inline std::string mask_token(std::string_view url) {
    std::string masked;
    for (;;) {
        const auto pos = url.find(kTokenParameter);
        if (pos == std::string_view::npos) return masked.append(url);
        masked.append(url.substr(0, pos + kTokenParameter.size())).append("***");
        const auto end = url.find('&', pos);
        if (end == std::string_view::npos) return masked;
        url.remove_prefix(end);
    }
}

} // namespace seekserve
