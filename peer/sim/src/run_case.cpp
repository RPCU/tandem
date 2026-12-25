#include "tandem/sim/run_case.hpp"

#include "tandem/endpoint.hpp"
#include "tandem/interpolation.hpp"
#include "tandem/traffic.hpp"

#include <algorithm>
#include <cmath>
#include <filesystem>
#include <format>
#include <fstream>
#include <iostream>
#include <iterator>
#include <map>
#include <optional>
#include <sstream>
#include <utility>

namespace tandem::sim {
namespace {
double Apart(const proto::Vec3 &a, const proto::Vec3 &b) {
  return std::hypot(a.x - b.x, a.y - b.y, a.z - b.z);
}

using Key = std::pair<Mover, std::uint32_t>;

// What one event says moved, as the plugin hands it to its tracks
// (Runtime::PushRemote, PushRemoteVehicle, PushNpcStates, PushTrafficStates).
void Take(const SessionEvent &event, std::vector<std::pair<Key, Told>> &into) {
  if (const auto *body = std::get_if<events::RemoteState>(&event)) {
    into.push_back({{Mover::Player, body->state.player},
                    {.state = body->state, .recovered = body->recovered}});
  } else if (const auto *car = std::get_if<events::RemoteVehicle>(&event)) {
    proto::PlayerState state;
    state.player = car->vehicle.player;
    state.seq = car->vehicle.seq;
    state.timeUs = car->vehicle.timeUs;
    state.position = car->vehicle.position;
    state.orientation = car->vehicle.orientation;
    state.velocity = car->vehicle.velocity;
    into.push_back({{Mover::Car, car->vehicle.player}, {.state = state}});
  } else if (const auto *npcs = std::get_if<events::HostNpcStates>(&event)) {
    for (const auto &entry : npcs->states.npcs) {
      proto::PlayerState state;
      state.seq = npcs->states.seq;
      state.timeUs = npcs->states.timeUs;
      state.position = entry.position;
      state.orientation = sync::FromYaw(entry.yaw);
      state.velocity = entry.velocity;
      into.push_back({{Mover::Npc, entry.npc}, {.state = state}});
    }
  } else if (const auto *street = std::get_if<events::TrafficMoved>(&event)) {
    for (const auto &entry : street->states.cars) {
      const auto unpacked = traffic::Unpack(entry);
      proto::PlayerState state;
      state.seq = street->states.seq;
      state.timeUs = street->states.timeUs;
      state.position = unpacked.position;
      state.orientation = unpacked.orientation;
      state.velocity = unpacked.velocity;
      into.push_back({{Mover::Street, entry.id}, {.state = state}});
    }
  }
}

std::int64_t Tenths(float metres) { return std::llround(static_cast<double>(metres) * 1e4); }

struct Shown {
  std::uint64_t localUs{}, hostUs{}, bodyDelayUs{};
  std::int64_t stepUs{-1};
};

// The frames the thing was asked for in: a car's own draws, a player's
// body's; an NPC's body is written now and then only, and a street car's
// never: every frame.
std::vector<Shown> FramesFor(const Moved &thing, const std::vector<runs::Entry> &entries) {
  std::vector<Shown> frames;
  std::uint64_t last = 0;
  for (const auto &entry : entries) {
    const bool own = thing.mover == Mover::Car
                         ? entry.kind == runs::Entry::Kind::Car && entry.car.player == thing.id
                     : thing.mover == Mover::Player
                         ? entry.kind == runs::Entry::Kind::Body && entry.body.id == thing.id
                         : entry.kind == runs::Entry::Kind::Frame;
    if (!own || entry.frame.number == last)
      continue;
    last = entry.frame.number;
    const float step = entry.frame.engineStepS;
    frames.push_back(
        {.localUs = entry.frame.momentUs,
         .hostUs = entry.frame.hostUs,
         .bodyDelayUs = entry.kind == runs::Entry::Kind::Car ? entry.car.bodyDelayUs : 0,
         .stepUs = step < 0.f ? -1 : std::llround(static_cast<double>(step) * 1e6)});
  }
  return frames;
}
} // namespace

std::string_view NameOf(Mover mover) {
  constexpr std::string_view kNames[] = {"player", "npc", "car", "street"};
  return kNames[static_cast<std::size_t>(mover)];
}

double Moved::Seconds() const {
  return states.empty() ? 0.0
                        : static_cast<double>(states.back().hostUs - states.front().hostUs) / 1e6;
}
double Moved::Metres() const {
  double metres = 0;
  for (std::size_t n = 1; n < states.size(); ++n)
    metres += Apart(states[n].state.position, states[n - 1].state.position);
  return metres;
}
double Moved::Fastest() const {
  double fastest = 0;
  for (const auto &told : states)
    fastest = std::max(fastest, Apart(told.state.velocity, {}));
  return fastest;
}

Heard HeardIn(const trace::Trace &trace) {
  std::map<Key, Moved> things;
  std::vector<std::pair<Key, Told>> step;
  Heard heard;
  trace::Replayer replay(trace);
  replay.OnEvents([&](const std::vector<SessionEvent> &events) {
    for (const auto &event : events)
      Take(event, step);
  });
  // After the step, not in it: its readings are the endpoint's own.
  replay.OnStep([&] {
    if (step.empty())
      return;
    const auto now = replay.Wire().PeekHostNowUs();
    if (heard.startUs == 0)
      heard.startUs = now;
    for (auto &[key, told] : step) {
      auto &thing = things[key];
      thing.mover = key.first;
      thing.id = key.second;
      told.hostUs = now;
      thing.states.push_back(std::move(told));
    }
    step.clear();
  });
  replay.Run();
  heard.report = replay.Result();
  std::vector<std::pair<double, Moved>> sorted;
  for (auto &[key, thing] : things)
    sorted.emplace_back(thing.Metres(), std::move(thing));
  std::ranges::stable_sort(sorted, [](const auto &a, const auto &b) { return a.first > b.first; });
  for (auto &[metres, thing] : sorted)
    heard.things.push_back(std::move(thing));
  return heard;
}

std::optional<std::uint64_t> HostAtWall(const std::vector<runs::Entry> &entries,
                                        std::uint64_t wallMs) {
  // A frame before the clocks met says 0 for the host's.
  const auto clock = std::ranges::find_if(entries, [](const runs::Entry &entry) {
    return entry.kind == runs::Entry::Kind::Frame && entry.frame.hostUs != 0;
  });
  if (clock == entries.end())
    return std::nullopt;
  const auto &begin = entries.front();
  return begin.frame.momentUs + (wallMs - begin.wallMs) * 1'000 +
         (clock->frame.hostUs - clock->frame.momentUs);
}

std::string CaseOf(const Moved &thing, const std::vector<runs::Entry> &entries,
                   const CaseOptions &options, std::string &error) {
  std::vector<const Told *> states;
  for (const auto &told : thing.states)
    if (told.hostUs >= options.fromUs && told.hostUs < options.toUs)
      states.push_back(&told);
  if (states.size() < 2) {
    error = "it was not told to move in that time";
    return {};
  }
  auto frames = FramesFor(thing, entries);
  if (entries.empty()) {
    const auto apart = 1e6 / std::max(options.fps, 1.0);
    const auto first = states.front()->hostUs, last = states.back()->hostUs;
    for (double at = 0; first + static_cast<std::uint64_t>(at) < last; at += apart) {
      const auto us = first + static_cast<std::uint64_t>(at);
      frames.push_back({.localUs = us, .hostUs = us, .stepUs = std::llround(apart)});
    }
  }
  std::erase_if(frames, [&](const Shown &frame) {
    return frame.hostUs < options.fromUs || frame.hostUs >= options.toUs ||
           frame.hostUs < states.front()->hostUs;
  });
  if (frames.empty()) {
    error = "this game drew no frame of it in that time";
    return {};
  }
  const bool body = thing.mover == Mover::Player || thing.mover == Mover::Npc;
  std::string text =
      std::format("tandem-ride 1\nkind {}\nwhat {}\ncut\n", NameOf(thing.mover), options.what);
  // Each kind of line counts from the one before; all from just before the
  // first stamp, and every place from the first.
  const auto base = std::min(states.front()->state.timeUs, states.front()->hostUs) - 1'000;
  const auto since = [](std::uint64_t now, std::uint64_t &then) {
    return static_cast<std::int64_t>(now - std::exchange(then, now));
  };
  std::uint64_t then = base;
  std::int64_t at[3]{Tenths(states.front()->state.position.x),
                     Tenths(states.front()->state.position.y),
                     Tenths(states.front()->state.position.z)};
  for (const auto *told : states) {
    const auto &state = told->state;
    text += std::format("D {}", since(state.timeUs, then));
    const float place[3]{state.position.x, state.position.y, state.position.z};
    for (int axis = 0; axis < 3; ++axis) {
      const auto now = Tenths(place[axis]);
      text += std::format(" {}", now - std::exchange(at[axis], now));
    }
    for (const float speed : {state.velocity.x, state.velocity.y, state.velocity.z})
      text += std::format(" {}", std::llround(static_cast<double>(speed) * 100));
    for (const float part :
         {state.orientation.i, state.orientation.j, state.orientation.k, state.orientation.r})
      text += std::format(" {}", Tenths(part));
    if (body)
      text += std::format(" {} {} {}", state.stance, state.flags, told->recovered ? 1 : 0);
    text += '\n';
  }
  // A state that came by a frame's moment was there for it.
  std::uint64_t came = base;
  std::optional<std::uint64_t> local;
  std::int64_t firstOffset = 0;
  auto next = states.begin();
  const auto arrive = [&](std::uint64_t byUs) {
    for (; next != states.end() && (*next)->hostUs <= byUs; ++next)
      text += std::format("A {} 1\n", since((*next)->hostUs, came));
  };
  for (const auto &frame : frames) {
    arrive(frame.hostUs);
    // Its own clock on the case's: apart from the host's only by what the
    // offset between them changed since the first frame.
    const auto offset = static_cast<std::int64_t>(frame.hostUs - frame.localUs);
    if (!local) {
      firstOffset = offset;
      local = base - static_cast<std::uint64_t>(offset);
    }
    text += std::format("F {} {} {} {}\n", since(frame.localUs, *local), offset - firstOffset,
                        frame.stepUs, frame.bodyDelayUs);
  }
  arrive(UINT64_MAX);
  return text;
}

int RunCaseMain(const std::vector<std::string> &args) {
  std::string file, framesFile, out, thingName;
  CaseOptions options;
  double from = -1, to = -1;
  std::uint64_t wallFromMs = 0, wallToMs = 0;
  bool list = false;
  for (std::size_t n = 0; n < args.size(); ++n) {
    const auto &flag = args[n];
    const bool more = n + 1 < args.size();
    if (flag == "--list")
      list = true;
    else if (flag == "--frames" && more)
      framesFile = args[++n];
    else if (flag == "--out" && more)
      out = args[++n];
    else if (flag == "--thing" && more)
      thingName = args[++n];
    else if (flag == "--what" && more)
      options.what = args[++n];
    else if (flag == "--from" && more)
      from = std::stod(args[++n]);
    else if (flag == "--to" && more)
      to = std::stod(args[++n]);
    else if (flag == "--fps" && more)
      options.fps = std::stod(args[++n]);
    else if (flag == "--wall-from" && more)
      wallFromMs = std::stoull(args[++n]);
    else if (flag == "--wall-to" && more)
      wallToMs = std::stoull(args[++n]);
    else if (!flag.starts_with("--") && file.empty())
      file = flag;
    else {
      std::cerr << "tandem-peer: run-case: " << flag << "?\n";
      return 2;
    }
  }
  if (file.empty() || (!list && (out.empty() || thingName.empty()))) {
    std::cerr << "tandem-peer run-case TRACE.ttrace [--frames F.tframes] --list | --thing KIND:ID "
                 "--out FILE [--what TEXT] [--from S] [--to S] [--wall-from MS --wall-to MS] "
                 "[--fps N]\n";
    return 2;
  }
  std::string error;
  const auto trace = trace::Load(file, error);
  if (!trace) {
    std::cerr << "tandem-peer: " << file << ": " << error << '\n';
    return 2;
  }
  std::vector<runs::Entry> frames;
  if (framesFile.empty()) {
    auto beside = std::filesystem::path(file).replace_extension(".tframes");
    if (std::filesystem::exists(beside))
      framesFile = beside.string();
  }
  if (!framesFile.empty()) {
    std::ifstream in(framesFile, std::ios::binary);
    std::ostringstream text;
    text << in.rdbuf();
    frames = runs::Read(text.str(), error);
    if (frames.empty()) {
      std::cerr << "tandem-peer: " << framesFile << ": " << error << '\n';
      return 2;
    }
  }
  const auto heard = HeardIn(*trace);
  if (heard.things.empty()) {
    std::cerr << "tandem-peer: " << file << ": nothing was told to move\n";
    return 1;
  }
  // The scenario's time in the session: the wall clock against our moments
  // (the frame file's first line), our moments against the host's clock.
  auto zero = heard.startUs;
  if (wallFromMs != 0 && !frames.empty()) {
    const auto begun = HostAtWall(frames, wallFromMs);
    if (!begun) {
      std::cerr << "tandem-peer: " << framesFile << ": no frame in it knew the host's clock\n";
      return 1;
    }
    zero = std::max(zero, *begun);
    options.toUs = wallToMs != 0 ? HostAtWall(frames, wallToMs).value_or(UINT64_MAX) : UINT64_MAX;
  }
  options.fromUs = zero;
  if (from >= 0)
    options.fromUs = zero + static_cast<std::uint64_t>(from * 1e6);
  if (to >= 0)
    options.toUs = zero + static_cast<std::uint64_t>(to * 1e6);
  if (list) {
    std::cout << std::format(
        "{}: {}, {:.0f} s, {} frames{}\n", file, trace->header.host ? "host" : "guest",
        static_cast<double>(trace->DurationUs()) / 1e6,
        std::ranges::count(frames, runs::Entry::Kind::Frame, &runs::Entry::kind),
        heard.report.undecodable
            ? std::format(", {} messages of another protocol", heard.report.undecodable)
            : "");
    for (const auto &thing : heard.things) {
      Moved within{.mover = thing.mover, .id = thing.id, .states = {}};
      for (const auto &told : thing.states)
        if (told.hostUs >= options.fromUs && told.hostUs < options.toUs)
          within.states.push_back(told);
      if (within.states.size() < 2)
        continue;
      const auto seconds = [&](std::uint64_t us) {
        return (static_cast<double>(us) - static_cast<double>(zero)) / 1e6;
      };
      std::cout << std::format("  {}:{}  {} states, {:.1f} to {:.1f} s, {:.0f} m, {:.1f} m/s at "
                               "most\n",
                               NameOf(within.mover), within.id, within.states.size(),
                               seconds(within.states.front().hostUs),
                               seconds(within.states.back().hostUs), within.Metres(),
                               within.Fastest());
    }
    return 0;
  }
  for (const auto &thing : heard.things) {
    if (std::format("{}:{}", NameOf(thing.mover), thing.id) != thingName)
      continue;
    const auto text = CaseOf(thing, frames, options, error);
    if (text.empty()) {
      std::cerr << "tandem-peer: " << thingName << ": " << error << '\n';
      return 1;
    }
    std::ofstream written(out, std::ios::binary | std::ios::trunc);
    written << text;
    if (!written) {
      std::cerr << "tandem-peer: cannot write " << out << '\n';
      return 1;
    }
    std::cout << std::format("run-case: {} ({} lines{})\n", out, std::ranges::count(text, '\n'),
                             frames.empty() ? ", its frames made up" : "");
    return 0;
  }
  std::cerr << "tandem-peer: no " << thingName << " in " << file << " (--list)\n";
  return 1;
}
} // namespace tandem::sim
