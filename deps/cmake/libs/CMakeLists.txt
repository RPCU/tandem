# The libraries psiberx's mods take from xmake-repo (their xmake.lua's
# add_requires), from our pins (TANDEM_SRC_<PIN>), each built as its
# xmake-repo package script builds it, with its own flags, not the mod's
# (a directory of its own: the mod's flags are set after this one is added).
# Nothing here installs: the mod's files are install component `mod`.

# mimalloc 2.x (packages/m/mimalloc): CMake, static, no malloc override. The
# rltgenrandom config TiltedCore asks for: MI_USE_RTLGENRANDOM, the random
# seed from RtlGenRandom (advapi32) instead of BCrypt.
foreach(opt MI_BUILD_TESTS MI_BUILD_OBJECT MI_BUILD_SHARED MI_DEBUG_FULL MI_SECURE MI_TRACK_ETW
    MI_OVERRIDE MI_USE_CXX MI_TRACK_ASAN)
  set(${opt} OFF CACHE BOOL "" FORCE)
endforeach()
set(MI_BUILD_STATIC ON CACHE BOOL "" FORCE)
set(MI_INSTALL_TOPLEVEL ON CACHE BOOL "" FORCE)
add_subdirectory("${TANDEM_SRC_MIMALLOC}" mimalloc EXCLUDE_FROM_ALL)
target_compile_definitions(mimalloc-static PRIVATE MI_USE_RTLGENRANDOM)

# hopscotch-map: headers only.
add_library(hopscotch-map INTERFACE)
target_include_directories(hopscotch-map SYSTEM INTERFACE "${TANDEM_SRC_HOPSCOTCH_MAP}/include")

# TiltedCore (packages/t/tiltedcore): its own xmake.lua, target TiltedCore:
# static, C++17, NDEBUG in release; its headers installed as <TiltedCore/*.hpp>.
file(GLOB tiltedcore_sources "${TANDEM_SRC_TILTEDCORE}/Code/core/src/*.cpp")
add_library(TiltedCore STATIC ${tiltedcore_sources})
set_target_properties(TiltedCore PROPERTIES CXX_STANDARD 17 CXX_STANDARD_REQUIRED ON)
set(tiltedcore_include "${CMAKE_CURRENT_BINARY_DIR}/tiltedcore/include")
file(MAKE_DIRECTORY "${tiltedcore_include}")
file(CREATE_LINK "${TANDEM_SRC_TILTEDCORE}/Code/core/include" "${tiltedcore_include}/TiltedCore"
  SYMBOLIC)
target_include_directories(TiltedCore
  PRIVATE "${TANDEM_SRC_TILTEDCORE}/Code/core/include"
  SYSTEM INTERFACE "${tiltedcore_include}")
target_link_libraries(TiltedCore PUBLIC mimalloc-static hopscotch-map)

# minhook (packages/m/minhook): the xmake.lua it writes: static, src/*.c and
# the x64 disassembler.
file(GLOB minhook_sources "${TANDEM_SRC_MINHOOK}/src/*.c")
add_library(minhook STATIC ${minhook_sources} "${TANDEM_SRC_MINHOOK}/src/hde/hde64.c")
target_include_directories(minhook
  PRIVATE "${TANDEM_SRC_MINHOOK}/src" "${TANDEM_SRC_MINHOOK}/src/hde"
  SYSTEM INTERFACE "${TANDEM_SRC_MINHOOK}/include")

# spdlog (packages/s/spdlog): its defaults, header only with its bundled fmt;
# with cl the package adds /utf-8 to whatever uses it.
add_library(spdlog INTERFACE)
target_include_directories(spdlog SYSTEM INTERFACE "${TANDEM_SRC_SPDLOG}/include")
target_compile_options(spdlog INTERFACE "$<$<COMPILE_LANGUAGE:C,CXX>:/utf-8>")

# yaml-cpp (packages/y/yaml-cpp): CMake, static, no tests nor tools; users
# get YAML_CPP_STATIC_DEFINE.
set(YAML_CPP_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(YAML_CPP_BUILD_TOOLS OFF CACHE BOOL "" FORCE)
set(YAML_CPP_INSTALL OFF CACHE BOOL "" FORCE)
set(YAML_BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(YAML_MSVC_SHARED_RT OFF CACHE BOOL "" FORCE)
add_subdirectory("${TANDEM_SRC_YAML_CPP}" yaml-cpp EXCLUDE_FROM_ALL)
target_compile_definitions(yaml-cpp INTERFACE YAML_CPP_STATIC_DEFINE)
