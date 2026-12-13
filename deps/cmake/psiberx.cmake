# One of psiberx's mods (Codeware, TweakXL, ArchiveXL) built as its xmake.lua
# builds it, and installed (component `mod`) as its
# tools/dist/package-mod.ps1 packages it: docs/architecture/deps.md.
#
# The mod's own deps/<name>/CMakeLists.txt sets TANDEM_MOD_SOURCE_DIR,
# includes this, declares the mod's vendor targets, then calls
# psiberx_mod(PACKAGES … DEPS …) and its install rules.

set(SRC "${TANDEM_MOD_SOURCE_DIR}")
if(NOT EXISTS "${SRC}/xmake.lua")
  message(FATAL_ERROR "TANDEM_MOD_SOURCE_DIR (${SRC}) has no xmake.lua: run tools/deps.sh build")
endif()

# What xmake.lua says: set_project, set_version, set_configvar("AUTHOR").
file(READ "${SRC}/xmake.lua" _xmake)
string(REGEX MATCH "set_project\\(\"([^\"]+)\"\\)" _ "${_xmake}")
set(MOD_NAME "${CMAKE_MATCH_1}")
string(REGEX MATCH "set_version\\(\"([0-9]+)\\.([0-9]+)\\.([0-9]+)\"" _ "${_xmake}")
set(MOD_VERSION "${CMAKE_MATCH_1}.${CMAKE_MATCH_2}.${CMAKE_MATCH_3}")
set(MOD_VERSION_MAJOR "${CMAKE_MATCH_1}")
set(MOD_VERSION_MINOR "${CMAKE_MATCH_2}")
set(MOD_VERSION_ALTER "${CMAKE_MATCH_3}")
string(REGEX MATCH "set_configvar\\(\"AUTHOR\", \"([^\"]+)\"\\)" _ "${_xmake}")
set(MOD_AUTHOR "${CMAKE_MATCH_1}")
if(MOD_NAME STREQUAL "" OR MOD_VERSION_ALTER STREQUAL "" OR MOD_AUTHOR STREQUAL "")
  message(FATAL_ERROR "could not read the project, version or author from ${SRC}/xmake.lua")
endif()
message(STATUS "${MOD_NAME} ${MOD_VERSION} by ${MOD_AUTHOR}")

find_package(Python3 REQUIRED COMPONENTS Interpreter)

# The xmake-repo libraries, with their own flags (before the mod's below).
add_subdirectory("${CMAKE_CURRENT_LIST_DIR}/libs" libs)

# The flags xmake.lua gives every target of the project in release mode:
# set_languages("cxx20"), add_cxxflags("/GR- /EHsc /Zi" [/bigobj]),
# set_optimize("fastest") (/Ox), add_cxxflags("/Ob2 /Gy"). No NDEBUG (no
# mode.release rule): asserts stay, as in the official builds. /Zi is the
# toolchain's /Z7 (same debug info), /MP means nothing to Ninja. CMake's own
# defaults (/DWIN32 /D_WINDOWS /GR, /O2 /DNDEBUG) are not xmake's: dropped.
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_CXX_SCAN_FOR_MODULES OFF) # no modules; xmake does not scan
string(REGEX REPLACE " /D_?WIN(32|DOWS)| /GR( |$)" " " CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS}")
set(CMAKE_CXX_FLAGS_RELEASE "/Ox")
# Then the noise of MSVC-only idioms in the SDK (as tandem's plugin silences).
foreach(flag /GR- /EHsc /Ob2 /Gy
    -Wno-microsoft-include -Wno-pragma-pack -Wno-unknown-pragmas -Wno-invalid-offsetof)
  add_compile_options("$<$<COMPILE_LANGUAGE:CXX>:${flag}>")
endforeach()

# A vendor submodule that is only headers (xmake: set_kind("headeronly")).
function(psiberx_headers target)
  add_library(${target} INTERFACE)
  target_include_directories(${target} SYSTEM INTERFACE ${ARGN})
endfunction()

# The mod's DLL: src/**.cpp, lib/**.cpp, src/**.asm, the version resource and
# Project.hpp xmake configures from config/*.in, the precompiled src/pch.hpp.
function(psiberx_mod)
  cmake_parse_arguments(MOD "" "" "PACKAGES;DEPS" ${ARGN})
  # add_configfiles: xmake's ${VAR}s. MODE and DEBUG are xmake's built-in
  # variables (release, 0): Project.hpp's BUILD_SUFFIX names a CName shared
  # between the mods' builds. VERSION_BUILD: set_version's {build =
  # "%y%m%d%H%M"}, the build's time. Not SOURCE_DATE_EPOCH: Nix's shell sets
  # it to 1980, and 8001010000 is past what a resource's number holds.
  set(NAME "${MOD_NAME}")
  set(AUTHOR "${MOD_AUTHOR}")
  set(VERSION "${MOD_VERSION}")
  set(VERSION_MAJOR "${MOD_VERSION_MAJOR}")
  set(VERSION_MINOR "${MOD_VERSION_MINOR}")
  set(VERSION_ALTER "${MOD_VERSION_ALTER}")
  unset(ENV{SOURCE_DATE_EPOCH})
  string(TIMESTAMP VERSION_BUILD "%y%m%d%H%M" UTC)
  set(MODE release)
  set(DEBUG 0)
  set(config "${CMAKE_CURRENT_BINARY_DIR}/config")
  configure_file("${SRC}/config/Project.hpp.in" "${config}/App/Project.hpp")
  # rc.exe keeps the low 16 bits of each FILEVERSION number (the official
  # DLLs' 4th is VERSION_BUILD & 0xFFFF); llvm-rc refuses more: given those
  # bits. FileVersion's text keeps the whole number.
  math(EXPR VERSION_BUILD_RC "${VERSION_BUILD} & 0xFFFF")
  file(READ "${SRC}/config/Version.rc.in" rc)
  string(REPLACE ",\${VERSION_BUILD}" ",\${VERSION_BUILD_RC}" rc "${rc}")
  file(CONFIGURE OUTPUT "${config}/App/Version.rc" CONTENT "${rc}")

  file(GLOB_RECURSE sources CONFIGURE_DEPENDS
    "${SRC}/src/*.cpp" "${SRC}/lib/*.cpp" "${SRC}/src/*.asm")
  add_library(${MOD_NAME} SHARED ${sources} "${config}/App/Version.rc")
  set_target_properties(${MOD_NAME} PROPERTIES PREFIX "" OUTPUT_NAME "${MOD_NAME}")
  target_precompile_headers(${MOD_NAME} PRIVATE "${SRC}/src/pch.hpp")
  target_include_directories(${MOD_NAME} PRIVATE "${SRC}/src" "${SRC}/lib" "${config}")
  target_compile_definitions(${MOD_NAME} PRIVATE WINVER=0x0601 WIN32_LEAN_AND_MEAN NOMINMAX)
  target_link_libraries(${MOD_NAME} PRIVATE ${MOD_DEPS} ${MOD_PACKAGES} version user32)
  target_link_options(${MOD_NAME} PRIVATE /DEBUG:FULL /INCREMENTAL:NO /OPT:REF /OPT:ICF)

  # Includes written for Windows' paths (RED4ext/rtti/ for RTTI/) resolve
  # through links made at configure time, last on the include path.
  file(GLOB roots LIST_DIRECTORIES true "${SRC}/vendor/*/include" "${SRC}/vendor/*")
  execute_process(
    COMMAND "${Python3_EXECUTABLE}" -I "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/casefix.py"
      "${CMAKE_CURRENT_BINARY_DIR}/casefix" "${SRC}/src" "${SRC}/lib" ${roots}
      --sources "${SRC}/src" "${SRC}/lib" "${SRC}/vendor/RED4ext.SDK/include"
    COMMAND_ERROR_IS_FATAL ANY)
  target_include_directories(${MOD_NAME} SYSTEM AFTER PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/casefix")

  # package-mod.ps1: compose-red4ext, compose-red4ext-pdb (moved to
  # build/deps/symbols by tools/deps.sh), compose-redscripts,
  # compose-licenses.
  set(plugin "red4ext/plugins/${MOD_NAME}")
  install(TARGETS ${MOD_NAME} RUNTIME DESTINATION "${plugin}" COMPONENT mod)
  install(FILES "$<TARGET_PDB_FILE:${MOD_NAME}>" DESTINATION "${plugin}" COMPONENT mod)
  file(GLOB_RECURSE reds CONFIGURE_DEPENDS "${SRC}/scripts/*.reds")
  set(bundles "${CMAKE_CURRENT_BINARY_DIR}/Scripts")
  add_custom_command(OUTPUT "${bundles}.stamp"
    COMMAND "${Python3_EXECUTABLE}" -I "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/bundle_reds.py"
      "${SRC}/scripts" "${MOD_NAME}" "${MOD_VERSION}" "${bundles}"
    COMMAND "${CMAKE_COMMAND}" -E touch "${bundles}.stamp"
    DEPENDS ${reds} "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/bundle_reds.py"
    COMMENT "Bundling ${MOD_NAME}'s redscripts")
  add_custom_target(${MOD_NAME}-scripts ALL DEPENDS "${bundles}.stamp")
  install(DIRECTORY "${bundles}/" DESTINATION "${plugin}/Scripts" COMPONENT mod)
  install(FILES "${SRC}/LICENSE" "${SRC}/THIRD_PARTY_LICENSES" DESTINATION "${plugin}"
    COMPONENT mod)
  set(MOD_PLUGIN_DIR "${plugin}" PARENT_SCOPE)
endfunction()

# An empty directory in the package (make-tweaks-dir.ps1's r6/tweaks).
function(psiberx_install_dir dir)
  install(CODE "file(MAKE_DIRECTORY \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}/${dir}\")"
    COMPONENT mod)
endfunction()
