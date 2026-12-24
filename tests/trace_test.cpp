// Golden traces (tandem/trace.hpp, sim/golden.hpp): the file, a recorded
// session replayed through the same core with nothing changed, a change seen
// as a diff, and the traces kept in tests/data/traces replayed clean.

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/rigpose.hpp"
#include "tandem/sim/game.hpp"
#include "tandem/sim/golden.hpp"
#include "tandem/trace.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <filesystem>
#include <functional>
#include <unistd.h>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
std::filesystem::path TempDir(const std::string &name) {
  auto dir = std::filesystem::temp_directory_path() /
             ("tandem-" + std::to_string(getpid()) + "-trace-" + name);
  std::filesystem::remove_all(dir);
  std::filesystem::create_directories(dir);
  return dir;
}

std::vector<trace::Trace> LoadDir(const std::filesystem::path &dir) {
  std::vector<std::filesystem::path> files;
  for (const auto &entry : std::filesystem::directory_iterator(dir))
    if (entry.path().extension() == ".ttrace")
      files.push_back(entry.path());
  std::ranges::sort(files);
  std::vector<trace::Trace> traces;
  for (const auto &file : files) {
    std::string error;
    auto trace = trace::Load(file, error);
    REQUIRE_MESSAGE(trace, file.string() << ": " << error);
    traces.push_back(std::move(*trace));
  }
  return traces;
}

std::string Lines(const sim::GoldenResult &result) {
  std::string text;
  for (const auto &line : result.lines)
    text += line + "\n";
  return text;
}

// A simulated pair (sim.md), each endpoint traced.
std::vector<trace::Trace> RecordPair(const std::string &name, const char *host, const char *guest,
                                     std::uint64_t seed, double seconds) {
  const auto dir = TempDir(name);
  sim::Coverage coverage;
  const auto result = sim::RunPair({.hostPersona = host,
                                    .guestPersona = guest,
                                    .seed = seed,
                                    .seconds = seconds,
                                    .pace = 4.f,
                                    .timing = {.digest = 1000ms, .resyncCooldown = 2000ms},
                                    .playDir = "no-recordings",
                                    .traceDir = dir},
                                   coverage);
  REQUIRE(result.joined);
  auto traces = LoadDir(dir);
  std::filesystem::remove_all(dir);
  return traces;
}
} // namespace

TEST_CASE("trace: a file round-trips") {
  trace::Trace t;
  t.header.host = true;
  t.header.name = "Player 1";
  t.header.digestMs = 3000;
  t.header.startUs = 5'000'000'000;
  t.header.install.build = "0.0.0+test";
  t.entries.push_back({.kind = trace::Kind::Update, .atUs = 5'000'000'100});
  t.entries.push_back({.kind = trace::Kind::Net,
                       .atUs = 5'000'000'150,
                       .net = net::Event::Kind::Received,
                       .peer = 1,
                       .bytes = proto::Encode(proto::Ping{.sentUs = 42})});
  t.entries.push_back({.kind = trace::Kind::Events, .atUs = 5'000'000'200, .text = "Joined,"});
  t.entries.push_back({.kind = trace::Kind::Out,
                       .atUs = 5'000'000'210,
                       .peer = 2,
                       .bytes = proto::Encode(proto::Pong{})});
  t.entries.push_back({.kind = trace::Kind::Leave, .atUs = 5'000'001'000, .text = "bye"});
  std::string error;
  const auto back = trace::Decode(trace::Encode(t), error);
  REQUIRE_MESSAGE(back, error);
  CHECK(back->header.host);
  CHECK(back->header.name == "Player 1");
  CHECK(back->header.digestMs == 3000);
  CHECK(back->header.install.build == "0.0.0+test");
  REQUIRE(back->entries.size() == t.entries.size());
  for (std::size_t i = 0; i < t.entries.size(); ++i) {
    CHECK(back->entries[i].kind == t.entries[i].kind);
    CHECK(back->entries[i].atUs == t.entries[i].atUs);
    CHECK(back->entries[i].bytes == t.entries[i].bytes);
    CHECK(back->entries[i].text == t.entries[i].text);
  }
  // Cut short (a crash while writing): what was whole is kept.
  auto bytes = trace::Encode(t);
  bytes.resize(bytes.size() - 2);
  const auto cut = trace::Decode(bytes, error);
  REQUIRE(cut);
  CHECK(cut->truncated);
  CHECK(cut->entries.size() == t.entries.size() - 1);
  CHECK(trace::EventName(0) == "Joined");
}

TEST_CASE("trace: a simulated session replays clean through the core that recorded it") {
  const auto traces = RecordPair("pair", "companion", "companion", 1, 8.);
  REQUIRE(traces.size() == 2);
  const auto result = sim::ReplayGolden(traces);
  INFO(Lines(result));
  CHECK(result.diffs == 0);
  // Each Update read the clock as often as it did recorded: every decision
  // on time (a digest's round, a ping) met the reading it made, whatever
  // the machine's timing was (a reading handed to the next read sent a
  // digest an Update late, now and then, on CI).
  CHECK(result.clockOff == 0);
  CHECK(result.violations == 0);
  CHECK(result.pairFindings == 0);
  // Something happened: NPCs, states, digests both ways.
  for (const auto &t : traces) {
    trace::Replayer replay(t);
    replay.Wire().SetWireTap({}); // (the referee above saw it)
    replay.Run();
    CHECK(replay.Result().updates > 50);
    CHECK(replay.Result().recordedOut > 100);
    CHECK(replay.Result().unapplied == 0);
  }
}

TEST_CASE("trace: what the core would send differently is a diff") {
  auto traces = RecordPair("tamper", "speedrunner", "loner", 3, 4.);
  REQUIRE(traces.size() == 2);
  auto &host = traces[0].header.host ? traces[0] : traces[1];
  // A digest the host sent, as another core would have computed it.
  bool changed = false;
  for (auto &entry : host.entries) {
    if (entry.kind != trace::Kind::Out)
      continue;
    auto message = entry.Decoded();
    if (auto *digest = message ? std::get_if<proto::Digest>(&*message) : nullptr) {
      digest->world ^= 1;
      entry.bytes = proto::Encode(*message);
      changed = true;
      break;
    }
  }
  REQUIRE(changed);
  trace::Replayer replay(host);
  replay.Run();
  CHECK(replay.Result().diffCount >= 1);
  REQUIRE_FALSE(replay.Result().diffs.empty());
  CHECK(replay.Result().diffs.front().what.find("Digest") != std::string::npos);
}

// A machine that holds the game's thread inside a call (a busy runner,
// 2026-12-23: this suite went red on it): the readings the call made were
// kept from its last send on, and the replay stamped it milliseconds later.
TEST_CASE("trace: a call the machine held for 5 ms at each clock reading replays with its own "
          "stamps") {
  struct Held : net::ClockSource {
    std::uint64_t now = net::PeekNowUs();
    std::uint64_t Now() override { return now += 5'000; }
    // The time a send is recorded at: later than the reading that stamped it.
    std::uint64_t Peek() override { return now += 5'000; }
  };
  const Timing fast{.timeout = 1000ms, .takeover = 400ms};
  const auto port = test::NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, fast);
  REQUIRE_MESSAGE(host, error);
  trace::Recorder recorder(*host, {.note = "held"});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, fast);
  REQUIRE_MESSAGE(guest, error);
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(3s);
  while (host->Players().size() < 2 && std::chrono::steady_clock::now() < deadline) {
    host->Update(1ms);
    guest->Update(1ms);
  }
  REQUIRE(host->Players().size() == 2);
  {
    Held held;
    net::SetThreadClock(&held);
    host->SendNpcSpawn({.npc = 7, .record = 1});
    std::vector<rig::Bone> reference(24);
    auto pose = reference;
    const std::vector<float> rest(12, 0.25f);
    auto values = rest;
    for (int frame = 0; frame < 60; ++frame) {
      pose[5].translation.z = 0.004f * std::sin(static_cast<float>(frame) * 0.3f);
      values[4] = 0.5f + 0.5f * std::sin(static_cast<float>(frame) * 0.3f);
      host->SendRigPose(7, proto::kRigFace, 5, reference, pose);
      host->SendRigTracks(7, proto::kRigFace, 6, rest, values);
      held.now += static_cast<std::uint64_t>(frame % 7) * 1'000;
    }
    net::SetThreadClock(nullptr);
  }
  recorder.Detach();
  const auto recorded = recorder.Snapshot();
  trace::Replayer replay(recorded);
  replay.Run();
  INFO(replay.Result().Summary());
  for (const auto &diff : replay.Result().diffs)
    MESSAGE(diff.Line());
  CHECK(replay.Result().replayedOut >= 20);
  CHECK(replay.Result().Clean());
}

TEST_CASE("trace: a face's bones and tracks (SendRigPose, SendRigTracks) replay clean") {
  const Timing fast{.timeout = 1000ms, .takeover = 400ms};
  const auto port = test::NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, fast);
  REQUIRE_MESSAGE(host, error);
  trace::Recorder recorder(*host, {.note = "rig"});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, fast);
  REQUIRE_MESSAGE(guest, error);
  const auto pump = [&](const std::function<bool()> &done, std::chrono::milliseconds limit) {
    const auto deadline = std::chrono::steady_clock::now() + test::Patience(limit);
    while (std::chrono::steady_clock::now() < deadline) {
      host->Update(1ms);
      guest->Update(1ms);
      if (done())
        return true;
    }
    return false;
  };
  REQUIRE(pump([&] { return guest->IsJoined() && host->Players().size() == 2; }, 3s));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  REQUIRE(pump([&] { return guest->SharedNpcs().contains(7); }, 3s));
  // Bones and floats that are not round in any base: each bit kept.
  std::vector<rig::Bone> reference(24);
  for (std::size_t b = 0; b < reference.size(); ++b)
    reference[b].translation = {0.1f * static_cast<float>(b), -0.37f, 1.f / 3.f};
  auto pose = reference;
  const std::vector<float> rest(12, 0.25f);
  auto values = rest;
  const auto hash = rig::RigHash(std::vector<std::uint64_t>{4, 5, 6});
  for (int frame = 0; frame < 30; ++frame) {
    pose[5].translation.z = 0.004f * std::sin(static_cast<float>(frame) * 0.3f);
    pose[9].rotation.i = 0.02f * std::cos(static_cast<float>(frame) * 0.2f);
    values[4] = 0.5f + 0.5f * std::sin(static_cast<float>(frame) * 0.3f);
    host->SendRigPose(7, proto::kRigFace, hash, reference, pose);
    host->SendRigTracks(7, proto::kRigFace, hash + 1, rest, values);
    host->SendRigPose(55, proto::kRigFace, hash, reference, pose); // not shared: nothing
    pump([] { return false; }, 8ms);
  }
  recorder.Detach();
  const auto recorded = recorder.Snapshot();
  std::size_t invoked = 0, poses = 0, tracks = 0;
  for (const auto &entry : recorded.entries) {
    if (entry.kind == trace::Kind::Invoke &&
        (entry.text == "SendRigPose" || entry.text == "SendRigTracks"))
      ++invoked;
    if (entry.kind != trace::Kind::Out)
      continue;
    const auto message = entry.Decoded();
    poses += message && std::holds_alternative<proto::RigPose>(*message) ? 1 : 0;
    tracks += message && std::holds_alternative<proto::RigTracks>(*message) ? 1 : 0;
  }
  CHECK(invoked == 90);
  CHECK(poses >= 3);
  CHECK(tracks >= 3);
  // Replayed: the same frames, from the bones and floats as recorded.
  trace::Replayer replay(recorded);
  std::size_t replayedPoses = 0, replayedTracks = 0;
  replay.OnStep([&] {
    for (const auto &[to, message] : replay.StepSent()) {
      replayedPoses += std::holds_alternative<proto::RigPose>(message) ? 1 : 0;
      replayedTracks += std::holds_alternative<proto::RigTracks>(message) ? 1 : 0;
    }
  });
  replay.Run();
  INFO(replay.Result().Summary());
  for (const auto &diff : replay.Result().diffs)
    MESSAGE(diff.Line());
  CHECK(replay.Result().Clean());
  CHECK(replay.Result().unapplied == 0);
  CHECK(replay.Result().clockOff == 0);
  CHECK(replayedPoses == poses);
  CHECK(replayedTracks == tracks);
}

TEST_CASE("trace: scrubbed, the names are gone and the replay is the same") {
  auto traces = RecordPair("scrub", "companion", "companion", 5, 4.);
  trace::Scrub(traces, {.keepUs = 3'000'000});
  for (const auto &t : traces) {
    CHECK(t.header.name.starts_with("Player "));
    for (const auto &entry : t.entries)
      if (const auto message = entry.Decoded())
        if (const auto *roster = std::get_if<proto::Roster>(&*message))
          for (const auto &player : roster->players)
            CHECK(player.name.starts_with("Player "));
  }
  const auto result = sim::ReplayGolden(traces);
  INFO(Lines(result));
  CHECK(result.diffs == 0);
  CHECK(result.clockOff == 0);
}

TEST_CASE("trace: a seat token is never written whole, and a return still replays") {
  auto traces = RecordPair("seat", "partner", "partner", 6, 2.);
  std::size_t hellos = 0;
  for (const auto &t : traces)
    for (const auto &entry : t.entries)
      if (const auto message = entry.Decoded())
        if (const auto *hello = std::get_if<proto::Hello>(&*message)) {
          ++hellos;
          CHECK(hello->seat != 0);
          CHECK(hello->seat <= 0xFFFF);
        }
  CHECK(hellos == 2); // sent, and heard
  CHECK(sim::ReplayGolden(traces).Clean());
}

// The golden set: real sessions' traces (tests/data/traces/NAME/*.ttrace,
// one session a folder), each replayed through today's core.
TEST_CASE("trace: the golden traces replay clean") {
  const std::filesystem::path root = TANDEM_TEST_DATA "/traces";
  if (!std::filesystem::exists(root))
    return;
  std::vector<std::filesystem::path> sessions;
  for (const auto &entry : std::filesystem::directory_iterator(root))
    if (entry.is_directory())
      sessions.push_back(entry.path());
  std::ranges::sort(sessions);
  for (const auto &dir : sessions) {
    CAPTURE(dir.filename().string());
    const auto traces = LoadDir(dir);
    const auto result = sim::ReplayGolden(traces);
    INFO(Lines(result));
    CHECK(result.Clean());
  }
}
