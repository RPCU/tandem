// The run record's frame file (tandem/run_frames.hpp): what is written is
// read back, NPCs' bodies sampled, a crash's last line left out.

#include "tandem/run_frames.hpp"

#include <doctest/doctest.h>

#include <cmath>
#include <optional>
#include <string>

using namespace tandem;

namespace {
constexpr std::uint32_t kNpcs = 1'000;
bool Near(const proto::Vec3 &a, const proto::Vec3 &b) {
  return std::hypot(a.x - b.x, a.y - b.y, a.z - b.z) < 0.0005f;
}
} // namespace

TEST_CASE("run record: a test game's, never a player's") {
  // A player's tandem.ini names neither key: no record, host or guest.
  CHECK(!runs::Records(false, std::nullopt));
  CHECK(runs::Records(true, std::nullopt));
  // A scenario that measures the game itself (ensure ROLE run_record=off).
  CHECK(!runs::Records(true, false));
  CHECK(runs::Records(false, true));
}

TEST_CASE("run frames: written, read back") {
  runs::Writer writer(kNpcs);
  constexpr std::uint64_t kNow = 250'000'000'000, kHost = 991'000'000'000;
  writer.Begin(1'766'000'000'123, kNow, "guest");
  writer.Add(runs::Car{.player = 1}); // in no frame yet: not said
  int cars = 0, bodies = 0, npcs = 0;
  for (std::uint64_t n = 0; n < 30; ++n) {
    const runs::Frame frame{.number = 7'000 + n,
                            .momentUs = kNow + n * 33'000,
                            .hostUs = kHost + n * 33'001,
                            .engineStepS = n == 3 ? -1.f : 0.033f,
                            .worldStepS = 0.0066f,
                            .dilation = 0.2f};
    writer.Add(frame);
    writer.Add(frame); // two updates of one engine frame
    const auto x = static_cast<float>(n);
    writer.Add(runs::Car{.player = 1,
                         .bodyDelayUs = 66'000,
                         .delayUs = 81'234,
                         .at = {-1105.9962f + x * 0.7f, 1882.7307f, 20.9658f},
                         .turn = {0.f, 0.f, 0.6f, 0.8f}});
    for (int twice = 0; twice < 2; ++twice) {
      writer.Add(runs::Body{
          .id = 1, .placement = 2, .wanted = {x, 2.f, 3.f}, .at = {x - 0.1f, 2.f, 3.5f}});
      writer.Add(runs::Body{.id = kNpcs + 4, .wanted = {5.f, x, 0.f}, .at = {5.f, x, 0.f}});
    }
  }
  writer.Placed(1, runs::Holder::Seat);
  writer.Placed(1, runs::Holder::Seat); // no change
  const auto text = writer.Take();
  CHECK(writer.Size() == 0);

  std::string error;
  const auto entries = runs::Read(text, error);
  CHECK(error.empty());
  REQUIRE(!entries.empty());
  CHECK(entries.front().wallMs == 1'766'000'000'123);
  CHECK(entries.front().frame.momentUs == kNow);
  CHECK(entries.front().role == "guest");
  std::uint64_t frames = 0;
  for (const auto &entry : entries) {
    using Kind = runs::Entry::Kind;
    const auto n = frames - 1;
    if (entry.kind == Kind::Frame) {
      CHECK(entry.frame.number == 7'000 + frames);
      CHECK(entry.frame.momentUs == kNow + frames * 33'000);
      CHECK(entry.frame.hostUs == kHost + frames * 33'001);
      CHECK(entry.frame.engineStepS == doctest::Approx(frames == 3 ? -1.f : 0.033f));
      CHECK(entry.frame.dilation == doctest::Approx(0.2f));
      ++frames;
    } else if (entry.kind == Kind::Car) {
      ++cars;
      CHECK(entry.car.bodyDelayUs == 66'000);
      CHECK(entry.car.delayUs == 81'234);
      CHECK(Near(entry.car.at, {-1105.9962f + static_cast<float>(n) * 0.7f, 1882.7307f, 20.9658f}));
      CHECK(entry.car.turn.r == doctest::Approx(0.8f));
    } else if (entry.kind == Kind::Body && entry.body.id == 1) {
      ++bodies;
      CHECK(entry.body.placement == 2);
      CHECK(Near(entry.body.wanted, {static_cast<float>(n), 2.f, 3.f}));
      CHECK(Near(entry.body.at, {static_cast<float>(n) - 0.1f, 2.f, 3.5f}));
    } else if (entry.kind == Kind::Body) {
      ++npcs;
      CHECK(Near(entry.body.wanted, {5.f, static_cast<float>(n), 0.f}));
    } else if (entry.kind == Kind::Placed) {
      CHECK(entry.body.id == 1);
      CHECK(entry.holder == runs::Holder::Seat);
    }
  }
  CHECK(frames == 30);
  CHECK(cars == 30);
  CHECK(bodies == 30); // every frame, once
  CHECK(npcs == 5);    // every 200 ms (each 7th frame)
  CHECK(entries.back().kind == runs::Entry::Kind::Placed);

  // A crash while writing: all but the line it cut.
  const auto cut = runs::Read(std::string_view(text).substr(0, text.size() - 3), error);
  CHECK(cut.size() == entries.size() - 1);
  CHECK(!error.empty());
  CHECK(runs::Read("something else\n", error).empty());
  CHECK(!error.empty());
}
