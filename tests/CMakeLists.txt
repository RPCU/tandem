<<<<<<< HEAD
add_executable(tandem-tests main.cpp protocol_test.cpp compat_test.cpp report_test.cpp endpoint_test.cpp interpolation_test.cpp movement_test.cpp play_test.cpp pose_test.cpp vehicle_test.cpp vehicle_drive_test.cpp radio_test.cpp moves_test.cpp beside_test.cpp ramming_test.cpp puppet_rules_test.cpp saving_test.cpp story_test.cpp hosts_test.cpp campaigns_test.cpp listen_test.cpp recorder_test.cpp run_frames_test.cpp timebubble_test.cpp relay_test.cpp shaping_test.cpp regroup_test.cpp combat_test.cpp consistency_test.cpp vanish_test.cpp elsewhere_test.cpp instance_test.cpp carryover_test.cpp scene_test.cpp devices_test.cpp breach_test.cpp regions_test.cpp regions_endpoint_test.cpp traffic_test.cpp traffic_regions_test.cpp traffic_rules_test.cpp police_test.cpp presence_test.cpp settings_test.cpp activity_test.cpp races_test.cpp progress_test.cpp scaling_test.cpp trade_test.cpp trade_keeper_test.cpp comms_test.cpp comms_hacks_test.cpp vehicle_combat_test.cpp restrictions_test.cpp referee_test.cpp sim_test.cpp block_test.cpp netcode_test.cpp quality_test.cpp budget_test.cpp reliability_test.cpp names_test.cpp records_test.cpp vendors_test.cpp mods_test.cpp interact_test.cpp ledger_test.cpp owncontent_test.cpp prefabs_test.cpp openworld_test.cpp hostworld_test.cpp summons_test.cpp vrecord_test.cpp vrecord_writer_test.cpp vrecord_fuzz_test.cpp moments_test.cpp exceptions_test.cpp virtual_clock_test.cpp degraded_test.cpp observer_test.cpp props_test.cpp poses_test.cpp remote_views_test.cpp bosses_test.cpp npcs_test.cpp revive_test.cpp takedowns_test.cpp story_rules_test.cpp posture_test.cpp coop_menu_test.cpp trade_rules_test.cpp session_rules_test.cpp wording_test.cpp comms_rules_test.cpp degraded_rules_test.cpp notices_test.cpp trace_test.cpp riders_thunk_test.cpp lobby_test.cpp log_budget_test.cpp optics_test.cpp weather_test.cpp codescan_test.cpp natives_contract_test.cpp lipsync_test.cpp host_clock_test.cpp landing_test.cpp jump_test.cpp pillion_test.cpp blades_test.cpp sleeves_test.cpp look_variants_test.cpp)
=======
add_executable(tandem-tests main.cpp protocol_test.cpp compat_test.cpp report_test.cpp endpoint_test.cpp interpolation_test.cpp movement_test.cpp play_test.cpp pose_test.cpp vehicle_test.cpp vehicle_drive_test.cpp radio_test.cpp moves_test.cpp ramming_test.cpp puppet_rules_test.cpp saving_test.cpp story_test.cpp hosts_test.cpp campaigns_test.cpp listen_test.cpp recorder_test.cpp run_frames_test.cpp timebubble_test.cpp relay_test.cpp shaping_test.cpp regroup_test.cpp combat_test.cpp consistency_test.cpp vanish_test.cpp elsewhere_test.cpp instance_test.cpp carryover_test.cpp scene_test.cpp devices_test.cpp breach_test.cpp regions_test.cpp regions_endpoint_test.cpp traffic_test.cpp traffic_regions_test.cpp traffic_rules_test.cpp police_test.cpp presence_test.cpp settings_test.cpp activity_test.cpp races_test.cpp progress_test.cpp scaling_test.cpp trade_test.cpp trade_keeper_test.cpp comms_test.cpp comms_hacks_test.cpp vehicle_combat_test.cpp restrictions_test.cpp referee_test.cpp sim_test.cpp block_test.cpp netcode_test.cpp quality_test.cpp budget_test.cpp reliability_test.cpp names_test.cpp records_test.cpp vendors_test.cpp mods_test.cpp interact_test.cpp ledger_test.cpp owncontent_test.cpp prefabs_test.cpp openworld_test.cpp hostworld_test.cpp summons_test.cpp vrecord_test.cpp vrecord_writer_test.cpp vrecord_fuzz_test.cpp moments_test.cpp exceptions_test.cpp virtual_clock_test.cpp degraded_test.cpp observer_test.cpp props_test.cpp poses_test.cpp remote_views_test.cpp bosses_test.cpp npcs_test.cpp revive_test.cpp takedowns_test.cpp story_rules_test.cpp posture_test.cpp coop_menu_test.cpp trade_rules_test.cpp session_rules_test.cpp wording_test.cpp comms_rules_test.cpp degraded_rules_test.cpp notices_test.cpp trace_test.cpp riders_thunk_test.cpp lobby_test.cpp log_budget_test.cpp optics_test.cpp weather_test.cpp codescan_test.cpp natives_contract_test.cpp lipsync_test.cpp host_clock_test.cpp landing_test.cpp jump_test.cpp pillion_test.cpp blades_test.cpp sleeves_test.cpp look_variants_test.cpp guarded_test.cpp armpaint_test.cpp loose_parts_test.cpp)
>>>>>>> rpcu/try-mon-9
target_link_libraries(tandem-tests PRIVATE tandem_core tandem_sim)
target_include_directories(tandem-tests SYSTEM PRIVATE "${CMAKE_SOURCE_DIR}/vendor/doctest")
target_compile_definitions(tandem-tests PRIVATE TANDEM_TEST_DATA="${CMAKE_CURRENT_SOURCE_DIR}/data"
                                                TANDEM_SOURCE_DIR="${CMAKE_SOURCE_DIR}")
# Core's own headers too, for what tests check below the public API (sha256.hpp).
target_include_directories(tandem-tests PRIVATE "${CMAKE_SOURCE_DIR}/core/src")
tandem_simulated_time(tandem-tests)
add_test(NAME tandem-tests COMMAND tandem-tests)
add_test(NAME peer-flags COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/peer_flags.sh" $<TARGET_FILE:tandem-peer>)
add_test(NAME peer-replay COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/peer_replay.sh" $<TARGET_FILE:tandem-peer>)
add_test(NAME peer-play COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/peer_play.sh" $<TARGET_FILE:tandem-peer>)
add_test(NAME peer-devices COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/peer_devices.sh" $<TARGET_FILE:tandem-peer>)
add_test(NAME peer-breach COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/peer_breach.sh" $<TARGET_FILE:tandem-peer>)
add_test(NAME peer-interact COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/peer_interact.sh" $<TARGET_FILE:tandem-peer>)
add_test(NAME peer-regions COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/peer_regions.sh" $<TARGET_FILE:tandem-peer>)
add_test(NAME peer-street COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/peer_street.sh" $<TARGET_FILE:tandem-peer>)
add_test(NAME peer-wheels COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/peer_wheels.sh" $<TARGET_FILE:tandem-peer>)

# Sessions through a real relay process (built from relay/ with Go).
find_program(GO_EXECUTABLE go)
if(GO_EXECUTABLE)
  add_test(NAME relay-loopback
           COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/relay_loopback.sh" "${GO_EXECUTABLE}"
                   "${CMAKE_SOURCE_DIR}/relay" $<TARGET_FILE:tandem-tests> $<TARGET_FILE:tandem-peer>)
else()
  message(WARNING "go not found: the relay-loopback test is left out")
endif()
