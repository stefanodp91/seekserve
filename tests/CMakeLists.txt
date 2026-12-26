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
# libtorrent's own files, with a call to the test (integration/held_write.hpp)
# in front of the line that starts what it holds: linked before the library,
# they take the place of the library's. An executable of its own, the others
# keep libtorrent's.
function(seekserve_hooked_source name)
    set(original "${CMAKE_SOURCE_DIR}/extern/libtorrent/src/${name}")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${original}")
    file(READ "${original}" source)
    set(hooks ${ARGN})
    while(hooks)
        list(POP_FRONT hooks line call)
        string(REPLACE "${line}" "${call};\n${line}" hooked "${source}")
        if(hooked STREQUAL source)
            message(FATAL_ERROR "seekserve: libtorrent's ${name} has no \"${line}\" to hold")
        endif()
        set(source "${hooked}")
    endwhile()
    file(CONFIGURE OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/held_${name}"
        CONTENT "#include \"held_hooks.hpp\"\n${source}" @ONLY)
endfunction()

seekserve_hooked_source(mmap_storage.cpp
    "#ifdef TORRENT_SIMULATE_SLOW_WRITE" "seekserve_test_before_write(static_cast<int>(piece))"
    "// extend our file priorities in case it's truncated" "seekserve_test_before_priorities()")
seekserve_hooked_source(mmap_disk_io.cpp
    "m_completed_jobs.append(m_ios, std::move(jobs))" "if (ret) seekserve_test_before_answer()")

add_executable(seekserve-disk-tests
    integration/test_written_pieces.cpp
    "${CMAKE_CURRENT_BINARY_DIR}/held_mmap_storage.cpp"
    "${CMAKE_CURRENT_BINARY_DIR}/held_mmap_disk_io.cpp"
)

target_include_directories(seekserve-disk-tests PRIVATE
    integration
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
