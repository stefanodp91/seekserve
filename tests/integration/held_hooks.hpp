#pragma once

// What the copies of libtorrent's files in seekserve-disk-tests call
// (tests/CMakeLists.txt); defined with the tests.

// Before a block of `piece` is written.
void seekserve_test_before_write(int piece);
// Before a file goes from the part file to its own.
void seekserve_test_before_priorities();
// Before the end of a job that held others back is told.
void seekserve_test_before_answer();
