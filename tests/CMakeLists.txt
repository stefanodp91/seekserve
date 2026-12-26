find_package(GTest CONFIG REQUIRED)

include(GoogleTest)

# --- Unit tests ---
add_executable(seekserve-unit-tests
    unit/test_alert_dispatcher.cpp
    unit/test_byte_range_mapper.cpp
    unit/test_piece_availability.cpp
    unit/test_metadata_catalog.cpp
    unit/test_byte_source.cpp
    unit/test_file_source.cpp
    unit/test_mkv_subtitle_layout.cpp
    unit/test_mkv_subtitle_source.cpp
    unit/test_mp4_structure.cpp
    unit/test_mp4_mkv_file.cpp
    unit/test_streaming_scheduler.cpp
    unit/test_startup_focus.cpp
    unit/test_ends_ahead.cpp
    unit/test_piece_cache.cpp
    unit/test_written_pieces.cpp
    unit/test_piece_reader.cpp
    unit/test_wait_piece.cpp
    unit/test_tracker_list.cpp
    unit/test_tracker_turn.cpp
    unit/test_wait_focus.cpp
    unit/test_listener_need.cpp
    unit/test_peer_share.cpp
    unit/test_upload_tap.cpp
    unit/test_range_parser.cpp
    unit/test_offline_cache.cpp
    unit/test_resume_data.cpp
    unit/test_libtorrent_part_file.cpp
    unit/test_libtorrent_hashes.cpp
    unit/test_measured_settings.cpp
    unit/test_libtorrent_piece_picker.cpp
)

target_link_libraries(seekserve-unit-tests
    PRIVATE
        seekserve-core
        seekserve-serve
        GTest::gtest
        GTest::gtest_main
        GTest::gmock
)

target_compile_definitions(seekserve-unit-tests PRIVATE
    SEEKSERVE_FIXTURE_DIR="${CMAKE_SOURCE_DIR}/fixtures"
)

gtest_discover_tests(seekserve-unit-tests)

# --- Integration tests ---
add_executable(seekserve-integration-tests
    integration/test_session_lifecycle.cpp
    integration/test_http_range_server.cpp
    integration/test_http_range_server_wait.cpp
    integration/test_http_range_server_passenger.cpp
    integration/test_http_range_server_prepare.cpp
    integration/test_http_range_server_limits.cpp
    integration/test_engine_streaming.cpp
    integration/test_engine_tick.cpp
    integration/test_end_to_end_stream.cpp
    integration/test_stress.cpp
    integration/test_tracker_cas.cpp
    integration/test_hybrid_torrent.cpp
    integration/test_engine_resume_data.cpp
    integration/test_private_magnet.cpp
    integration/test_multi_file_torrent.cpp
    integration/test_passenger_leads.cpp
    integration/test_stuck_blocks.cpp
    integration/test_reannounce.cpp
    integration/test_upload_tap.cpp
)

target_link_libraries(seekserve-integration-tests
    PRIVATE
        seekserve-core
        seekserve-serve
        unofficial::sqlite3::sqlite3
        GTest::gtest
        GTest::gtest_main
        GTest::gmock
)

target_compile_definitions(seekserve-integration-tests PRIVATE
    SEEKSERVE_FIXTURE_DIR="${CMAKE_SOURCE_DIR}/fixtures"
)

gtest_discover_tests(seekserve-integration-tests)

# --- Tests with a disk that takes its time ---
# libtorrent's own mmap_storage.cpp, with a call to the test where libtorrent
# can simulate a slow write: linked before the library, it takes the place of
# the library's. An executable of its own, the others keep libtorrent's.
set(SEEKSERVE_MMAP_STORAGE "${CMAKE_SOURCE_DIR}/extern/libtorrent/src/mmap_storage.cpp")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${SEEKSERVE_MMAP_STORAGE}")
file(READ "${SEEKSERVE_MMAP_STORAGE}" storage_source)
string(REPLACE "#ifdef TORRENT_SIMULATE_SLOW_WRITE" "seekserve_test_before_write(static_cast<int>(piece));
#ifdef TORRENT_SIMULATE_SLOW_WRITE" held_source "${storage_source}")
if(held_source STREQUAL storage_source)
    message(FATAL_ERROR "seekserve: libtorrent's mmap_storage.cpp has no slow write to hold")
endif()
file(CONFIGURE OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/held_mmap_storage.cpp"
    CONTENT "void seekserve_test_before_write(int piece);\n${held_source}" @ONLY)

add_executable(seekserve-disk-tests
    integration/test_written_pieces.cpp
    "${CMAKE_CURRENT_BINARY_DIR}/held_mmap_storage.cpp"
)

target_include_directories(seekserve-disk-tests PRIVATE
    $<TARGET_PROPERTY:torrent-rasterbar,INCLUDE_DIRECTORIES>
)
target_compile_definitions(seekserve-disk-tests PRIVATE
    $<TARGET_PROPERTY:torrent-rasterbar,COMPILE_DEFINITIONS>
)
target_link_libraries(seekserve-disk-tests
    PRIVATE
        seekserve-core
        seekserve-serve
        nlohmann_json::nlohmann_json
        GTest::gtest
        GTest::gtest_main
)

gtest_discover_tests(seekserve-disk-tests)

# --- C API tests ---
add_executable(seekserve-capi-tests
    unit/test_capi.cpp
)

target_link_libraries(seekserve-capi-tests
    PRIVATE
        seekserve-capi
        nlohmann_json::nlohmann_json
        unofficial::sqlite3::sqlite3
        GTest::gtest
        GTest::gtest_main
)

target_compile_definitions(seekserve-capi-tests PRIVATE
    SEEKSERVE_FIXTURE_DIR="${CMAKE_SOURCE_DIR}/fixtures"
)

gtest_discover_tests(seekserve-capi-tests)
