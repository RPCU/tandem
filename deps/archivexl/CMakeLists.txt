# ArchiveXL as its xmake.lua builds it (deps/cmake/psiberx.cmake), from
# TANDEM_MOD_SOURCE_DIR (tools/deps.sh build archivexl).
cmake_minimum_required(VERSION 3.28)
# ASM_MASM: src/App/Utils/Registers.asm, through llvm-ml.
project(ArchiveXL LANGUAGES C CXX RC ASM_MASM)

set(TANDEM_MOD_SOURCE_DIR "" CACHE PATH "ArchiveXL's source (with its submodules)")
# The release's packed bundle (tools/deps.sh: the archivexl-release pin).
set(TANDEM_SRC_ARCHIVEXL_RELEASE "" CACHE FILEPATH "ArchiveXL's release zip")
include("${CMAKE_CURRENT_SOURCE_DIR}/../cmake/psiberx.cmake")

psiberx_headers(RED4ext.SDK "${SRC}/vendor/RED4ext.SDK/include")
psiberx_headers(nameof "${SRC}/vendor/nameof/include")
psiberx_headers(semver "${SRC}/vendor/semver/include")
psiberx_headers(wil "${SRC}/vendor/wil/include")

psiberx_mod(
  DEPS RED4ext.SDK nameof semver wil
  PACKAGES hopscotch-map minhook spdlog TiltedCore yaml-cpp)

# compose-bundle.ps1: bundle/packed/archive/pc/mod/* and
# bundle/source/resources/* -> Bundle/. The packed archive is WolvenKit's
# output, not in the repository: taken from the release zip of the same
# version (its bundle/ has not changed since).
set(bundle "${MOD_PLUGIN_DIR}/Bundle")
set(release "${CMAKE_CURRENT_BINARY_DIR}/release")
file(REMOVE_RECURSE "${release}")
file(ARCHIVE_EXTRACT INPUT "${TANDEM_SRC_ARCHIVEXL_RELEASE}" DESTINATION "${release}"
  PATTERNS "red4ext/plugins/ArchiveXL/Bundle/*.archive")
file(GLOB packed "${release}/red4ext/plugins/ArchiveXL/Bundle/*.archive")
if(NOT packed)
  message(FATAL_ERROR "no packed .archive in ${TANDEM_SRC_ARCHIVEXL_RELEASE}")
endif()
file(GLOB resources CONFIGURE_DEPENDS "${SRC}/bundle/source/resources/*")
install(FILES ${packed} ${resources} DESTINATION "${bundle}" COMPONENT mod)

# compose-config.ps1: config/Config.yaml -> ArchiveXL.yaml.
install(FILES "${SRC}/config/Config.yaml" DESTINATION "${MOD_PLUGIN_DIR}"
  RENAME "${MOD_NAME}.yaml" COMPONENT mod)
# compose-hints.ps1: support/hints/* -> r6/config/redsUserHints.
file(GLOB hints CONFIGURE_DEPENDS "${SRC}/support/hints/*")
install(FILES ${hints} DESTINATION r6/config/redsUserHints COMPONENT mod)
