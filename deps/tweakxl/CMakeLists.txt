# TweakXL as its xmake.lua builds it (deps/cmake/psiberx.cmake), from
# TANDEM_MOD_SOURCE_DIR (tools/deps.sh build tweakxl).
cmake_minimum_required(VERSION 3.28)
project(TweakXL LANGUAGES C CXX RC)

set(TANDEM_MOD_SOURCE_DIR "" CACHE PATH "TweakXL's source (with its submodules)")
include("${CMAKE_CURRENT_SOURCE_DIR}/../cmake/psiberx.cmake")

psiberx_headers(RED4ext.SDK "${SRC}/vendor/RED4ext.SDK/include")
psiberx_headers(nameof "${SRC}/vendor/nameof/include")
psiberx_headers(semver "${SRC}/vendor/semver/include")
psiberx_headers(pegtl "${SRC}/vendor/pegtl/include")
psiberx_headers(wil "${SRC}/vendor/wil/include")

psiberx_mod(
  DEPS RED4ext.SDK nameof semver wil pegtl
  PACKAGES hopscotch-map minhook spdlog TiltedCore yaml-cpp)

# compose-data.ps1: data/*.dat -> Data/; make-tweaks-dir.ps1: r6/tweaks.
file(GLOB data CONFIGURE_DEPENDS "${SRC}/data/*.dat")
install(FILES ${data} DESTINATION "${MOD_PLUGIN_DIR}/Data" COMPONENT mod)
psiberx_install_dir(r6/tweaks)
