# Platform-independent: the protocol and the session over ENet. Built into the
# game plugin (Windows) and into the mock player and the tests (Linux), so both
# sides always speak the same protocol.
add_library(tandem_core STATIC
  src/protocol.cpp
  src/message.cpp
  src/message_move.cpp
  src/message_make.cpp
  src/session.cpp
  src/relay.cpp
  src/lookup.cpp
  src/sha256.cpp
  src/consistency.cpp
  src/endpoint.cpp
  src/session_event.cpp
  src/session_event_make.cpp
  src/endpoint_regions.cpp
  src/story.cpp
  src/openworld.cpp
  src/conversations.cpp
  src/hostworld.cpp
  src/loot.cpp
  src/summons.cpp
  src/company.cpp
  src/guest_call.cpp
  src/locks.cpp
  src/landing.cpp
  src/vrecord.cpp
  src/vrecord_writer.cpp
  src/prefabs.cpp
  src/moments.cpp
  src/exceptions.cpp
  src/poses.cpp
  src/remote_views.cpp
  src/gaze.cpp
  src/optics.cpp
  src/carryover.cpp
  src/owncontent.cpp
  src/scene.cpp
  src/listen.cpp
  src/lipsync.cpp
  src/rigpose.cpp
  src/blades.cpp
  src/sleeves.cpp
  src/blocks.cpp
  src/armpaint.cpp
  src/combat.cpp
  src/interpolation.cpp
  src/movement.cpp
  src/play.cpp
  src/jump.cpp
  src/run_frames.cpp
  src/recorder.cpp
  src/trace.cpp
  src/pose.cpp
  src/radio.cpp
  src/vehicle.cpp
  src/moves.cpp
  src/beside.cpp
  src/ramming.cpp
  src/pillion.cpp
  src/puppet_rules.cpp
  src/loose_parts.cpp
  src/look_variants.cpp
  src/hosts.cpp
  src/campaigns.cpp
  src/bosses.cpp
  src/npcs.cpp
  src/revive.cpp
  src/takedowns.cpp
  src/coop_menu.cpp
  src/lobby.cpp
  src/log_budget.cpp
  src/session_rules.cpp
  src/silent.cpp
  src/wording.cpp
  src/timebubble.cpp
  src/shaping.cpp
  src/traffic.cpp
  src/netcode.cpp
  src/net_traffic.cpp
  src/interact.cpp
  src/lagcomp.cpp
  src/elsewhere.cpp
  src/compat.cpp
  src/codescan.cpp
  src/degraded.cpp
  src/degraded_rules.cpp
  src/natives_contract.cpp
  src/notices.cpp
  src/mods.cpp
  src/report.cpp
  src/instance.cpp
  src/traffic.cpp
  src/vehicle_combat.cpp
  src/endpoint_traffic.cpp
  src/traffic_rules.cpp
  src/endpoint_props.cpp
  src/endpoint_listen.cpp
  src/props.cpp
  src/prop_filters.cpp
  src/endpoint_vehicles.cpp
  src/endpoint_soak.cpp
  src/devices.cpp
  src/lifts.cpp
  src/regions.cpp
  src/presence.cpp
  src/settings.cpp
  src/activity.cpp
  src/races.cpp
  src/progress.cpp
  src/scaling.cpp
  src/trade.cpp
  src/trade_keeper.cpp
  src/trade_rules.cpp
  src/comms.cpp
  src/comms_rules.cpp
  src/names.cpp
  src/records.cpp
  src/vendors.cpp
  src/weather.cpp
  src/ledger.cpp
  src/twins.cpp
  src/observer.cpp)
target_include_directories(tandem_core PUBLIC include)
target_link_libraries(tandem_core PUBLIC enet zpp_bits)
target_compile_features(tandem_core PUBLIC cxx_std_23)
# The build's name, "0.2.0+2fa03ca": the release and the commit it was built
# from (the release alone outside git; TANDEM_BUILD_ID replaces it). Players
# whose builds differ are told at a join (tandem/compat.hpp).
set(TANDEM_BUILD_ID "" CACHE STRING "The build's name, instead of release+commit")
set(TANDEM_BUILD "${TANDEM_BUILD_ID}")
if(NOT TANDEM_BUILD)
  set(TANDEM_BUILD "${PROJECT_VERSION}")
  # A copy of the tree without its history (tools/remote.sh) is told the
  # commit it was copied from.
  set(_commit "$ENV{TANDEM_COMMIT}")
  find_package(Git QUIET)
  if(NOT _commit AND GIT_EXECUTABLE)
    execute_process(
      COMMAND "${GIT_EXECUTABLE}" -C "${CMAKE_SOURCE_DIR}" rev-parse --short=7 HEAD
      OUTPUT_VARIABLE _commit OUTPUT_STRIP_TRAILING_WHITESPACE
      ERROR_QUIET RESULT_VARIABLE _failed)
    if(_failed)
      set(_commit "")
    endif()
  endif()
  if(_commit)
    string(APPEND TANDEM_BUILD "+${_commit}")
  endif()
endif()
configure_file(src/tandem_build.hpp.in
               "${CMAKE_CURRENT_BINARY_DIR}/generated/tandem_build.hpp" @ONLY)
target_include_directories(tandem_core PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/generated")
