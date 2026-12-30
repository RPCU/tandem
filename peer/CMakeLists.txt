# The simulated second game (docs/architecture/sim.md): the referee, the
# world and player models, the personas. A library of its own so the tests
# run it without a network; never part of the plugin.
add_library(tandem_sim STATIC
  sim/src/referee.cpp
  sim/src/coverage.cpp
  sim/src/scene.cpp
  sim/src/persona.cpp
  sim/src/motion.cpp
  sim/src/player.cpp
  sim/src/world.cpp
  sim/src/story.cpp
  sim/src/social.cpp
  sim/src/streets.cpp
  sim/src/block.cpp
  sim/src/talk.cpp
  sim/src/game.cpp
  sim/src/looks.cpp
  sim/src/golden.cpp
  sim/src/run_case.cpp)
target_include_directories(tandem_sim PUBLIC sim/include)
target_link_libraries(tandem_sim PUBLIC tandem_core)

add_executable(tandem-peer src/main.cpp)
target_link_libraries(tandem-peer PRIVATE tandem_core tandem_sim)

# Simulated time (sim/virtual_clock.hpp): the target's, core's and ENet's
# clock readings and waits go through it; on the machine's clock until the
# program calls sim::SimulateTime().
add_library(tandem_clock OBJECT sim/src/virtual_clock.cpp)
target_include_directories(tandem_clock PRIVATE sim/include)
target_link_libraries(tandem_clock PRIVATE enet)
function(tandem_simulated_time target)
  target_sources(${target} PRIVATE $<TARGET_OBJECTS:tandem_clock>)
  foreach(symbol
      _ZNSt6chrono3_V212steady_clock3nowEv nanosleep enet_time_get enet_socket_wait
      enet_socketset_select enet_host_service _ZNSt6thread4joinEv
      _ZNSt6thread15_M_start_threadESt10unique_ptrINS_6_StateESt14default_deleteIS1_EEPFvvE)
    target_link_options(${target} PRIVATE "LINKER:--wrap=${symbol}")
  endforeach()
endfunction()
tandem_simulated_time(tandem-peer)
