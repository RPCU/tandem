// Devices and world objects (docs/architecture/devices.md): the session's
// record on its own, then a real host and real guests over loopback UDP,
// in one process. The "game" of each side is played by the test: it reports
// what its devices are and applies what it hears.

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/devices.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/props.hpp"

#include <doctest/doctest.h>

#include <cmath>

#include <functional>
#include <map>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
using test::NextPort;

constexpr std::uint64_t kDoor = 0x1122334455667788ULL, kDoorClass = 0xD00Dull;
constexpr std::uint64_t kLift = 0x99AABBCCDDEEFF00ULL, kLiftClass = 0x11F7ull;

proto::DeviceState Door(std::uint16_t flags, proto::PlayerId by = proto::kNoPlayer) {
  return {.entity = kDoor,
          .cls = kDoorClass,
          .status = proto::kDeviceOn,
          .flags = flags,
          .value = proto::kDeviceNoValue,
          .by = by};
}

proto::DeviceUse UseDoor(std::uint16_t flags) {
  return {.entity = kDoor, .cls = kDoorClass, .status = proto::kDeviceOn, .flags = flags};
}

bool Pump(std::vector<Endpoint *> endpoints,
          const std::function<bool(std::size_t, const std::vector<SessionEvent> &)> &done,
          std::chrono::milliseconds limit = 3s) {
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(limit);
  bool finished = false;
  while (!finished && std::chrono::steady_clock::now() < deadline)
    for (std::size_t i = 0; i < endpoints.size(); ++i)
      finished = done(i, endpoints[i]->Update(1ms)) || finished;
  return finished;
}

// What a game does with the device events of its endpoint. A guest's copy
// of each device follows the host's word; the host's game makes its own
// device what a guest asked (unless `refuse`: the game would not, a sealed
// door) and reports what it is now, as scripts/tandem/Devices.reds does.
struct Game {
  Endpoint *endpoint{};
  std::map<devices::Key, devices::What> world; // our game's own devices
  bool refuse{};
  // Behind its loading screen: questions wait for it to play (Answer).
  bool loading{};
  std::vector<proto::DeviceState> waiting;
  int words{}, quiet{}, asked{}, requested{}, resets{}, resyncs{};

  void Answer(const proto::DeviceState &question) {
    const auto key = devices::KeyOf(question);
    if (const auto it = world.find(key); it != world.end())
      endpoint->ReportDevice({.entity = key.entity,
                              .cls = key.cls,
                              .status = it->second.status,
                              .flags = it->second.flags,
                              .value = it->second.value});
  }
  void Plays() {
    loading = false;
    for (const auto &question : std::exchange(waiting, {}))
      Answer(question);
  }
  proto::PlayerId lastBy{};

  void See(const std::vector<SessionEvent> &events) {
    for (const auto &event : events) {
      if (const auto *word = std::get_if<events::HostDevice>(&event)) {
        ++words;
        quiet += word->state.how == proto::kDeviceQuiet ? 1 : 0;
        lastBy = word->state.by;
        world[devices::KeyOf(word->state)] = devices::WhatOf(word->state);
      } else if (const auto *ask = std::get_if<events::DeviceAsked>(&event)) {
        ++asked;
        // Our game has it: this is what it is here.
        if (loading)
          waiting.push_back(ask->state);
        else
          Answer(ask->state);
      } else if (const auto *use = std::get_if<events::DeviceRequested>(&event)) {
        ++requested;
        const auto key = devices::KeyOf(use->use);
        if (!refuse)
          world[key] = devices::WhatOf(use->use);
        const auto &now = world[key];
        endpoint->ReportDevice({.entity = key.entity,
                                .cls = key.cls,
                                .status = now.status,
                                .flags = now.flags,
                                .value = now.value,
                                .by = use->use.player});
      } else if (std::holds_alternative<events::DevicesReset>(event)) {
        ++resets;
      } else if (const auto *resync = std::get_if<events::Resync>(&event)) {
        resyncs += (resync->domains & proto::kDomainDevices) ? 1 : 0;
      }
    }
  }
};

constexpr Timing kQuick{.digest = 100ms, .resyncCooldown = 200ms};

struct Session {
  std::unique_ptr<Endpoint> host, a, b;
  Game hostGame, aGame, bGame;

  std::vector<Endpoint *> All() const {
    std::vector<Endpoint *> out{host.get()};
    if (a)
      out.push_back(a.get());
    if (b)
      out.push_back(b.get());
    return out;
  }
  // The endpoints in All()'s order see their events.
  bool Run(const std::function<bool()> &done, std::chrono::milliseconds limit = 3s) {
    return Pump(
        All(),
        [&](std::size_t i, const auto &events) {
          Game *games[] = {&hostGame, a ? &aGame : &bGame, &bGame};
          games[i]->See(events);
          return done();
        },
        limit);
  }
  void RunFor(std::chrono::milliseconds time) {
    Run([] { return false; }, time);
  }
};

Session Start(bool two, Timing timing = kQuick) {
  const auto port = NextPort();
  std::string error;
  Session s;
  s.host = Endpoint::Host({"host"}, port, error, timing);
  s.a = Endpoint::Join({"a"}, "127.0.0.1", port, error, timing);
  if (two)
    s.b = Endpoint::Join({"b"}, "127.0.0.1", port, error, timing);
  REQUIRE((s.host && s.a && (!two || s.b)));
  s.hostGame.endpoint = s.host.get();
  s.aGame.endpoint = s.a.get();
  s.bGame.endpoint = s.b.get();
  REQUIRE(s.Run([&] {
    return s.a->Players().size() == (two ? 3u : 2u) && (!two || s.b->Players().size() == 3u);
  }));
  return s;
}

const devices::Key kDoorKey{kDoor, kDoorClass};
} // namespace

TEST_CASE("the device record counts changes, not repeats") {
  devices::Ledger ledger;
  const auto first = ledger.Report(Door(0));
  REQUIRE(first);
  CHECK(first->revision == 1);
  CHECK_FALSE(ledger.Report(Door(0)));
  // Who says it again does not make it a change.
  CHECK_FALSE(ledger.Report(Door(0, 3)));
  const auto opened = ledger.Report(Door(proto::kDeviceOpen, 2));
  REQUIRE(opened);
  CHECK(opened->revision == 2);
  CHECK(opened->by == 2);
  CHECK(ledger.Size() == 1);
  REQUIRE(ledger.Find(kDoorKey));
  CHECK(ledger.Find(kDoorKey)->flags == proto::kDeviceOpen);
}

TEST_CASE("a request stands when nobody else changed the device since the asker saw it") {
  devices::Ledger ledger;
  using Verdict = devices::Ledger::Verdict;
  auto use = UseDoor(proto::kDeviceOpen);
  use.player = 2;
  // Unknown to the session: granted, our game says what it is.
  CHECK(ledger.Judge(use) == Verdict::Grant);
  ledger.Report(Door(0)); // revision 1, closed
  use.seen = 1;
  CHECK(ledger.Judge(use) == Verdict::Grant);
  ledger.Report(Door(proto::kDeviceOpen, 2)); // revision 2, by player 2
  CHECK(ledger.Judge(use) == Verdict::Same);
  // Player 3 saw revision 1 and locks it: player 2 was first.
  auto late = UseDoor(proto::kDeviceLocked);
  late.player = 3;
  late.seen = 1;
  CHECK(ledger.Judge(late) == Verdict::Stale);
  // Player 2 closes it again before hearing of its own change: its own.
  auto again = UseDoor(0);
  again.player = 2;
  again.seen = 1;
  CHECK(ledger.Judge(again) == Verdict::Grant);
  late.seen = 2;
  CHECK(ledger.Judge(late) == Verdict::Grant);
}

TEST_CASE("a guest's copy takes the host's word once, and never an older one") {
  devices::Ledger host, guest;
  const auto first = *host.Report(Door(0));
  const auto second = *host.Report(Door(proto::kDeviceOpen, 2));
  CHECK(guest.Accept(second));
  CHECK_FALSE(guest.Accept(second)); // a repeat
  CHECK_FALSE(guest.Accept(first));  // older
  auto quiet = second;
  quiet.how = proto::kDeviceQuiet; // the same record, sent again in a resync
  CHECK_FALSE(guest.Accept(quiet));
  CHECK(guest.Digest() == host.Digest());
  host.Report({.entity = kLift, .cls = kLiftClass, .status = proto::kDeviceOn, .value = 3});
  CHECK(guest.Digest() != host.Digest());
}

TEST_CASE("the record is bounded") {
  devices::Ledger ledger;
  for (std::uint64_t i = 1; i <= devices::kMaxDevices; ++i)
    REQUIRE(ledger.Report({.entity = i, .cls = 1}));
  CHECK_FALSE(ledger.Report({.entity = devices::kMaxDevices + 1, .cls = 1}));
  proto::DeviceUse use{.entity = devices::kMaxDevices + 2, .cls = 1, .flags = proto::kDeviceOpen};
  CHECK(ledger.Judge(use) == devices::Ledger::Verdict::Full);
  // What it knows still changes.
  CHECK(ledger.Report({.entity = 1, .cls = 1, .flags = proto::kDeviceOpen}));
}

TEST_CASE("the device digest check asks after two differences in a row, then waits") {
  devices::DigestCheck check(1'000'000);
  const proto::DeviceDigest host{.count = 2, .hash = 7}, ours{.count = 1, .hash = 3};
  CHECK_FALSE(check.Compare(host, ours, 1'000));
  CHECK_FALSE(check.Compare(host, host, 2'000)); // it was a race
  CHECK_FALSE(check.Compare(host, ours, 3'000));
  CHECK(check.Compare(host, ours, 4'000));
  CHECK_FALSE(check.Compare(host, ours, 5'000));
  CHECK_FALSE(check.Compare(host, ours, 6'000)); // asked: cooling down
  CHECK(check.Compare(host, ours, 1'100'000));
  CHECK(check.Requests() == 2);
}

TEST_CASE("a door the host opens opens for every guest, and for a late joiner quietly") {
  auto s = Start(false);
  s.hostGame.world[kDoorKey] = {proto::kDeviceOn, proto::kDeviceOpen, proto::kDeviceNoValue};
  s.host->ReportDevice(Door(proto::kDeviceOpen, s.host->You()));
  REQUIRE(s.Run([&] { return s.aGame.words == 1; }));
  CHECK(s.aGame.quiet == 0); // it just happened: played the game's way
  CHECK(s.aGame.world[kDoorKey].flags == proto::kDeviceOpen);
  // Said again: nothing new for anyone.
  s.host->ReportDevice(Door(proto::kDeviceOpen, s.host->You()));
  s.RunFor(100ms);
  CHECK(s.aGame.words == 1);

  // Someone joins later: the door as it is, set, not played.
  std::string error;
  s.b = Endpoint::Join({"b"}, "127.0.0.1", s.host->LocalPort(), error, kQuick);
  REQUIRE(s.b);
  s.bGame.endpoint = s.b.get();
  REQUIRE(s.Run([&] { return s.bGame.words == 1; }));
  CHECK(s.bGame.quiet == 1);
  CHECK(s.bGame.world[kDoorKey].flags == proto::kDeviceOpen);
  // Everyone's record is the host's: the digests find nothing to fix.
  s.RunFor(400ms);
  CHECK(s.a->Devices().Digest() == s.host->Devices().Digest());
  CHECK(s.b->Devices().Digest() == s.host->Devices().Digest());
  CHECK(s.a->DeviceChecks().Requests() == 0);
  CHECK(s.b->DeviceChecks().Requests() == 0);
}

TEST_CASE("a guest operates a device: the host's game follows and everyone hears who did it") {
  auto s = Start(true);
  s.a->UseDevice(UseDoor(proto::kDeviceOpen));
  REQUIRE(s.Run([&] { return s.aGame.words == 1 && s.bGame.words == 1; }));
  CHECK(s.hostGame.requested == 1);
  CHECK(s.hostGame.world[kDoorKey].flags == proto::kDeviceOpen);
  CHECK(s.bGame.world[kDoorKey].flags == proto::kDeviceOpen);
  CHECK(s.bGame.lastBy == s.a->You());
  CHECK(s.host->DeviceStale() == 0);
  // What the session has already is not asked again.
  s.b->UseDevice(UseDoor(proto::kDeviceOpen));
  s.RunFor(100ms);
  CHECK(s.hostGame.requested == 1);
}

TEST_CASE("two guests operate one device at once: the first wins, the other gets it back") {
  auto s = Start(true);
  s.hostGame.world[kDoorKey] = {proto::kDeviceOn, 0, proto::kDeviceNoValue};
  s.host->ReportDevice(Door(0));
  REQUIRE(s.Run([&] { return s.aGame.words == 1 && s.bGame.words == 1; }));
  // Both saw revision 1: a opens it, b locks it, within a ping.
  s.a->UseDevice(UseDoor(proto::kDeviceOpen));
  s.b->UseDevice(UseDoor(proto::kDeviceLocked));
  REQUIRE(s.Run(
      [&] { return s.host->DeviceStale() == 1 && s.aGame.words >= 2 && s.bGame.words >= 2; }));
  CHECK(s.hostGame.requested == 1);
  // Whichever reached the host first: the door is that for everyone (the
  // other's own copy changed at once; the host's word puts it back).
  const auto won = s.hostGame.world[kDoorKey].flags;
  CHECK((won == proto::kDeviceOpen || won == proto::kDeviceLocked));
  CHECK(s.aGame.world[kDoorKey].flags == won);
  CHECK(s.bGame.world[kDoorKey].flags == won);
  s.RunFor(100ms);
  CHECK(s.a->Devices().Digest() == s.host->Devices().Digest());
  CHECK(s.b->Devices().Digest() == s.host->Devices().Digest());
  // Having seen it, the next request of either stands.
  s.b->UseDevice(UseDoor(0));
  REQUIRE(s.Run([&] { return s.hostGame.requested == 2 && s.aGame.world[kDoorKey].flags == 0; }));
  CHECK(s.host->DeviceStale() == 1);
}

TEST_CASE("a request the host's game refuses comes back to the asker, though nothing changed") {
  auto s = Start(false);
  s.hostGame.world[kDoorKey] = {proto::kDeviceOn, proto::kDeviceSealed, proto::kDeviceNoValue};
  s.host->ReportDevice(Door(proto::kDeviceSealed));
  REQUIRE(s.Run([&] { return s.aGame.words == 1; }));
  s.hostGame.refuse = true;                           // sealed: the game will not open it
  s.aGame.world[kDoorKey].flags = proto::kDeviceOpen; // the guest's copy did, at once
  s.a->UseDevice(UseDoor(proto::kDeviceOpen));
  REQUIRE(s.Run([&] { return s.aGame.words == 2; }));
  CHECK(s.aGame.world[kDoorKey].flags == proto::kDeviceSealed);
  CHECK(s.host->Devices().Find(kDoorKey)->revision == 1);
}

TEST_CASE("a device that comes into a guest's world: the host says what it is when they differ") {
  auto s = Start(false);
  // The host's save has the lift on floor 3; the guest's has it on 0.
  const devices::Key lift{kLift, kLiftClass};
  s.hostGame.world[lift] = {proto::kDeviceOn, 0, 3};
  s.a->AskDevice({.entity = kLift, .cls = kLiftClass, .status = proto::kDeviceOn, .value = 0});
  REQUIRE(s.Run([&] { return s.aGame.words == 1; }));
  CHECK(s.hostGame.asked == 1);
  CHECK(s.aGame.world[lift].value == 3);
  CHECK(s.aGame.quiet == 1); // it was like that: set, not played
  // Now known: the guest's game is told again without asking anyone (its
  // copy streamed out and in again, back at what its own save had).
  s.a->AskDevice({.entity = kLift, .cls = kLiftClass, .status = proto::kDeviceOn, .value = 0});
  REQUIRE(s.Run([&] { return s.aGame.words == 2; }));
  CHECK(s.aGame.quiet == 2);
  CHECK(s.hostGame.asked == 1);
  // The same as the session's: nothing to say.
  s.a->AskDevice({.entity = kLift, .cls = kLiftClass, .status = proto::kDeviceOn, .value = 3});
  s.RunFor(100ms);
  CHECK(s.aGame.words == 2);
  // A device the host's game does not have: no answer, the guest keeps its own.
  s.a->AskDevice({.entity = 42, .cls = 43, .status = proto::kDeviceOff});
  s.RunFor(100ms);
  CHECK(s.hostGame.asked == 2);
  CHECK(s.aGame.words == 2);
  CHECK(s.host->Devices().Size() == 1);
  // One the host's game has as the guest's copy is: nothing to say, and
  // nothing recorded (every device a guest streamed in filled the record:
  // pass 5, 2026-12-15).
  const devices::Key bin{44, 45};
  s.hostGame.world[bin] = {proto::kDeviceOn, 0, 7};
  s.a->AskDevice({.entity = 44, .cls = 45, .status = proto::kDeviceOn, .value = 7});
  REQUIRE(s.Run([&] { return s.hostGame.asked == 3; }));
  s.RunFor(100ms);
  CHECK(s.aGame.words == 2);
  CHECK(s.host->Devices().Size() == 1);
  CHECK(s.host->Devices().Find(bin) == nullptr);
  // Later made something by the host's game: recorded then, and told.
  s.hostGame.world[bin] = {proto::kDeviceOff, 0, 7};
  s.host->ReportDevice({.entity = 44, .cls = 45, .status = proto::kDeviceOff, .value = 7});
  REQUIRE(s.Run([&] { return s.aGame.words == 3; }));
  CHECK(s.host->Devices().Size() == 2);
}

TEST_CASE("a guest converges on the host's devices although a third of them is lost") {
  auto s = Start(false);
  s.host->SetFaults({.drop = 0.33, .dup = 0.33, .seed = 5});
  s.a->SetFaults({.drop = 0.2, .seed = 9});
  for (std::uint64_t i = 1; i <= 60; ++i)
    s.host->ReportDevice({.entity = i, .cls = kDoorClass, .status = proto::kDeviceOn});
  for (std::uint64_t i = 1; i <= 60; i += 2)
    s.host->ReportDevice(
        {.entity = i, .cls = kDoorClass, .status = proto::kDeviceOn, .flags = proto::kDeviceOpen});
  s.RunFor(800ms);
  s.host->SetFaults({});
  s.a->SetFaults({});
  CHECK(s.Run(
      [&] {
        return s.a->Devices().Size() == 60 && s.a->Devices().Digest() == s.host->Devices().Digest();
      },
      5s));
  CHECK(s.aGame.resyncs > 0);
  CHECK(s.aGame.resets > 0);
  // What the guest's game shows is the host's, device by device.
  for (std::uint64_t i = 1; i <= 60; ++i)
    CHECK(s.aGame.world[{i, kDoorClass}].flags == (i % 2 ? proto::kDeviceOpen : 0));
  // Settled: more digests find nothing to fix.
  const auto requests = s.a->DeviceChecks().Requests();
  s.RunFor(500ms);
  CHECK(s.a->DeviceChecks().Requests() == requests);
}

TEST_CASE("a guest vanishes with a request in flight: the device is what the host has") {
  auto s = Start(true, {.timeout = 1000ms, .takeover = 400ms, .digest = 100ms});
  s.hostGame.world[kDoorKey] = {proto::kDeviceOn, 0, proto::kDeviceNoValue};
  s.host->ReportDevice(Door(0));
  REQUIRE(s.Run([&] { return s.aGame.words == 1 && s.bGame.words == 1; }));
  // a opens the door and is gone before the host's game answers (no Bye).
  s.hostGame.endpoint = nullptr; // the host's game is busy: no answer yet
  s.a->UseDevice(UseDoor(proto::kDeviceOpen));
  s.a->Update(20ms);
  s.a.reset();
  s.bGame.endpoint = s.b.get();
  bool left = false;
  REQUIRE(Pump({s.host.get(), s.b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      s.bGame.See(events);
    for (const auto &event : events)
      if (i == 0 && std::holds_alternative<events::PlayerLeft>(event))
        left = true;
    return left;
  }));
  // The host's game answers now: the door opened there, for a player who
  // is gone. It is the world's: b sees it open, nothing waits for a.
  s.host->ReportDevice(Door(proto::kDeviceOpen, 2));
  REQUIRE(Pump({s.host.get(), s.b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      s.bGame.See(events);
    return s.bGame.words == 2;
  }));
  CHECK(s.bGame.world[kDoorKey].flags == proto::kDeviceOpen);
  CHECK(s.host->Devices().Find(kDoorKey)->flags == proto::kDeviceOpen);
}

TEST_CASE("the host vanishes: a guest keeps the record to put its own devices back") {
  auto s = Start(false, {.timeout = 1000ms, .takeover = 400ms, .digest = 100ms});
  s.host->ReportDevice(Door(proto::kDeviceOpen));
  REQUIRE(s.Run([&] { return s.aGame.words == 1; }));
  s.host.reset();
  bool ended = false;
  REQUIRE(Pump({s.a.get()}, [&](std::size_t, const auto &events) {
    for (const auto &event : events)
      ended = ended || std::holds_alternative<events::Ended>(event);
    return ended;
  }));
  // Nothing more is asked of anyone: requests go nowhere, the copy stays.
  s.a->UseDevice(UseDoor(0));
  s.a->AskDevice(Door(0));
  CHECK(s.a->Update(10ms).empty());
  CHECK(s.a->Devices().Size() == 1);
}

TEST_CASE(
    "a host's load: its new world answers for the old record, the rest goes after the grace") {
  devices::Ledger record;
  const devices::Key lift{kLift, kLiftClass};
  REQUIRE(record.Report(Door(proto::kDeviceOpen, 1)).has_value());
  REQUIRE(
      record.Report({.entity = kLift, .cls = kLiftClass, .status = proto::kDeviceOn, .value = 3})
          .has_value());
  devices::Anew anew;
  CHECK_FALSE(anew.Asking());
  CHECK_FALSE(anew.Answer(kDoorKey, 0));
  anew.Begin(record, 1000);
  CHECK(anew.Asking());
  // Our game not heard yet (its loading screen): never due, however long.
  CHECK_FALSE(anew.Due(1'000'000'000));
  // Its first answer: heard, the grace from then.
  CHECK(anew.Answer(kDoorKey, 5000));
  CHECK_FALSE(anew.Answer(kDoorKey, 5100)); // answered already
  CHECK_FALSE(anew.Answer({1, 2}, 5200));   // never asked
  CHECK_FALSE(anew.Due(5999));
  const auto due = anew.Due(6000);
  REQUIRE(due.has_value());
  CHECK(*due == std::vector<devices::Key>{lift});
  CHECK_FALSE(anew.Asking());
  CHECK_FALSE(anew.Due(7000));
  // Its V's state comes behind the loading screen: only the backstop starts
  // there (once); the grace runs from its first answer, once it plays
  // (pass 5: the grace ran out behind a loading screen, every device lost).
  anew.Begin(record, 1000, 50'000);
  anew.Heard(10'000);
  anew.Heard(20'000);
  CHECK_FALSE(anew.Due(11'000));
  CHECK_FALSE(anew.Due(59'999));
  const auto all = anew.Due(60'000);
  REQUIRE(all.has_value());
  CHECK(all->size() == 2);
  // Heard, then its first answer 40 ms on: the grace from the answer.
  anew.Begin(record, 1000, 50'000);
  anew.Heard(100'000);
  CHECK(anew.Answer(lift, 140'000));
  CHECK_FALSE(anew.Due(140'999));
  const auto rest = anew.Due(141'000);
  REQUIRE(rest.has_value());
  CHECK(*rest == std::vector<devices::Key>{kDoorKey});

  // Its answer is set quietly: a change, never played (a barrel its save
  // has blown up would blow up on every screen).
  const auto quiet = record.Report(Door(0), true);
  REQUIRE(quiet.has_value());
  CHECK(quiet->how == proto::kDeviceQuiet);
  CHECK(quiet->revision == 2u);
  CHECK_FALSE(record.Report(Door(0), true).has_value()); // the same: nothing to say
  CHECK(record.Forget(lift));
  CHECK_FALSE(record.Forget(lift));
  CHECK(record.Size() == 1);
}

TEST_CASE("a turned camera or turret: a player's turn, or a quest's to a group friendly to V") {
  using devices::Turned;
  // The player's: Friendly Mode, a breach's daemon (and its copy, as the
  // session's word sets it), or held (the takeover).
  CHECK(Turned(false, true, false, false));
  CHECK(Turned(true, false, false, false));
  CHECK_FALSE(Turned(false, false, false, false));
  // A quest's force: "hostile" or "neutral" is no turn; "friendly" or
  // "player" is.
  CHECK_FALSE(Turned(false, true, true, false));
  CHECK(Turned(false, true, true, true));
  // Held by a player, whatever the quest said.
  CHECK(Turned(true, true, true, false));
}

TEST_CASE("the device queues: thousands of answers at a load go through, a page at a time") {
  // A host's load asks its new world about every device of the record (up
  // to 4096): answered in one tick, those past the answers' queue (2048)
  // were dropped, never said (pass 5).
  devices::Queue questions(8192), answers(2048);
  for (std::uint32_t i = 0; i < 4096; ++i)
    CHECK(questions.Push(proto::DeviceState{.entity = 1000 + i, .how = proto::kDeviceAsk}));
  std::size_t answered = 0, ticks = 0;
  while (questions.Size() > 0) {
    // The game's tick: a page of questions, each answered.
    const auto page = questions.Take(devices::kDevicePage);
    CHECK(page.size() <= devices::kDevicePage);
    for (const auto &question : page)
      answers.Push(question);
    // The net thread's poll: every answer to the endpoint.
    answered += answers.Take(answers.Size()).size();
    ++ticks;
  }
  CHECK(answered == 4096);
  CHECK(ticks == 4096 / devices::kDevicePage);
  CHECK(answers.TakeDropped() == 0);
  // In order, the rest waiting.
  questions.Push(proto::DeviceState{.entity = 1});
  questions.Push(proto::DeviceState{.entity = 2});
  const auto one = questions.Take(1);
  REQUIRE(one.size() == 1);
  const auto *first = std::get_if<proto::DeviceState>(&one[0]);
  REQUIRE(first != nullptr);
  CHECK(first->entity == 1);
  CHECK(questions.Size() == 1);
  // Full: refused and counted, never silently.
  devices::Queue small(1);
  CHECK(small.Push(proto::DeviceState{.entity = 3}));
  CHECK_FALSE(small.Push(proto::DeviceState{.entity = 4}));
  CHECK(small.TakeDropped() == 1);
  CHECK(small.TakeDropped() == 0);
  // Past its cap when the caller's consistency::Admit takes it.
  CHECK(small.Push(proto::DeviceState{.entity = 5}, true));
  CHECK(small.Size() == 2);
  CHECK(small.TakeDropped() == 0);
}

TEST_CASE(
    "the host loads a save inside the session: its new world's devices become the session's") {
  // Pass 3 (2026-12-14): after the host's own load (a death screen's
  // reload) its record stayed its old world's: the guests kept the old
  // doors, and the digests, equal, healed nothing.
  auto s = Start(false, {.digest = 100ms, .resyncCooldown = 200ms, .anewGrace = 300ms});
  const devices::Key lift{kLift, kLiftClass}, far{42, 43};
  // The old world: the door the host's V opened, the lift on floor 3, and
  // a device far from the host's V the guest operated.
  s.hostGame.world[kDoorKey] = {proto::kDeviceOn, proto::kDeviceOpen, proto::kDeviceNoValue};
  s.hostGame.world[lift] = {proto::kDeviceOn, 0, 3};
  s.host->ReportDevice(Door(proto::kDeviceOpen, s.host->You()));
  s.host->ReportDevice(
      {.entity = kLift, .cls = kLiftClass, .status = proto::kDeviceOn, .value = 3});
  s.a->UseDevice({.entity = 42, .cls = 43, .status = proto::kDeviceOff});
  REQUIRE(s.Run([&] { return s.aGame.words == 3 && s.a->Devices().Size() == 3; }));
  // The host's save: the door shut, the lift where it was, and nothing of
  // the far device (its game never had it).
  s.hostGame.world = {{kDoorKey, {proto::kDeviceOn, 0, proto::kDeviceNoValue}},
                      {lift, {proto::kDeviceOn, 0, 3}}};
  const auto words = s.aGame.words, quiet = s.aGame.quiet, asked = s.hostGame.asked;
  s.host->OurWorldAnew();
  CHECK(s.host->DevicesAnew());
  CHECK(s.host->Devices().Size() == 3); // nothing emptied before it speaks
  // Each asked of the new world, as a guest's question; the door set
  // quietly on the guest, the lift (the same) not said at all.
  REQUIRE(s.Run([&] { return s.aGame.world[kDoorKey].flags == 0; }));
  CHECK(s.hostGame.asked == asked + 3);
  CHECK(s.aGame.words == words + 1);
  CHECK(s.aGame.quiet == quiet + 1);
  // The grace over: the far device forgotten and the record sent again
  // (the guest's copy of it back to its own save's).
  REQUIRE(s.Run([&] { return !s.host->DevicesAnew() && s.aGame.resets == 1; }));
  REQUIRE(s.Run([&] { return s.a->Devices().Digest() == s.host->Devices().Digest(); }));
  CHECK(s.host->Devices().Size() == 2);
  CHECK(s.host->Devices().Find(far) == nullptr);
  CHECK(s.a->Devices().Find(far) == nullptr);
  REQUIRE(s.host->Devices().Find(kDoorKey) != nullptr);
  CHECK(s.host->Devices().Find(kDoorKey)->flags == 0);
  // A device the new world has, asked again later: its own state, quietly.
  s.hostGame.world[far] = {proto::kDeviceOn, 0, proto::kDeviceNoValue};
  s.a->AskDevice({.entity = 42, .cls = 43, .status = proto::kDeviceOff});
  REQUIRE(s.Run([&] { return s.a->Devices().Find(far) != nullptr; }));
  CHECK(s.aGame.world[far].status == proto::kDeviceOn);
}

TEST_CASE("the host's load: a device a guest asked about, the same then, is asked of the new "
          "world") {
  // Pass 6: one our old world had as the guest's copy was not recorded, so
  // the host's load never asked its new world about it, and the guest's
  // copy kept the old world's state while it stayed streamed in.
  auto s = Start(false, {.digest = 100ms, .resyncCooldown = 200ms, .anewGrace = 300ms});
  const devices::Key bin{44, 45};
  s.hostGame.world[bin] = {proto::kDeviceOn, 0, 7};
  s.a->AskDevice({.entity = 44, .cls = 45, .status = proto::kDeviceOn, .value = 7});
  REQUIRE(s.Run([&] { return s.hostGame.asked == 1; }));
  s.RunFor(100ms);
  CHECK(s.host->Devices().Find(bin) == nullptr);
  CHECK_FALSE(s.aGame.world.contains(bin));
  // The host's save has it off: asked again, recorded, and told.
  s.hostGame.world[bin] = {proto::kDeviceOff, 0, 7};
  s.host->OurWorldAnew();
  REQUIRE(s.Run([&] {
    return s.aGame.world.contains(bin) && s.aGame.world[bin].status == proto::kDeviceOff;
  }));
  CHECK(s.hostGame.asked == 2);
  REQUIRE(s.host->Devices().Find(bin) != nullptr);
  // The grace over, it stays (answered): nothing forgotten.
  REQUIRE(s.Run([&] { return !s.host->DevicesAnew(); }));
  CHECK(s.host->Devices().Find(bin) != nullptr);
  // One the same in the new world too is still not recorded.
  const devices::Key box{46, 47};
  s.hostGame.world[box] = {proto::kDeviceOn, 0, 1};
  s.a->AskDevice({.entity = 46, .cls = 47, .status = proto::kDeviceOn, .value = 1});
  REQUIRE(s.Run([&] { return s.hostGame.asked == 3; }));
  s.host->OurWorldAnew();
  REQUIRE(s.Run([&] { return s.hostGame.asked >= 5; }));
  s.RunFor(100ms);
  CHECK(s.host->Devices().Find(box) == nullptr);
}

TEST_CASE("the host's load: its V's state behind the loading screen does not end the grace") {
  // Pass 5 (2026-12-15): the grace began at the host's first state after
  // the load, sent behind the loading screen; its game answers once it
  // plays, after it: every device was forgotten, the guests' copies snapped
  // back to their saves until the late answers re-added them.
  auto s = Start(false, {.digest = 100ms, .resyncCooldown = 200ms, .anewGrace = 300ms});
  const devices::Key lift{kLift, kLiftClass};
  s.hostGame.world[kDoorKey] = {proto::kDeviceOn, proto::kDeviceOpen, proto::kDeviceNoValue};
  s.hostGame.world[lift] = {proto::kDeviceOn, 0, 3};
  s.host->ReportDevice(Door(proto::kDeviceOpen, s.host->You()));
  s.host->ReportDevice(
      {.entity = kLift, .cls = kLiftClass, .status = proto::kDeviceOn, .value = 3});
  REQUIRE(s.Run([&] { return s.a->Devices().Size() == 2; }));
  s.hostGame.loading = true;
  s.host->OurWorldAnew();
  // A second of loading screen, the host's V sending its state all along.
  const auto until = std::chrono::steady_clock::now() + 1s;
  while (std::chrono::steady_clock::now() < until) {
    s.host->SendLocalState({.position = {1.f, 2.f, 3.f}});
    s.RunFor(20ms);
  }
  CHECK(s.host->DevicesAnew());
  CHECK(s.host->Devices().Size() == 2);
  CHECK(s.aGame.resets == 0);
  // It plays: its answers, then the grace; nothing it has is forgotten.
  s.hostGame.Plays();
  REQUIRE(s.Run([&] { return !s.host->DevicesAnew(); }));
  CHECK(s.host->Devices().Size() == 2);
  REQUIRE(s.Run([&] { return s.a->Devices().Digest() == s.host->Devices().Digest(); }));
  CHECK(s.a->Devices().Size() == 2);
}

TEST_CASE("a guest's load asks the host's device record again") {
  auto s = Start(false);
  s.host->ReportDevice(Door(proto::kDeviceOpen, s.host->You()));
  REQUIRE(s.Run([&] { return s.aGame.words == 1; }));
  // Its new world is its save's: the devices asked with the rest (until
  // 2026-12-14 the devices' bit was masked off and never asked).
  s.a->AskResync(proto::kDomainDevices | proto::kDomainWorld);
  REQUIRE(s.Run([&] { return s.aGame.resets == 1 && s.aGame.words == 2; }));
  CHECK(s.aGame.quiet == 1);
  CHECK(s.aGame.resyncs >= 1);
  CHECK(s.a->Devices().Digest() == s.host->Devices().Digest());
}

TEST_CASE("the device record asked inside the host's cooldown is answered when it ends") {
  // A guest's save load a moment after a digest's ask: the host dropped the
  // second one, and nothing healed it (the guest's record, equal to the
  // host's, was right; its new world's devices were not).
  auto s = Start(false, {.digest = 100ms, .resyncCooldown = 1s});
  s.host->ReportDevice(Door(proto::kDeviceOpen, s.host->You()));
  REQUIRE(s.Run([&] { return s.aGame.words == 1; }));
  s.a->AskResync(proto::kDomainDevices);
  REQUIRE(s.Run([&] { return s.aGame.resets == 1 && s.aGame.words == 2; }));
  // Twice at once: owed, one answer once its half cooldown (500 ms) is over.
  s.a->AskResync(proto::kDomainDevices);
  s.a->AskResync(proto::kDomainDevices);
  s.RunFor(150ms);
  CHECK(s.aGame.resets == 1);
  CHECK(s.Run([&] { return s.aGame.resets == 2 && s.aGame.words == 3; }));
  CHECK(s.a->Devices().Digest() == s.host->Devices().Digest());
  // Nothing more owed: no third answer.
  s.RunFor(700ms);
  CHECK(s.aGame.resets == 2);
}

// ---- Glass and breakable scenery (devices.md) ----

TEST_CASE("fractures: a pane is told once, and what our replay breaks never") {
  devices::Fractures glass;
  const std::uint64_t t = 10'000'000;
  const proto::Fracture pane{.at = {10.f, 20.f, 3.f}};
  CHECK(glass.Ours(pane, t));
  // The same pane's other pieces, moments later.
  CHECK_FALSE(glass.Ours({.at = {10.3f, 20.f, 3.2f}}, t + 100'000));
  // Another window, further along the wall.
  CHECK(glass.Ours({.at = {14.f, 20.f, 3.f}}, t + 200'000));
  // What stood behind the first one goes much later: news again.
  CHECK(glass.Ours(pane, t + 5'000'000));
  CHECK(glass.Told() == 3);
  CHECK(glass.Repeats() == 1);

  // Another game's break is ours to replay, once...
  const proto::Fracture theirs{.player = 2, .at = {40.f, 5.f, 1.f}};
  CHECK(glass.Theirs(theirs, t + 6'000'000));
  CHECK_FALSE(glass.Theirs(theirs, t + 6'010'000));
  CHECK(glass.Replayed() == 1);
  // ...and what our replay breaks here is news for nobody.
  CHECK_FALSE(glass.Ours({.at = {40.9f, 5.f, 1.4f}}, t + 6'050'000));
  CHECK(glass.Echoes() == 1);
  // Later the same place breaks again, by our own doing: told.
  CHECK(glass.Ours({.at = {40.9f, 5.f, 1.4f}}, t + 9'000'000));
  // Both shot one window: ours is told, theirs needs no replay.
  CHECK(glass.Ours({.at = {60.f, 0.f, 0.f}}, t + 10'000'000));
  CHECK_FALSE(glass.Theirs({.player = 2, .at = {60.2f, 0.f, 0.f}}, t + 10'100'000));
}

TEST_CASE("fractures: a named part breaks once, whoever says it") {
  devices::Fractures glass;
  const proto::Fracture part{.entity = 0xABC, .component = 0x11, .at = {1.f, 2.f, 3.f}, .level = 1};
  auto beside = part; // the pane next to it in the same frame, 20 cm away
  beside.component = 0x12;
  beside.at.x += 0.2f;
  CHECK(glass.Theirs(part, 1'000'000));
  CHECK_FALSE(glass.Theirs(part, 1'000'001));
  // Our replay broke it here: our game's own event of it is its echo.
  CHECK_FALSE(glass.Ours(part, 1'050'000));
  CHECK(glass.Echoes() == 1);
  // The pane beside it is ours, although right next to a replay.
  CHECK(glass.Ours(beside, 1'060'000));
  // Broken for good: never again, either way.
  CHECK_FALSE(glass.Ours(beside, 60'000'000));
  CHECK_FALSE(glass.Theirs(beside, 60'000'001));
  CHECK(glass.Repeats() == 3);
  // A new session starts whole.
  glass.Clear();
  CHECK(glass.Ours(beside, 61'000'000));
}

TEST_CASE("fractures: when our game last saw an entity's named part break") {
  devices::Fractures glass;
  const proto::Fracture pole{
      .entity = 0x3453E0A3F5B80EFF, .component = 0x11, .at = {1.f, 2.f, 3.f}};
  auto lamp = pole; // another part of the same entity
  lamp.component = 0x12;
  auto other = pole; // the next lamp post
  other.entity = 0x3453E0A3F5B80F00;
  CHECK_FALSE(glass.BrokeAt(pole.entity).has_value());
  // A late joiner's replay of the record, then our own break of another part.
  CHECK(glass.Theirs(pole, 1'000'000));
  CHECK(glass.BrokeAt(pole.entity) == 1'000'000u);
  CHECK(glass.Ours(lamp, 5'000'000));
  CHECK(glass.BrokeAt(pole.entity) == 5'000'000u);
  CHECK_FALSE(glass.BrokeAt(other.entity).has_value());
  // A replay that waited for our V: when it broke here.
  glass.Replaying(other, 9'000'000);
  CHECK(glass.BrokeAt(other.entity) == 9'000'000u);
  // A nameless piece names no entity.
  CHECK_FALSE(glass.BrokeAt(0).has_value());
  CHECK_FALSE(glass.BrokeEarlier(pole.entity));
  glass.Clear();
  CHECK_FALSE(glass.BrokeAt(pole.entity).has_value());
  // The next session: our world keeps both wrecks, known broken earlier
  // (pair-device-shortcircuit 2026-12-21), and still after another start.
  CHECK(glass.BrokeEarlier(pole.entity));
  CHECK(glass.BrokeEarlier(other.entity));
  CHECK_FALSE(glass.BrokeEarlier(0x3453E0A3F5B80F01));
  glass.Clear();
  CHECK(glass.BrokeEarlier(pole.entity));
}

TEST_CASE("fractures: a world node's instance mended here breaks anew") {
  devices::Fractures glass;
  const proto::Fracture bag{
      .entity = 0xC9F9, .component = props::NodePart(0), .at = {-916.f, 1875.f, 36.f}};
  CHECK(glass.Ours(bag, 1'000'000, true));
  // The engine streamed it in whole again; broken again much later: told.
  CHECK(glass.Ours(bag, 600'000'000, true));
  CHECK(glass.Told() == 2);
  // Not seen whole in between: a repeat, as any part.
  CHECK_FALSE(glass.Ours(bag, 600'100'000));
  CHECK(glass.Repeats() == 1);

  // Another game breaks it: replayed, though known, since it stands whole
  // here; our replay's own break is its echo, even from whole.
  CHECK_FALSE(glass.Theirs(bag, 700'000'000));
  CHECK(glass.Theirs(bag, 700'000'000, true));
  CHECK_FALSE(glass.Ours(bag, 700'200'000, true));
  CHECK(glass.Echoes() == 1);
  // Mended again, and our V breaks it: told.
  CHECK(glass.Ours(bag, 760'000'000, true));
}

TEST_CASE("fractures: a game is held to its own rate") {
  devices::Fractures glass;
  int told = 0;
  for (int i = 0; i < 100; ++i)
    told += glass.Ours({.at = {static_cast<float>(i) * 5.f, 0.f, 0.f}}, 1'000'000 + i) ? 1 : 0;
  CHECK(told == static_cast<int>(devices::kFractureBurst));
  CHECK(glass.Held() == 100u - static_cast<unsigned>(told));
  // Two seconds later: a whole burst again, no more.
  told = 0;
  for (int i = 0; i < 100; ++i)
    told += glass.Ours({.at = {static_cast<float>(i) * 5.f, 100.f, 0.f}}, 3'100'000 + i) ? 1 : 0;
  CHECK(told == static_cast<int>(devices::kFractureBurst));
}

namespace {
// The fractures and device fire each endpoint of a session hears (host, a, b).
struct Heard {
  std::vector<proto::Fracture> broke[3];
  std::vector<proto::DeviceFire> fired[3];
  bool Run(const std::vector<Endpoint *> &endpoints, const std::function<bool()> &done,
           std::chrono::milliseconds limit = 3s) {
    return Pump(
        endpoints,
        [&](std::size_t i, const auto &events) {
          for (const auto &event : events) {
            if (const auto *glass = std::get_if<events::Fractured>(&event))
              broke[i].push_back(glass->fracture);
            else if (const auto *fire = std::get_if<events::DeviceFired>(&event))
              fired[i].push_back(fire->fire);
          }
          return done();
        },
        limit);
  }
};
} // namespace

TEST_CASE("glass: what breaks in one game breaks in the others, in its player's name, never "
          "its own") {
  auto s = Start(true);
  Heard heard;
  // A guest's shot breaks a window: a part of a placed entity.
  s.a->SendFracture({.entity = 0x77, .component = 0x9, .at = {1.f, 2.f, 3.f}, .level = 2});
  REQUIRE(
      heard.Run(s.All(), [&] { return heard.broke[0].size() == 1 && heard.broke[2].size() == 1; }));
  // Stamped when it broke (the host clock), no later than the host's now.
  CHECK(heard.broke[0][0].timeUs != 0);
  CHECK(heard.broke[0][0].timeUs <= s.host->HostNowUs());
  CHECK(heard.broke[0][0] == proto::Fracture{.player = s.a->You(),
                                             .entity = 0x77,
                                             .component = 0x9,
                                             .at = {1.f, 2.f, 3.f},
                                             .level = 2,
                                             .timeUs = heard.broke[0][0].timeUs});
  CHECK(heard.broke[2][0] == heard.broke[0][0]);
  // The host's own, a piece of the world with no name: to every guest.
  s.host->SendFracture({.at = {5.f, 6.f, 7.f}});
  REQUIRE(
      heard.Run(s.All(), [&] { return heard.broke[1].size() == 1 && heard.broke[2].size() == 2; }));
  CHECK(heard.broke[1][0].timeUs != 0);
  CHECK(heard.broke[1][0] == proto::Fracture{.player = s.host->You(),
                                             .at = {5.f, 6.f, 7.f},
                                             .timeUs = heard.broke[1][0].timeUs});
  // Nobody hears its own again.
  heard.Run(s.All(), [] { return false; }, 100ms);
  CHECK(heard.broke[0].size() == 1);
  CHECK(heard.broke[1].size() == 1);
  CHECK(heard.broke[2].size() == 2);
}

TEST_CASE("glass: the host holds a guest's fractures to a rate") {
  auto s = Start(true);
  Heard heard;
  for (int i = 0; i < 200; ++i)
    s.a->SendFracture({.at = {static_cast<float>(i), 0.f, 0.f}});
  REQUIRE(heard.Run(s.All(), [&] {
    return heard.broke[0].size() + s.host->FracturesDropped() == 200 &&
           heard.broke[2].size() == heard.broke[0].size();
  }));
  CHECK(heard.broke[0].size() >= static_cast<std::size_t>(devices::kHostFractureBurst));
  CHECK(s.host->FracturesDropped() > 0);
}

TEST_CASE("glass: another piece of a known break, from a guest apart, is counted, not shown to "
          "the host") {
  auto s = Start(false);
  Heard heard;
  // a 1 km from the host: not linked.
  s.host->SendLocalState({.position = {0.f, 0.f, 0.f}});
  s.a->SendLocalState({.position = {1000.f, 0.f, 0.f}});
  REQUIRE(heard.Run(s.All(), [&] { return !s.host->LinkedWith(s.a->You()); }));
  // A piece new to the session: every player's, the host's too.
  s.a->SendFracture({.at = {1.f, 2.f, 3.f}});
  REQUIRE(heard.Run(s.All(), [&] { return heard.broke[0].size() == 1; }));
  // The same metre cell: a piece of that pane, not in the host's world.
  s.a->SendFracture({.at = {1.2f, 2.1f, 3.3f}});
  REQUIRE(heard.Run(s.All(), [&] { return s.host->FracturesUnshown() == 1; }));
  CHECK(heard.broke[0].size() == 1);
  CHECK(s.host->FracturesDropped() == 0);
}

TEST_CASE("glass: a break heard as it happens has its pieces followed; one of the session's past "
          "does not") {
  using devices::FreshBreak;
  using devices::kBreakFreshUs;
  constexpr std::uint64_t at = 50'000'000;
  // Heard on its way (a ping, a tick), or stamped a little ahead of our
  // guess of the host clock.
  CHECK(FreshBreak(at, at));
  CHECK(FreshBreak(at, at + kBreakFreshUs));
  CHECK(FreshBreak(at + 300'000, at));
  // A late joiner's replay of the record (pair-crowd-crossings 2026-12-06:
  // a pole broken 52 s before), a break that waited for our V.
  CHECK_FALSE(FreshBreak(at, at + kBreakFreshUs + 1));
  CHECK_FALSE(FreshBreak(at, at + 52'000'000));
  // Unstamped: not as it happens.
  CHECK_FALSE(FreshBreak(0, at));
  CHECK_FALSE(FreshBreak(0, 0));
}

TEST_CASE("the fracture record keeps a piece once, by its name or its metre, in any order") {
  devices::FractureRecord host, guest;
  const proto::Fracture part{.player = 2, .entity = 0x77, .component = 0x9, .at = {1.f, 2.f, 3.f}};
  const proto::Fracture pane{.player = 1, .at = {10.2f, -3.4f, 1.f}};
  CHECK(host.Note(part));
  CHECK(host.Note(pane));
  // The same part anywhere, by anyone; another piece in the pane's metre.
  CHECK_FALSE(host.Note({.player = 3, .entity = 0x77, .component = 0x9, .at = {9.f, 9.f, 9.f}}));
  CHECK_FALSE(host.Note({.player = 2, .at = {10.9f, -3.1f, 1.5f}}));
  CHECK(host.Note({.at = {11.1f, -3.4f, 1.f}}));
  CHECK(host.Size() == 3);
  CHECK(host.InOrder().front() == part);
  // Heard in another order: the same digest.
  CHECK(guest.Note({.at = {11.1f, -3.4f, 1.f}}));
  CHECK(guest.Digest() != host.Digest());
  CHECK(guest.Note(pane));
  CHECK(guest.Note(part));
  CHECK(guest.Digest() == host.Digest());
  // Bounded: full, a new piece takes the oldest's place (kept and relayed:
  // the players there see it break); every game's record forgets the same.
  devices::FractureRecord full, follower;
  for (std::size_t i = 0; i < devices::kMaxFractureRecord; ++i) {
    full.Note({.at = {static_cast<float>(i) * 2.f, 0.f, 0.f}});
    follower.Note({.at = {static_cast<float>(i) * 2.f, 0.f, 0.f}});
  }
  CHECK(full.Full());
  CHECK(full.Has({.at = {0.5f, 0.f, 0.f}}));
  CHECK(full.Note({.at = {-50.f, 0.f, 0.f}}));
  CHECK(full.Has({.at = {-50.f, 0.f, 0.f}}));
  CHECK_FALSE(full.Has({.at = {0.5f, 0.f, 0.f}}));
  CHECK(full.Size() == devices::kMaxFractureRecord);
  CHECK(full.Forgotten() == 1);
  CHECK(full.Has({.at = {2.f, 0.f, 0.f}}));
  CHECK(follower.Note({.at = {-50.f, 0.f, 0.f}}));
  CHECK(follower.Digest() == full.Digest());
  CHECK_FALSE(full.Note({.at = {-50.f, 0.f, 0.f}}));
}

TEST_CASE("glass: what broke before a player joined is broken for it, and every record is the "
          "host's") {
  auto s = Start(false);
  Heard heard;
  s.a->SendFracture({.entity = 0x77, .component = 0x9, .at = {1.f, 2.f, 3.f}, .level = 2});
  s.host->SendFracture({.at = {5.f, 6.f, 7.f}});
  REQUIRE(heard.Run(s.All(), [&] {
    return heard.broke[0].size() == 1 && heard.broke[1].size() == 1 && s.a->Fractures().Size() == 2;
  }));
  // Another piece of the host's pane: news to the linked, not to the record.
  s.host->SendFracture({.at = {5.2f, 6.1f, 7.3f}});
  REQUIRE(heard.Run(s.All(), [&] { return heard.broke[1].size() == 2; }));
  CHECK(s.host->Fractures().Size() == 2);

  // b joins later: both pieces, once each, in their players' names.
  std::string error;
  s.b = Endpoint::Join({"b"}, "127.0.0.1", s.host->LocalPort(), error, kQuick);
  REQUIRE(s.b);
  REQUIRE(heard.Run(s.All(), [&] { return heard.broke[2].size() == 2; }));
  // In any order (the record is a set): a's part, and the host's pane.
  const auto &late = heard.broke[2];
  const bool aFirst = late[0].entity == 0x77;
  const auto &part = late[aFirst ? 0 : 1];
  const auto &pane = late[aFirst ? 1 : 0];
  CHECK(part.player == s.a->You());
  CHECK(part.entity == 0x77);
  CHECK(pane.player == s.host->You());
  CHECK(pane.entity == 0);
  // Each when it broke, not when b heard it: of the session's past for b.
  CHECK(part.timeUs == heard.broke[0][0].timeUs);
  CHECK(pane.timeUs == heard.broke[1][0].timeUs);
  heard.Run(s.All(), [] { return false; }, 400ms);
  CHECK(heard.broke[2].size() == 2);
  CHECK(s.a->Fractures().Digest() == s.host->Fractures().Digest());
  CHECK(s.b->Fractures().Digest() == s.host->Fractures().Digest());
}

TEST_CASE("a turret in a player's hands: shown to the others in its name, never to itself") {
  auto s = Start(true);
  std::vector<proto::TurretHands> held[3];
  const auto run = [&](const std::function<bool()> &done) {
    return Pump(
        s.All(),
        [&](std::size_t i, const auto &events) {
          for (const auto &event : events)
            if (const auto *hands = std::get_if<events::TurretHeld>(&event))
              held[i].push_back(hands->hands);
          return done();
        },
        3s);
  };
  s.a->SendTurretHands({.entity = 0x55, .at = {1.f, 2.f, 3.f}, .flags = proto::kHandsFiring});
  REQUIRE(run([&] { return held[0].size() == 1 && held[2].size() == 1; }));
  CHECK(held[0][0] == proto::TurretHands{.player = s.a->You(),
                                         .entity = 0x55,
                                         .at = {1.f, 2.f, 3.f},
                                         .flags = proto::kHandsFiring});
  CHECK(held[2][0] == held[0][0]);
  s.host->SendTurretHands({.entity = 0x66, .flags = proto::kHandsLetGo});
  REQUIRE(run([&] { return held[1].size() == 1 && held[2].size() == 2; }));
  CHECK(held[1][0].player == s.host->You());
  // Nobody hears its own; an unnamed turret goes nowhere.
  s.b->SendTurretHands({.at = {1.f, 1.f, 1.f}});
  run([] { return false; });
  CHECK(held[0].size() == 1);
  CHECK(held[1].size() == 1);
  CHECK(held[2].size() == 2);
}

TEST_CASE("a held device no id names is named by its place, the same on every game") {
  const proto::Vec3 at{-915.3f, 1879.6f, 36.19f};
  const auto key = devices::PlaceKey(at);
  CHECK((key >> 63) == 1u);
  const auto back = devices::PlaceOf(key);
  CHECK(back.x == doctest::Approx(at.x).epsilon(0.0005));
  CHECK(std::abs(back.x - at.x) <= 0.125f);
  CHECK(std::abs(back.y - at.y) <= 0.125f);
  CHECK(std::abs(back.z - at.z) <= 0.125f);
  // Two games' copies a few centimetres apart: one key, or neighbours
  // within reach of each other.
  const auto near = devices::PlaceOf(devices::PlaceKey({at.x + 0.05f, at.y - 0.04f, at.z}));
  CHECK(std::abs(near.x - back.x) < devices::kPlaceReach);
  CHECK(devices::PlaceKey({1.f, 2.f, 3.f}) != devices::PlaceKey({1.f, 2.f, 4.f}));
  // Far corners of the map and below the ground.
  const proto::Vec3 far{-6000.f, 7000.f, -250.f};
  const auto farBack = devices::PlaceOf(devices::PlaceKey(far));
  CHECK(farBack.x == doctest::Approx(far.x));
  CHECK(farBack.y == doctest::Approx(far.y));
  CHECK(farBack.z == doctest::Approx(far.z));
}

TEST_CASE("a turret's holds: first come; a second claim refused once a second; a let-go or a "
          "silence of 3 s frees it") {
  using Verdict = devices::TurretHolds::Verdict;
  devices::TurretHolds holds;
  constexpr std::uint64_t kTurret = 0x55;
  const proto::TurretHands claim{.entity = kTurret};
  const proto::TurretHands letGo{.entity = kTurret, .flags = proto::kHandsLetGo};
  CHECK(holds.On(2, claim, 1'000'000).verdict == Verdict::Pass);
  CHECK(holds.Holder(kTurret, 1'000'000) == 2);
  // Player 3 claims it: refused, told who holds it; again within the second,
  // nobody told; a second later, told again.
  CHECK(holds.On(3, claim, 1'100'000) == devices::TurretHolds::Answer{Verdict::Refuse, 2});
  CHECK(holds.On(3, claim, 1'300'000).verdict == Verdict::Drop);
  CHECK(holds.On(2, claim, 1'900'000).verdict == Verdict::Pass);
  CHECK(holds.On(3, claim, 2'200'000) == devices::TurretHolds::Answer{Verdict::Refuse, 2});
  // 3's let-go would free the holder's copies: dropped.
  CHECK(holds.On(3, letGo, 2'300'000).verdict == Verdict::Drop);
  CHECK(holds.Refused() == 2);
  // The holder lets go: 3's claim takes it.
  CHECK(holds.On(2, letGo, 2'400'000).verdict == Verdict::Pass);
  CHECK(holds.Holder(kTurret, 2'400'000) == proto::kNoPlayer);
  CHECK(holds.On(3, claim, 2'500'000).verdict == Verdict::Pass);
  CHECK(holds.Holder(kTurret, 2'500'000) == 3);
  // 3 falls silent past a copy's second: still its own (its words lost on a
  // lossy link, its game still at the turret); 2 is refused.
  const auto silent = 2'500'000 + devices::kTurretHoldUs + 100'000;
  CHECK(holds.Holder(kTurret, silent) == 3);
  CHECK(holds.On(2, claim, silent) == devices::TurretHolds::Answer{Verdict::Refuse, 3});
  // Silent for longer than kTurretClaimUs: 2's claim takes it.
  CHECK(holds.Holder(kTurret, 2'500'000 + devices::kTurretClaimUs + 1) == proto::kNoPlayer);
  CHECK(holds.On(2, claim, 2'500'000 + devices::kTurretClaimUs + 1).verdict == Verdict::Pass);
  // Its holder leaves: free.
  holds.Forget(2);
  CHECK(holds.On(3, claim, 6'600'000).verdict == Verdict::Pass);
  // A let-go of a turret nobody holds is passed on (harmless).
  CHECK(holds.On(2, proto::TurretHands{.entity = 0x66, .flags = proto::kHandsLetGo}, 6'700'000)
            .verdict == Verdict::Pass);
}

// sim-fuzz --players 4, seed 6019 (run 51364759665): player 2's words, 5 a
// second, last heard at 28.382 s, then 1.1 s of them lost; player 3's claim
// at 29.484 took the turret while 2 still held it in its game, both at the
// turret until 2 heard the refusal at 30.976. The host's times, from its
// golden trace.
TEST_CASE("a turret's holds: a holder's words lost for 1.1 s keep it its own (seed 6019)") {
  using Verdict = devices::TurretHolds::Verdict;
  devices::TurretHolds holds;
  constexpr std::uint64_t kTurret = 0xbfc7b203b0d00093;
  const proto::TurretHands claim{.entity = kTurret};
  for (std::uint64_t at = 24'628'000; at <= 28'382'000; at += 200'000)
    REQUIRE(holds.On(2, claim, at).verdict == Verdict::Pass);
  REQUIRE(holds.On(2, claim, 28'382'000).verdict == Verdict::Pass);
  CHECK(holds.On(3, claim, 28'878'000) == devices::TurretHolds::Answer{Verdict::Refuse, 2});
  CHECK(holds.On(3, claim, 29'318'000).verdict == Verdict::Drop);
  // Was passed on (2 unheard of for 1.1 s): now 2's still.
  CHECK(holds.On(3, claim, 29'484'000).verdict == Verdict::Drop);
  CHECK(holds.On(3, claim, 29'890'000) == devices::TurretHolds::Answer{Verdict::Refuse, 2});
  CHECK(holds.Holder(kTurret, 29'890'000) == 2);
  // 2's words come through again: its hold goes on.
  CHECK(holds.On(2, claim, 30'100'000).verdict == Verdict::Pass);
  CHECK(holds.Holder(kTurret, 30'100'000 + devices::kTurretClaimUs) == 2);
}

TEST_CASE("a turret in a player's hands is that player's alone: the host refuses another's claim, "
          "its own too, until a let-go or a silence") {
  auto s = Start(true);
  std::vector<proto::TurretHands> held[3];
  std::vector<proto::TurretBusy> refused[3];
  const auto run = [&](const std::function<bool()> &done, std::chrono::milliseconds limit = 3s) {
    return Pump(
        s.All(),
        [&](std::size_t i, const auto &events) {
          for (const auto &event : events)
            if (const auto *hands = std::get_if<events::TurretHeld>(&event))
              held[i].push_back(hands->hands);
            else if (const auto *busy = std::get_if<events::TurretRefused>(&event))
              refused[i].push_back(busy->busy);
          return done();
        },
        limit);
  };
  constexpr std::uint64_t kTurret = 0x55;
  const auto a = s.a->You(), b = s.b->You();
  // a holds it (again: each word keeps the hold a second, whatever the
  // machine's pace), heard by the host.
  const auto aHolds = [&] {
    const auto before = held[0].size();
    s.a->SendTurretHands({.entity = kTurret, .at = {1.f, 2.f, 3.f}});
    return run([&] { return held[0].size() > before; });
  };
  REQUIRE(aHolds());
  REQUIRE(run([&] { return !held[2].empty(); }));
  CHECK(s.host->TurretHolder(kTurret) == a);
  // b's claim: not passed on; b is told a holds it.
  REQUIRE(aHolds());
  s.b->SendTurretHands({.entity = kTurret, .at = {9.f, 9.f, 9.f}, .flags = proto::kHandsFiring});
  REQUIRE(run([&] { return refused[2].size() == 1; }));
  CHECK(refused[2][0] == proto::TurretBusy{.entity = kTurret, .holder = a});
  // The host's own claim too, from its endpoint at once.
  REQUIRE(aHolds());
  s.host->SendTurretHands({.entity = kTurret, .at = {5.f, 5.f, 5.f}});
  REQUIRE(run([&] { return refused[0].size() == 1; }));
  CHECK(refused[0][0] == proto::TurretBusy{.entity = kTurret, .holder = a});
  // b's let-go is dropped: a's copies stay a's.
  REQUIRE(aHolds());
  s.b->SendTurretHands({.entity = kTurret, .flags = proto::kHandsLetGo});
  run([] { return false; }, 300ms);
  for (const auto &hands : held[0]) {
    CHECK(hands.player == a);
    CHECK(hands.flags == 0);
  }
  CHECK(held[1].empty());
  CHECK(refused[1].empty());
  // a lets go: b's next claim takes it, for everyone else.
  s.a->SendTurretHands({.entity = kTurret, .flags = proto::kHandsLetGo});
  REQUIRE(run([&] { return held[0].back().flags == proto::kHandsLetGo; }));
  CHECK(s.host->TurretHolder(kTurret) == proto::kNoPlayer);
  s.b->SendTurretHands({.entity = kTurret, .at = {4.f, 4.f, 4.f}});
  REQUIRE(run([&] { return held[0].back().player == b && held[1].size() == 1; }));
  CHECK(held[1][0].player == b);
  CHECK(s.host->TurretHolder(kTurret) == b);
  // b falls silent past a copy's second (its words lost): still b's, a's
  // claim refused (seed 6019). Silent past kTurretClaimUs: free, and a's
  // claim is passed on with no refusal.
  run([] { return false; }, std::chrono::milliseconds(devices::kTurretHoldUs / 1000 + 300));
  CHECK(s.host->TurretHolder(kTurret) == b);
  const auto refusedBefore = refused[1].size();
  s.a->SendTurretHands({.entity = kTurret, .at = {1.f, 2.f, 3.f}});
  REQUIRE(run([&] { return refused[1].size() > refusedBefore; }));
  CHECK(refused[1].back() == proto::TurretBusy{.entity = kTurret, .holder = b});
  run([] { return false; }, std::chrono::milliseconds(devices::kTurretClaimUs / 1000));
  CHECK(s.host->TurretHolder(kTurret) == proto::kNoPlayer);
  REQUIRE(aHolds());
  CHECK(held[0].back().player == a);
  CHECK(s.host->TurretHolder(kTurret) == a);
  CHECK(refused[1].size() == 1); // only while b still held it
  CHECK(s.host->TurretsRefused() == 3);
}

TEST_CASE("a device's fire: the host's turret's aim and shots reach every guest; what a copy "
          "sees, the host alone") {
  using Kind = proto::DeviceFireKind;
  constexpr std::uint64_t kTurret = 0x7E77E7ull;
  auto s = Start(true);
  Heard heard;
  const auto a = s.a->You();
  // a's copy of the turret locks a's V: the host's game hears it, once.
  s.a->SendDeviceFire({.entity = kTurret, .kind = Kind::Seen, .at = {1.f, 2.f, 3.f}});
  s.a->SendDeviceFire({.entity = kTurret, .kind = Kind::Seen, .at = {1.f, 2.f, 3.f}});
  REQUIRE(heard.Run(s.All(), [&] { return heard.fired[0].size() == 1; }));
  CHECK(heard.fired[0][0].kind == Kind::Seen);
  CHECK(heard.fired[0][0].player == a);
  CHECK(heard.fired[0][0].entity == kTurret);
  CHECK(s.host->DevicesSeeing().at(a).contains(kTurret));
  // The host's turret turns to a's puppet and fires: every guest hears at whom.
  const proto::TargetRef target{proto::TargetKind::Player, a};
  s.host->SendDeviceFire(
      {.entity = kTurret, .kind = Kind::Aim, .target = target, .at = {1.f, 2.f, 3.f}});
  s.host->SendDeviceFire(
      {.entity = kTurret, .kind = Kind::Shot, .target = target, .at = {1.f, 2.f, 3.f}});
  REQUIRE(
      heard.Run(s.All(), [&] { return heard.fired[1].size() == 2 && heard.fired[2].size() == 2; }));
  CHECK(heard.fired[1][0].kind == Kind::Aim);
  CHECK(heard.fired[1][0].timeUs == 0);
  CHECK(heard.fired[1][1].kind == Kind::Shot);
  CHECK(heard.fired[1][1].target == target);
  CHECK(heard.fired[1][1].timeUs != 0); // the host clock, for a shot that comes too late
  CHECK(heard.fired[2][1] == heard.fired[1][1]);
  // Not theirs to say: a guest's "shot", the host's "seen", a turret that
  // never had b's V losing it. Nobody hears any of it.
  s.a->SendDeviceFire({.entity = kTurret, .kind = Kind::Shot, .target = target});
  s.host->SendDeviceFire({.entity = kTurret, .kind = Kind::Seen});
  s.b->SendDeviceFire({.entity = kTurret, .kind = Kind::Lost});
  heard.Run(s.All(), [] { return false; }, 100ms);
  CHECK(heard.fired[0].size() == 1);
  CHECK(heard.fired[1].size() == 2);
  CHECK(heard.fired[2].size() == 2);
  // a's copy loses a's V, then the host's turret follows nobody.
  s.a->SendDeviceFire({.entity = kTurret, .kind = Kind::Lost});
  REQUIRE(heard.Run(s.All(), [&] { return heard.fired[0].size() == 2; }));
  CHECK(heard.fired[0][1].kind == Kind::Lost);
  CHECK(heard.fired[0][1].player == a);
  CHECK(s.host->DevicesSeeing().at(a).empty());
  s.host->SendDeviceFire({.entity = kTurret, .kind = Kind::Idle});
  REQUIRE(
      heard.Run(s.All(), [&] { return heard.fired[1].size() == 3 && heard.fired[2].size() == 3; }));
  CHECK(heard.fired[2][2].kind == Kind::Idle);
}

TEST_CASE("a device's fire: a guest that vanishes is let go by the turrets that had its V") {
  using Kind = proto::DeviceFireKind;
  auto s = Start(true, {.timeout = 1000ms, .takeover = 400ms, .digest = 100ms});
  Heard heard;
  const auto a = s.a->You();
  s.a->SendDeviceFire({.entity = 7, .kind = Kind::Seen});
  s.a->SendDeviceFire({.entity = 8, .kind = Kind::Seen});
  REQUIRE(heard.Run(s.All(), [&] { return heard.fired[0].size() == 2; }));
  s.a.reset(); // no goodbye
  REQUIRE(heard.Run({s.host.get(), s.b.get()}, [&] { return heard.fired[0].size() == 4; }));
  for (std::size_t i = 2; i < 4; ++i) {
    CHECK(heard.fired[0][i].kind == Kind::Lost);
    CHECK(heard.fired[0][i].player == a);
  }
  CHECK(heard.fired[0][2].entity + heard.fired[0][3].entity == 15);
  CHECK_FALSE(s.host->DevicesSeeing().contains(a));
}

TEST_CASE("a device's fire: a guest apart from the host speaks for its area's turrets") {
  using Kind = proto::DeviceFireKind;
  constexpr std::uint64_t kTurret = 0x7E77E8ull;
  auto s = Start(true, {.timeout = 1000ms, .takeover = 400ms, .digest = 100ms});
  Heard heard;
  const auto a = s.a->You(), b = s.b->You();
  // a and b together, 1 km from the host: a (the lower id) owns their area
  // and speaks for its turrets, on every game.
  const auto place = [](Endpoint &endpoint, float x) {
    endpoint.SendLocalState({.position = {x, 0.f, 0.f}});
  };
  REQUIRE(heard.Run(s.All(), [&] {
    place(*s.host, 0.f);
    place(*s.a, 1000.f);
    place(*s.b, 1005.f);
    return s.host->TurretSpeaker(b) == a && s.a->TurretSpeaker(a) == a &&
           s.b->TurretSpeaker(b) == a;
  }));
  CHECK(s.host->TurretSpeaker(s.host->You()) == s.host->You());
  // a's turret turns to b and fires: b hears it in a's name, the host (who
  // shows neither) does not.
  const proto::TargetRef atB{proto::TargetKind::Player, b};
  s.a->SendDeviceFire({.entity = kTurret, .kind = Kind::Aim, .target = atB, .at = {1.f, 2.f, 3.f}});
  s.a->SendDeviceFire(
      {.entity = kTurret, .kind = Kind::Shot, .target = atB, .at = {1.f, 2.f, 3.f}});
  REQUIRE(heard.Run(s.All(), [&] { return heard.fired[2].size() == 2; }));
  CHECK(heard.fired[2][0].kind == Kind::Aim);
  CHECK(heard.fired[2][0].player == a);
  CHECK(heard.fired[2][1].kind == Kind::Shot);
  CHECK(heard.fired[2][1].target == atB);
  CHECK(heard.fired[2][1].timeUs != 0);
  CHECK(heard.fired[2][1].timeUs <= s.host->HostNowUs());
  // b is no speaker: its "shot" goes nowhere.
  s.b->SendDeviceFire({.entity = kTurret, .kind = Kind::Shot, .target = atB});
  heard.Run(s.All(), [] { return false; }, 100ms);
  CHECK(heard.fired[0].empty());
  CHECK(heard.fired[1].empty());
  // b's copy locks b's V: the host passes it to a, whose turret takes b's
  // puppet; once.
  s.b->SendDeviceFire({.entity = kTurret, .kind = Kind::Seen, .at = {1.f, 2.f, 3.f}});
  s.b->SendDeviceFire({.entity = kTurret, .kind = Kind::Seen, .at = {1.f, 2.f, 3.f}});
  REQUIRE(heard.Run(s.All(), [&] { return heard.fired[1].size() == 1; }));
  heard.Run(s.All(), [] { return false; }, 100ms);
  CHECK(heard.fired[1].size() == 1);
  CHECK(heard.fired[1][0].kind == Kind::Seen);
  CHECK(heard.fired[1][0].player == b);
  CHECK(heard.fired[0].empty());
  CHECK(s.host->DevicesSeeing().at(b).at(kTurret) == a);
  // ...and loses it: to a again.
  s.b->SendDeviceFire({.entity = kTurret, .kind = Kind::Lost});
  REQUIRE(heard.Run(s.All(), [&] { return heard.fired[1].size() == 2; }));
  CHECK(heard.fired[1][1].kind == Kind::Lost);
  CHECK(heard.fired[1][1].player == b);
  CHECK(s.host->DevicesSeeing().at(b).empty());
  // Seen again, then b vanishes: a's turret lets it go.
  s.b->SendDeviceFire({.entity = kTurret, .kind = Kind::Seen});
  REQUIRE(heard.Run(s.All(), [&] { return heard.fired[1].size() == 3; }));
  s.b.reset(); // no goodbye
  REQUIRE(heard.Run(s.All(), [&] { return heard.fired[1].size() == 4; }, 5s));
  CHECK(heard.fired[1][3].kind == Kind::Lost);
  CHECK(heard.fired[1][3].player == b);
  CHECK(heard.fired[0].empty());
}

TEST_CASE("devices: who speaks for a player's turrets, and where their fire goes") {
  using Kind = proto::DeviceFireKind;
  using devices::FireRoute;
  constexpr proto::PlayerId host = 1, a = 2, b = 3, none = proto::kNoPlayer;
  // The host's game for itself and for whoever it is linked with; apart,
  // the area's owner (the player's own game if none is known).
  CHECK(devices::TurretSpeaker(host, host, false, a) == host);
  CHECK(devices::TurretSpeaker(a, host, true, a) == host);
  CHECK(devices::TurretSpeaker(b, host, false, a) == a);
  CHECK(devices::TurretSpeaker(b, host, false, none) == b);
  // A guest's turret fire: relayed when it speaks, else dropped.
  CHECK(devices::RouteFire(Kind::Aim, a, a, host) == FireRoute::Relay);
  CHECK(devices::RouteFire(Kind::Shot, b, a, host) == FireRoute::Drop);
  CHECK(devices::RouteFire(Kind::Idle, a, host, host) == FireRoute::Drop);
  // A copy's word: ours when we speak, the speaker's, never its own.
  CHECK(devices::RouteFire(Kind::Seen, b, host, host) == FireRoute::Ours);
  CHECK(devices::RouteFire(Kind::Seen, b, a, host) == FireRoute::Speaker);
  CHECK(devices::RouteFire(Kind::Lost, a, a, host) == FireRoute::Drop);
  CHECK(devices::RouteFire(Kind::Seen, host, host, host) == FireRoute::Drop);
  CHECK(devices::RouteFire(Kind::Seen, none, host, host) == FireRoute::Drop);
  // What a guest hears: its speaker's fire, a copy's word when it speaks.
  CHECK(devices::HearsFire(Kind::Shot, none, b, host, host));
  CHECK(devices::HearsFire(Kind::Shot, a, b, a, host));
  CHECK_FALSE(devices::HearsFire(Kind::Shot, a, b, host, host));
  CHECK_FALSE(devices::HearsFire(Kind::Shot, a, a, a, host));
  CHECK_FALSE(devices::HearsFire(Kind::Shot, none, b, a, host));
  CHECK(devices::HearsFire(Kind::Seen, b, a, a, host));
  CHECK_FALSE(devices::HearsFire(Kind::Seen, b, a, host, host));
  CHECK_FALSE(devices::HearsFire(Kind::Seen, a, a, a, host));
  CHECK_FALSE(devices::HearsFire(Kind::Seen, b, host, host, host));
}

// ---- A device's quickhack, on every copy (devices.md) ----

namespace {
constexpr std::uint64_t kTv = 0x5150'7476'0000'0001ULL, kTvClass = 0x7465'6c65ull;

proto::DeviceHack TvHack(float seconds, proto::PlayerId player = proto::kNoPlayer,
                         std::uint64_t startUs = 0) {
  return {.player = player,
          .entity = kTv,
          .cls = kTvClass,
          .kind = proto::DeviceHackKind::Distraction,
          .action = 0x2a'0000'1234ULL,
          .seconds = seconds,
          .startUs = startUs};
}
} // namespace

TEST_CASE("device hacks: one hold per device; another player's second is a double") {
  devices::Hacks hacks;
  constexpr std::uint64_t kS = 1'000'000;
  CHECK(hacks.Judge(TvHack(10.f, 2, 100 * kS), 100 * kS) == devices::Hacks::Verdict::Pass);
  CHECK(hacks.Holder({kTv, kTvClass}, 105 * kS) == 2);
  // Another player within its length: a double, counted; the same player: passes.
  CHECK(hacks.Judge(TvHack(10.f, 3, 104 * kS), 104 * kS) == devices::Hacks::Verdict::Double);
  CHECK(hacks.Doubled() == 1);
  CHECK(hacks.Judge(TvHack(10.f, 2, 106 * kS), 106 * kS) == devices::Hacks::Verdict::Pass);
  // Run out: anyone's.
  CHECK(hacks.Holder({kTv, kTvClass}, 117 * kS) == proto::kNoPlayer);
  CHECK(hacks.Judge(TvHack(10.f, 3, 117 * kS), 117 * kS) == devices::Hacks::Verdict::Pass);
  // A hack at once holds a second; a start later than now counts from now.
  auto trap = TvHack(0.f, 2, 200 * kS);
  trap.entity = 9;
  CHECK(hacks.Judge(trap, 200 * kS) == devices::Hacks::Verdict::Pass);
  trap.player = 3;
  CHECK(hacks.Judge(trap, 200 * kS + kS / 2) == devices::Hacks::Verdict::Double);
  CHECK(hacks.Judge(trap, 201 * kS) == devices::Hacks::Verdict::Pass);
  auto future = TvHack(5.f, 2, 900 * kS);
  future.entity = 10;
  CHECK(hacks.Judge(future, 300 * kS) == devices::Hacks::Verdict::Pass);
  CHECK(hacks.Holder({10, kTvClass}, 306 * kS) == proto::kNoPlayer);
}

TEST_CASE("device hacks: bounded, the one that ends first makes room") {
  devices::Hacks hacks;
  for (std::uint64_t i = 0; i < devices::kMaxDeviceHacks; ++i) {
    auto hack = TvHack(10.f + static_cast<float>(i), 2, 0);
    hack.entity = i + 1;
    REQUIRE(hacks.Judge(hack, 0) == devices::Hacks::Verdict::Pass);
  }
  auto more = TvHack(30.f, 3, 0);
  more.entity = 100'000;
  CHECK(hacks.Judge(more, 0) == devices::Hacks::Verdict::Pass);
  CHECK(hacks.Size() == devices::kMaxDeviceHacks);
  CHECK(hacks.Holder({1, kTvClass}, 0) == proto::kNoPlayer); // the first to end went
  CHECK(hacks.Holder({2, kTvClass}, 0) == 2);
}

TEST_CASE("device hacks: what is left to play, and whether our copy plays it") {
  constexpr std::uint64_t kS = 1'000'000;
  // Played with what is left on the host clock.
  CHECK(devices::HackLeft(10.f, 100 * kS, 100 * kS).value_or(-1.f) == doctest::Approx(10.f));
  CHECK(devices::HackLeft(10.f, 100 * kS, 103 * kS).value_or(-1.f) == doctest::Approx(7.f));
  CHECK(devices::HackLeft(10.f, 100 * kS, 99 * kS).value_or(-1.f) ==
        doctest::Approx(10.f)); // a clock behind
  CHECK_FALSE(devices::HackLeft(10.f, 100 * kS, 110 * kS - kS / 8).has_value());
  CHECK_FALSE(devices::HackLeft(10.f, 100 * kS, 200 * kS).has_value());
  // At once: within 3 s of its start, else what it did is in the state.
  CHECK(devices::HackLeft(0.f, 100 * kS, 102 * kS).value_or(-1.f) == doctest::Approx(0.f));
  CHECK_FALSE(devices::HackLeft(0.f, 100 * kS, 104 * kS).has_value());
  // Our copy: in our world and not playing a hack still.
  CHECK(devices::ReplayOf(true, 0.f) == devices::Replay::Play);
  CHECK(devices::ReplayOf(true, 3.f) == devices::Replay::Playing);
  CHECK(devices::ReplayOf(false, 0.f) == devices::Replay::NotHere);
}

TEST_CASE("device hacks: a distraction played without the wheel waits for its investigators") {
  using K = proto::DeviceHackKind;
  const auto kind = [](K k) { return static_cast<std::int32_t>(k); };
  // Kinds that bring NPCs to look: listed first, run kPrimeS later.
  CHECK(devices::PrimeSeconds(kind(K::Distraction), 12.f) == doctest::Approx(devices::kPrimeS));
  CHECK(devices::PrimeSeconds(kind(K::GlitchScreen), 8.f) == doctest::Approx(devices::kPrimeS));
  CHECK(devices::PrimeSeconds(kind(K::HighPitchNoise), 5.f) == doctest::Approx(devices::kPrimeS));
  // Just long enough to wait, or not: at once.
  CHECK(devices::PrimeSeconds(kind(K::Distraction), devices::kPrimeS + devices::kHackLeastS) ==
        doctest::Approx(devices::kPrimeS));
  CHECK(devices::PrimeSeconds(kind(K::Distraction),
                              devices::kPrimeS + devices::kHackLeastS - 0.01f) == 0.f);
  // The others bring nobody to look, or happen at once.
  CHECK(devices::PrimeSeconds(kind(K::Overload), 12.f) == 0.f);
  CHECK(devices::PrimeSeconds(kind(K::Activate), 12.f) == 0.f);
  CHECK(devices::PrimeSeconds(kind(K::AoeDamage), 0.f) == 0.f);
  CHECK(devices::PrimeSeconds(-1, 12.f) == 0.f);
}

TEST_CASE("device hacks: a copy told to glitch by a lure it plays leaves the glitch to it") {
  using K = proto::DeviceHackKind;
  const auto kind = [](K k) { return static_cast<std::int32_t>(k); };
  // Another player's lure playing on our copy: its action glitches it.
  CHECK(devices::GlitchIsTheHacks(kind(K::Distraction), 12.f));
  CHECK(devices::GlitchIsTheHacks(kind(K::GlitchScreen), 0.1f));
  CHECK(devices::GlitchIsTheHacks(kind(K::HighPitchNoise), 5.f));
  // Over, or none: the word's glitch is played (a late joiner, a stream-in).
  CHECK_FALSE(devices::GlitchIsTheHacks(kind(K::Distraction), 0.f));
  CHECK_FALSE(devices::GlitchIsTheHacks(kind(K::Distraction), -1.f));
  CHECK_FALSE(devices::GlitchIsTheHacks(-1, 12.f));
  // A kind that lures nobody: its glitch is what it left (a trap set off).
  CHECK_FALSE(devices::GlitchIsTheHacks(kind(K::Activate), 12.f));
  CHECK_FALSE(devices::GlitchIsTheHacks(kind(K::Overload), 12.f));
}

TEST_CASE("devices: with every device exposed by default, the exposed bit is not compared") {
  constexpr auto E = proto::kDeviceExposed;
  constexpr auto B = proto::kDeviceBreached;
  // A breached access point: the host's word has it exposed, our look cannot.
  CHECK(devices::Matches(B, B | E, true));
  CHECK(devices::Matches(B | E, B, true));
  CHECK_FALSE(devices::Matches(B, B | E, false));
  CHECK(devices::Matches(B | E, B | E, false));
  // Every other bit still counts.
  CHECK_FALSE(devices::Matches(E, B | E, true));
  CHECK_FALSE(devices::Matches(proto::kDeviceOpen, 0, true));
}

TEST_CASE("devices: a lift the host's quest holds is held on our copy on its way, never at rest") {
  constexpr auto P = proto::kDevicePaused;
  // gamePlatformMovementState: 0 stopped, 1 paused, 2 up, 3 down.
  CHECK(devices::LiftPause(2, true) == 1);
  CHECK(devices::LiftPause(3, true) == 1);
  CHECK(devices::LiftPause(1, true) == 0);   // held already
  CHECK(devices::LiftPause(0, true) == 0);   // arrived first: nothing to hold
  CHECK(devices::LiftPause(1, false) == -1); // let go
  CHECK(devices::LiftPause(2, false) == 0);
  CHECK(devices::LiftPause(0, false) == 0);
  // Ours at rest matches a word that holds it (its floor says the rest);
  // one on its way does not, until held.
  CHECK(devices::Matches(0, P, false, false));
  CHECK_FALSE(devices::Matches(0, P, false, true));
  CHECK(devices::Matches(P, P, false, true));
  CHECK_FALSE(devices::Matches(P, 0, false, true));
}

TEST_CASE("devices: an automatic door's closing is each game's own, its opening asked") {
  constexpr std::uint16_t O = proto::kDeviceOpen, L = proto::kDeviceLocked,
                          I = proto::kDeviceIndestructible;
  // Ours shut by itself, the word open: neither asked nor put back.
  CHECK(devices::ClosesItself(true, I, O | I));
  // Not an automatic door, or another bit differs too, or ours is open.
  CHECK_FALSE(devices::ClosesItself(false, I, O | I));
  CHECK_FALSE(devices::ClosesItself(true, L, O));
  CHECK_FALSE(devices::ClosesItself(true, O, 0));
  CHECK_FALSE(devices::ClosesItself(true, 0, 0));
}

TEST_CASE("devices: an automatic door's own state is shut, any other device's as read") {
  constexpr std::uint16_t O = proto::kDeviceOpen, L = proto::kDeviceLocked,
                          I = proto::kDeviceInvulnerable;
  // Open by itself at the first look: kept shut, the rest as read.
  CHECK(devices::OwnFlags(true, O | I) == I);
  CHECK(devices::OwnFlags(true, L) == L);
  CHECK(devices::OwnFlags(true, 0) == 0);
  // Any other door (or device): as read, open or not.
  CHECK(devices::OwnFlags(false, O | I) == (O | I));
  CHECK(devices::OwnFlags(false, L) == L);
}

TEST_CASE("devices: a guest's camera watch feeds the host's security system once a second in "
          "combat") {
  CHECK(devices::CameraFeeds(true, true, false, 1.f));
  CHECK(devices::CameraFeeds(true, true, false, -3.f)); // a clock gone back
  CHECK_FALSE(devices::CameraFeeds(true, true, false, 0.5f));
  CHECK_FALSE(devices::CameraFeeds(false, true, false, 5.f)); // no alarm: none raised by us
  CHECK_FALSE(devices::CameraFeeds(true, false, false, 5.f));
  CHECK_FALSE(devices::CameraFeeds(true, true, true, 5.f)); // turned: it sees no V
}

TEST_CASE("devices: a camera's copy loses our V past its senses' reach") {
  // pair-devices-camera-watch: our V 230 m off a camera that senses 30 m.
  CHECK(devices::CameraLosesTarget(230.f, 30.f));
  CHECK(devices::CameraLosesTarget(30.f, 30.f)); // vanilla's >=
  CHECK_FALSE(devices::CameraLosesTarget(12.f, 30.f));
  CHECK_FALSE(devices::CameraLosesTarget(230.f, 0.f)); // no cone: unknown, kept
  CHECK_FALSE(devices::CameraLosesTarget(230.f, -1.f));
}

TEST_CASE("a lift a quest paused keeps the floor its record named, and starts no ride") {
  // gamePlatformMovementState: 0 stopped, 1 paused, 2 up, 3 down.
  CHECK_FALSE(devices::LiftRides(0));
  CHECK(devices::LiftRides(1));
  CHECK(devices::LiftRides(2));
  CHECK(devices::LiftRides(3));
  // At rest: the floor it is at, whatever target it last had.
  CHECK(devices::LiftFloor(0, 5, 2, 5) == 2);
  // Riding from 2 to 5: floor 5 (its active floor is 2 until it arrives).
  CHECK(devices::LiftFloor(3, 5, 2, 2) == 5);
  CHECK(devices::LiftFloor(2, -1, 2, 2) == 2);
  // Held there by a quest: floor 5 still, as the record named it.
  CHECK(devices::LiftFloor(1, 5, 2, 5) == 5);
  // Paused at rest at floor 3 (its target is 0 before any ride, and after
  // a load): floor 3, as before.
  CHECK(devices::LiftFloor(1, 0, 3, 3) == 3);
  // Never read before: where it is.
  CHECK(devices::LiftFloor(1, 0, 3, -1) == 3);
}

TEST_CASE("device hacks: a hack that ended on our copy still glitches while the word does") {
  constexpr auto G = proto::kDeviceGlitching;
  constexpr std::uint16_t kOpen = proto::kDeviceOpen;
  // Ended a moment ago, the word glitching (or no word yet): glitching.
  CHECK(devices::SeenFlags(kOpen, true, kOpen | G, 0.5f) == (kOpen | G));
  CHECK(devices::SeenFlags(0, false, 0, 29.f) == G);
  // The word says it is over, or the grace is over, or no hack ended: as it is.
  CHECK(devices::SeenFlags(kOpen, true, kOpen, 0.5f) == kOpen);
  CHECK(devices::SeenFlags(0, true, G, devices::kGlitchHoldS) == 0);
  CHECK(devices::SeenFlags(0, true, G, -1.f) == 0);
  // Glitching already: as it is.
  CHECK(devices::SeenFlags(G, true, 0, 0.5f) == G);
}

TEST_CASE("device hacks: our V's start of one is told, not its end, nor anyone else's") {
  constexpr auto kDistraction = static_cast<std::int32_t>(proto::DeviceHackKind::Distraction);
  constexpr auto kOverload = static_cast<std::int32_t>(proto::DeviceHackKind::Overload);
  constexpr auto kActivate = static_cast<std::int32_t>(proto::DeviceHackKind::Activate);
  CHECK(devices::TellsHack(kDistraction, true, true));
  CHECK_FALSE(devices::TellsHack(kDistraction, false, true)); // its completion
  CHECK_FALSE(devices::TellsHack(kDistraction, true, false)); // a replay's, a quest's
  CHECK(devices::TellsHack(kOverload, false, true));          // at once
  CHECK(devices::TellsHack(kActivate, false, true));
  CHECK(
      devices::TellsHack(static_cast<std::int32_t>(proto::DeviceHackKind::AoeDamage), false, true));
  CHECK_FALSE(devices::TellsHack(static_cast<std::int32_t>(proto::DeviceHackKind::HighPitchNoise),
                                 false, true));
  CHECK_FALSE(devices::TellsHack(-1, true, true));
  CHECK_FALSE(
      devices::TellsHack(static_cast<std::int32_t>(proto::kDeviceHackLast) + 1, true, true));
}

TEST_CASE("device hacks: our V's hack's end is no new hack of it") {
  // An overload's end: the same action at no length, until 1 s past it.
  CHECK(devices::OurHackEnds(0.f, 20.f, 19.f));
  CHECK(devices::OurHackEnds(0.f, 20.f, 20.9f));
  CHECK_FALSE(devices::OurHackEnds(0.f, 20.f, 21.f));
  CHECK_FALSE(devices::OurHackEnds(0.f, 0.f, 19.f)); // none of ours
  // pair-device-distract-streamed 2026-12-21: the distraction (12.7 s) told
  // at 42.38 came back at its full length at 55.17, its end.
  CHECK(devices::OurHackEnds(12.7f, 42.38f + 12.7f, 55.17f));
  CHECK(devices::OurHackEnds(12.7f, 55.08f, 54.7f));
  // A hack of ours long over, or none: a new one.
  CHECK_FALSE(devices::OurHackEnds(12.7f, 55.08f, 56.f));
  CHECK_FALSE(devices::OurHackEnds(12.7f, 55.08f, 42.38f));
  CHECK_FALSE(devices::OurHackEnds(12.7f, 0.f, 55.17f));
}

TEST_CASE("device hacks: a distraction is marked on any device, a turn or a shutdown on an "
          "enemy's") {
  constexpr auto G = proto::kDeviceGlitching;
  CHECK(devices::Marked(proto::kDeviceOn, G, false, false, -1));
  CHECK(devices::Marked(proto::kDeviceOn, G, true, false, -1));
  CHECK(devices::Marked(proto::kDeviceOn, proto::kDeviceFriendly, true, false, -1));
  CHECK_FALSE(devices::Marked(proto::kDeviceOn, proto::kDeviceFriendly, false, false, -1));
  CHECK(devices::Marked(proto::kDeviceOff, proto::kDeviceHacked, true, false, -1));
  CHECK_FALSE(devices::Marked(proto::kDeviceOff, proto::kDeviceHacked, false, false, -1));
  CHECK_FALSE(devices::Marked(proto::kDeviceOn, proto::kDeviceHacked, true, false, -1));
  CHECK_FALSE(devices::Marked(proto::kDeviceDisabled, proto::kDeviceHacked, true, false, -1));
  CHECK_FALSE(devices::Marked(proto::kDeviceOff, 0, true, false, -1));
  // A hack of theirs our copy plays (an overload that disabled it, a trap
  // set off at once): marked while it holds, on any device.
  CHECK(devices::Marked(proto::kDeviceDisabled, proto::kDeviceHacked, false, true, -1));
  CHECK(devices::Marked(proto::kDeviceOn, 0, false, true, -1));
  // Glitching after a hack of theirs that lures (a distraction): marked; a
  // trap set off, spent and glitching for good: not once it has played.
  using K = proto::DeviceHackKind;
  CHECK(devices::Marked(proto::kDeviceOn, G, false, false,
                        static_cast<std::int32_t>(K::Distraction)));
  CHECK(devices::Marked(proto::kDeviceOn, G, false, false,
                        static_cast<std::int32_t>(K::GlitchScreen)));
  CHECK_FALSE(
      devices::Marked(proto::kDeviceOff, G, false, false, static_cast<std::int32_t>(K::Activate)));
  CHECK_FALSE(
      devices::Marked(proto::kDeviceOn, G, true, false, static_cast<std::int32_t>(K::Overload)));
  CHECK(devices::Marked(proto::kDeviceOff, G, false, true, static_cast<std::int32_t>(K::Activate)));
}

TEST_CASE("device hacks: a guest never tells the glitch of a hack that ended") {
  constexpr auto G = proto::kDeviceGlitching;
  constexpr auto H = proto::kDeviceHacked;
  // The game sets the hacked bit as the glitch ends: told without the glitch.
  CHECK(devices::ToldFlags(H | G, 0.05f) == H);
  CHECK(devices::ToldFlags(G, 0.f) == 0); // an activation's, at once
  // While the hack plays, or long after: as it is.
  CHECK(devices::ToldFlags(H | G, -3.f) == (H | G));
  CHECK(devices::ToldFlags(G, devices::kGlitchHoldS) == G);
  CHECK(devices::ToldFlags(proto::kDeviceOpen, 1.f) == proto::kDeviceOpen);
}

TEST_CASE("a device's quickhack plays on every other game, once, in its hacker's name") {
  auto s = Start(true);
  std::vector<events::DeviceHacked> heard[3];
  const auto run = [&](const std::function<bool()> &done, std::chrono::milliseconds limit = 3s) {
    return Pump(
        s.All(),
        [&](std::size_t i, const auto &events) {
          for (const auto &event : events)
            if (const auto *hacked = std::get_if<events::DeviceHacked>(&event))
              heard[i].push_back(*hacked);
          return done();
        },
        limit);
  };
  // A guest's: the host's game and the other guest's play it, with what is left.
  s.a->SendDeviceHack(TvHack(10.f));
  REQUIRE(run([&] { return heard[0].size() == 1 && heard[2].size() == 1; }));
  CHECK(heard[0][0].hack.player == s.a->You());
  CHECK(heard[0][0].hack.entity == kTv);
  CHECK(heard[0][0].hack.kind == proto::DeviceHackKind::Distraction);
  CHECK(heard[0][0].left > 9.f);
  CHECK(heard[0][0].left <= 10.f);
  CHECK(heard[2][0].hack == heard[0][0].hack);
  CHECK(heard[1].empty()); // never our own back
  // The host's own, while a's holds the device: a double, nobody plays it.
  s.host->SendDeviceHack(TvHack(10.f));
  // b's too.
  s.b->SendDeviceHack(TvHack(10.f));
  run([] { return false; }, 300ms);
  CHECK(heard[0].size() == 1);
  CHECK(heard[1].empty());
  CHECK(heard[2].size() == 1);
  CHECK(s.host->DeviceHacks().Doubled() == 2);
  // Another device: the host's own reaches both guests.
  auto light = TvHack(0.f);
  light.entity = kTv + 1;
  light.kind = proto::DeviceHackKind::Activate;
  s.host->SendDeviceHack(light);
  REQUIRE(run([&] { return heard[1].size() == 1 && heard[2].size() == 2; }));
  CHECK(heard[1][0].hack.player == s.host->You());
  CHECK(heard[1][0].left == 0.f);
  CHECK(heard[0].size() == 1);
  // An unnamed device goes nowhere.
  auto unnamed = TvHack(5.f);
  unnamed.entity = 0;
  s.b->SendDeviceHack(unnamed);
  run([] { return false; }, 300ms);
  CHECK(heard[0].size() == 1);
  CHECK(heard[1].size() == 1);
}
