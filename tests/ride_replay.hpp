#pragma once

// A real ride's moment (tests/data/rides/*.ride, written by
// tools/ride-case.py from the two games' ride records, or by tandem-peer
// run-case from a run record) and its replay: the
// driver's car as its game submitted it, which submissions came and when,
// and the passenger's own frames, fed to sync::RemoteCar as the plugin does
// (Runtime::PushRemoteVehicle, Runtime::VehicleOf). The camera is not in
// it: what is judged is where the copy is put.
// docs/architecture/recordings.md, "Ride moments".

#include "tandem/netcode.hpp"
#include "tandem/vehicle.hpp"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace tandem::ride {
// What happened on the passenger's game, in order: a state came (a
// submission of the driver's, by its place in Cut::driver) or a frame.
struct Event {
  bool frame{};
  std::uint64_t hostUs{};  // on the host's clock
  std::size_t submitted{}; // a state's
  std::uint64_t localUs{}; // a frame's moment on the passenger's clock
  float stepS{};           // the engine's own step to it
  std::uint64_t bodyUs{};  // the driver's body's delay (sync::RemoteCar::Draw)
  // What the game drew there, when the case has it (--drawn).
  bool drawn{};
  proto::Vec3 at;
};
struct Cut {
  std::vector<proto::VehicleState> driver;
  // A walker's or an NPC's (Moment::Body), the same states: how each stands
  // and moves, and whether it was lost and put back from the next one's.
  struct Body {
    std::uint8_t stance{};
    std::uint16_t flags{};
    bool recovered{};
  };
  std::vector<Body> bodies;
  std::vector<Event> events;
};
struct Moment {
  std::string what;
  std::string kind{"car"}; // or "player", "npc", "street" (run-case)
  bool Body() const { return kind == "player" || kind == "npc"; }
  std::vector<Cut> cuts;
};

inline constexpr std::uint64_t kStartUs = 1'000'000'000;

// A record from before the orientation was recorded: the car heads where it
// goes, or away from it when that is a turn of over 100 degrees from one
// submission to the next (it reverses), as before while it stands. What a
// drift is not.
inline void HeadAlong(std::vector<proto::VehicleState> &driver) {
  float yaw = 0.f;
  bool known = false;
  for (auto &state : driver) {
    if (std::hypot(state.velocity.x, state.velocity.y) > 0.5f) {
      const float along = std::atan2(-state.velocity.x, state.velocity.y);
      constexpr float kPi = 3.14159265f;
      const bool back = known && std::cos(along - yaw) < std::cos(100.f / 180.f * kPi);
      yaw = back ? along + kPi : along;
      known = true;
    }
    state.orientation = sync::FromYaw(yaw);
  }
}

inline Moment Read(const std::string &path) {
  std::ifstream file(path);
  std::string line;
  if (!std::getline(file, line) || line != "tandem-ride 1")
    throw std::runtime_error("not a ride moment: " + path);
  Moment moment;
  std::uint64_t driverUs = 0, arrivedUs = 0, localUs = 0;
  std::int64_t at[3]{};
  std::ptrdiff_t arrived = -1;
  bool turns = false;
  const auto finish = [&] {
    if (!moment.cuts.empty() && !turns)
      HeadAlong(moment.cuts.back().driver);
  };
  while (std::getline(file, line)) {
    if (line.starts_with("what ")) {
      moment.what = line.substr(5);
      continue;
    }
    if (line.starts_with("kind ")) {
      moment.kind = line.substr(5);
      continue;
    }
    if (line.starts_with("then ") && !moment.cuts.empty()) {
      // The same car goes on, silent this long and found this far off: the
      // cut before's clocks and places run on.
      std::istringstream in(line.substr(5));
      std::uint64_t silentUs = 0;
      std::int64_t away = 0;
      in >> silentUs >> away;
      driverUs = arrivedUs = localUs = std::max({driverUs, arrivedUs, localUs}) + silentUs;
      at[0] += away;
      arrived = std::ssize(moment.cuts.back().driver) - 1;
      continue;
    }
    if (line == "cut") {
      finish();
      moment.cuts.emplace_back();
      driverUs = arrivedUs = localUs = kStartUs;
      std::ranges::fill(at, 0);
      arrived = -1;
      turns = false;
      continue;
    }
    std::istringstream in(line);
    std::string kind;
    in >> kind;
    std::vector<std::int64_t> n;
    for (std::int64_t value; in >> value;)
      n.push_back(value);
    if (moment.cuts.empty() || !in.eof())
      throw std::runtime_error("a line of no sense in " + path + ": " + line);
    auto &cut = moment.cuts.back();
    if (kind == "D" && (n.size() == 7 || n.size() == (moment.Body() ? 14u : 11u))) {
      driverUs += static_cast<std::uint64_t>(n[0]);
      for (int axis = 0; axis < 3; ++axis)
        at[axis] += n[1 + axis];
      proto::VehicleState state;
      state.player = 1;
      state.seq = static_cast<std::uint32_t>(cut.driver.size() + 1);
      state.timeUs = driverUs;
      state.position = {at[0] / 1e4f, at[1] / 1e4f, at[2] / 1e4f};
      state.velocity = {n[4] / 1e2f, n[5] / 1e2f, n[6] / 1e2f};
      if (n.size() > 7) {
        turns = true;
        state.orientation = {n[7] / 1e4f, n[8] / 1e4f, n[9] / 1e4f, n[10] / 1e4f};
      }
      cut.driver.push_back(state);
      if (n.size() == 14)
        cut.bodies.push_back({.stance = static_cast<std::uint8_t>(n[11]),
                              .flags = static_cast<std::uint16_t>(n[12]),
                              .recovered = n[13] != 0});
    } else if (kind == "A" && n.size() == 2) {
      arrivedUs += static_cast<std::uint64_t>(n[0]);
      arrived += n[1];
      if (arrived < 0 || arrived >= std::ssize(cut.driver))
        throw std::runtime_error("a state the driver never submitted in " + path);
      cut.events.push_back({.hostUs = arrivedUs, .submitted = static_cast<std::size_t>(arrived)});
    } else if (kind == "F" && n.size() == 4) {
      localUs += static_cast<std::uint64_t>(n[0]);
      cut.events.push_back({.frame = true,
                            .hostUs = localUs + static_cast<std::uint64_t>(n[1]),
                            .localUs = localUs,
                            .stepS = n[2] / 1e6f,
                            .bodyUs = static_cast<std::uint64_t>(n[3])});
    } else if (kind == "W" && n.size() == 3 && !cut.events.empty()) {
      auto &frame = cut.events.back();
      frame.drawn = true;
      frame.at = {n[0] / 1e4f, n[1] / 1e4f, n[2] / 1e4f};
    } else {
      throw std::runtime_error("a line of no sense in " + path + ": " + line);
    }
  }
  finish();
  return moment;
}

// The same ride with the driver's game frozen for `us` after its submission
// `at`: its world waits while its clock runs, so all it says after comes
// that much later, as it was. The passenger's own frames go on as they were
// (what comes after the last of them is left out).
inline Cut Frozen(Cut cut, std::size_t at, std::uint64_t us) {
  for (auto n = at + 1; n < cut.driver.size(); ++n)
    cut.driver[n].timeUs += us;
  std::vector<Event> frames, states;
  for (const auto &event : cut.events) {
    (event.frame ? frames : states).push_back(event);
    if (!event.frame && event.submitted > at)
      states.back().hostUs += us;
  }
  cut.events.clear();
  auto state = states.begin();
  for (const auto &frame : frames) {
    for (; state != states.end() && state->hostUs <= frame.hostUs; ++state)
      cut.events.push_back(*state);
    cut.events.push_back(frame);
  }
  return cut;
}

// Frozen, and said so: from FrozenWatch::kAfterUs on, the last state again
// every kEveryUs, as the frozen game's net thread does.
inline Cut FrozenSaid(Cut from, std::size_t at, std::uint64_t us) {
  auto cut = Frozen(std::move(from), at, us);
  const auto last = std::ranges::find_if(
      cut.events, [&](const Event &event) { return !event.frame && event.submitted == at; });
  if (last == cut.events.end())
    return cut; // that state was lost: nothing to say again
  const auto wayUs = last->hostUs - cut.driver[at].timeUs;
  for (auto after = netcode::FrozenWatch::kAfterUs; after < us;
       after += netcode::FrozenWatch::kEveryUs) {
    const auto comesUs = cut.driver[at].timeUs + after + wayUs;
    const auto next = std::ranges::find_if(
        cut.events, [&](const Event &event) { return event.hostUs > comesUs; });
    cut.events.insert(next, {.hostUs = comesUs, .submitted = at});
  }
  return cut;
}

// The same ride with every state submitted in the `us` after submission `at`
// lost on the way: the car drives on, unheard.
inline Cut Lost(Cut cut, std::size_t at, std::uint64_t us) {
  const auto from = cut.driver[at].timeUs;
  std::erase_if(cut.events, [&](const Event &event) {
    return !event.frame && event.submitted > at && cut.driver[event.submitted].timeUs < from + us;
  });
  return cut;
}

struct Frame {
  const Event *event{};
  sync::RemoteCar::Drawn drawn;
  sync::VehicleTrack::Trace trace;
};

// Its frames as today's code draws them.
inline std::vector<Frame> Replay(const Cut &cut) {
  sync::RemoteCar car;
  std::vector<Frame> frames;
  for (const auto &event : cut.events) {
    if (!event.frame) {
      car.Push(cut.driver[event.submitted], event.hostUs);
      continue;
    }
    if (car.Car().Empty())
      continue; // the plugin has no car to draw yet
    Frame frame{.event = &event};
    frame.drawn = car.Draw(event.localUs, event.hostUs, event.bodyUs, event.stepS);
    frame.trace = car.Car().LastTrace();
    frames.push_back(frame);
  }
  return frames;
}

// A walker or an NPC (Moment::Body), as Runtime::PushRemote, PushNpcStates
// and ViewOf have today's sync::Track draw it.
struct BodyFrame {
  const Event *event{};
  sync::View view;
  std::uint64_t delayUs{};
};
inline std::vector<BodyFrame> ReplayBody(const Cut &cut) {
  sync::Track track;
  std::vector<BodyFrame> frames;
  for (const auto &event : cut.events) {
    if (!event.frame) {
      const auto &from = cut.driver[event.submitted];
      const auto &body = cut.bodies[event.submitted];
      proto::PlayerState state;
      state.player = from.player;
      state.seq = from.seq;
      state.timeUs = from.timeUs;
      state.position = from.position;
      state.orientation = from.orientation;
      state.velocity = from.velocity;
      state.stance = body.stance;
      state.flags = body.flags;
      track.Push(state, event.hostUs, body.recovered);
      continue;
    }
    if (track.Empty())
      continue;
    BodyFrame frame{.event = &event};
    frame.view = track.At(event.hostUs);
    frame.delayUs = track.DelayUs();
    frames.push_back(frame);
  }
  return frames;
}

// A street car, as Runtime::PushTrafficStates and TrafficOf draw it (as
// before 0.4.1, behind its own stream).
inline std::vector<Frame> ReplayStreet(const Cut &cut) {
  sync::VehicleTrack track;
  track.SetAsBefore(true);
  sync::Track pace;
  std::vector<Frame> frames;
  for (const auto &event : cut.events) {
    if (!event.frame) {
      const auto &state = cut.driver[event.submitted];
      track.Push(state);
      proto::PlayerState at;
      at.seq = state.seq;
      at.timeUs = state.timeUs;
      at.position = state.position;
      pace.Push(at, event.hostUs);
      continue;
    }
    if (track.Empty())
      continue;
    pace.At(event.hostUs);
    Frame frame{.event = &event};
    frame.drawn.delayUs = pace.DelayUs();
    frame.drawn.targetUs = event.hostUs - frame.drawn.delayUs;
    frame.drawn.view = track.Draw(event.localUs, frame.drawn.targetUs);
    frame.trace = track.LastTrace();
    frames.push_back(frame);
  }
  return frames;
}
} // namespace tandem::ride
