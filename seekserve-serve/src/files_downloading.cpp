#include "files_downloading.hpp"

#include <cstdint>

#include <libtorrent/download_priority.hpp>
#include <libtorrent/error_code.hpp>

namespace seekserve {

std::vector<FileIndex> files_downloading(const lt::torrent_handle& handle,
                                         const std::vector<FileInfo>& files) {
    std::vector<lt::download_priority_t> priorities;
    std::vector<std::int64_t> there;
    try {
        priorities = handle.get_file_priorities();
        there = handle.file_progress(lt::torrent_handle::piece_granularity);
    } catch (const lt::system_error&) {
        return {};
    }
    std::vector<FileIndex> found;
    for (const auto& file : files) {
        const auto i = static_cast<std::size_t>(file.index);
        if (i < priorities.size() && i < there.size() &&
            priorities[i] != lt::dont_download && there[i] < file.size) {
            found.push_back(file.index);
        }
    }
    return found;
}

}  // namespace seekserve
