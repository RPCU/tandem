# RED4ext reads its version from git tags (cmake/ConfigureVersionFromGit.cmake);
# its pinned source has no history, so tools/deps.sh turns that lookup off
# and includes this after project(RED4ext): the newest release tag at or
# before the pin (update it on a bump), the pin's revision as metadata.
set(RED4EXT_GIT_VERSION_MAJOR 1)
set(RED4EXT_GIT_VERSION_MINOR 31)
set(RED4EXT_GIT_VERSION_PATCH 1)
set(RED4EXT_GIT_VERSION_PRERELEASE "")
set(RED4EXT_GIT_VERSION
    "${RED4EXT_GIT_VERSION_MAJOR}.${RED4EXT_GIT_VERSION_MINOR}.${RED4EXT_GIT_VERSION_PATCH}")
if(TANDEM_PIN_REVISION)
  string(SUBSTRING "${TANDEM_PIN_REVISION}" 0 7 _rev)
  string(APPEND RED4EXT_GIT_VERSION "+${_rev}")
endif()
