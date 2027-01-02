#pragma once

// What the copies of sources in the tests call (tests/CMakeLists.txt); defined
// with the tests that use them.

#include <libtorrent/error_code.hpp>

// Before a block of `piece` is written. False: it is not, for the error given.
bool seekserve_test_before_write(int piece, libtorrent::storage_error& error);
// Before a file goes from the part file to its own.
void seekserve_test_before_priorities();
// Before the files of a torrent are deleted.
void seekserve_test_before_deletion();
// Before the files of a torrent are let go, which is how libtorrent waits for
// what the disk was doing with them.
void seekserve_test_before_release();
// Before the end of a job is told, on the thread that did it.
void seekserve_test_before_answer(bool held_others_back);

// seekserve-integration-tests: a torrent added is in the session, and the engine
// has not written its row yet.
void seekserve_test_torrent_added();
// A torrent has left the session, whose manager still holds its lock.
void seekserve_test_torrent_removed();
// A file chosen has its stream on the server there is now, and the engine does
// not know it as the reader's yet.
void seekserve_test_stream_given();
// The servers start again: the engine has read which file had a stream, and has
// not given it a new one yet.
void seekserve_test_stream_to_renew();
// A choice of files is about to be given to the catalog.
void seekserve_test_files_to_want();
// A start with priority is over: the engine has read which files are wanted, and
// has not set their priorities again yet.
void seekserve_test_start_to_end();
