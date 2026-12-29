#pragma once

// A bare HTTP client of the stream server on loopback, for the integration
// tests: one GET with a Range on a connection of its own. And a POST to the
// control API.

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <cstdint>
#include <cstdlib>
#include <string>

namespace seekserve::test {

// A connection to a port of 127.0.0.1 that has sent `request`, for the caller
// to close; -1 when refused.
inline int http_send(int port, const std::string& request) {
    int fd = ::socket(AF_INET, SOCK_STREAM, 0);
    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(static_cast<std::uint16_t>(port));
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (::connect(fd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
        ::close(fd);
        return -1;
    }
    ::send(fd, request.data(), request.size(), 0);
    return fd;
}

// The same with a GET with a Range on a stream URL (http://127.0.0.1:PORT/...).
inline int http_ask(const std::string& url, const std::string& range) {
    auto rest = url.substr(std::string("http://127.0.0.1:").size());
    auto slash = rest.find('/');
    return http_send(std::stoi(rest.substr(0, slash)),
                     "GET " + rest.substr(slash) + " HTTP/1.1\r\nHost: 127.0.0.1\r\nRange: " + range +
                         "\r\nConnection: close\r\n\r\n");
}

// The whole answer on a connection, which it closes: status line and headers
// first.
inline std::string http_answer(int fd) {
    if (fd < 0) return "";
    std::string out;
    char buf[65536];
    ssize_t n;
    while ((n = ::recv(fd, buf, sizeof(buf), 0)) > 0) out.append(buf, static_cast<std::size_t>(n));
    ::close(fd);
    return out;
}

inline std::string http_get(const std::string& url, const std::string& range) {
    return http_answer(http_ask(url, range));
}

inline std::string http_get_body(const std::string& url, const std::string& range) {
    auto out = http_get(url, range);
    auto body = out.find("\r\n\r\n");
    return body == std::string::npos ? "" : out.substr(body + 4);
}

// The status code of an answer ("HTTP/1.1 206 ..."), or 0.
inline int status_of(const std::string& answer) {
    return answer.size() >= 12 ? std::atoi(answer.c_str() + 9) : 0;
}

inline int http_status(const std::string& url, const std::string& range) {
    return status_of(http_get(url, range));
}

// The status code of a POST to the control API.
inline int http_post_status(int port, const std::string& path, const std::string& token,
                            const std::string& body) {
    return status_of(http_answer(
        http_send(port, "POST " + path + " HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer " +
                            token + "\r\nContent-Length: " + std::to_string(body.size()) +
                            "\r\nConnection: close\r\n\r\n" + body)));
}

}  // namespace seekserve::test
