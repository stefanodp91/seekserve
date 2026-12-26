#pragma once

#include <vector>

#include <libtorrent/torrent_handle.hpp>

#include "seekserve/types.hpp"

namespace seekserve {

// The files of a torrent that libtorrent still downloads: wanted, and not
// whole. None when the torrent is gone, which can happen at any moment.
std::vector<FileIndex> files_downloading(const lt::torrent_handle& handle,
                                         const std::vector<FileInfo>& files);

}  // namespace seekserve
