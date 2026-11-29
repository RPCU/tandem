#pragma once

// A device's quickhack, on every copy (docs/architecture/devices.md): the
// queues between the threads. The net thread pushes another player's hack
// it heard (Heard); our game's `Notify` wrap, on any thread, queues our V's
// own (Ours); the scripts take both on the tick (device_natives.cpp).

#include "tandem/protocol.hpp"

#include <cstdint>
#include <vector>

namespace tandem::plugin::device_hacks {
struct Heard {
  proto::DeviceHack hack;
  std::uint64_t hostNowUs{}; // the host clock when it was heard
  std::uint64_t heardUs{};   // our steady clock then (net::NowUs)
};
// Net thread: another player's hack (events::DeviceHacked).
void Push(const Heard &heard);

struct Ours {
  std::uint64_t entity{}, cls{};
  proto::DeviceHackKind kind{};
  std::uint64_t action{}, program{};
  float seconds{};
};
} // namespace tandem::plugin::device_hacks
