set(RED4EXT_HEADER_ONLY ON CACHE BOOL "" FORCE)

# The SDK as vendored, with our patches (plugin/sdk-patches, in name order):
# its address table and the inline code around it for game patch 2.51, which
# upstream has not ported yet (docs/architecture/deps.md, "tandem's SDK").
# Copied into the build tree and patched there: vendor/ stays as upstream has
# it. Redone when a patch or the submodule's commit changes.
set(_sdk_vendor "${CMAKE_SOURCE_DIR}/vendor/RED4ext.SDK")
set(_sdk "${CMAKE_BINARY_DIR}/RED4ext.SDK-src")
file(GLOB _sdk_patches CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/sdk-patches/*.patch")
list(SORT _sdk_patches)
execute_process(COMMAND git -C "${_sdk_vendor}" rev-parse HEAD
  OUTPUT_VARIABLE _sdk_stamp OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
foreach(_patch IN LISTS _sdk_patches)
  file(SHA256 "${_patch}" _hash)
  string(APPEND _sdk_stamp " ${_hash}")
endforeach()
set(_sdk_old_stamp "")
if(EXISTS "${_sdk}.stamp")
  file(READ "${_sdk}.stamp" _sdk_old_stamp)
endif()
if(NOT _sdk_stamp STREQUAL _sdk_old_stamp OR NOT EXISTS "${_sdk}/include")
  file(REMOVE_RECURSE "${_sdk}")
  file(COPY "${_sdk_vendor}/" DESTINATION "${_sdk}" PATTERN ".git" EXCLUDE)
  foreach(_patch IN LISTS _sdk_patches)
    # The build tree sits inside our own repository: git must not take the
    # patch's paths as relative to it.
    execute_process(
      COMMAND ${CMAKE_COMMAND} -E env "GIT_CEILING_DIRECTORIES=${CMAKE_BINARY_DIR}"
              git apply --whitespace=nowarn "${_patch}"
      WORKING_DIRECTORY "${_sdk}" RESULT_VARIABLE _failed ERROR_VARIABLE _why)
    if(_failed)
      message(FATAL_ERROR "RED4ext.SDK: ${_patch} does not apply to vendor/RED4ext.SDK:\n${_why}")
    endif()
  endforeach()
  file(WRITE "${_sdk}.stamp" "${_sdk_stamp}")
endif()

add_subdirectory("${_sdk}" "${CMAKE_BINARY_DIR}/RED4ext.SDK" EXCLUDE_FROM_ALL)
# Its headers are not ours to warn about.
set_property(TARGET RED4ext.SDK PROPERTY SYSTEM TRUE)

# The SDK is written on Windows, where paths ignore case: a few includes say
# RED4ext/rtti/ for the RED4ext/RTTI/ directory. A link in the build tree makes
# them resolve on Linux without touching the vendored SDK.
set(_casefix "${CMAKE_BINARY_DIR}/sdk-casefix/RED4ext")
file(MAKE_DIRECTORY "${_casefix}")
file(CREATE_LINK "${_sdk}/include/RED4ext/RTTI" "${_casefix}/rtti" SYMBOLIC)

# Each file players get says what it is (version.rc.in). type: 1 a program,
# 2 a DLL.
function(tandem_version_resource target file type description)
  set(RC_FILE "${file}")
  set(RC_TYPE "${type}")
  set(RC_DESCRIPTION "${description}")
  configure_file(version.rc.in "${CMAKE_CURRENT_BINARY_DIR}/${target}.rc" @ONLY)
  set(rc "${CMAKE_CURRENT_BINARY_DIR}/${target}.rc")
  set(res "${CMAKE_CURRENT_BINARY_DIR}/${target}.res")
  # Not CMake's own rule for .rc: llvm-rc then looks for a clang beside
  # itself to preprocess, which Nix's has not. This one includes nothing.
  add_custom_command(OUTPUT "${res}" DEPENDS "${rc}"
    COMMAND "${CMAKE_RC_COMPILER}" /no-preprocess /fo "${res}" "${rc}"
    COMMENT "Version resource of ${file}")
  set_source_files_properties("${res}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
  target_sources(${target} PRIVATE "${res}")
endfunction()

add_library(tandem SHARED
  src/main.cpp
  src/config.cpp
  src/log.cpp
  src/file_work.cpp
  src/perf.cpp
  src/net_thread.cpp
  src/runtime.cpp
  src/natives.cpp
  src/installed.cpp
  src/addresses.cpp
  src/recording.cpp
  src/ride_record.cpp
  src/run_record.cpp
  src/story.cpp
  src/story_natives.cpp
  src/hostworld_natives.cpp
  src/elsewhere_natives.cpp
  src/presence.cpp
  src/presence_natives.cpp
  src/activity.cpp
  src/activity_natives.cpp
  src/combat.cpp
  src/combat_natives.cpp
  src/combat_rules_natives.cpp
  src/shared_loot_natives.cpp
  src/summons_natives.cpp
  src/sync_natives.cpp
  src/street_natives.cpp
  src/wheels_natives.cpp
  src/pilot_natives.cpp
  src/regions.cpp
  src/region_natives.cpp
  src/progress_natives.cpp
  src/trade.cpp
  src/trade_natives.cpp
  src/comms.cpp
  src/comms_natives.cpp
  src/mods.cpp
  src/mods_natives.cpp
  src/streaming_natives.cpp
  src/device_natives.cpp
  src/lift_natives.cpp
  src/lift_riders.cpp
  src/objects_natives.cpp
  src/degradations.cpp
  src/scripts_check.cpp
  src/enums_check.cpp
  src/exceptions.cpp
  src/degraded_natives.cpp
  src/body_natives.cpp
  src/campaign_natives.cpp
  src/pose_natives.cpp
  src/remote_view_natives.cpp
  src/optics.cpp
  src/optics_natives.cpp
  src/gaze_natives.cpp
  src/boss_natives.cpp
  src/record_natives.cpp
  src/npc_natives.cpp
  src/revive_natives.cpp
  src/takedown_natives.cpp
  src/coop_natives.cpp
  src/clipboard.cpp
  src/lobby_natives.cpp
  src/threads.cpp
  src/stall.cpp
  src/observer.cpp
  src/engine/access.cpp
  src/engine/animation.cpp
  src/engine/controller.cpp
  src/engine/hooks.cpp
  src/engine/forceguard.cpp
  src/engine/guards.cpp
  src/engine/partsguard.cpp
  src/engine/crowd.cpp
  src/engine/riders.cpp
  src/engine/nodeprops.cpp
  src/engine/look.cpp
  src/engine/lookkind.cpp
  src/engine/armpicture.cpp
  src/engine/armtint.cpp
  src/engine/ownlook.cpp
  src/engine/variants.cpp
  src/engine/trace.cpp
  src/engine/boundary.cpp
  src/engine/pose.cpp
  src/engine/posescan.cpp
  src/engine/posestream.cpp
  src/engine/quests.cpp
  src/engine/conversations.cpp
  src/engine/lipsync.cpp
  src/engine/storychoices.cpp
  src/engine/prefabs.cpp
  src/engine/worldstate.cpp
  src/engine/communities.cpp
  src/engine/poses.cpp
  src/engine/scenes.cpp
  src/engine/slots.cpp
  src/engine/mappins.cpp
  src/engine/physics.cpp
  src/engine/ragdoll.cpp
  src/engine/rarity.cpp
  src/engine/record_watch.cpp
  src/engine/turret.cpp
  src/engine/radio_song.cpp
  src/engine/weather.cpp
  src/engine/journal.cpp
  src/engine/lamps.cpp
  src/engine/dissolve.cpp
  src/engine/scenetest.cpp
  src/engine/scenelook.cpp
  src/engine/ride_frame.cpp
  src/engine/vehiclemove.cpp
  src/engine/casts.cpp
  src/engine/workspots.cpp)
target_link_libraries(tandem PRIVATE tandem_core RED4ext::SDK iphlpapi user32 version)
target_include_directories(tandem SYSTEM PRIVATE
  "${CMAKE_BINARY_DIR}/sdk-casefix"
  "${CMAKE_SOURCE_DIR}/vendor/RedLib/include"
  "${CMAKE_SOURCE_DIR}/vendor/RedLib/vendor")
target_compile_definitions(tandem PRIVATE
  WIN32_LEAN_AND_MEAN NOMINMAX
  TANDEM_VERSION_MAJOR=${PROJECT_VERSION_MAJOR}
  TANDEM_VERSION_MINOR=${PROJECT_VERSION_MINOR}
  TANDEM_VERSION_PATCH=${PROJECT_VERSION_PATCH})
# The SDK and RedLib are written for MSVC; keep clang-cl quiet about them.
target_compile_options(tandem PRIVATE -Wno-microsoft-include -Wno-pragma-pack -Wno-unknown-pragmas
  -Wno-invalid-offsetof)
set_target_properties(tandem PROPERTIES OUTPUT_NAME "tandem" PREFIX "")
tandem_version_resource(tandem tandem.dll 2 "tandem: co-op for Cyberpunk 2077 (RED4ext plugin)")

# tandem-report.exe: the bug report zip when the game does not start (the
# co-op menu writes the same one from inside the game). Installed next to
# the DLL; no engine code, only core/ and the installed-versions reader.
add_executable(tandem-report report/main.cpp src/installed.cpp)
target_link_libraries(tandem-report PRIVATE tandem_core version)
target_compile_definitions(tandem-report PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX UNICODE _UNICODE)
tandem_version_resource(tandem-report tandem-report.exe 1 "tandem: writes a bug report zip, sends nothing")

# tandem_reader.dll: a test tool, never packaged (tools/no-tandem-check.sh):
# one native that writes a log line, for a game without tandem.
add_library(tandem_reader SHARED reader/main.cpp)
target_link_libraries(tandem_reader PRIVATE RED4ext::SDK)
target_include_directories(tandem_reader SYSTEM PRIVATE
  "${CMAKE_BINARY_DIR}/sdk-casefix"
  "${CMAKE_SOURCE_DIR}/vendor/RedLib/include"
  "${CMAKE_SOURCE_DIR}/vendor/RedLib/vendor")
target_compile_definitions(tandem_reader PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX)
target_compile_options(tandem_reader PRIVATE -Wno-microsoft-include -Wno-pragma-pack
  -Wno-unknown-pragmas -Wno-invalid-offsetof)
set_target_properties(tandem_reader PROPERTIES PREFIX "")
