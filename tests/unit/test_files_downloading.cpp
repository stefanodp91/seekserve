#include <gtest/gtest.h>

#include "../../seekserve-serve/src/files_downloading.hpp"

using namespace seekserve;

// A torrent can go between the list of them and the question: the file of
// another one that just ended must still be told (app #598).
TEST(FilesDownloading, ATorrentThatWentHasNone) {
    FileInfo file;
    file.index = 0;
    file.size = 100;
    std::vector<FileIndex> found{7};
    EXPECT_NO_THROW(found = files_downloading(lt::torrent_handle{}, {file}));
    EXPECT_TRUE(found.empty());
}
