#pragma once

// A run's frame file (.tframes; docs/architecture/recordings.md, "The run
// record"): what the wire trace beside it (tandem/trace.hpp) cannot say, one
// line each: every frame of this game, where a partner's car was drawn, and
// where the bodies of ours stood against where the stream had them. With
// the trace's arrivals, the frames are all a sync::Track or VehicleTrack is
// given: what a player saw is drawn again offline, whatever moved.
//
// Text: a version line, then
//   T wall_ms moment_us role            the session began
//   F frame moment_us host_us engine_step_us world_step_us dilation
//   C player body_delay_us delay_us x y z qi qj qk qr
//   B id placement  x y z (the stream's)  dx dy dz (the body less it)
//   P id why                            placed by something else, or again (0)
// Moments are this game's clock, places 0.1 mm, turns and dilation 1e-4.
// F's moment and frame, and C's and B's places, are differences from the
// line of its kind (and id) before. A line cut short (a crash) ends it.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::runs {
// Whether a game records its runs: what tandem.ini's run_record says, else
// only a test game (test = on, which tools/game.sh role host|join|off and
// tools/instance.sh role write; off by default, never a player's).
constexpr bool Records(bool test, std::optional<bool> written) { return written.value_or(test); }

// Why a body is not the stream's to move now (Placed).
enum class Holder : std::uint8_t { Stream = 0, Seat = 1, Ride = 2, Held = 3 };

struct Frame {
  std::uint64_t number{};   // the engine's
  std::uint64_t momentUs{}; // as it began (net::NowUs)
  std::uint64_t hostUs{};   // the same on the host's clock (0: none)
  // The engine's own step and the world's, in seconds, and the world's time
  // dilation; below 0: not read.
  float engineStepS{-1.f}, worldStepS{}, dilation{-1.f};
};
struct Car {
  proto::PlayerId player{};
  std::uint64_t bodyDelayUs{}; // its driver's body's (the delay's floor)
  std::uint64_t delayUs{};
  proto::Vec3 at;
  proto::Quat turn;
};
struct Body {
  std::uint32_t id{}; // a player, or an NPC's puppet number
  std::uint8_t placement{};
  proto::Vec3 wanted; // where the stream has it
  proto::Vec3 at;     // where it stands
};

// Builds the lines; not thread safe (the plugin's run_record.cpp holds the
// lock). Bodies from `slowFrom` on (NPCs) are written every kSlowUs at most.
class Writer {
public:
  static constexpr std::uint64_t kSlowUs = 200'000;
  explicit Writer(std::uint32_t slowFrom) : m_slowFrom(slowFrom) {}
  void Begin(std::uint64_t wallMs, std::uint64_t momentUs, std::string_view role);
  void Add(const Frame &frame); // the same number again: nothing
  void Add(const Car &car);
  void Add(const Body &body);
  void Placed(std::uint32_t id, Holder holder); // on a change
  std::size_t Size() const { return m_text.size(); }
  std::string Take();

private:
  struct Cell {
    std::int64_t x{}, y{}, z{};
  };
  struct Last {
    Cell at;
    std::uint64_t frame{}, momentUs{};
    Holder holder{Holder::Stream};
  };
  void Move(Cell &last, const proto::Vec3 &to);
  void Number(std::int64_t value);

  std::uint32_t m_slowFrom;
  std::string m_text;
  std::uint64_t m_frame{}, m_momentUs{};
  std::map<proto::PlayerId, Last> m_cars;
  std::map<std::uint32_t, Last> m_bodies;
};

struct Entry {
  enum class Kind : std::uint8_t { Begin, Frame, Car, Body, Placed } kind{};
  std::uint64_t wallMs{};
  std::string role;
  runs::Frame frame; // the frame it is in, for every kind
  runs::Car car;
  runs::Body body;
  Holder holder{};
};
// The file's text back; stops at the first line it cannot read, `error` then
// says which (a crash's last line: what came before it is good).
std::vector<Entry> Read(std::string_view text, std::string &error);
} // namespace tandem::runs
