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
    unit/test_mp4_chapterless_source.cpp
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
    unit/test_resume_requests.cpp
    unit/test_listener_need.cpp
    unit/test_peer_share.cpp
    unit/test_upload_tap.cpp
    unit/test_range_parser.cpp
    unit/test_request_log.cpp
    unit/test_url_path.cpp
    unit/test_auth_utils.cpp
    unit/test_error_event.cpp
    unit/test_logger.cpp
    unit/test_offline_cache.cpp
    unit/test_resume_data.cpp
    unit/test_libtorrent_part_file.cpp
    unit/test_libtorrent_priorities.cpp
    unit/test_libtorrent_removal.cpp
    unit/test_libtorrent_hashes.cpp
    unit/test_measured_settings.cpp
    unit/test_libtorrent_piece_picker.cpp
    unit/test_engine_config.cpp
    unit/test_files_downloading.cpp
    ${CMAKE_SOURCE_DIR}/seekserve-capi/src/engine_config.cpp
)

target_link_libraries(seekserve-unit-tests
    PRIVATE
        seekserve-core
        seekserve-serve
        GTest::gtest
        GTest::gtest_main
        GTest::gmock
)

# How the C API reads its configuration, which the library does not show.
target_include_directories(seekserve-unit-tests PRIVATE ${CMAKE_SOURCE_DIR}/seekserve-capi/src)

target_compile_definitions(seekserve-unit-tests PRIVATE
    SEEKSERVE_FIXTURE_DIR="${CMAKE_SOURCE_DIR}/fixtures"
)

gtest_discover_tests(seekserve-unit-tests DISCOVERY_TIMEOUT 60)

# A source with a call to the test (integration/held_hooks.hpp) in front of the
# line that starts what it holds: held_<name>, linked before the library, takes
# the place of the library's.
function(seekserve_hooked_source path)
    set(original "${CMAKE_SOURCE_DIR}/${path}")
    get_filename_component(name "${path}" NAME)
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${original}")
    file(READ "${original}" source)
    set(hooks ${ARGN})
    while(hooks)
        list(POP_FRONT hooks line call)
        string(REPLACE "${line}" "${call};\n${line}" hooked "${source}")
        if(hooked STREQUAL source)
            message(FATAL_ERROR "seekserve: ${path} has no \"${line}\" to hold")
        endif()
        set(source "${hooked}")
    endwhile()
    file(CONFIGURE OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/held_${name}"
        CONTENT "#include \"held_hooks.hpp\"\n${source}" @ONLY)
endfunction()

# --- Integration tests ---
seekserve_hooked_source(seekserve-core/src/session_manager.cpp
    "logger::info(\"TorrentSessionManager: added torrent {}\"" "seekserve_test_torrent_added()"
    "logger::info(\"TorrentSessionManager: removed torrent {}\"" "seekserve_test_torrent_removed()")
seekserve_hooked_source(seekserve-serve/src/engine.cpp
    "update_shares(id, reader, state->source, file_info.value().path)" "seekserve_test_stream_given()"
    "if (wanted.reader < 0) continue" "seekserve_test_stream_to_renew()"
    "auto result = choose()" "seekserve_test_files_to_want()"
    "if (wanted.reader < 0 && wanted.background < 0) return" "seekserve_test_start_to_end()")

add_executable(seekserve-integration-tests
    "${CMAKE_CURRENT_BINARY_DIR}/held_session_manager.cpp"
    "${CMAKE_CURRENT_BINARY_DIR}/held_engine.cpp"
    integration/test_session_lifecycle.cpp
    integration/test_http_range_server.cpp
    integration/test_http_range_server_wait.cpp
    integration/test_http_range_server_passenger.cpp
    integration/test_http_range_server_prepare.cpp
    integration/test_http_range_server_limits.cpp
    integration/test_control_api_limits.cpp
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
    integration/test_loopback_socks5.cpp
    integration/test_stuck_blocks.cpp
    integration/test_reannounce.cpp
    integration/test_upload_tap.cpp
)

target_include_directories(seekserve-integration-tests PRIVATE
    integration "${CMAKE_SOURCE_DIR}/seekserve-serve/src"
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

if(SEEKSERVE_SLIM)
    # Some tests watch or refuse SQL statements with what the small SQLite
    # leaves out.
    target_compile_definitions(seekserve-unit-tests PRIVATE SEEKSERVE_SMALL_SQLITE)
    target_compile_definitions(seekserve-integration-tests PRIVATE SEEKSERVE_SMALL_SQLITE)
endif()

gtest_discover_tests(seekserve-integration-tests DISCOVERY_TIMEOUT 60)

# Opt-in storage race tests. Replace the archive's mmap_disk_io object
# in this executable only. No fault injection is linked into the SDK.
if(UNIX AND CMAKE_SIZEOF_VOID_P EQUAL 8)
    set(mapped_source "${CMAKE_SOURCE_DIR}/extern/libtorrent/src/mmap_disk_io.cpp")
    set(delayed_source "${CMAKE_CURRENT_BINARY_DIR}/pending_write_disk.cpp")
    add_custom_command(
        OUTPUT "${delayed_source}"
        COMMAND "${CMAKE_COMMAND}" "-DINPUT=${mapped_source}" "-DOUTPUT=${delayed_source}"
            -P "${CMAKE_CURRENT_SOURCE_DIR}/integration/inject_pending_write.cmake"
        DEPENDS "${mapped_source}" integration/inject_pending_write.cmake
        VERBATIM
    )
    add_executable(seekserve-pending-write-tests EXCLUDE_FROM_ALL
        integration/test_multi_file_torrent.cpp
        "${delayed_source}"
    )
    set_source_files_properties("${delayed_source}" PROPERTIES
        COMPILE_DEFINITIONS "$<TARGET_PROPERTY:torrent-rasterbar,COMPILE_DEFINITIONS>"
    )
    target_include_directories(seekserve-pending-write-tests PRIVATE
        integration "${CMAKE_SOURCE_DIR}/extern/libtorrent/src"
    )
    target_compile_definitions(seekserve-pending-write-tests PRIVATE SEEKSERVE_PENDING_WRITE_TEST)
    target_link_libraries(seekserve-pending-write-tests PRIVATE
        seekserve-core seekserve-serve GTest::gtest_main
    )
endif()

# --- Tests with a disk that takes its time ---
# libtorrent's storage with calls to the test in it. An executable of its own,
# the others keep libtorrent's.
seekserve_hooked_source(extern/libtorrent/src/mmap_storage.cpp
    "#ifdef TORRENT_SIMULATE_SLOW_WRITE"
    "if (!seekserve_test_before_write(static_cast<int>(piece), error)) return -1"
    "// extend our file priorities in case it's truncated" "seekserve_test_before_priorities()")
seekserve_hooked_source(extern/libtorrent/src/mmap_disk_io.cpp
    "m_completed_jobs.append(m_ios, std::move(jobs))" "seekserve_test_before_answer(ret > 0)"
    "j->storage->delete_files(a.flags, j->error)" "seekserve_test_before_deletion()"
    "j->storage->release_files(j->error)" "seekserve_test_before_release()")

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
# Keep SQLite out of the C API test process. The shared SDK already
# contains a private copy and POSIX file locks are process-wide.
add_executable(seekserve-capi-resume-reader unit/capi_resume_reader.cpp)
target_link_libraries(seekserve-capi-resume-reader PRIVATE unofficial::sqlite3::sqlite3 torrent-rasterbar)

add_executable(seekserve-capi-tests
    unit/test_capi.cpp
)

target_link_libraries(seekserve-capi-tests
    PRIVATE
        seekserve-capi
        nlohmann_json::nlohmann_json
        GTest::gtest
        GTest::gtest_main
)

add_dependencies(seekserve-capi-tests seekserve-capi-resume-reader)
target_compile_definitions(seekserve-capi-tests PRIVATE
    SEEKSERVE_RESUME_READER="$<TARGET_FILE:seekserve-capi-resume-reader>"
    SEEKSERVE_FIXTURE_DIR="${CMAKE_SOURCE_DIR}/fixtures"
)

gtest_discover_tests(seekserve-capi-tests DISCOVERY_TIMEOUT 60)
