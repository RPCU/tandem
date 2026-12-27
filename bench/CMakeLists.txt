# The plugin on Linux for the script tests (docs/architecture/script-bench.md):
# plugin/src as it is, less what needs the engine or Windows, against the
# value types and the RTTI table of bench/shim, with the bench's clock, wire
# and partners. A shared library redscript-vm loads; built in CI (ci.yaml),
# never part of the plugin.
set(_plugin "${CMAKE_SOURCE_DIR}/plugin/src")
file(GLOB _sources CONFIGURE_DEPENDS "${_plugin}/*.cpp")
# main.cpp: the DLL's entry. The others read Windows or the engine's memory;
# what the rest calls of them is stubbed by name (stubs.py). enums_check.cpp:
# a check of the SDK's own enums, made as the DLL is built, nothing to run.
foreach(_name main stall installed exceptions scripts_check addresses lobby_natives pilot_natives clipboard enums_check)
  list(REMOVE_ITEM _sources "${_plugin}/${_name}.cpp")
endforeach()

add_library(tandem_bench_objects OBJECT ${_sources} src/bench.cpp src/partner.cpp src/engine.cpp)
target_include_directories(tandem_bench_objects PRIVATE shim src "${_plugin}")
target_compile_options(tandem_bench_objects PRIVATE -include "${CMAKE_CURRENT_SOURCE_DIR}/shim/crt.hpp"
                                                    -fvisibility=hidden -O1 -g0)
target_link_libraries(tandem_bench_objects PRIVATE tandem_core tandem_sim)
set_property(TARGET tandem_bench_objects tandem_core tandem_sim enet
             PROPERTY POSITION_INDEPENDENT_CODE ON)

# What the bench puts itself in front of (bench.cpp, partner.cpp): the clocks,
# the net thread, the Endpoint. By name: stubs.py fails the build when nobody
# calls one any more (a changed signature would undo a wrap unseen).
set(_wraps
  "nanosleep"
  "_ZNSt6chrono3_V212steady_clock3nowEv"
  "_ZNSt6chrono3_V212system_clock3nowEv"
  "_ZN6tandem6plugin9NetThreadC1ENS0_6ConfigENS_5proto4BodyE"
  "_ZN6tandem6plugin9NetThreadD1Ev"
  "_ZN6tandem8Endpoint6UpdateENSt6chrono8durationIlSt5ratioILl1ELl1000EEEE"
  "_ZN6tandem8EndpointD1Ev"
  "_ZN6tandem8Endpoint4HostENS_8IdentityEtRNSt7__cxx1112basic_stringIcSt11char_traitsIcESaIcEEENS_6TimingESt8optionalINS_3net12RelayOptionsEE"
  "_ZN6tandem8Endpoint4JoinENS_8IdentityERKNS_10JoinTargetERNSt7__cxx1112basic_stringIcSt11char_traitsIcESaIcEEENS_6TimingE"
)
list(JOIN _wraps "," _wrapped_names)
list(TRANSFORM _wraps PREPEND "-Wl,--wrap=" OUTPUT_VARIABLE _wrapped)

find_package(Python3 REQUIRED COMPONENTS Interpreter)
enable_language(ASM)
set(_stubs "${CMAKE_CURRENT_BINARY_DIR}/engine_stubs.S")
add_custom_command(
  OUTPUT "${_stubs}"
  COMMAND Python3::Interpreter "${CMAKE_CURRENT_SOURCE_DIR}/stubs.py" "${_stubs}" "${_plugin}"
          "${_wrapped_names}"
          "$<TARGET_OBJECTS:tandem_bench_objects>" "$<TARGET_FILE:tandem_core>"
          "$<TARGET_FILE:tandem_sim>"
  DEPENDS tandem_bench_objects tandem_core tandem_sim stubs.py
  COMMAND_EXPAND_LISTS VERBATIM)

add_library(tandem_bench SHARED "${_stubs}")
set_target_properties(tandem_bench PROPERTIES LINKER_LANGUAGE CXX)
target_link_libraries(tandem_bench PRIVATE tandem_bench_objects tandem_sim tandem_core enet)
# Its own libstdc++ (the clocks are wrapped inside it, and it runs on another
# machine than it was linked on), nothing but the C interface seen.
target_link_options(tandem_bench PRIVATE
  -Wl,--strip-debug -static-libstdc++ -static-libgcc -Wl,-Bsymbolic -Wl,--exclude-libs,ALL
  -Wl,--no-undefined
  ${_wrapped})

add_executable(tandem_bench_check src/check.cpp)
target_link_libraries(tandem_bench_check PRIVATE ${CMAKE_DL_LIBS})
