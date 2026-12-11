# Codeware as its xmake.lua builds it (deps/cmake/psiberx.cmake), from
# TANDEM_MOD_SOURCE_DIR (tools/deps.sh build codeware).
cmake_minimum_required(VERSION 3.28)
project(Codeware LANGUAGES C CXX RC)

set(TANDEM_MOD_SOURCE_DIR "" CACHE PATH "Codeware's source (with its submodules)")
include("${CMAKE_CURRENT_SOURCE_DIR}/../cmake/psiberx.cmake")

# add_cxxflags("/bigobj"): Codeware's alone.
add_compile_options("$<$<COMPILE_LANGUAGE:CXX>:/bigobj>")

psiberx_headers(RED4ext.SDK "${SRC}/vendor/RED4ext.SDK/include")
psiberx_headers(nameof "${SRC}/vendor/nameof/include")
psiberx_headers(semver "${SRC}/vendor/semver/include")
psiberx_headers(wil "${SRC}/vendor/wil/include")
psiberx_headers(float16_t "${SRC}/vendor/float16_t")
add_library(clip STATIC "${SRC}/vendor/clip/clip.cpp" "${SRC}/vendor/clip/clip_win.cpp")
target_include_directories(clip SYSTEM PUBLIC "${SRC}/vendor/clip")

psiberx_mod(
  DEPS RED4ext.SDK clip nameof semver wil float16_t
  PACKAGES hopscotch-map minhook spdlog TiltedCore)

# compose-data.ps1: data/* -> Data/.
file(GLOB data CONFIGURE_DEPENDS "${SRC}/data/*")
install(FILES ${data} DESTINATION "${MOD_PLUGIN_DIR}/Data" COMPONENT mod)
