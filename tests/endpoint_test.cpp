// A real host and real guests over loopback UDP, in one process.

#include "ports.hpp"
#include "referee_expect.hpp"
#include "slowdown.hpp"
#include "tandem/combat.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/scaling.hpp"
#include "tandem/silent.hpp"
#include "tandem/timebubble.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <functional>
#include <future>
#include <limits>
#include <map>
#include <set>
#include <string>
#include <type_traits>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
using test::NextPort;

template <class E> bool Has(const std::vector<SessionEvent> &events) {
  for (const auto &event : events)
    if (std::holds_alternative<E>(event))
      return true;
  return false;
}

// Runs every endpoint until `done` holds or `limit` passes. `wait` is each
// endpoint's turn; 0 busy-loops, so no endpoint waits on another's turn.
bool Pump(std::vector<Endpoint *> endpoints,
          const std::function<bool(std::size_t, const std::vector<SessionEvent> &)> &done,
          std::chrono::milliseconds wait = 1ms, std::chrono::milliseconds limit = 2s) {
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(limit);
  bool finished = false;
  while (!finished && std::chrono::steady_clock::now() < deadline) {
    for (std::size_t i = 0; i < endpoints.size(); ++i)
      finished = done(i, endpoints[i]->Update(wait)) || finished;
  }
  return finished;
}

using Seen = std::function<void(std::size_t, const std::vector<SessionEvent> &)>;

// Runs the endpoints for `time`, whatever happens.
void PumpFor(
    std::vector<Endpoint *> endpoints, std::chrono::milliseconds time,
    const Seen &seen = [](std::size_t, const auto &) {}) {
  Pump(
      std::move(endpoints),
      [&](std::size_t i, const auto &events) {
        seen(i, events);
        return false;
      },
      1ms, time);
}

// Runs the endpoints until endpoint `which` reports the end of its session.
std::optional<std::string> EndOf(std::vector<Endpoint *> endpoints, std::size_t which,
                                 std::chrono::milliseconds limit = 3s) {
  std::optional<std::string> reason;
  Pump(
      std::move(endpoints),
      [&](std::size_t i, const auto &events) {
        for (const auto &event : events)
          if (const auto *ended = std::get_if<events::Ended>(&event); ended && i == which)
            reason = ended->reason;
        return reason.has_value();
      },
      1ms, limit);
  return reason;
}

double SecondsSince(std::chrono::steady_clock::time_point start) {
  return std::chrono::duration<double>(std::chrono::steady_clock::now() - start).count();
}

// Liveness tests run on a shorter clock than play (5 s, 2 s): the same rules,
// scaled down so the suite stays fast.
constexpr Timing kFast{.timeout = 1000ms, .takeover = 400ms};
} // namespace

TEST_CASE("a guest joins, both see each other's V") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);

  bool guestJoined = false, hostSawGuest = false;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0)
      hostSawGuest |= Has<events::PlayerJoined>(events);
    else
      guestJoined |= Has<events::Joined>(events);
    return guestJoined && hostSawGuest;
  }));
  CHECK(guest->You() == 2);
  CHECK(host->Players().size() == 2);

  proto::PlayerState fromGuest;
  fromGuest.player = 99; // a guest can't speak for someone else
  fromGuest.position = {1.f, 2.f, 3.f};
  guest->SendLocalState(fromGuest);
  host->SendLocalState(proto::PlayerState{.position = {7.f, 8.f, 9.f}});

  std::optional<proto::PlayerState> atHost, atGuest;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *remote = std::get_if<events::RemoteState>(&event))
        (i == 0 ? atHost : atGuest) = remote->state;
    return atHost && atGuest;
  }));
  CHECK(atHost->player == 2);
  CHECK(atHost->position == proto::Vec3{1.f, 2.f, 3.f});
  CHECK(atGuest->player == 1);
  CHECK(atGuest->position == proto::Vec3{7.f, 8.f, 9.f});
}

TEST_CASE("each side knows its link to the others (the co-op menu's ping)") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));

  CHECK(host->LinkStatsOf(a->You()).has_value());
  CHECK(host->LinkStatsOf(b->You()).has_value());
  CHECK(a->LinkStatsOf(1).has_value());              // the host
  CHECK_FALSE(a->LinkStatsOf(b->You()).has_value()); // reached through the host
  CHECK_FALSE(host->LinkStatsOf(1).has_value());     // ourselves
  CHECK_FALSE(host->LinkStatsOf(42).has_value());    // nobody
}

TEST_CASE("the host relays one guest to the other") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));

  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));

  a->SendLocalState(proto::PlayerState{.position = {5.f, 5.f, 5.f}});
  std::optional<proto::PlayerState> atB;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 2)
      for (const auto &event : events)
        if (const auto *remote = std::get_if<events::RemoteState>(&event))
          atB = remote->state;
    return atB.has_value();
  }));
  CHECK(atB->player == a->You());
}

TEST_CASE("guests share the host's clock") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE((host && guest));
  // A few pings for the offset to settle. The midpoint estimate is off by at
  // most half the round trip, so measure the method, not the test loop: no waits.
  Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) { return false; }, 0ms);
  const auto skew =
      static_cast<std::int64_t>(guest->HostNowUs()) - static_cast<std::int64_t>(host->HostNowUs());
  CHECK(std::abs(skew) < 500); // under half a millisecond over loopback
}

TEST_CASE("a leaving guest is reported") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE((host && guest));
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return host->Players().size() == 2; }));

  guest->Leave();
  REQUIRE(Pump({host.get()},
               [&](std::size_t, const auto &events) { return Has<events::PlayerLeft>(events); }));
  CHECK(host->Players().size() == 1);
}

TEST_CASE("looks travel on join, and a late joiner gets everyone's") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host", proto::Body::Male}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SetLocalAppearance({.body = proto::Body::Male, .look = {{1, 2}}, .items = {7}});

  // Set before joining: sent as soon as the guest is in.
  auto first = Endpoint::Join({"first"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(first, error);
  first->SetLocalAppearance({.body = proto::Body::Female, .look = {{3, 4}, {5, 6}}});

  std::optional<proto::Appearance> hostHeard, firstHeard;
  REQUIRE(Pump({host.get(), first.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *a = std::get_if<events::RemoteAppearance>(&event))
        (i == 0 ? hostHeard : firstHeard) = a->appearance;
    return hostHeard && firstHeard;
  }));
  CHECK(hostHeard->player == first->You());
  CHECK(hostHeard->look.size() == 2);
  CHECK(firstHeard->player == 1);
  CHECK(firstHeard->items == std::vector<std::uint64_t>{7});

  // A later guest receives the host's and the first guest's looks.
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::map<proto::PlayerId, proto::Appearance> lateHeard;
  REQUIRE(Pump({host.get(), first.get(), late.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *a = std::get_if<events::RemoteAppearance>(&event); a && i == 2)
        lateHeard[a->appearance.player] = a->appearance;
    return lateHeard.size() == 2;
  }));
  CHECK(lateHeard.at(1).body == proto::Body::Male);
  CHECK(lateHeard.at(first->You()).look.size() == 2);
}

TEST_CASE("what a guest holds and its shots reach the host, stamped") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  // Before joining: sent once in, a mod's record with its hint (what the
  // host resolves it by); the host holds nothing, which the guest hears.
  const proto::RecordHint hint{.type = 0x1234, .tag = 0x5678};
  host->SetLocalHeld({});
  guest->SetLocalHeld({.right = 42, .rightHint = hint});
  std::optional<proto::Held> held;
  std::optional<proto::Shot> shot;
  bool shotSent = false;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1 && guest->IsJoined() && !shotSent) {
      guest->SendLocalShot({.player = 99, .hand = proto::Hand::Right, .effect = 16});
      shotSent = true;
    }
    for (const auto &event : events) {
      if (const auto *h = std::get_if<events::RemoteHeld>(&event); h && i == 0)
        held = h->held;
      if (const auto *s = std::get_if<events::RemoteShot>(&event); s && i == 0)
        shot = s->shot;
    }
    return held && shot;
  }));
  CHECK(held->right == 42);
  CHECK(held->rightHint == hint);
  CHECK(held->player == guest->You());
  CHECK(shot->player == guest->You());
  CHECK(shot->effect == 16);
}

TEST_CASE("a guest's hit reaches the host, stamped; health reaches guests, late ones too") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcHealth({.npc = 7, .health = 0.5f}); // before anyone joined: kept

  std::optional<proto::NpcHit> hit;
  std::optional<proto::NpcHealth> health;
  bool hitSent = false;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1 && guest->IsJoined() && !hitSent) {
      guest->SendNpcHit({.player = 99, .npc = 7, .damage = 30.f, .flags = proto::kHitWeakSpot});
      hitSent = true;
    }
    for (const auto &event : events) {
      if (const auto *h = std::get_if<events::NpcHitBy>(&event); h && i == 0)
        hit = h->hit;
      if (const auto *h = std::get_if<events::HostNpcHealth>(&event); h && i == 1)
        health = h->health;
    }
    return hit && health;
  }));
  CHECK(hit->player == guest->You()); // a guest can't hit in someone else's name
  CHECK(hit->npc == 7);
  CHECK(hit->damage == 30.f);
  CHECK(health->health == 0.5f);

  // The host's own "hits" are its game's: nothing is sent.
  host->SendNpcHit({.npc = 7, .damage = 1.f});
  // Gone: no health kept for the next joiner.
  host->SendNpcGone({.npc = 7, .reason = 1});
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  bool lateJoined = false, lateGotHealth = false;
  Pump({host.get(), guest.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 2) {
      lateJoined |= Has<events::Joined>(events);
      lateGotHealth |= Has<events::HostNpcHealth>(events);
    }
    return false; // run the full two seconds: nothing more may arrive
  });
  CHECK(lateJoined);
  CHECK_FALSE(lateGotHealth);
}

TEST_CASE("the health of an NPC the host never announced reaches no guest") {
  // A crowd driver that got out: our scripts track it, the host never
  // shared it (arms-host, 2026-12-14: the guest's referee, ids.unknown-npc).
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    return i == 1 && Has<events::HostNpcSpawn>(events);
  }));
  host->SendNpcHealth({.npc = 8, .health = 0.f});
  host->SendNpcHealth({.npc = 7, .health = 0.25f});
  std::set<proto::NpcId> heard;
  Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *h = std::get_if<events::HostNpcHealth>(&event); h && i == 1)
        heard.insert(h->health.npc);
    return heard.contains(7) && heard.contains(8);
  });
  CHECK(heard == std::set<proto::NpcId>{7});
}

TEST_CASE("an NPC's new look reaches its copies once, and late joiners spawn it in that look") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  host->SendNpcSpawn({.npc = 7, .record = 1, .appearance = 0xA0});
  std::vector<std::uint64_t> looks; // the guest's spawns of NPC 7
  const auto spawns = [](const std::vector<SessionEvent> &events, std::vector<std::uint64_t> &out) {
    for (const auto &event : events)
      if (const auto *spawn = std::get_if<events::HostNpcSpawn>(&event))
        out.push_back(spawn->spawn.appearance);
  };
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      spawns(events, looks);
    return !looks.empty();
  }));
  // Its game changed its look (a boss's stage): said again, and again.
  host->SendNpcSpawn({.npc = 7, .record = 1, .appearance = 0xA3});
  host->SendNpcSpawn({.npc = 7, .record = 1, .appearance = 0xA3});
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::vector<std::uint64_t> lateLooks;
  Pump({host.get(), guest.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      spawns(events, looks);
    if (i == 2)
      spawns(events, lateLooks);
    return false; // the full two seconds: no repeat may arrive
  });
  CHECK(looks == std::vector<std::uint64_t>{0xA0, 0xA3});
  CHECK(lateLooks == std::vector<std::uint64_t>{0xA3});
}

TEST_CASE("quickhacks: uploads to the host, states to all, NPC hacks and car hacks to one V") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(a, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(b, error);
  REQUIRE(Pump({host.get(), a.get(), b.get()},
               [&](std::size_t, const auto &) { return a->IsJoined() && b->IsJoined(); }));

  // NPC 7 is the host's, shared with both (regions: its word to one V goes
  // only to a game that shows it).
  host->SendNpcSpawn({.npc = 7, .record = 1});
  // a uploads on NPC 7: the host hears it in a's name, nobody else does.
  a->SendNpcHack({.player = 99, .npc = 7, .action = 0x55, .uploadMs = 1200});
  std::optional<proto::NpcHack> upload;
  int othersHeard = 0;
  PumpFor({host.get(), a.get(), b.get()}, 300ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *h = std::get_if<events::NpcHackBy>(&event)) {
        if (i == 0)
          upload = h->hack;
        else
          ++othersHeard;
      }
  });
  REQUIRE(upload);
  CHECK(upload->player == a->You());
  CHECK(upload->uploadMs == 1200);
  CHECK(othersHeard == 0);

  // The host tells everyone what runs on it; the effect reaches all but
  // the V whose hack it is.
  host->SendNpcHackState({.npc = 7, .player = a->You(), .action = 0x55});
  host->SendNpcStatus({.npc = 7, .player = a->You(), .effect = 0x66, .applied = true});
  // A host netrunner hacks b's V: only b hears it.
  host->SendPlayerHack({.player = b->You(), .npc = 7, .action = 0x77, .flags = 1});
  int states = 0, statusA = 0, statusB = 0, hackA = 0, hackB = 0;
  PumpFor({host.get(), a.get(), b.get()}, 300ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events) {
      if (std::holds_alternative<events::HostNpcHackState>(event))
        ++states;
      if (std::holds_alternative<events::HostNpcStatus>(event))
        ++(i == 1 ? statusA : statusB);
      if (const auto *h = std::get_if<events::HostPlayerHack>(&event)) {
        ++(i == 1 ? hackA : hackB);
        CHECK(h->hack.action == 0x77);
      }
    }
  });
  CHECK(states == 2);
  CHECK(statusA == 0);
  CHECK(statusB == 1);
  CHECK(hackA == 0);
  CHECK(hackB == 1);
  // An effect of a player no longer in the session ends as nobody's (a
  // game that joined since never heard of that player).
  host->SendNpcStatus({.npc = 7, .player = 9, .effect = 0x67});
  std::vector<proto::PlayerId> named;
  PumpFor({host.get(), a.get(), b.get()}, 300ms, [&](std::size_t, const auto &events) {
    for (const auto &event : events)
      if (const auto *s = std::get_if<events::HostNpcStatus>(&event); s && s->status.effect == 0x67)
        named.push_back(s->status.player);
  });
  CHECK(named == std::vector<proto::PlayerId>(2, proto::kNoPlayer));

  // a hacks the car b drives: it goes through the host to b, in a's name;
  // and one the host drives stays on the host.
  a->SendVehicleHack({.player = 99, .driver = b->You(), .hack = proto::CarHack::ForceBrakes});
  a->SendVehicleHack({.driver = host->You(), .hack = proto::CarHack::Explode, .seconds = 2.f});
  std::optional<proto::VehicleHack> onB, onHost;
  PumpFor({host.get(), a.get(), b.get()}, 300ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *h = std::get_if<events::VehicleHackOn>(&event)) {
        CHECK(i != 1);
        (i == 2 ? onB : onHost) = h->hack;
      }
  });
  REQUIRE(onB);
  CHECK(onB->player == a->You());
  CHECK(onB->hack == proto::CarHack::ForceBrakes);
  REQUIRE(onHost);
  CHECK(onHost->player == a->You());
  CHECK(onHost->seconds == 2.f);
}

TEST_CASE("quickhacks: an upload starts only for the game that asked it, not its next one") {
  // soak-host 2026-12-05: the host's game thread stalled 144 s with a guest's
  // upload request queued; the guest came back twice under its id meanwhile,
  // and the host then started the upload in its name (reply.unasked).
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  const auto id = a->You();
  const proto::NpcHackState started{
      .npc = 7, .player = id, .action = 0x55, .step = proto::HackStep::Started, .uploadMs = 1500};
  const auto asked = [&](const std::vector<Endpoint *> &endpoints) {
    return Pump(endpoints, [&](std::size_t i, const auto &events) {
      return i == 0 && Has<events::NpcHackBy>(events);
    });
  };
  const auto startsHeard = [&](const std::vector<Endpoint *> &endpoints) {
    int heard = 0;
    PumpFor(endpoints, 300ms, [&](std::size_t i, const auto &events) {
      for (const auto &event : events)
        if (const auto *s = std::get_if<events::HostNpcHackState>(&event);
            s && i == 1 && s->state.step == proto::HackStep::Started)
          ++heard;
    });
    return heard;
  };

  // Asked once: said once; a second start of that one request is not said.
  a->SendNpcHack({.npc = 7, .action = 0x55, .uploadMs = 1500});
  REQUIRE(asked({host.get(), a.get()}));
  host->SendNpcHackState(started);
  host->SendNpcHackState(started);
  CHECK(startsHeard({host.get(), a.get()}) == 1);

  // Asked again, then a's game crashes and comes back under its id before
  // the host's game answers: the answer was its old game's, not said.
  a->SendNpcHack({.npc = 7, .action = 0x55, .uploadMs = 1500});
  REQUIRE(asked({host.get(), a.get()}));
  a.reset();
  PumpFor({host.get()}, kFast.takeover + 100ms);
  auto back = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(back);
  // Until its new game has the host's welcome too: the host says it returned
  // first, and You() is 0 until the welcome lands (CI, 5ba08fb0).
  bool returned = false;
  REQUIRE(Pump({host.get(), back.get()}, [&](std::size_t i, const auto &events) {
    returned |= i == 0 && Has<events::PlayerReturned>(events);
    return back->IsJoined() && returned;
  }));
  REQUIRE(back->You() == id);
  host->SendNpcHackState(started);
  CHECK(startsHeard({host.get(), back.get()}) == 0);

  // Its new game's own request is answered as ever.
  back->SendNpcHack({.npc = 7, .action = 0x55, .uploadMs = 1500});
  REQUIRE(asked({host.get(), back.get()}));
  host->SendNpcHackState(started);
  CHECK(startsHeard({host.get(), back.get()}) == 1);
}

TEST_CASE("uploads: the steps of an upload whose player left are not said") {
  // sim-fuzz --players 4, seed 5019: a chaos guest vanished mid-upload; the
  // NPC's game finished it and said so, naming a player a guest that joined
  // since never heard of (ids.unknown-player).
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->IsJoined() && b->IsJoined() && b->Players().size() == 3;
  }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  const auto id = a->You();
  a->SendNpcHack({.npc = 7, .action = 0x55, .uploadMs = 1500});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    return i == 0 && Has<events::NpcHackBy>(events);
  }));
  host->SendNpcHackState(
      {.npc = 7, .player = id, .action = 0x55, .step = proto::HackStep::Started, .uploadMs = 1500});
  a->Leave("gone");
  REQUIRE(Pump({host.get(), b.get()},
               [&](std::size_t, const auto &) { return !b->Players().contains(id); }));
  host->SendNpcHackState(
      {.npc = 7, .player = id, .action = 0x55, .step = proto::HackStep::Done, .uploadMs = 1500});
  int done = 0;
  PumpFor({host.get(), b.get()}, 300ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *s = std::get_if<events::HostNpcHackState>(&event);
          s && i == 1 && s->state.step == proto::HackStep::Done)
        ++done;
  });
  CHECK(done == 0);
}

TEST_CASE("takedowns: an action is answered only to the game that asked it, not its next one") {
  // As the uploads above: a guest's grab queued on the host through a stall
  // across the guest's rejoin was answered to its next game (reply.unasked),
  // and the host's game held the NPC in the name of a game that never asked.
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  const auto id = a->You();
  const proto::NpcActionReply reply{.npc = 7, .kind = proto::NpcActionKind::Grab, .accepted = true};
  const auto asked = [&](const std::vector<Endpoint *> &endpoints) {
    return Pump(endpoints, [&](std::size_t i, const auto &events) {
      return i == 0 && Has<events::NpcActionBy>(events);
    });
  };
  const auto answersHeard = [&](const std::vector<Endpoint *> &endpoints) {
    int heard = 0;
    PumpFor(endpoints, 300ms, [&](std::size_t i, const auto &events) {
      for (const auto &event : events)
        if (std::holds_alternative<events::NpcActionAnswered>(event) && i == 1)
          ++heard;
    });
    return heard;
  };

  // Asked once: answered once; a second answer to that one request is not said.
  a->SendNpcAction({.npc = 7, .kind = proto::NpcActionKind::Grab});
  REQUIRE(asked({host.get(), a.get()}));
  host->SendNpcActionReply(id, reply);
  host->SendNpcActionReply(id, reply);
  CHECK(answersHeard({host.get(), a.get()}) == 1);

  // Asked again, then a's game crashes and comes back under its id before
  // the host's game answers: the answer was its old game's, not said.
  a->SendNpcAction({.npc = 7, .kind = proto::NpcActionKind::Grab});
  REQUIRE(asked({host.get(), a.get()}));
  a.reset();
  PumpFor({host.get()}, kFast.takeover + 100ms);
  auto back = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(back);
  // Until its new game has the host's welcome too (You() is 0 before it).
  bool returned = false;
  REQUIRE(Pump({host.get(), back.get()}, [&](std::size_t i, const auto &events) {
    returned |= i == 0 && Has<events::PlayerReturned>(events);
    return back->IsJoined() && returned;
  }));
  REQUIRE(back->You() == id);
  host->SendNpcActionReply(id, reply);
  CHECK(answersHeard({host.get(), back.get()}) == 0);

  // Its new game's own request is answered as ever.
  back->SendNpcAction({.npc = 7, .kind = proto::NpcActionKind::Grab});
  REQUIRE(asked({host.get(), back.get()}));
  host->SendNpcActionReply(id, reply);
  CHECK(answersHeard({host.get(), back.get()}) == 1);
}

TEST_CASE("takedowns: a game back under its old id holds nothing its old game held") {
  // Pass 5: the host's takeover kept the old game's grabs and region hold;
  // its puppet stays, so the NPC's game never saw "its holder is gone": the
  // NPC stayed in the grab, or on the shoulder, for good, and the player's
  // group waited on a gig its new game never held.
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->IsJoined() && b->IsJoined() && b->Players().size() == 3;
  }));
  const auto id = a->You();
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcSpawn({.npc = 8, .record = 1});
  host->SendNpcHold({.npc = 7, .player = id, .how = proto::NpcHoldKind::Carried});
  host->SendNpcHold({.npc = 8, .player = host->You(), .how = proto::NpcHoldKind::Grappled});
  a->SetRegionHold(true);
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return b->NpcHolds().contains(7) && b->NpcHolds().contains(8) &&
           host->RegionHolders().contains(id);
  }));

  // a's game crashes and comes back under its id before its link timed out.
  a.reset();
  PumpFor({host.get(), b.get()}, kFast.takeover + 100ms);
  auto back = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(back);
  bool returned = false, ourGameFreed = false;
  REQUIRE(Pump({host.get(), back.get(), b.get()}, [&](std::size_t i, const auto &events) {
    returned |= i == 0 && Has<events::PlayerReturned>(events);
    for (const auto &event : events)
      if (const auto *hold = std::get_if<events::HostNpcHold>(&event);
          i == 0 && hold && hold->hold.npc == 7 && hold->hold.player == proto::kNoPlayer)
        ourGameFreed = true;
    return back->IsJoined() && returned && !b->NpcHolds().contains(7);
  }));
  REQUIRE(back->You() == id);
  // Its old game's hold ended for everyone, our own game included; the
  // host's own hold stands; its region hold ended.
  CHECK(ourGameFreed);
  CHECK(!host->NpcHolds().contains(7));
  CHECK(host->NpcHolds().contains(8));
  CHECK(b->NpcHolds().contains(8));
  CHECK(!host->RegionHolders().contains(id));
  PumpFor({host.get(), back.get(), b.get()}, 200ms);
  CHECK(!b->RegionHolders().contains(id));
  CHECK(!back->NpcHolds().contains(7));
}

TEST_CASE("an NPC's hit on a guest reaches that guest only, whole") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));

  host->SendNpcSpawn({.npc = 7, .record = 1}); // the attacker, shared with both
  const proto::PlayerHit sent{.player = a->You(),
                              .npc = 7,
                              .physical = 10.f,
                              .thermal = 2.f,
                              .attackType = 10,
                              .flags = proto::kHitWeakSpot,
                              .pierce = 0.25f,
                              .position = {1, 2, 3},
                              .direction = {0, 1, 0},
                              .attack = 0x1234,
                              .weapon = 0x5678,
                              .timeUs = host->HostNowUs()}; // (kept: only none is stamped)
  CHECK(host->SendPlayerHit(sent));
  // Nobody to send to: the host's own V, a player not in the session.
  CHECK_FALSE(host->SendPlayerHit({.player = host->You(), .physical = 1.f}));
  CHECK_FALSE(host->SendPlayerHit({.player = 42, .physical = 1.f}));
  // A guest never sends one for no NPC, nor for an NPC it does not run.
  CHECK_FALSE(b->SendPlayerHit({.player = a->You(), .physical = 99.f}));
  CHECK_FALSE(b->SendPlayerHit({.player = a->You(), .npc = 7, .physical = 99.f}));

  std::vector<proto::PlayerHit> atA, atB, atHost;
  PumpFor({host.get(), a.get(), b.get()}, 500ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *hit = std::get_if<events::HitByNpc>(&event))
        (i == 0 ? atHost : i == 1 ? atA : atB).push_back(hit->hit);
  });
  REQUIRE(atA.size() == 1);
  CHECK(atA[0] == sent);
  CHECK(atB.empty());
  CHECK(atHost.empty());
}

TEST_CASE("NPC animation states reach guests and late joiners; shots too; guests can't send them") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcSpawn({.npc = 8, .record = 1});
  // Kept before anyone joined; an NPC never announced (9) is dropped.
  host->SendNpcAnims({.npcs = {{.npc = 7, .highLevel = 2, .upperBody = 0, .weapon = 42},
                               {.npc = 9, .highLevel = 2}}});
  host->SendNpcAnims({.npcs = {{.npc = 8, .flags = proto::kNpcAnimInWorkspot, .workspot = 5}}});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);

  std::map<proto::NpcId, proto::NpcAnim> heard;
  std::optional<proto::NpcShot> shot;
  bool sent = false, hostHeardAnims = false;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1 && guest->IsJoined() && !sent) {
      // A guest's NPC messages are refused: it owns no NPC.
      guest->SendNpcAnims({.npcs = {{.npc = 7, .highLevel = 4}}});
      sent = true;
    }
    if (i == 0 && heard.size() == 2 && !shot)
      host->SendNpcShot({.npc = 7, .effect = 16});
    for (const auto &event : events) {
      if (const auto *a = std::get_if<events::HostNpcAnims>(&event); a && i == 1)
        for (const auto &anim : a->anims.npcs)
          heard[anim.npc] = anim;
      if (const auto *s = std::get_if<events::HostNpcShot>(&event); s && i == 1)
        shot = s->shot;
      hostHeardAnims |= i == 0 && Has<events::HostNpcAnims>(events);
    }
    return heard.size() == 2 && shot;
  }));
  CHECK_FALSE(heard.contains(9));
  CHECK(heard.at(7).weapon == 42);
  CHECK(heard.at(7).highLevel == 2);
  CHECK(heard.at(8).workspot == 5);
  CHECK(shot->effect == 16);
  CHECK_FALSE(hostHeardAnims);

  // Gone: its state is not handed to the next joiner.
  host->SendNpcGone({.npc = 8});
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::map<proto::NpcId, proto::NpcAnim> lateHeard;
  Pump({host.get(), guest.get(), late.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *a = std::get_if<events::HostNpcAnims>(&event); a && i == 2)
        for (const auto &anim : a->anims.npcs)
          lateHeard[anim.npc] = anim;
    return false; // the full two seconds: nothing more may arrive
  });
  CHECK(lateHeard.size() == 1);
  CHECK(lateHeard.contains(7));
}

TEST_CASE("A boss's AI events of one tick each reach its proxies, in order, repeats too") {
  // Cerberus's behaviour sends three together every ~130 ms (research
  // §13.218): each its own count, none merged into the tick's last.
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return guest->IsJoined(); }));

  constexpr std::uint64_t kStopYellow = 11, kFlareRed = 12, kStopScan = 13;
  proto::NpcAnims tick;
  std::uint8_t seq = 0;
  for (int burst = 0; burst < 2; ++burst)
    for (const auto event : {kStopYellow, kFlareRed, kStopScan})
      tick.npcs.push_back({.npc = 7, .highLevel = 2, .aiEvent = event, .aiSeq = ++seq});
  host->SendNpcAnims(tick);

  std::vector<std::pair<std::uint64_t, std::uint8_t>> heard;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *a = std::get_if<events::HostNpcAnims>(&event); a && i == 1)
        for (const auto &anim : a->anims.npcs)
          heard.emplace_back(anim.aiEvent, anim.aiSeq);
    return heard.size() >= 6;
  }));
  CHECK(heard == std::vector<std::pair<std::uint64_t, std::uint8_t>>{{kStopYellow, 1},
                                                                     {kFlareRed, 2},
                                                                     {kStopScan, 3},
                                                                     {kStopYellow, 4},
                                                                     {kFlareRed, 5},
                                                                     {kStopScan, 6}});
}

namespace {
// The pause changes an endpoint reported, in order.
void CollectPauses(const std::vector<SessionEvent> &events, std::vector<proto::Pause> &into) {
  for (const auto &event : events)
    if (const auto *p = std::get_if<events::PauseChanged>(&event))
      into.push_back(p->pause);
}
} // namespace

TEST_CASE("a guest's pause menu reaches the host and the other guest, stamped") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));

  a->SetLocalPaused(true);
  std::vector<proto::Pause> atHost, atA, atB;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    CollectPauses(events, i == 0 ? atHost : i == 1 ? atA : atB);
    return !atHost.empty() && !atB.empty();
  }));
  CHECK(atHost.front() == proto::Pause{a->You(), true});
  CHECK(atB.front() == proto::Pause{a->You(), true});
  CHECK(atA.empty()); // never told about its own
  CHECK(host->Paused() == std::set<proto::PlayerId>{a->You()});
  CHECK(b->Paused() == std::set<proto::PlayerId>{a->You()});

  // The host's own pause reaches both guests; a resumes.
  host->SetLocalPaused(true);
  a->SetLocalPaused(false);
  atHost.clear(), atA.clear(), atB.clear();
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    CollectPauses(events, i == 0 ? atHost : i == 1 ? atA : atB);
    return !atHost.empty() && atB.size() == 2 && !atA.empty();
  }));
  CHECK(atHost.front() == proto::Pause{a->You(), false});
  CHECK(atA.front() == proto::Pause{1, true});
  CHECK(b->Paused() == std::set<proto::PlayerId>{1});
  CHECK(host->Paused() == std::set<proto::PlayerId>{1});
}

TEST_CASE("a guest's numbers that are none reach neither the host's game nor another's") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto other = Endpoint::Join({"other"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(other, error);
  REQUIRE(Pump({host.get(), other.get()},
               [&](std::size_t, const auto &) { return other->Players().size() == 2; }));
  // A raw connection, to send what the Endpoint API never would.
  auto raw = net::Session::Connect("127.0.0.1", port, error);
  REQUIRE_MESSAGE(raw, error);

  const float nan = std::numeric_limits<float>::quiet_NaN();
  bool sent = false;
  std::vector<proto::PlayerState> atHost, atOther;
  std::size_t hits = 0;
  const auto look = [&](const std::vector<SessionEvent> &events,
                        std::vector<proto::PlayerState> &states) {
    for (const auto &event : events) {
      if (const auto *state = std::get_if<events::RemoteState>(&event);
          state && state->state.position.x != 0.f)
        states.push_back(state->state);
      hits += std::holds_alternative<events::NpcHitBy>(event) ||
              std::holds_alternative<events::NoiseBy>(event);
    }
  };
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(3s);
  while ((atHost.empty() || atOther.empty()) && std::chrono::steady_clock::now() < deadline) {
    for (const auto &event : raw->Poll(1ms)) {
      if (event.kind == net::Event::Kind::Connected)
        raw->Send(event.peer, proto::Hello{.name = "raw"});
      if (event.kind != net::Event::Kind::Received || sent ||
          !std::holds_alternative<proto::Welcome>(*event.message))
        continue;
      sent = true;
      const auto now = host->HostNowUs();
      raw->Send(event.peer, proto::NpcHit{.npc = proto::NpcId{7}, .damage = nan});
      raw->Send(event.peer, proto::Noise{.stim = 250, .radius = 5.f}); // a kind no game has
      raw->Send(event.peer,
                proto::PlayerState{.seq = 1, .timeUs = now, .position = {nan, 1.f, 1.f}});
      raw->Send(event.peer,
                proto::PlayerState{.seq = 2, .timeUs = now + 1, .position = {5.f, 6.f, 7.f}});
    }
    look(host->Update(1ms), atHost);
    look(other->Update(1ms), atOther);
  }
  REQUIRE(sent);
  REQUIRE(atHost.size() == 1);
  CHECK(atHost[0].position == proto::Vec3{5.f, 6.f, 7.f});
  REQUIRE(atOther.size() == 1);
  CHECK(atOther[0].position == proto::Vec3{5.f, 6.f, 7.f});
  CHECK(hits == 0);
  CHECK(host->Counters().notFinite == 3);
  CHECK(host->Players().size() == 3); // it stays: a game's own fault is no reason to end it
}

TEST_CASE("a guest that announces without end fills nothing past a resync's set") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  // A raw connection, to send what no game of ours would.
  auto raw = net::Session::Connect("127.0.0.1", port, error);
  REQUIRE_MESSAGE(raw, error);
  proto::PlayerId you = proto::kNoPlayer;
  net::PeerId peer{};
  const auto run = [&](auto done) {
    const auto deadline = std::chrono::steady_clock::now() + test::Patience(5s);
    while (!done() && std::chrono::steady_clock::now() < deadline) {
      for (const auto &event : raw->Poll(1ms)) {
        if (event.kind == net::Event::Kind::Connected)
          raw->Send(event.peer, proto::Hello{.name = "raw"});
        if (event.kind != net::Event::Kind::Received)
          continue;
        if (const auto *welcome = std::get_if<proto::Welcome>(&*event.message)) {
          you = welcome->you;
          peer = event.peer;
        }
      }
      host->Update(1ms);
    }
    return done();
  };
  REQUIRE(run([&] { return you != proto::kNoPlayer; }));
  const auto npc = [&](std::uint32_t counter) { return regions::MakeNpcId(you, counter); };
  // 30 of each past the most.
  constexpr std::uint32_t kNpcs = proto::kMaxNpcSet + 30, kCars = proto::kMaxTrafficSet + 30;
  for (std::uint32_t i = 1; i <= kNpcs; ++i)
    raw->Send(peer, proto::NpcSpawn{.npc = npc(i), .record = 9});
  for (std::uint32_t i = 1; i <= kCars; ++i)
    raw->Send(peer, proto::TrafficSpawn{.id = proto::MakeTrafficId(you, i), .record = 8});
  REQUIRE(run([&] { return host->SharedTraffic().size() >= proto::kMaxTrafficSet; }));
  // One goes: there is room again.
  raw->Send(peer, proto::NpcGone{.npc = npc(1)});
  raw->Send(peer, proto::NpcSpawn{.npc = npc(kNpcs + 1), .record = 9});
  CHECK(run([&] { return host->SharedNpcs().contains(npc(kNpcs + 1)); }));
  CHECK(host->SharedNpcs().size() == proto::kMaxNpcSet);
  CHECK(host->SharedTraffic().size() == proto::kMaxTrafficSet);
  CHECK(host->Players().size() == 2); // it stays, its other words heard
}

TEST_CASE("one of our NPCs at no place does not move the others") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE((host && guest));
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return guest->Players().size() == 2; }));
  host->SendNpcSpawn({.npc = 1, .record = 9, .position = {10.f, 20.f, 30.f}});
  host->SendNpcSpawn({.npc = 2, .record = 9, .position = {11.f, 20.f, 30.f}});
  const float nan = std::numeric_limits<float>::quiet_NaN();
  // The broken one first: the wire form's origin is taken from it.
  host->SendNpcStates({.npcs = {{.npc = 1, .position = {nan, nan, nan}},
                                {.npc = 2, .position = {12.f, 20.f, 30.f}}}});
  std::vector<proto::NpcEntry> heard;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *states = std::get_if<events::HostNpcStates>(&event); states && i == 1)
        heard = states->states.npcs;
    return !heard.empty();
  }));
  REQUIRE(heard.size() == 1);
  CHECK(heard[0].npc == 2);
  CHECK(heard[0].position.x == doctest::Approx(12.f).epsilon(0.01));
}

TEST_CASE("a guest cannot pause or resume in someone else's name") {
  // The guest forges another player's name on purpose.
  test::ExpectReferee({"authority.not-yours"});
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SetLocalPaused(true);
  // A raw connection, to send what the Endpoint API never would.
  auto raw = net::Session::Connect("127.0.0.1", port, error);
  REQUIRE_MESSAGE(raw, error);

  proto::PlayerId rawId = proto::kNoPlayer;
  std::vector<proto::Pause> atHost;
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(2s);
  bool sent = false;
  while (atHost.empty() && std::chrono::steady_clock::now() < deadline) {
    for (const auto &event : raw->Poll(1ms)) {
      if (event.kind == net::Event::Kind::Connected)
        raw->Send(event.peer, proto::Hello{.name = "raw"});
      if (event.kind != net::Event::Kind::Received)
        continue;
      if (const auto *welcome = std::get_if<proto::Welcome>(&*event.message); welcome && !sent) {
        rawId = welcome->you;
        raw->Send(event.peer, proto::Pause{.player = 99, .paused = true});
        raw->Send(event.peer, proto::Pause{.player = 1, .paused = false});
        sent = true;
      }
    }
    CollectPauses(host->Update(1ms), atHost);
  }
  // Both landed on the sender: paused (in its own name), the host untouched.
  // (Its second message, "1 resumes", became "rawId resumes".)
  Pump({host.get()}, [&](std::size_t, const auto &events) {
    CollectPauses(events, atHost);
    return atHost.size() >= 2;
  });
  REQUIRE(atHost.size() == 2);
  CHECK(rawId != proto::kNoPlayer);
  CHECK(atHost[0] == proto::Pause{rawId, true});
  CHECK(atHost[1] == proto::Pause{rawId, false});
  CHECK(host->Paused() == std::set<proto::PlayerId>{1});
}

TEST_CASE("a late joiner learns who is paused; a guest that leaves paused no longer is") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE((host && a));
  a->SetLocalPaused(true); // before joining: sent once in
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return host->Paused().size() == 1; }));

  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::vector<proto::Pause> atLate;
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 2)
      CollectPauses(events, atLate);
    return !atLate.empty();
  }));
  CHECK(atLate.front() == proto::Pause{a->You(), true});

  // a leaves while paused: the host and the late joiner both drop it.
  const auto aId = a->You();
  a->Leave();
  std::vector<proto::Pause> atHost;
  atLate.clear();
  REQUIRE(Pump({host.get(), late.get()}, [&](std::size_t i, const auto &events) {
    CollectPauses(events, i == 0 ? atHost : atLate);
    return !atHost.empty() && !atLate.empty() && late->Players().size() == 2;
  }));
  CHECK(atHost.front() == proto::Pause{aId, false});
  CHECK(atLate.front() == proto::Pause{aId, false});
  CHECK(host->Paused().empty());
  CHECK(late->Paused().empty());
}

TEST_CASE("a driver's car radio reaches everyone, stamped, and late joiners") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->Players().size() == 2; }));

  // a drives with its radio on: the host hears it in a's name.
  a->SetLocalVehicleRadio({.player = 99, .on = true, .station = 4, .track = 0xabc});
  std::optional<proto::VehicleRadio> atHost;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *radio = std::get_if<events::RemoteVehicleRadio>(&event); radio && i == 0)
        atHost = radio->radio;
    return atHost.has_value();
  }));
  CHECK(atHost->player == a->You());
  CHECK(atHost->on);
  CHECK(atHost->station == 4);
  CHECK(atHost->track == 0xabc);

  // Sent again unchanged (a passenger got in): it goes out again.
  a->SetLocalVehicleRadio({.on = true, .station = 4, .track = 0xabc});
  atHost.reset();
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *radio = std::get_if<events::RemoteVehicleRadio>(&event); radio && i == 0)
        atHost = radio->radio;
    return atHost.has_value();
  }));
  CHECK(atHost->revision == 2);

  // A player joining later learns it from the host, and the host's own.
  host->SetLocalVehicleRadio({.on = false, .station = -1});
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::map<proto::PlayerId, proto::VehicleRadio> atLate;
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *radio = std::get_if<events::RemoteVehicleRadio>(&event); radio && i == 2)
        atLate[radio->radio.player] = radio->radio;
    return atLate.size() == 2;
  }));
  CHECK(atLate[a->You()].station == 4);
  CHECK_FALSE(atLate[1].on);
}

namespace {
// The world items and takes an endpoint reported.
struct LootSeen {
  std::vector<proto::WorldItem> items;
  std::vector<proto::WorldItemTaken> taken;
  void Add(const std::vector<SessionEvent> &events) {
    for (const auto &event : events) {
      if (const auto *e = std::get_if<events::WorldItemAppeared>(&event))
        items.push_back(e->item);
      if (const auto *e = std::get_if<events::WorldItemTakenBy>(&event))
        taken.push_back(e->taken);
    }
  }
};
} // namespace

TEST_CASE("a dropped bag is numbered by the host and lies in every game, late joiners' too") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));

  // a drops two stacks (one empty one is dropped on the way) in someone
  // else's name: the host stamps it a's, numbers it, and everyone hears it.
  a->DropWorldItem({.id = 42,
                    .dropper = 99,
                    .token = 7,
                    .position = {1.f, 2.f, 3.f},
                    .stacks = {{.record = 0xaa, .seed = 5, .quantity = 1},
                               {.record = 0xbb, .quantity = 0},
                               {.record = 0xcc, .quantity = 30}}});
  LootSeen seen[3];
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    seen[i].Add(events);
    return !seen[0].items.empty() && !seen[1].items.empty() && !seen[2].items.empty();
  }));
  for (const auto &s : seen) {
    REQUIRE(s.items.size() == 1);
    CHECK(s.items[0].id != 42);
    CHECK(s.items[0].dropper == a->You());
    CHECK(s.items[0].token == 7); // a knows its bag again by it
    CHECK(s.items[0].position == proto::Vec3{1.f, 2.f, 3.f});
    REQUIRE(s.items[0].stacks.size() == 2);
    CHECK(s.items[0].stacks[1].record == 0xcc);
  }
  CHECK(host->WorldItems().size() == 1);

  // The host drops one too: its own game hears it, numbered.
  host->DropWorldItem({.token = 1, .stacks = {{.record = 0xdd, .quantity = 2}}});
  LootSeen hostOwn;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0)
      hostOwn.Add(events);
    return !hostOwn.items.empty();
  }));
  CHECK(hostOwn.items[0].dropper == 1);
  CHECK(hostOwn.items[0].id != seen[0].items[0].id);

  // A player joining later finds both lying there.
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  LootSeen atLate;
  REQUIRE(Pump({host.get(), a.get(), b.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 3)
      atLate.Add(events);
    return atLate.items.size() == 2;
  }));
}

// The soak's chaos guest, 2026-11-22: a joiner heard a bag of a player who
// left before it came (ids.unknown-player; the referee watches this test).
TEST_CASE("a bag outlives its dropper and its taker, and names neither to a later joiner") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));
  a->DropWorldItem(
      {.token = 3, .stacks = {{.record = 0xaa, .quantity = 1}, {.record = 0xbb, .quantity = 2}}});
  LootSeen seen[3];
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    seen[i].Add(events);
    return !seen[2].items.empty();
  }));
  const auto id = seen[2].items[0].id;
  b->TakeWorldItem(id, 0);
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    seen[i].Add(events);
    return !seen[0].taken.empty();
  }));
  // Both leave: the bag stays, its last stack still lying there.
  a->Leave();
  b->Leave();
  REQUIRE(Pump({host.get(), a.get(), b.get()},
               [&](std::size_t, const auto &) { return host->Players().size() == 1; }));
  REQUIRE(host->WorldItems().contains(id));
  CHECK(host->WorldItems().at(id).dropper == proto::kNoPlayer);

  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  LootSeen atLate;
  REQUIRE(Pump({host.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atLate.Add(events);
    return !atLate.items.empty();
  }));
  CHECK(atLate.items[0].dropper == proto::kNoPlayer);
  // Its claim on the stack b took hears it was gone, not b's name.
  late->TakeWorldItem(id, 0);
  REQUIRE(Pump({host.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atLate.Add(events);
    return !atLate.taken.empty();
  }));
  CHECK(atLate.taken[0] == proto::WorldItemTaken{id, 0, proto::kNoPlayer});
}

TEST_CASE(
    "the host loads a save inside the session: its own bags go, the others' come back to it") {
  // Its V's inventory is the save's again: the bag it dropped since would
  // have been its items twice (taken by a guest, back in its pack). A
  // guest's bag is that guest's (its game did not rewind): kept, and shown
  // to the host's new world, whose scripts know none (pass 3, 2026-12-14).
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->Players().size() == 2; }));
  host->DropWorldItem(
      {.token = 1, .stacks = {{.record = 0xaa, .quantity = 1}, {.record = 0xbb, .quantity = 2}}});
  a->DropWorldItem({.token = 2, .stacks = {{.record = 0xcc, .quantity = 3}}});
  LootSeen seen[2];
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    seen[i].Add(events);
    return seen[0].items.size() == 2 && seen[1].items.size() == 2;
  }));
  const auto hosts =
      seen[1].items[0].dropper == host->You() ? seen[1].items[0].id : seen[1].items[1].id;
  const auto theirs =
      seen[1].items[0].dropper == host->You() ? seen[1].items[1].id : seen[1].items[0].id;
  // a takes a stack of the host's bag: what lies there is one stack.
  a->TakeWorldItem(hosts, 1);
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    seen[i].Add(events);
    return seen[1].taken.size() == 1;
  }));

  seen[0] = {};
  seen[1] = {};
  host->OurWorldAnew();
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    seen[i].Add(events);
    return !seen[1].taken.empty() && !seen[0].items.empty();
  }));
  // Gone for everyone (the stack still lying there, taken by nobody); the
  // guest's bag shown to the host's new world again.
  CHECK(seen[1].taken == std::vector<proto::WorldItemTaken>{{hosts, 0, proto::kNoPlayer}});
  REQUIRE(seen[0].items.size() == 1);
  CHECK(seen[0].items[0].id == theirs);
  CHECK(host->WorldItems().size() == 1);
  CHECK(host->WorldItems().contains(theirs));
  // A late claim on the host's old bag: gone, nobody has it.
  a->TakeWorldItem(hosts, 0);
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    seen[i].Add(events);
    return seen[1].taken.size() == 2;
  }));
  CHECK(seen[1].taken[1] == proto::WorldItemTaken{hosts, 0, proto::kNoPlayer});
  // A guest's own load changes nothing of the record, and its new world is
  // shown what lies in the session but the host's bag gone; its own bag
  // (dropped in its world before) waits for the trip home's verdict.
  CHECK(a->WorldItems().size() == 1);
  seen[1] = {};
  a->OurWorldAnew();
  PumpFor({host.get(), a.get()}, 200ms, [&](std::size_t i, const auto &events) {
    if (i == 1)
      seen[1].Add(events);
  });
  CHECK(host->WorldItems().size() == 1);
  CHECK(seen[1].items.empty());
  SUBCASE("its V is its record's again (the join's save given it): its bag is real") {
    a->OurBagsAnew(true);
    PumpFor({host.get(), a.get()}, 200ms, [&](std::size_t i, const auto &events) {
      if (i == 1)
        seen[1].Add(events);
    });
    REQUIRE(seen[1].items.size() == 1);
    CHECK(seen[1].items[0].id == theirs);
    CHECK(seen[1].items[0].dropper == a->You());
    CHECK(host->WorldItems().contains(theirs));
    // A second load, of a save from before the drop (its record held): the
    // bag shown after the first is in that pack too, so it goes to nobody,
    // not shown again (pass 5: every load inside the session asks).
    seen[1] = {};
    a->OurWorldAnew();
    PumpFor({host.get(), a.get()}, 200ms, [&](std::size_t i, const auto &events) {
      if (i == 1)
        seen[1].Add(events);
    });
    CHECK(seen[1].items.empty());
    a->OurBagsAnew(false);
    REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
      return !host->WorldItems().contains(theirs) && a->WorldItems().empty();
    }));
    CHECK(seen[1].items.empty());
  }
  SUBCASE("its pack is a save's from before the drop: the bag goes to nobody") {
    a->OurBagsAnew(false);
    REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
      return !host->WorldItems().contains(theirs) && a->WorldItems().empty();
    }));
    CHECK(seen[1].items.empty());
    // Asked once: a second verdict has nothing left to decide.
    a->OurBagsAnew(true);
    PumpFor({host.get(), a.get()}, 100ms, [&](std::size_t i, const auto &events) {
      if (i == 1)
        seen[1].Add(events);
    });
    CHECK(seen[1].items.empty());
  }
  SUBCASE("another load before the verdict: the bag still waits for it") {
    // Pass 5: the second load forgot the first's waiting bags (their tokens
    // cleared then) and showed them unasked, twice its items where the
    // save was from before the drop.
    a->OurWorldAnew();
    PumpFor({host.get(), a.get()}, 200ms, [&](std::size_t i, const auto &events) {
      if (i == 1)
        seen[1].Add(events);
    });
    CHECK(seen[1].items.empty());
    a->OurBagsAnew(false);
    REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
      return !host->WorldItems().contains(theirs) && a->WorldItems().empty();
    }));
    CHECK(seen[1].items.empty());
  }
}

TEST_CASE("one loot: a guest asks, the host's game answers, the first claim has it") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));
  std::vector<proto::LootList> lists[3];
  std::vector<proto::LootTaken> taken[3];
  std::vector<proto::LootKey> asked;
  const auto see = [&](std::size_t i, const auto &events) {
    for (const auto &event : events) {
      if (const auto *e = std::get_if<events::LootListed>(&event))
        lists[i].push_back(e->list);
      if (const auto *e = std::get_if<events::LootTakenBy>(&event))
        taken[i].push_back(e->taken);
      if (const auto *e = std::get_if<events::LootAsked>(&event))
        asked.push_back(e->what);
    }
  };
  // A container the host's world has: its list, whatever the asker's copy holds.
  const proto::LootKey box{proto::LootKind::Placed, 77};
  const std::vector<proto::LootStack> ours{
      {.item = {0xaa, 3, 1}, .stats = {{.stat = 4, .value = 2.f}}},
      {.item = {0xbb, 0, 10}, .stats = {}}};
  a->OfferLoot({.what = box, .flags = 0, .stacks = {{.item = {0xcc, 0, 1}, .stats = {}}}});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    see(i, events);
    return !asked.empty();
  }));
  CHECK(asked[0] == box);
  host->OfferLoot({.what = box, .flags = 0, .stacks = ours});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    see(i, events);
    return !lists[0].empty() && !lists[1].empty();
  }));
  CHECK(lists[1][0].stacks == ours);
  CHECK(lists[2].empty()); // b never asked
  // One it has not: the asker's.
  const proto::LootKey far{proto::LootKind::Placed, 78};
  b->OfferLoot({.what = far, .flags = 0, .stacks = {{.item = {0xcc, 0, 1}, .stats = {}}}});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    see(i, events);
    return asked.size() == 2;
  }));
  host->LootAbsent(far);
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    see(i, events);
    return !lists[2].empty();
  }));
  CHECK(lists[2][0].stacks.size() == 1);

  // The host and a take the same: one has it, the other hears who.
  host->TakeLoot({.what = box, .item = {0xaa, 3, 1}, .refused = 0, .taker = 0});
  a->TakeLoot({.what = box, .item = {0xaa, 3, 1}, .refused = 0, .taker = 9});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    see(i, events);
    return taken[1].size() == 2 && taken[2].size() == 1;
  }));
  CHECK(taken[2][0] ==
        proto::LootTaken{.what = box, .item = {0xaa, 3, 1}, .refused = 0, .taker = host->You()});
  CHECK(taken[1][1] ==
        proto::LootTaken{.what = box, .item = {0xaa, 3, 0}, .refused = 1, .taker = host->You()});
  REQUIRE(host->Loot().Find(box));
  CHECK(host->Loot().Find(box)->size() == 1);
  // The host's load: its containers are asked about anew, its game's word the list.
  host->OurWorldAnew();
  host->OfferLoot({.what = box, .flags = 0, .stacks = ours});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    see(i, events);
    return lists[1].size() == 2;
  }));
  CHECK(lists[1][1].stacks == ours); // what the host took is back in its world
}

TEST_CASE("the first to pick a stack up keeps it; a later claim hears who has it") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));
  host->DropWorldItem(
      {.token = 1,
       .stacks = {{.record = 0xaa, .seed = 3, .quantity = 1}, {.record = 0xbb, .quantity = 10}}});
  LootSeen seen[3];
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    seen[i].Add(events);
    return !seen[1].items.empty() && !seen[2].items.empty();
  }));
  const auto id = seen[1].items[0].id;

  // a and b both pick up stack 0; a's claim reaches the host first.
  a->TakeWorldItem(id, 0);
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    seen[i].Add(events);
    return !seen[0].taken.empty();
  }));
  b->TakeWorldItem(id, 0);
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    seen[i].Add(events);
    return seen[2].taken.size() == 2 && !seen[1].taken.empty();
  }));
  // Everyone hears a has it; b, who claimed second, hears it twice (the
  // broadcast, then the answer to its own claim), never itself.
  CHECK(seen[0].taken.size() == 1);
  CHECK(seen[0].taken[0] == proto::WorldItemTaken{id, 0, a->You()});
  CHECK(seen[1].taken[0].taker == a->You());
  for (const auto &taken : seen[2].taken)
    CHECK(taken.taker == a->You());
  // A claim in someone else's name is the claimer's.
  REQUIRE(host->WorldItems().contains(id));
  CHECK(host->WorldItems().at(id).stacks[0].quantity == 0);

  // The host takes the last stack: the bag is gone from the host's record,
  // and a later claim on it is told nobody has it for the claimer.
  host->TakeWorldItem(id, 1);
  LootSeen hostOwn;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0)
      hostOwn.Add(events);
    else
      seen[i].Add(events);
    return !hostOwn.taken.empty() && seen[1].taken.size() == 2 && seen[2].taken.size() == 3;
  }));
  CHECK(hostOwn.taken[0] == proto::WorldItemTaken{id, 1, 1});
  CHECK(host->WorldItems().empty());
  b->TakeWorldItem(id, 1);
  const auto before = seen[2].taken.size();
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    seen[i].Add(events);
    return seen[2].taken.size() == before + 1;
  }));
  CHECK(seen[2].taken.back() == proto::WorldItemTaken{id, 1, proto::kNoPlayer});
}

TEST_CASE("a quest item one player got reaches every other player, stamped") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));
  std::vector<proto::SharedItem> seen[3];
  const auto collect = [&](std::size_t i, const std::vector<SessionEvent> &events) {
    for (const auto &event : events)
      if (const auto *e = std::get_if<events::SharedItemFrom>(&event))
        seen[i].push_back(e->item);
  };

  // a loots one (claiming to be someone, on a corpse): the host and b get it
  // as a's loot; a hears nothing back.
  a->SendSharedItem({.player = 99,
                     .kind = proto::kSharedOnCorpse,
                     .npc = 4,
                     .item = {.record = 0xabc, .quantity = 1}});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return !seen[0].empty() && !seen[2].empty();
  }));
  for (const auto i : {0, 2}) {
    CHECK(seen[i][0].player == a->You());
    CHECK(seen[i][0].kind == proto::kSharedLooted);
    CHECK(seen[i][0].npc == 0);
    CHECK(seen[i][0].item.record == 0xabc);
  }

  // The host's corpse holds one: both guests hear it, on npc 7.
  host->SendSharedItem({.kind = proto::kSharedOnCorpse, .npc = 7, .item = {.record = 0xdef}});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return !seen[1].empty() && seen[2].size() == 2;
  }));
  CHECK(seen[1][0].npc == 7);
  CHECK(seen[1][0].player == 1);
  CHECK(seen[0].size() == 1); // the host's own is never reported back
}

TEST_CASE("a guest that crashes is reported gone within the timeout") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && guest));
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return host->Players().size() == 2; }));

  // No goodbye: the process is gone, its socket with it.
  guest.reset();
  const auto start = std::chrono::steady_clock::now();
  REQUIRE(Pump(
      {host.get()},
      [&](std::size_t, const auto &events) { return Has<events::PlayerLeft>(events); }, 1ms, 3s));
  const auto took = SecondsSince(start);
  MESSAGE("crashed guest reported gone after " << took << " s (timeout 1 s)");
  CHECK(took > 0.8);
  CHECK(took < 1.4);
  CHECK(host->Players().size() == 1);
}

TEST_CASE("a hung guest is reported gone, and finds the session over when it wakes") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && guest));
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return guest->IsJoined(); }));

  // Its socket stays open, nothing answers.
  const auto start = std::chrono::steady_clock::now();
  REQUIRE(Pump(
      {host.get()},
      [&](std::size_t, const auto &events) { return Has<events::PlayerLeft>(events); }, 1ms, 3s));
  const auto took = SecondsSince(start);
  MESSAGE("hung guest reported gone after " << took << " s (timeout 1 s)");
  CHECK(took < 1.4);
  CHECK(EndOf({host.get(), guest.get()}, 1) == "the host is gone");
}

TEST_CASE("a guest notices a host that vanished within the timeout") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && guest));
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return guest->IsJoined(); }));

  host.reset(); // the host's game crashed
  const auto start = std::chrono::steady_clock::now();
  const auto reason = EndOf({guest.get()}, 0);
  const auto took = SecondsSince(start);
  MESSAGE("vanished host noticed after " << took << " s (timeout 1 s)");
  CHECK(reason == "the host is gone");
  CHECK(took > 0.8);
  CHECK(took < 1.4);
}

TEST_CASE("a host that quits hosts again on its port at once, its guests still there") {
  // Its socket goes with its session, whoever was in it (sim-fuzz --storm,
  // seed 33012: a port another socket had taken meanwhile).
  const auto port = NextPort();
  for (int round = 0; round < 10; ++round) {
    CAPTURE(round);
    std::string error;
    auto host = Endpoint::Host({"host"}, port, error, kFast);
    REQUIRE_MESSAGE(host, error);
    auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kFast);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(Pump({host.get(), guest.get()},
                 [&](std::size_t, const auto &) { return guest->IsJoined(); }));
    if (round % 2 == 0)
      host->Leave("the host quits"); // (else gone without a word, as a crash)
    host.reset();
    host = Endpoint::Host({"host"}, port, error, kFast);
    CHECK_MESSAGE(host, error);
  }
}

TEST_CASE("a host that never answers is given up within the timeout") {
  std::string error;
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", NextPort(), error, kFast);
  REQUIRE_MESSAGE(guest, error);
  const auto start = std::chrono::steady_clock::now();
  CHECK(EndOf({guest.get()}, 0) == "could not reach the host");
  CHECK(SecondsSince(start) < 1.4);
}

TEST_CASE("a hiccup shorter than the timeout disconnects nobody") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && guest));
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return guest->IsJoined(); }));

  // 0.7 of the timeout without a word from the guest (3.5 s in play), then
  // both run on.
  PumpFor({host.get()}, 700ms);
  bool left = false, ended = false;
  PumpFor({host.get(), guest.get()}, 1500ms, [&](std::size_t i, const auto &events) {
    if (i == 0)
      left |= Has<events::PlayerLeft>(events);
    else
      ended |= Has<events::Ended>(events);
  });
  CHECK_FALSE(left);
  CHECK_FALSE(ended);
  CHECK(host->Players().size() == 2);
  CHECK(guest->IsJoined());
}

TEST_CASE("a guest back from a crash gets in at once, under its old id, even in a full session") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  auto c = Endpoint::Join({"c"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a && b && c));
  REQUIRE(Pump({host.get(), a.get(), b.get(), c.get()}, [&](std::size_t, const auto &) {
    return host->Players().size() == 4 && a->IsJoined() && b->IsJoined() && c->IsJoined();
  }));
  const auto id = a->You();

  // The session is full: someone new is refused.
  auto newcomer = Endpoint::Join({"d"}, "127.0.0.1", port, error, kFast);
  REQUIRE(newcomer);
  const auto refused = EndOf({host.get(), a.get(), b.get(), c.get(), newcomer.get()}, 4);
  CHECK(refused.value_or("(still waiting)") == "refused: " + std::string(kSessionFull));

  // a's latest state reaches b; then a's game crashes.
  a->SendLocalState(proto::PlayerState{.position = {1.f, 0.f, 0.f}});
  std::optional<proto::PlayerState> before;
  REQUIRE(Pump({host.get(), a.get(), b.get(), c.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *remote = std::get_if<events::RemoteState>(&event); remote && i == 2)
        before = remote->state;
    return before.has_value();
  }));
  a.reset();
  const auto crashed = std::chrono::steady_clock::now();
  bool left = false;
  const Seen watchLeft = [&](std::size_t, const auto &events) {
    left |= Has<events::PlayerLeft>(events);
  };
  PumpFor({host.get(), b.get(), c.get()}, kFast.takeover + 100ms, watchLeft);

  // It comes back before its old connection times out.
  auto back = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(back);
  bool returned = false;
  REQUIRE(Pump({host.get(), b.get(), c.get(), back.get()}, [&](std::size_t i, const auto &events) {
    watchLeft(i, events);
    returned |= i == 0 && Has<events::PlayerReturned>(events);
    return back->IsJoined() && returned;
  }));
  const auto took = SecondsSince(crashed);
  MESSAGE("back in the session " << took << " s after the crash (timeout 1 s)");
  CHECK(took < 1.0);
  CHECK(back->You() == id);
  CHECK(host->Players().size() == 4);

  // Its states drive its puppet again: newer than anything it sent before.
  back->SendLocalState(proto::PlayerState{.position = {2.f, 0.f, 0.f}});
  std::optional<proto::PlayerState> after;
  REQUIRE(Pump({host.get(), b.get(), c.get(), back.get()}, [&](std::size_t i, const auto &events) {
    watchLeft(i, events);
    for (const auto &event : events)
      if (const auto *remote = std::get_if<events::RemoteState>(&event); remote && i == 1)
        after = remote->state;
    return after.has_value();
  }));
  CHECK(after->player == id);
  CHECK(static_cast<std::int32_t>(after->seq - before->seq) > 0);

  // Past the old connection's timeout: nobody ever saw it leave.
  PumpFor({host.get(), b.get(), c.get(), back.get()}, kFast.timeout, watchLeft);
  CHECK_FALSE(left);
  CHECK(host->Players().size() == 4);
  CHECK(back->IsJoined());
}

TEST_CASE("four players: everyone sees everyone, one guest reaches all, the fifth is refused") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  auto c = Endpoint::Join({"c"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a && b && c));
  const std::vector<Endpoint *> four{host.get(), a.get(), b.get(), c.get()};
  REQUIRE(Pump(four, [&](std::size_t, const auto &) {
    return std::ranges::all_of(four, [](const Endpoint *e) { return e->Players().size() == 4; });
  }));
  // One roster everywhere, four ids, each one bit of a byte.
  std::set<proto::PlayerId> ids;
  for (const auto *e : four) {
    CHECK(e->HostPlayer() == 1);
    CHECK((e->You() >= 1 && e->You() <= proto::kMaxPlayerId));
    ids.insert(e->You());
    for (const auto &[id, info] : e->Players())
      CHECK(host->Players().at(id).name == info.name);
  }
  CHECK(ids.size() == 4);

  // c's V reaches the host and both other guests, stamped with c's id.
  c->SendLocalState(proto::PlayerState{.position = {3.f, 0.f, 0.f}});
  std::set<std::size_t> heard;
  REQUIRE(Pump(four, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *remote = std::get_if<events::RemoteState>(&event);
          remote && remote->state.player == c->You())
        heard.insert(i);
    return heard.size() == 3;
  }));
  CHECK_FALSE(heard.contains(3));

  // The host's NPC has detected the last guest: its bit is there for it.
  host->SendNpcSpawn({.npc = 7, .record = 1});
  REQUIRE(Pump(four, [&](std::size_t, const auto &) { return c->SharedNpcs().contains(7); }));
  const auto bit = static_cast<std::uint8_t>(1u << (c->You() - 1));
  host->SendNpcStates({.npcs = {{.npc = 7, .detected = bit}}});
  std::optional<proto::NpcStates> states;
  REQUIRE(Pump(four, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *s = std::get_if<events::HostNpcStates>(&event); s && i == 3)
        states = s->states;
    return states.has_value();
  }));
  REQUIRE(states->npcs.size() == 1);
  CHECK(states->npcs[0].detected == bit);

  // A fifth player is refused, and told why; nobody else notices.
  auto fifth = Endpoint::Join({"e"}, "127.0.0.1", port, error, kFast);
  REQUIRE(fifth);
  bool joined = false;
  const auto refused = EndOf({host.get(), a.get(), b.get(), c.get(), fifth.get()}, 4);
  CHECK(refused.value_or("(still waiting)") == "refused: " + std::string(kSessionFull));
  PumpFor(four, 100ms,
          [&](std::size_t, const auto &events) { joined |= Has<events::PlayerJoined>(events); });
  CHECK_FALSE(joined);
  CHECK(host->Players().size() == 4);
}

TEST_CASE("player ids are handed out again, never two at once, never one just freed") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto stays = Endpoint::Join({"stays"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && stays));
  REQUIRE(Pump({host.get(), stays.get()}, [&](std::size_t, const auto &) {
    return stays->IsJoined() && host->Players().size() == 2;
  }));
  // Players come and go beside the one who stays, past a full round: the
  // ids go round 2..8 (one bit each in NpcEntry::detected), skip the one in
  // use, and the id that just left is not the next one handed out.
  proto::PlayerId last = proto::kNoPlayer;
  std::set<proto::PlayerId> given;
  for (int i = 0; i < 12; ++i) {
    CAPTURE(i);
    auto guest = Endpoint::Join({"guest " + std::to_string(i)}, "127.0.0.1", port, error, kFast);
    REQUIRE(guest);
    REQUIRE(Pump({host.get(), stays.get(), guest.get()}, [&](std::size_t, const auto &) {
      return guest->IsJoined() && stays->Players().size() == 3;
    }));
    const auto id = guest->You();
    CHECK(id >= 2);
    CHECK(id <= proto::kMaxPlayerId);
    CHECK(id != stays->You());
    CHECK(id != last);
    // Everyone's roster names the newcomer, not someone who held the id before.
    CHECK(stays->Players().at(id).name == "guest " + std::to_string(i));
    last = id;
    given.insert(id);
    guest->Leave();
    REQUIRE(Pump({host.get(), stays.get()}, [&](std::size_t, const auto &) {
      return host->Players().size() == 2 && stays->Players().size() == 2;
    }));
    // One process plays every game here: the leaver's disconnect is never
    // acknowledged, so its connection idles out on the host (the timeout).
    // Room for the next ones: the spare connections, a few at a time.
    PumpFor({host.get(), stays.get()}, kFast.timeout / 3);
  }
  CHECK(given.size() == proto::kMaxPlayerId - 2); // every id but the host's and stays'
}

TEST_CASE("a live player cannot be replaced by a namesake") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  PumpFor({host.get(), a.get()}, kFast.takeover + 100ms); // in for longer than the takeover delay

  auto other = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(other);
  bool returned = false, aEnded = false;
  const Seen watch = [&](std::size_t i, const auto &events) {
    returned |= i == 0 && Has<events::PlayerReturned>(events);
    aEnded |= i == 1 && Has<events::Ended>(events);
  };
  REQUIRE(Pump({host.get(), a.get(), other.get()}, [&](std::size_t i, const auto &events) {
    watch(i, events);
    return other->IsJoined();
  }));
  CHECK(other->You() != a->You()); // someone else, under the same name
  PumpFor({host.get(), a.get(), other.get()}, kFast.timeout + 200ms, watch);
  CHECK_FALSE(returned);
  CHECK_FALSE(aEnded);
  CHECK(a->IsJoined());
  CHECK(host->Players().size() == 3);
  // ...shown under a name of its own.
  CHECK(host->Players().at(other->You()).name == "a (2)");
}

TEST_CASE("names are unique in a session: the host adds (2), (3); each guest learns its own") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"V"}, port, error, kFast);
  auto a = Endpoint::Join({"V"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  std::vector<std::string> namedA, namedB;
  const auto noteNamed = [](std::vector<std::string> &into, const auto &events) {
    for (const auto &event : events)
      if (const auto *named = std::get_if<events::NamedAs>(&event))
        into.push_back(named->shown);
  };
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      noteNamed(namedA, events);
    return a->Players().size() == 2 && !namedA.empty();
  }));
  CHECK(namedA == std::vector<std::string>{"V (2)"});

  // A third V, and a guest whose name only differs by its case: unique too.
  auto b = Endpoint::Join({" v "}, "127.0.0.1", port, error, kFast);
  auto c = Endpoint::Join({"Panam"}, "127.0.0.1", port, error, kFast);
  REQUIRE((b && c));
  const std::vector<Endpoint *> four{host.get(), a.get(), b.get(), c.get()};
  REQUIRE(Pump(four, [&](std::size_t i, const auto &events) {
    if (i == 1)
      noteNamed(namedA, events);
    if (i == 2)
      noteNamed(namedB, events);
    return std::ranges::all_of(four, [](const Endpoint *e) { return e->Players().size() == 4; }) &&
           !namedB.empty();
  }));
  CHECK(namedA.size() == 1); // told once
  CHECK(namedB == std::vector<std::string>{"v (3)"});
  // One roster everywhere, with the shown names.
  for (const auto *e : four) {
    CHECK(e->Players().at(1).name == "V");
    CHECK(e->Players().at(a->You()).name == "V (2)");
    CHECK(e->Players().at(b->You()).name == "v (3)");
    CHECK(e->Players().at(c->You()).name == "Panam");
  }

  // The second V leaves: its name is free for the next one.
  const auto ofA = a->You();
  a.reset();
  REQUIRE(Pump(
      {host.get(), b.get(), c.get()},
      [&](std::size_t, const auto &) {
        return !host->Players().contains(ofA) && !c->Players().contains(ofA);
      },
      1ms, kFast.timeout * 3));
  auto d = Endpoint::Join({"V"}, "127.0.0.1", port, error, kFast);
  REQUIRE(d);
  REQUIRE(Pump({host.get(), b.get(), c.get(), d.get()}, [&](std::size_t, const auto &) {
    return d->IsJoined() && c->Players().size() == 4;
  }));
  CHECK(host->Players().at(d->You()).name == "V (2)");
  CHECK(c->Players().at(d->You()).name == "V (2)");
}

TEST_CASE("a returning player is matched by the name it asked for, not the one it is shown") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"V"}, port, error, kFast);
  auto a = Endpoint::Join({"V"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  const auto id = a->You();
  a.reset(); // its game crashed
  PumpFor({host.get()}, kFast.takeover + 100ms);
  auto back = Endpoint::Join({"V"}, "127.0.0.1", port, error, kFast);
  REQUIRE(back);
  bool returned = false;
  REQUIRE(Pump({host.get(), back.get()}, [&](std::size_t i, const auto &events) {
    returned |= i == 0 && Has<events::PlayerReturned>(events);
    return back->IsJoined() && returned;
  }));
  CHECK(back->You() == id);
  CHECK(host->Players().size() == 2);
  CHECK(host->Players().at(id).name == "V (2)"); // still, not "V (3)"
}

TEST_CASE(
    "a guest's stealth reaches everyone, stamped, late joiners too; its noise only the host") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  // Set before joining: sent once in.
  guest->SetLocalStealth(
      {.player = 99, .flags = proto::kStealthCamo, .visibility = 0.5f, .camo = 0x77});
  std::optional<proto::Stealth> atHost;
  std::optional<proto::Noise> noise;
  bool noiseSent = false;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1 && guest->IsJoined() && !noiseSent) {
      guest->SendNoise({.player = 99, .stim = 23, .radius = 25.f});
      noiseSent = true;
    }
    for (const auto &event : events) {
      if (const auto *s = std::get_if<events::RemoteStealth>(&event); s && i == 0)
        atHost = s->stealth;
      if (const auto *n = std::get_if<events::NoiseBy>(&event); n && i == 0)
        noise = n->noise;
    }
    return atHost && noise;
  }));
  CHECK(atHost->player == guest->You()); // a guest can't hide someone else
  CHECK(atHost->flags == proto::kStealthCamo);
  CHECK(atHost->visibility == 0.5f);
  CHECK(atHost->camo == 0x77);
  CHECK(noise->player == guest->You());
  CHECK(noise->stim == 23);

  // A later guest gets the first one's stealth; the noise was never relayed.
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::optional<proto::Stealth> atLate;
  bool lateHeardNoise = false;
  Pump({host.get(), guest.get(), late.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (i == 2) {
        if (const auto *s = std::get_if<events::RemoteStealth>(&event))
          atLate = s->stealth;
        lateHeardNoise |= std::holds_alternative<events::NoiseBy>(event);
      }
    return atLate.has_value();
  });
  REQUIRE(atLate);
  CHECK(atLate->player == guest->You());
  CHECK(atLate->flags == proto::kStealthCamo);
  CHECK_FALSE(lateHeardNoise);

  // The host's NPCs' awareness reaches the guests; a guest cannot send any.
  guest->SendNpcAwareness({.entries = {{.npc = 1, .player = 1, .level = 9}}});
  host->SendNpcAwareness({.entries = {{.npc = 7, .player = guest->You(), .level = 200}}});
  std::optional<proto::NpcAwareness> awareness;
  bool hostHeardAwareness = false;
  Pump({host.get(), guest.get(), late.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *a = std::get_if<events::HostNpcAwareness>(&event)) {
        if (i == 1)
          awareness = a->awareness;
        hostHeardAwareness |= i == 0;
      }
    return awareness.has_value();
  });
  REQUIRE(awareness);
  REQUIRE(awareness->entries.size() == 1);
  CHECK(awareness->entries[0].npc == 7);
  CHECK(awareness->entries[0].level == 200);
  CHECK_FALSE(hostHeardAwareness);
}

TEST_CASE("a guest's takedown request reaches the host stamped; the answer only the asker") {
  // NPC 7 is never spawned: only the routing is tested.
  test::ExpectReferee({"ids.unknown-npc"});
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));

  a->SendNpcAction({.player = 99, .npc = 7, .kind = proto::NpcActionKind::Grab, .name = 5});
  std::optional<proto::NpcAction> asked;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *e = std::get_if<events::NpcActionBy>(&event); e && i == 0)
        asked = e->action;
    return asked.has_value();
  }));
  CHECK(asked->player == a->You()); // a guest acts only in its own name
  CHECK(asked->kind == proto::NpcActionKind::Grab);
  CHECK(asked->name == 5);

  host->SendNpcActionReply(asked->player,
                           {.npc = 7, .kind = proto::NpcActionKind::Grab, .accepted = true});
  host->SendNpcHold({.npc = 7, .player = a->You(), .how = proto::NpcHoldKind::Grappled});
  std::optional<proto::NpcActionReply> answered;
  bool bAnswered = false;
  std::optional<proto::NpcHold> bHold;
  Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events) {
      if (const auto *e = std::get_if<events::NpcActionAnswered>(&event)) {
        if (i == 1)
          answered = e->reply;
        else
          bAnswered = true;
      }
      if (const auto *e = std::get_if<events::HostNpcHold>(&event); e && i == 2)
        bHold = e->hold;
    }
    return false; // the full time: b must hear no answer
  });
  REQUIRE(answered);
  CHECK(answered->accepted);
  CHECK_FALSE(bAnswered);
  REQUIRE(bHold);
  CHECK(bHold->player == a->You());
  CHECK(host->NpcHolds().size() == 1);
}

TEST_CASE("holds reach late joiners and end with the NPC or the holder") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto holder = Endpoint::Join({"holder"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(holder, error);
  REQUIRE(Pump({host.get(), holder.get()},
               [&](std::size_t, const auto &) { return host->Players().size() == 2; }));
  host->SendNpcHold({.npc = 7, .player = 2, .how = proto::NpcHoldKind::Carried});
  host->SendNpcHold({.npc = 8, .player = 1, .how = proto::NpcHoldKind::Grappled});
  host->SendNpcHold({.npc = 9, .player = 1, .how = proto::NpcHoldKind::Grappled});
  host->SendNpcGone({.npc = 9, .reason = proto::kGoneDead}); // gone: no longer held

  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::map<proto::NpcId, proto::NpcHold> lateHeard;
  REQUIRE(Pump({host.get(), holder.get(), late.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *e = std::get_if<events::HostNpcHold>(&event); e && i == 2)
        lateHeard[e->hold.npc] = e->hold;
    return lateHeard.size() == 2;
  }));
  CHECK(lateHeard.at(7).how == proto::NpcHoldKind::Carried);
  CHECK(lateHeard.at(8).player == 1);
  CHECK_FALSE(lateHeard.contains(9));

  // The holder leaves: what it carried is released for everyone.
  holder->Leave();
  bool released = false;
  REQUIRE(Pump({host.get(), late.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *e = std::get_if<events::HostNpcHold>(&event);
          e && i == 1 && e->hold.npc == 7 && e->hold.player == proto::kNoPlayer)
        released = true;
    return released;
  }));
  CHECK(host->NpcHolds().size() == 1);
  CHECK(late->NpcHolds().size() == 1);

  // Its grab, asked just before it left, applied by the host's game after
  // the leave freed what it held: held by nobody there, neither kept nor
  // said (sim-fuzz --players 3, seed 301032).
  const auto gone = static_cast<proto::PlayerId>(2);
  REQUIRE_FALSE(host->Players().contains(gone));
  host->SendNpcHold({.npc = 10, .player = gone, .how = proto::NpcHoldKind::Grappled});
  bool heard = false;
  PumpFor({host.get(), late.get()}, 200ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *e = std::get_if<events::HostNpcHold>(&event); e && i == 1)
        heard = heard || e->hold.npc == 10;
  });
  CHECK_FALSE(heard);
  CHECK_FALSE(host->NpcHolds().contains(10));
}

TEST_CASE("a request about an NPC that left the record goes to the game that ran it last") {
  // Pass 3, under fifteen parties at once: the host passed a ShotHit for an
  // NPC that had left its record to the NPC's announcer, whose game had
  // vanished and come back under its id, never having known it.
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));
  const auto id = a->You();
  const auto npc = regions::MakeNpcId(id, 1);
  a->SendNpcSpawn({.npc = npc, .record = 1});
  REQUIRE(Pump({host.get(), a.get(), b.get()},
               [&](std::size_t, const auto &) { return host->SharedNpcs().contains(npc); }));
  a->SendNpcGone({.npc = npc, .reason = proto::kGoneAway});
  REQUIRE(Pump({host.get(), a.get(), b.get()},
               [&](std::size_t, const auto &) { return !host->SharedNpcs().contains(npc); }));
  // A shot at b crossing its end: to the game that ran it, which knows.
  const auto shot = [&](Endpoint &to) {
    b->SendShotHit({.npc = npc});
    bool heard = false;
    PumpFor({host.get(), &to, b.get()}, 300ms, [&](std::size_t i, const auto &events) {
      heard = heard || (i == 1 && Has<events::ShotHitBy>(events));
    });
    return heard;
  };
  CHECK(shot(*a));
  // a's game crashes and comes back under its id: its new game never knew
  // the NPC, and nobody else ran it.
  a.reset();
  PumpFor({host.get(), b.get()}, kFast.takeover + 100ms);
  auto back = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(back);
  REQUIRE(Pump({host.get(), back.get(), b.get()}, [&](std::size_t, const auto &) {
    return back->IsJoined() && back->Players().size() == 3;
  }));
  REQUIRE(back->You() == id);
  CHECK_FALSE(shot(*back));
}

TEST_CASE("an upload on an NPC that left the record ends for its uploader alone") {
  // sim-fuzz --players 3, seed 2008019: the NPC died with an upload on it; a
  // guest that joined since heard the upload's end of an NPC it never knew.
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->Players().size() == 2; }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcGone({.npc = 7, .reason = proto::kGoneDead, .killer = 1});
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE(late);
  REQUIRE(Pump({host.get(), a.get(), late.get()},
               [&](std::size_t, const auto &) { return late->Players().size() == 3; }));
  host->SendNpcHackState(
      {.npc = 7, .player = a->You(), .action = 5, .step = proto::HackStep::Failed});
  bool uploader = false, other = false;
  PumpFor({host.get(), a.get(), late.get()}, 300ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (std::holds_alternative<events::HostNpcHackState>(event))
        (i == 1 ? uploader : other) = true;
  });
  CHECK(uploader);
  CHECK_FALSE(other);
}

TEST_CASE("an NPC cue reaches only the player it is for") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));
  host->SendNpcSpawn({.npc = 7, .record = 1}); // shared with both
  host->SendNpcCue({.npc = 7, .player = b->You(), .cue = proto::NpcCueKind::CombatStart});
  bool aHeard = false;
  std::optional<proto::NpcCue> bHeard;
  Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *e = std::get_if<events::HostNpcCue>(&event)) {
        if (i == 2)
          bHeard = e->cue;
        else
          aHeard = true;
      }
    return false;
  });
  REQUIRE(bHeard);
  CHECK(bHeard->cue == proto::NpcCueKind::CombatStart);
  CHECK_FALSE(aHeard);
  // A guest cannot answer or announce for the host.
  a->SendNpcActionReply(b->You(), {.npc = 7, .kind = proto::NpcActionKind::Grab});
  a->SendNpcHold({.npc = 7, .player = 2});
  CHECK(a->NpcHolds().empty());
}

namespace {
void CollectTimes(const std::vector<SessionEvent> &events, std::vector<proto::TimeEffect> &into) {
  for (const auto &event : events)
    if (const auto *t = std::get_if<events::RemoteTimeEffect>(&event))
      into.push_back(t->effect);
}
} // namespace

TEST_CASE("time abilities: stamped, made safe, kept for late joiners, ended when a player leaves") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE((host && a));
  // Before joining: sent once in. A wild scale is clamped (a bubble never
  // stops NPCs); the player field is ignored.
  a->SetLocalTimeEffect({.player = 9, .abilities = proto::kTimeSandevistan, .scale = -3.f});
  std::vector<proto::TimeEffect> atHost;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0)
      CollectTimes(events, atHost);
    return !atHost.empty();
  }));
  const proto::TimeEffect sandevistan{.player = a->You(),
                                      .abilities = proto::kTimeSandevistan,
                                      .scale = sync::TimeBubbles::kSlowest};
  CHECK(atHost.front() == sandevistan);
  CHECK(host->TimeEffects().at(a->You()) == sandevistan);

  // The host's own too: two Vs in a Sandevistan at once.
  host->SetLocalTimeEffect({.abilities = proto::kTimeSandevistan, .scale = 0.3f});
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::vector<proto::TimeEffect> atLate, atA;
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      CollectTimes(events, atA);
    if (i == 2)
      CollectTimes(events, atLate);
    return atLate.size() == 2 && !atA.empty();
  }));
  CHECK(atA.front() == proto::TimeEffect{1, proto::kTimeSandevistan, 0.3f});
  CHECK(late->TimeEffects().size() == 2);
  CHECK(late->TimeEffects().at(a->You()) == sandevistan);

  // The scanner makes a bubble too: its scale is kept.
  late->SetLocalTimeEffect({.abilities = proto::kTimeScanning, .scale = 0.1f});
  atHost.clear();
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0)
      CollectTimes(events, atHost);
    return !atHost.empty();
  }));
  CHECK(atHost.front() == proto::TimeEffect{late->You(), proto::kTimeScanning, 0.1f});

  // The host scans too: the guest hears it with its scale. Each game then
  // weighs the others' bubbles against its own ability, the scanner
  // counting as one on both sides: the guest scanning at 0.1 is slowed by
  // a's Sandevistan (0.02) by the ratio, and the host scanning at 0.2 too.
  host->SetLocalTimeEffect({.abilities = proto::kTimeScanning, .scale = 0.2f});
  atLate.clear();
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 2)
      CollectTimes(events, atLate);
    return !atLate.empty();
  }));
  CHECK(atLate.front() == proto::TimeEffect{1, proto::kTimeScanning, 0.2f});
  const auto factorOn = [](const Endpoint &game, const proto::TimeEffect &ours) {
    std::vector<sync::TimeBubbles::Owner> owners;
    for (const auto &[player, effect] : game.TimeEffects())
      owners.push_back({.player = player,
                        .scale = sync::TimeBubbles::BubbleScale(effect.abilities, effect.scale)});
    return sync::TimeBubbles::PlayerFactor(
        game.You(), sync::TimeBubbles::BubbleScale(ours.abilities, ours.scale), {}, owners);
  };
  CHECK(factorOn(*late, {.abilities = proto::kTimeScanning, .scale = 0.1f}) ==
        doctest::Approx(0.2f));
  CHECK(factorOn(*host, {.abilities = proto::kTimeScanning, .scale = 0.2f}) ==
        doctest::Approx(0.1f));

  // It goes on: said again by its game (its beat alone), the host hears it
  // and passes it to the other guest; the same said twice goes nowhere.
  const proto::TimeEffect goesOn{.abilities = proto::kTimeScanning, .scale = 0.1f, .beat = 1};
  const auto digest = host->LocalDigest().players;
  late->SetLocalTimeEffect(goesOn);
  late->SetLocalTimeEffect(goesOn);
  atHost.clear(), atA.clear();
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i < 2)
      CollectTimes(events, i == 0 ? atHost : atA);
    return !atHost.empty() && std::ranges::any_of(atA, [&](const auto &effect) {
      return effect.player == late->You() && effect.beat == 1;
    });
  }));
  CHECK(atHost ==
        std::vector<proto::TimeEffect>{{late->You(), proto::kTimeScanning, 0.1f, std::uint8_t{1}}});
  CHECK(a->TimeEffects().at(late->You()).beat == 1);
  // A beat on its way is no mismatch between two games.
  CHECK(host->LocalDigest().players == digest);

  // What makes no bubble (a quickhack that uploads; a bit nobody knows yet, the
  // same way): its scale is 1 whatever is sent.
  late->SetLocalTimeEffect({.abilities = proto::kTimeHacking, .scale = 0.1f});
  atHost.clear();
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0)
      CollectTimes(events, atHost);
    return !atHost.empty();
  }));
  CHECK(atHost.front() == proto::TimeEffect{late->You(), 0x10, 1.f});

  // a leaves in its Sandevistan: its bubble ends on every game.
  const auto aId = a->You();
  a->Leave();
  atHost.clear(), atLate.clear();
  REQUIRE(Pump({host.get(), late.get()}, [&](std::size_t i, const auto &events) {
    CollectTimes(events, i == 0 ? atHost : atLate);
    return !atHost.empty() && !atLate.empty();
  }));
  CHECK(atHost.front() == proto::TimeEffect{aId, 0, 1.f});
  CHECK(atLate.front() == proto::TimeEffect{aId, 0, 1.f});
  CHECK_FALSE(host->TimeEffects().contains(aId));
  CHECK_FALSE(late->TimeEffects().contains(aId));
}

namespace {
struct DownAndOut {
  std::vector<proto::Vitals> vitals;
  std::vector<proto::Revive> revives;
  std::vector<proto::GameOver> lost;
  void Collect(const std::vector<SessionEvent> &events) {
    for (const auto &event : events) {
      if (const auto *v = std::get_if<events::RemoteVitals>(&event))
        vitals.push_back(v->vitals);
      else if (const auto *r = std::get_if<events::ReviveBy>(&event))
        revives.push_back(r->revive);
      else if (const auto *l = std::get_if<events::SessionLost>(&event))
        lost.push_back(l->over);
    }
  }
};
} // namespace

TEST_CASE("down and out: a guest's life reaches everyone, stamped, and late joiners") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));

  a->SetLocalVitals({.player = 99, .life = proto::Life::Down}); // never in someone else's name
  DownAndOut atHost, atA, atB;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    (i == 0 ? atHost : i == 1 ? atA : atB).Collect(events);
    return !atHost.vitals.empty() && !atB.vitals.empty();
  }));
  CHECK(atHost.vitals.front().player == a->You());
  CHECK(atHost.vitals.front().life == proto::Life::Down);
  CHECK(atB.vitals.front().player == a->You());
  CHECK(atA.vitals.empty()); // never told about its own
  CHECK(host->LifeOf(a->You()) == proto::Life::Down);
  CHECK(b->LifeOf(a->You()) == proto::Life::Down);
  CHECK(atHost.lost.empty()); // two Vs are still up

  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  DownAndOut atLate;
  REQUIRE(Pump({host.get(), a.get(), b.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 3)
      atLate.Collect(events);
    return !atLate.vitals.empty();
  }));
  CHECK(atLate.vitals.front().player == a->You());
  CHECK(late->LifeOf(a->You()) == proto::Life::Down);

  // A player who leaves is forgotten.
  const auto aId = a->You();
  a->Leave();
  REQUIRE(Pump({host.get(), b.get(), late.get()},
               [&](std::size_t, const auto &) { return late->Players().size() == 3; }));
  CHECK(host->LifeOf(aId) == proto::Life::Up);
  CHECK(late->LifeOf(aId) == proto::Life::Up);
}

TEST_CASE("down and out: a revive reaches the downed V's game only, and only while it is down") {
  // A revive of a V that is not down, refused on purpose.
  test::ExpectReferee({"authority.revive-not-down"});
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));

  // Not down: the host drops it.
  b->SendRevive({.target = a->You(), .step = proto::ReviveStep::Start});
  DownAndOut atHost, atA, atB;
  PumpFor({host.get(), a.get(), b.get()}, 200ms, [&](std::size_t i, const auto &events) {
    (i == 0 ? atHost : i == 1 ? atA : atB).Collect(events);
  });
  CHECK(atA.revives.empty());

  a->SetLocalVitals({.life = proto::Life::Down});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return host->LifeOf(a->You()) == proto::Life::Down;
  }));
  b->SendRevive({.player = 1, .target = a->You(), .step = proto::ReviveStep::Start});
  b->SendRevive({.target = a->You(), .step = proto::ReviveStep::Done});
  atA = {};
  atB = {};
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    (i == 0 ? atHost : i == 1 ? atA : atB).Collect(events);
    return atA.revives.size() == 2;
  }));
  CHECK(atA.revives[0] == proto::Revive{b->You(), a->You(), proto::ReviveStep::Start});
  CHECK(atA.revives[1] == proto::Revive{b->You(), a->You(), proto::ReviveStep::Done});
  CHECK(atHost.revives.empty());
  CHECK(atB.revives.empty());

  // The host revives a guest directly; a guest revives the host.
  host->SendRevive({.target = a->You(), .step = proto::ReviveStep::Cancel});
  host->SetLocalVitals({.life = proto::Life::Down});
  atA = {};
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    (i == 0 ? atHost : i == 1 ? atA : atB).Collect(events);
    return a->LifeOf(1) == proto::Life::Down;
  }));
  a->SendRevive({.target = 1, .step = proto::ReviveStep::Done});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    (i == 0 ? atHost : i == 1 ? atA : atB).Collect(events);
    return !atHost.revives.empty() && !atA.revives.empty();
  }));
  CHECK(atA.revives.front() == proto::Revive{1, a->You(), proto::ReviveStep::Cancel});
  CHECK(atHost.revives.front() == proto::Revive{a->You(), 1, proto::ReviveStep::Done});
}

TEST_CASE("down and out: the session is lost when no V is up, once, and again after a revive") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->Players().size() == 2; }));

  DownAndOut atHost, atA;
  const auto collect = [&](std::size_t i, const auto &events) {
    (i == 0 ? atHost : atA).Collect(events);
  };
  host->SetLocalVitals({.life = proto::Life::Down});
  PumpFor({host.get(), a.get()}, 200ms, collect);
  CHECK(atHost.lost.empty());
  CHECK(atA.lost.empty());

  a->SetLocalVitals({.life = proto::Life::Out});
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return !atHost.lost.empty() && !atA.lost.empty();
  }));
  CHECK(atHost.lost.front().round == 1);
  CHECK(atA.lost.front().round == 1);
  // Nothing more while it stays lost.
  a->SetLocalVitals({.life = proto::Life::Down});
  PumpFor({host.get(), a.get()}, 200ms, collect);
  CHECK(atHost.lost.size() == 1);

  // Up again (the reload), then everyone down again: a second loss.
  host->SetLocalVitals({.life = proto::Life::Up});
  PumpFor({host.get(), a.get()}, 100ms, collect);
  host->SetLocalVitals({.life = proto::Life::Out});
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return atA.lost.size() == 2;
  }));
  CHECK(atA.lost.back().round == 2);
}

TEST_CASE("down and out: the last V up leaving loses the session for the one left down") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->Players().size() == 2; }));
  host->SetLocalVitals({.life = proto::Life::Down});
  DownAndOut atHost;
  PumpFor({host.get(), a.get()}, 200ms,
          [&](std::size_t i, const auto &events) { i == 0 ? atHost.Collect(events) : void(); });
  CHECK(atHost.lost.empty());
  a->Leave();
  REQUIRE(Pump({host.get()}, [&](std::size_t, const auto &events) {
    atHost.Collect(events);
    return !atHost.lost.empty();
  }));
}

// The in-game bug of 2026-11-19: after down, out and a respawn, our V is
// up; the partner leaving must not count it as down (no loss, no death), and
// a partner joining finds it up.
TEST_CASE("down and out: up again after down, out and a respawn, a partner leaving or joining "
          "changes nothing") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->Players().size() == 2; }));
  DownAndOut atHost, atA;
  const auto collect = [&](std::size_t i, const auto &events) {
    (i == 0 ? atHost : atA).Collect(events);
  };
  for (const auto life : {proto::Life::Down, proto::Life::Out, proto::Life::Up}) {
    host->SetLocalVitals({.life = life});
    REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
      collect(i, events);
      return a->LifeOf(1) == life;
    }));
  }
  CHECK(atA.vitals.back().life == proto::Life::Up);
  CHECK(host->LifeOf(1) == proto::Life::Up);
  CHECK(atHost.lost.empty());

  // The partner leaves: our V is up, nothing is lost.
  a->Leave();
  REQUIRE(Pump({host.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return host->Players().size() == 1;
  }));
  PumpFor({host.get()}, 200ms, collect);
  CHECK(atHost.lost.empty());
  CHECK(host->LifeOf(1) == proto::Life::Up);

  // A partner joins: it finds our V up, and is told nothing else of it.
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(b, error);
  DownAndOut atB;
  REQUIRE(Pump({host.get(), b.get()}, [&](std::size_t i, const auto &events) {
    (i == 0 ? atHost : atB).Collect(events);
    return b->Players().size() == 2;
  }));
  PumpFor({host.get(), b.get()}, 200ms,
          [&](std::size_t i, const auto &events) { (i == 0 ? atHost : atB).Collect(events); });
  CHECK(b->LifeOf(1) == proto::Life::Up);
  for (const auto &vitals : atB.vitals)
    CHECK(vitals.life == proto::Life::Up);
  CHECK(atHost.lost.empty());
  CHECK(atB.lost.empty());

  // A guest's V the same way (down, out, up): it leaving loses nothing.
  for (const auto life : {proto::Life::Down, proto::Life::Out, proto::Life::Up}) {
    b->SetLocalVitals({.life = life});
    REQUIRE(Pump({host.get(), b.get()}, [&](std::size_t i, const auto &events) {
      (i == 0 ? atHost : atB).Collect(events);
      return host->LifeOf(b->You()) == life;
    }));
  }
  b->Leave();
  REQUIRE(Pump({host.get()}, [&](std::size_t, const auto &events) {
    atHost.Collect(events);
    return host->Players().size() == 1;
  }));
  PumpFor({host.get()}, 200ms, [&](std::size_t, const auto &events) { atHost.Collect(events); });
  CHECK(atHost.lost.empty());
}

TEST_CASE("an NPC's poise said before its spawn goes after it; one never announced, never") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(a, error);
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->Players().size() == 2; }));
  std::vector<proto::Message> heard;
  const auto collect = [&](std::size_t i, const std::vector<SessionEvent> &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event); combat && i == 1)
        heard.push_back(combat->message);
  };
  // The game's poise of NPC 9 comes before its spawn (another queue); NPC 8
  // is never announced.
  CHECK_FALSE(host->SendCombat(proto::NpcPoise{.npc = 9, .poise = 0.25f}));
  CHECK_FALSE(host->SendCombat(proto::NpcPoise{.npc = 8, .poise = 0.75f}));
  PumpFor({host.get(), a.get()}, 200ms, collect);
  CHECK(heard.empty());
  host->SendNpcSpawn({.npc = 9, .record = 1});
  PumpFor({host.get(), a.get()}, 300ms, collect);
  REQUIRE(heard.size() == 1);
  const auto *poise = std::get_if<proto::NpcPoise>(&heard[0]);
  REQUIRE(poise);
  CHECK(poise->npc == 9);
  CHECK(poise->poise == 0.25f);
}

TEST_CASE("a poise said after its NPC is gone reaches nobody, a later joiner included") {
  // One host, two guests in turn (markers after hacks-ultimate, 2026-11-29):
  // the host's game said NPC 2's poise after its removal, and the guest
  // that joined next heard it of an NPC it was never told of (the
  // referee's ids.unknown-npc).
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(a, error);
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->Players().size() == 2; }));
  host->SendNpcSpawn({.npc = 2, .record = 1});
  host->SendNpcSpawn({.npc = 3, .record = 1});
  CHECK(host->SendCombat(proto::NpcPoise{.npc = 2, .poise = 0.5f}));
  CHECK(host->SendCombat(proto::NpcPoise{.npc = 3, .poise = 0.25f}));
  PumpFor({host.get(), a.get()}, 200ms);
  host->SendNpcGone({.npc = 2, .reason = proto::kGoneDead});
  CHECK_FALSE(host->SendCombat(proto::NpcPoise{.npc = 2, .poise = 0.f}));
  PumpFor({host.get(), a.get()}, 200ms);
  a->Leave();
  REQUIRE(
      Pump({host.get()}, [&](std::size_t, const auto &) { return host->Players().size() == 1; }));
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(b, error);
  std::vector<proto::NpcPoise> heard;
  const auto collect = [&](std::size_t i, const std::vector<SessionEvent> &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event); combat && i == 1)
        if (const auto *poise = std::get_if<proto::NpcPoise>(&combat->message))
          heard.push_back(*poise);
  };
  REQUIRE(Pump({host.get(), b.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return b->Players().size() == 2;
  }));
  PumpFor({host.get(), b.get()}, 300ms, collect);
  // NPC 3's poise, the one it is shown; nothing of NPC 2.
  REQUIRE(heard.size() == 1);
  CHECK(heard[0].npc == 3);
  CHECK(heard[0].poise == 0.25f);
}

TEST_CASE("hit outcomes: strikes to the host, wounds and rules to all, area hits to their V") {
  // NPC 7 is never spawned: only the routing is tested.
  test::ExpectReferee({"ids.unknown-npc"});
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  // NPC 7 is the host's (a word on an NPC never announced is nobody's).
  host->SendNpcSpawn({.npc = 7, .record = 1});
  // Before anyone joined: kept for whoever joins.
  CHECK(host->SendCombat(proto::Difficulty{.level = 2}));
  CHECK(host->SendCombat(proto::NpcPoise{.npc = 7, .poise = 0.5f}));
  // Friendly fire on, so the Vs' area hits below reach each other.
  CHECK(host->SendCombat(proto::Rules{.flags = proto::kRuleFriendlyFire}));
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((a && b));
  std::map<std::size_t, std::vector<proto::Message>> heard;
  const auto collect = [&](std::size_t i, const std::vector<SessionEvent> &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        heard[i].push_back(combat->message);
  };
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));
  PumpFor({host.get(), a.get(), b.get()}, 200ms, collect);
  for (const std::size_t guest : {1u, 2u}) {
    // The difficulty, the rules and the poise, late as they were.
    REQUIRE(heard[guest].size() == 3);
    CHECK(std::ranges::count_if(heard[guest], [](const auto &m) {
            const auto *d = std::get_if<proto::Difficulty>(&m);
            return d && d->level == 2;
          }) == 1);
    CHECK(std::ranges::count_if(heard[guest], [](const auto &m) {
            const auto *r = std::get_if<proto::Rules>(&m);
            return r && r->flags == proto::kRuleFriendlyFire;
          }) == 1);
  }
  heard.clear();

  // a strikes NPC 7: the host hears it in a's name, nobody else; the host
  // cannot strike its own NPC over the wire.
  CHECK(a->SendCombat(proto::NpcStrike{.player = 99, .npc = 7, .damage = 20.f, .poise = 5.f}));
  CHECK_FALSE(host->SendCombat(proto::NpcStrike{.npc = 7}));
  // A guest does not speak for the host's NPCs or rules.
  CHECK_FALSE(b->SendCombat(proto::NpcWound{.npc = 7}));
  CHECK_FALSE(b->SendCombat(proto::Difficulty{.level = 3}));
  // a's grenade on b's V: to b only, from a; on the host's V: to the host.
  CHECK(a->SendCombat(proto::AreaHit{.from = 42, .player = b->You(), .physical = 30.f}));
  CHECK(a->SendCombat(proto::AreaHit{.player = host->You(), .physical = 10.f}));
  CHECK_FALSE(a->SendCombat(proto::AreaHit{.player = a->You(), .physical = 10.f}));
  // The host's grenade on a's V; and its NPC's wound, to everyone.
  CHECK(host->SendCombat(proto::AreaHit{.player = a->You(), .physical = 15.f}));
  CHECK_FALSE(host->SendCombat(proto::AreaHit{.player = 42, .physical = 15.f}));
  CHECK(host->SendCombat(proto::NpcWound{.npc = 7, .player = a->You(), .part = 4}));
  PumpFor({host.get(), a.get(), b.get()}, 300ms, collect);

  // Each game's messages, by kind (the order across senders is not fixed).
  const auto find = [&]<class T>(std::size_t i, std::type_identity<T>) -> const T * {
    for (const auto &message : heard[i])
      if (const auto *m = std::get_if<T>(&message))
        return m;
    return nullptr;
  };
  constexpr std::type_identity<proto::NpcStrike> kStrike;
  constexpr std::type_identity<proto::AreaHit> kArea;
  constexpr std::type_identity<proto::NpcWound> kWound;
  REQUIRE(heard[0].size() == 2);
  const auto *strike = find(0, kStrike);
  REQUIRE(strike);
  CHECK(strike->player == a->You());
  CHECK(strike->poise == 5.f);
  const auto *onHost = find(0, kArea);
  REQUIRE(onHost);
  CHECK(onHost->from == a->You());
  CHECK(onHost->physical == 10.f);
  CHECK_FALSE(find(0, kWound)); // the host's own

  // a: the host's grenade and the wound; b: a's grenade and the wound.
  REQUIRE(heard[1].size() == 2);
  REQUIRE(find(1, kArea));
  CHECK(find(1, kArea)->from == host->You());
  REQUIRE(find(1, kWound));
  CHECK(find(1, kWound)->part == 4);
  REQUIRE(heard[2].size() == 2);
  const auto *onB = find(2, kArea);
  REQUIRE(onB);
  CHECK(onB->from == a->You());
  CHECK(onB->physical == 30.f);
  CHECK(find(2, kWound));

  // Gone: its poise is not handed to the next joiner.
  host->SendNpcGone({.npc = 7, .reason = 2});
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  heard.clear();
  PumpFor({host.get(), a.get(), b.get(), late.get()}, 600ms, collect);
  REQUIRE(heard[3].size() == 2);
  CHECK(std::holds_alternative<proto::Difficulty>(heard[3][0]));
  CHECK(std::holds_alternative<proto::Rules>(heard[3][1]));
}

TEST_CASE("friendly fire off: no V's hit reaches another V") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((a && b));
  std::map<std::size_t, std::vector<proto::Message>> heard;
  const auto collect = [&](std::size_t i, const std::vector<SessionEvent> &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        heard[i].push_back(combat->message);
  };
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));
  // No rules said yet: on, the default. A hit made then reaches its V.
  CHECK(combat::FriendlyFire(a->Rules()));
  CHECK(a->SendCombat(proto::AreaHit{.player = b->You(), .physical = 30.f}));
  PumpFor({host.get(), a.get(), b.get()}, 200ms, collect);
  REQUIRE(heard[2].size() == 1);
  CHECK(std::holds_alternative<proto::AreaHit>(heard[2][0]));
  heard.clear();
  // The host's rule off, one of a's on its way as it says so: the host
  // passes it on to nobody. Off for all then, said once.
  CHECK(host->SendCombat(proto::Rules{}));
  CHECK(a->SendCombat(proto::AreaHit{.player = b->You(), .physical = 30.f}));
  CHECK(a->SendCombat(proto::AreaHit{.player = host->You(), .physical = 30.f}));
  CHECK_FALSE(host->SendCombat(proto::AreaHit{.player = a->You(), .physical = 30.f}));
  CHECK(host->SendCombat(proto::Rules{}));
  PumpFor({host.get(), a.get(), b.get()}, 200ms, collect);
  CHECK(heard[0].empty());
  for (const std::size_t guest : {1u, 2u}) {
    REQUIRE(heard[guest].size() == 1);
    CHECK(std::holds_alternative<proto::Rules>(heard[guest][0]));
  }
  heard.clear();
  // On: a's grenade reaches b. Off again: a's game sends none.
  CHECK(host->SendCombat(proto::Rules{.flags = proto::kRuleFriendlyFire}));
  PumpFor({host.get(), a.get(), b.get()}, 200ms, collect);
  CHECK(combat::FriendlyFire(a->Rules()));
  CHECK(a->SendCombat(proto::AreaHit{.player = b->You(), .physical = 30.f}));
  PumpFor({host.get(), a.get(), b.get()}, 200ms, collect);
  CHECK(std::ranges::count_if(heard[2], [](const auto &m) {
          return std::holds_alternative<proto::AreaHit>(m);
        }) == 1);
  CHECK(host->SendCombat(proto::Rules{}));
  PumpFor({host.get(), a.get(), b.get()}, 200ms, collect);
  CHECK_FALSE(combat::FriendlyFire(a->Rules()));
  CHECK_FALSE(a->SendCombat(proto::AreaHit{.player = b->You(), .physical = 30.f}));
}

TEST_CASE("throws: each copy everywhere but the thrower's game; defences to the host only") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((a && b));
  std::map<std::size_t, std::vector<proto::Message>> heard;
  const auto collect = [&](std::size_t i, const std::vector<SessionEvent> &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        heard[i].push_back(combat->message);
  };
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));
  // The host's NPC 7 strikes a and traces it (what a's parry and the
  // trace's end below answer).
  host->SendNpcSpawn({.npc = 7, .record = 1});
  CHECK(host->SendPlayerHit({.player = a->You(), .npc = 7, .physical = 5.f}));
  host->SendPlayerHack({.player = a->You(), .npc = 7, .flags = proto::kPlayerHackReveal});
  bool struck = false;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      struck = struck || (i == 1 && std::holds_alternative<events::HostPlayerHack>(event));
    return struck;
  }));
  heard.clear();
  // a throws a grenade (in someone else's name: stamped) and it explodes;
  // the host throws a knife; a parries NPC 7, and the host cannot.
  // (and says where it is as it flies: its copies' path.)
  CHECK(a->SendCombat(proto::Throw{.player = 99, .id = 1, .kind = proto::ThrowKind::Grenade}));
  CHECK(a->SendCombat(
      proto::ThrowPath{.player = 99, .id = 1, .position = {1, 2, 3}, .velocity = {0, 4, 3}}));
  CHECK(a->SendCombat(proto::ThrowEnd{.id = 1, .how = proto::ThrowEndKind::Exploded}));
  CHECK(host->SendCombat(proto::Throw{.id = 5, .kind = proto::ThrowKind::Knife}));
  CHECK(a->SendCombat(proto::Defended{.npc = 7, .how = proto::DefendKind::Parried}));
  CHECK_FALSE(host->SendCombat(proto::Defended{.npc = 7, .how = proto::DefendKind::Blocked}));
  // a breaks a weak spot of NPC 7 and is traced by it to the end: for its
  // owner, the host; the host's own are its game's.
  CHECK(a->SendCombat(proto::WeakSpotHit{.player = 99, .npc = 7, .record = 5, .drain = 30.f}));
  CHECK(a->SendCombat(proto::HackTraced{.npc = 7}));
  CHECK_FALSE(host->SendCombat(proto::WeakSpotHit{.npc = 7, .record = 5, .drain = 30.f}));
  CHECK_FALSE(host->SendCombat(proto::HackTraced{.npc = 7}));
  PumpFor({host.get(), a.get(), b.get()}, 300ms, collect);
  const auto count = [&]<class T>(std::size_t i, std::type_identity<T>, proto::PlayerId by) {
    return std::ranges::count_if(heard[i], [&](const auto &m) {
      const auto *t = std::get_if<T>(&m);
      return t && t->player == by;
    });
  };
  constexpr std::type_identity<proto::Throw> kThrow;
  constexpr std::type_identity<proto::ThrowEnd> kEnd;
  constexpr std::type_identity<proto::Defended> kDefended;
  constexpr std::type_identity<proto::ThrowPath> kPath;
  constexpr std::type_identity<proto::WeakSpotHit> kWeakSpot;
  constexpr std::type_identity<proto::HackTraced> kTraced;
  // The host: a's grenade, its path and its end, a's parry, weak spot hit
  // and trace; never its own knife.
  CHECK(count(0, kThrow, a->You()) == 1);
  CHECK(count(0, kPath, a->You()) == 1);
  CHECK(count(0, kEnd, a->You()) == 1);
  CHECK(count(0, kDefended, a->You()) == 1);
  CHECK(count(0, kWeakSpot, a->You()) == 1);
  CHECK(count(0, kTraced, a->You()) == 1);
  CHECK(count(0, kThrow, host->You()) == 0);
  CHECK(heard[0].size() == 6);
  // a: the host's knife only (its own grenade is its game's).
  CHECK(count(1, kThrow, host->You()) == 1);
  CHECK(heard[1].size() == 1);
  // b: a's grenade, its path and its end, the host's knife; no parry.
  CHECK(count(2, kThrow, a->You()) == 1);
  CHECK(count(2, kPath, a->You()) == 1);
  CHECK(count(2, kEnd, a->You()) == 1);
  CHECK(count(2, kThrow, host->You()) == 1);
  CHECK(count(2, kDefended, a->You()) == 0);
  CHECK(count(2, kWeakSpot, a->You()) == 0);
  CHECK(heard[2].size() == 4);
}

TEST_CASE("street races: each word reaches every other game, in its sender's name") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((a && b));
  std::map<std::size_t, std::vector<proto::Race>> heard;
  const auto collect = [&](std::size_t i, const std::vector<SessionEvent> &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        if (const auto *race = std::get_if<proto::Race>(&combat->message))
          heard[i].push_back(*race);
  };
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));
  heard.clear();
  // a starts a race (in someone else's name: stamped); b joins it; the host
  // watches.
  CHECK(a->SendCombat(proto::Race{.player = 99,
                                  .starter = a->You(),
                                  .race = 1,
                                  .kind = proto::RaceKind::Info,
                                  .arg = proto::kRaceGrid,
                                  .checkpoints = 5}));
  CHECK(b->SendCombat(
      proto::Race{.starter = a->You(), .race = 1, .kind = proto::RaceKind::Join, .arg = 1}));
  PumpFor({host.get(), a.get(), b.get()}, 300ms, collect);
  // The host: both. a: b's join only. b: a's race only.
  REQUIRE(heard[0].size() == 2);
  REQUIRE(heard[1].size() == 1);
  CHECK(heard[1][0].kind == proto::RaceKind::Join);
  CHECK(heard[1][0].player == b->You());
  REQUIRE(heard[2].size() == 1);
  CHECK(heard[2][0].kind == proto::RaceKind::Info);
  CHECK(heard[2][0].player == a->You());
  CHECK(heard[2][0].checkpoints == 5);
}

namespace {
void CollectElsewhere(const std::vector<SessionEvent> &events,
                      std::vector<proto::Elsewhere> &into) {
  for (const auto &event : events)
    if (const auto *e = std::get_if<events::RemoteElsewhere>(&event))
      into.push_back(e->state);
}
} // namespace

TEST_CASE("other worlds: stamped, made safe, kept for late joiners, back when a player leaves") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE((host && a));
  // Before joining: sent once in, in its own name; a settled flag without
  // moved is dropped.
  a->SetLocalElsewhere({.player = 9, .place = proto::Place::Braindance, .flags = 2});
  std::vector<proto::Elsewhere> atHost;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0)
      CollectElsewhere(events, atHost);
    return !atHost.empty();
  }));
  const proto::Elsewhere braindance{.player = a->You(), .place = proto::Place::Braindance};
  CHECK(atHost.front() == braindance);
  CHECK(host->Elsewheres().at(a->You()) == braindance);

  // The host dives into cyberspace from a chair: a late joiner hears both.
  const proto::Elsewhere dive{.place = proto::Place::Cyberspace,
                              .flags = proto::kElsewhereMoved | proto::kElsewhereSettled,
                              .anchor = {10.f, 20.f, 30.f},
                              .yaw = 0.5f};
  host->SetLocalElsewhere(dive);
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::vector<proto::Elsewhere> atLate, atA;
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      CollectElsewhere(events, atA);
    if (i == 2)
      CollectElsewhere(events, atLate);
    return atLate.size() == 2 && !atA.empty();
  }));
  auto stamped = dive;
  stamped.player = host->You();
  CHECK(atA.front() == stamped);
  CHECK(late->Elsewheres().at(host->You()) == stamped);
  CHECK(late->Elsewheres().at(a->You()) == braindance);

  // Back in the city: said once.
  host->SetLocalElsewhere({});
  atA.clear();
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      CollectElsewhere(events, atA);
    return !atA.empty();
  }));
  CHECK(atA.front() == proto::Elsewhere{.player = host->You()});
  CHECK_FALSE(a->Elsewheres().contains(host->You()));

  // a leaves in its braindance: back in the city on every game.
  const auto aId = a->You();
  a->Leave();
  atHost.clear(), atLate.clear();
  REQUIRE(Pump({host.get(), late.get()}, [&](std::size_t i, const auto &events) {
    CollectElsewhere(events, i == 0 ? atHost : atLate);
    return !atHost.empty() && !atLate.empty();
  }));
  CHECK(atHost.front() == proto::Elsewhere{.player = aId});
  CHECK(atLate.front() == proto::Elsewhere{.player = aId});
  CHECK_FALSE(host->Elsewheres().contains(aId));
  CHECK_FALSE(late->Elsewheres().contains(aId));
}

namespace {
void CollectTransits(const std::vector<SessionEvent> &events, std::vector<proto::Transit> &into) {
  for (const auto &event : events)
    if (const auto *t = std::get_if<events::RemoteTransit>(&event))
      into.push_back(t->transit);
}
void CollectNpcSeats(const std::vector<SessionEvent> &events, std::vector<proto::NpcSeat> &into) {
  for (const auto &event : events)
    if (const auto *s = std::get_if<events::HostNpcSeat>(&event))
      into.push_back(s->seat);
}
} // namespace

TEST_CASE("rides and NPC seats: stamped, kept for late joiners, ended when they end") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE((host && a));
  // a boards the NCART before it is even in: sent once in, in its own name.
  const std::uint64_t seat = 0xb000b1d029d0cea0ULL;
  a->SetLocalTransit({.player = 9,
                      .kind = proto::TransitKind::Metro,
                      .at = 5,
                      .next = 6,
                      .vehicle = 0x77,
                      .seat = seat});
  std::vector<proto::Transit> atHost;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0)
      CollectTransits(events, atHost);
    return !atHost.empty();
  }));
  CHECK(atHost.front().player == a->You());
  CHECK(atHost.front().kind == proto::TransitKind::Metro);
  CHECK(atHost.front().next == 6);
  CHECK(host->Transits().at(a->You()).seat == seat);

  // The host rides a quest car Panam drives: its scene offers seats, and its
  // NPC 7 sits at the wheel. A late joiner learns all of it.
  host->SetLocalTransit({.kind = proto::TransitKind::Scene, .flags = proto::kTransitSeats});
  host->SendNpcSpawn({.npc = 7, .record = 0x2a});
  host->SendNpcSeat({.npc = 7, .owner = host->You(), .seat = seat});
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::vector<proto::Transit> atLate, atA;
  std::vector<proto::NpcSeat> seatsAtLate;
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      CollectTransits(events, atA);
    if (i == 2) {
      CollectTransits(events, atLate);
      CollectNpcSeats(events, seatsAtLate);
    }
    return atLate.size() == 2 && !atA.empty() && !seatsAtLate.empty();
  }));
  CHECK(atA.front().player == host->You());
  CHECK(atA.front().kind == proto::TransitKind::Scene);
  CHECK(late->Transits().size() == 2);
  CHECK(late->Transits().at(a->You()).kind == proto::TransitKind::Metro);
  CHECK(seatsAtLate.front() == proto::NpcSeat{.npc = 7, .owner = host->You(), .seat = seat});

  // The same ride again says nothing new; a skip does.
  const auto revision = host->Transits().at(a->You()).revision;
  a->SetLocalTransit(
      {.kind = proto::TransitKind::Metro, .at = 5, .next = 6, .vehicle = 0x77, .seat = seat});
  a->SetLocalTransit({.kind = proto::TransitKind::Metro,
                      .flags = proto::kTransitSkipping,
                      .at = 5,
                      .next = 6,
                      .vehicle = 0x77,
                      .seat = seat});
  atLate.clear();
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 2)
      CollectTransits(events, atLate);
    return !atLate.empty();
  }));
  CHECK(atLate.size() == 1);
  CHECK(atLate.front().flags == proto::kTransitSkipping);
  CHECK(atLate.front().revision == revision + 1);

  // a gets off: its ride ends everywhere and is no longer handed to joiners.
  a->SetLocalTransit({});
  atHost.clear(), atLate.clear();
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0)
      CollectTransits(events, atHost);
    if (i == 2)
      CollectTransits(events, atLate);
    return !atHost.empty() && !atLate.empty();
  }));
  CHECK(atLate.front().kind == proto::TransitKind::None);
  CHECK_FALSE(host->Transits().contains(a->You()));
  CHECK_FALSE(late->Transits().contains(a->You()));

  // Panam gets out; an NPC seated in late's car gets out when late leaves.
  host->SendNpcSeat({.npc = 7});
  host->SendNpcSpawn({.npc = 8, .record = 0x2b});
  host->SendNpcSeat({.npc = 8, .owner = late->You(), .seat = seat});
  std::vector<proto::NpcSeat> seatsAtA;
  REQUIRE(Pump({host.get(), a.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      CollectNpcSeats(events, seatsAtA);
    return seatsAtA.size() == 2;
  }));
  CHECK(seatsAtA[0] == proto::NpcSeat{.npc = 7});
  CHECK(seatsAtA[1].owner == late->You());
  late->Leave();
  seatsAtA.clear();
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      CollectNpcSeats(events, seatsAtA);
    return !seatsAtA.empty();
  }));
  CHECK(seatsAtA.front() == proto::NpcSeat{.npc = 8});
}

TEST_CASE(
    "an NPC shot reaches the guest it is at only; the guest's hit report comes back stamped") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return a->Players().size() == 3 && b->Players().size() == 3;
  }));
  host->SendNpcSpawn({.npc = 7, .record = 1});               // the shooter, shared with both
  CHECK_FALSE(host->SendNpcShotAt({.player = 1, .npc = 7})); // the host's own V: its game's
  CHECK_FALSE(host->SendNpcShotAt({.player = 9, .npc = 7})); // nobody
  const auto before = host->HostNowUs();
  REQUIRE(host->SendNpcShotAt({.player = a->You(), .npc = 7, .attack = 5, .factor = 0.25f}));
  std::optional<proto::NpcShotAt> atA;
  bool bHeard = false;
  Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events) {
      if (const auto *s = std::get_if<events::ShotAtUs>(&event); s && i == 1)
        atA = s->shot;
      bHeard |= i == 2 && std::holds_alternative<events::ShotAtUs>(event);
    }
    return atA.has_value();
  });
  REQUIRE(atA);
  CHECK(atA->npc == 7);
  CHECK(atA->factor == 0.25f);
  CHECK(atA->timeUs >= before); // stamped on the host clock
  CHECK_FALSE(bHeard);

  // The same shot's cosmetic NpcShot: b draws it on its proxy, a does not
  // (its proxy fires the shot itself).
  host->SendNpcSpawn({.npc = 7, .record = 1});
  REQUIRE(host->SendNpcShotAt({.player = a->You(), .npc = 7}));
  host->SendNpcShot({.npc = 7, .effect = 16});
  bool aDrew = false, bDrew = false;
  PumpFor({host.get(), a.get(), b.get()}, 300ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (std::holds_alternative<events::HostNpcShot>(event))
        (i == 1 ? aDrew : bDrew) |= i != 0;
  });
  CHECK_FALSE(aDrew);
  CHECK(bDrew);

  a->SendShotHit({.player = 99, .npc = 7, .position = {1, 2, 3}});
  std::optional<proto::ShotHit> atHost;
  Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *h = std::get_if<events::ShotHitBy>(&event); h && i == 0)
        atHost = h->hit;
    return atHost.has_value();
  });
  REQUIRE(atHost);
  CHECK(atHost->player == a->You()); // a guest only reports its own V
  CHECK(atHost->npc == 7);
}

TEST_CASE("presence reaches everyone, stamped, and late joiners; cues are relayed, never kept") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  // Set before joining: sent once in.
  guest->SetLocalPresence({.player = 99, .health = 200});
  host->SetLocalPresence({.health = 255, .flags = proto::kPresenceMenu});
  std::optional<proto::Presence> atHost, atGuest;
  std::optional<proto::Cue> cueAtHost;
  std::optional<proto::HitTaken> hitAtHost;
  bool cued = false;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1 && guest->IsJoined() && !cued) {
      guest->SendLocalCue(
          {.player = 99, .kind = proto::CueKind::Trace, .arg = 2, .at = {1.f, 2.f, 3.f}});
      // A hit its V took, in another's name: stamped as its own.
      guest->SendLocalHitTaken({.player = 99,
                                .by = proto::HitBy::Player,
                                .attacker = 1,
                                .zone = 8,
                                .direction = {1.f, 0.f, 0.f}});
      cued = true;
    }
    for (const auto &event : events) {
      if (const auto *p = std::get_if<events::RemotePresence>(&event))
        (i == 0 ? atHost : atGuest) = p->presence;
      if (const auto *c = std::get_if<events::RemoteCue>(&event); c && i == 0)
        cueAtHost = c->cue;
      if (const auto *h = std::get_if<events::RemoteHitTaken>(&event); h && i == 0)
        hitAtHost = h->hit;
    }
    return atHost && atGuest && cueAtHost && hitAtHost;
  }));
  CHECK(atHost->player == guest->You()); // a guest only speaks for its own V
  CHECK(atHost->health == 200);
  CHECK(atGuest->player == host->You());
  CHECK(atGuest->flags == proto::kPresenceMenu);
  CHECK(cueAtHost->player == guest->You());
  CHECK(cueAtHost->kind == proto::CueKind::Trace);
  CHECK(cueAtHost->at == proto::Vec3{1.f, 2.f, 3.f});
  CHECK(hitAtHost->player == guest->You());
  CHECK(hitAtHost->by == proto::HitBy::Player);
  CHECK(hitAtHost->zone == 8);
  CHECK(host->Presences().at(guest->You()).health == 200);
  CHECK(guest->Presences().at(host->You()).flags == proto::kPresenceMenu);

  // A change reaches the host; a repeat of it says nothing new.
  guest->SetLocalPresence({.health = 90, .flags = proto::kPresenceCombat});
  int changes = 0;
  PumpFor({host.get(), guest.get()}, 150ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *p = std::get_if<events::RemotePresence>(&event); p && i == 0) {
        ++changes;
        atHost = p->presence;
      }
  });
  CHECK(changes == 1);
  CHECK(atHost->health == 90);

  // A later guest gets both presences, and the first guest's cue is relayed
  // to it as it happens; the old cue is never replayed.
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::map<proto::PlayerId, proto::Presence> atLate;
  std::vector<proto::Cue> lateCues;
  std::vector<proto::HitTaken> lateHits;
  bool second = false;
  REQUIRE(Pump({host.get(), guest.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (late->IsJoined() && atLate.size() == 2 && !second) {
      guest->SendLocalCue({.kind = proto::CueKind::MeleeHit, .at = {7.f, 8.f, 9.f}});
      guest->SendLocalHitTaken({.flags = proto::kHitTakenMelee});
      second = true;
    }
    for (const auto &event : events)
      if (i == 2) {
        if (const auto *p = std::get_if<events::RemotePresence>(&event))
          atLate[p->presence.player] = p->presence;
        if (const auto *c = std::get_if<events::RemoteCue>(&event))
          lateCues.push_back(c->cue);
        if (const auto *h = std::get_if<events::RemoteHitTaken>(&event))
          lateHits.push_back(h->hit);
      }
    return atLate.size() == 2 && !lateCues.empty() && !lateHits.empty();
  }));
  CHECK(atLate.at(guest->You()).health == 90);
  CHECK(atLate.at(host->You()).flags == proto::kPresenceMenu);
  REQUIRE(lateCues.size() == 1);
  CHECK(lateCues[0].kind == proto::CueKind::MeleeHit);
  CHECK(lateCues[0].player == guest->You());
  // ...and its hits the same: relayed as they happen, never kept.
  REQUIRE(lateHits.size() == 1);
  CHECK(lateHits[0].player == guest->You());
  CHECK(lateHits[0].flags == proto::kHitTakenMelee);

  // The guest leaves: its presence goes with it.
  const auto gone = guest->You();
  guest->Leave();
  REQUIRE(Pump({host.get(), guest.get(), late.get()}, [&](std::size_t, const auto &) {
    return !host->Presences().contains(gone) && !late->Presences().contains(gone);
  }));
}

TEST_CASE("status visuals reach everyone as one set, stamped, late joiners too; they go with "
          "their player") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  // Set before joining, in any order with a repeat: one sorted set, sent once in.
  guest->SetLocalStatusVisuals({30, 10, 30});
  host->SetLocalStatusVisuals({5});
  std::optional<proto::StatusVisuals> atHost, atGuest;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *v = std::get_if<events::RemoteStatusVisuals>(&event))
        (i == 0 ? atHost : atGuest) = v->visuals;
    return atHost && atGuest;
  }));
  CHECK(atHost->player == guest->You()); // a guest only speaks for its own V
  CHECK(atHost->records == std::vector<std::uint64_t>{10, 30});
  CHECK(atGuest->player == host->You());
  CHECK(atGuest->records == std::vector<std::uint64_t>{5});

  // The same set again says nothing; a change does, once; clearing is a
  // change too (an empty set, not silence).
  guest->SetLocalStatusVisuals({10, 30});
  guest->SetLocalStatusVisuals({10});
  guest->SetLocalStatusVisuals({});
  std::vector<proto::StatusVisuals> changes;
  PumpFor({host.get(), guest.get()}, 150ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *v = std::get_if<events::RemoteStatusVisuals>(&event); v && i == 0)
        changes.push_back(v->visuals);
  });
  REQUIRE(changes.size() == 2);
  CHECK(changes[0].records == std::vector<std::uint64_t>{10});
  CHECK(changes[1].records.empty());
  CHECK(host->StatusVisualsOf().at(guest->You()).records.empty());
  guest->SetLocalStatusVisuals({42});

  // A late joiner hears both sets as they are now.
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  std::map<proto::PlayerId, proto::StatusVisuals> atLate;
  REQUIRE(Pump({host.get(), guest.get(), late.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *v = std::get_if<events::RemoteStatusVisuals>(&event); v && i == 2)
        atLate[v->visuals.player] = v->visuals;
    return atLate.size() == 2 && atLate.at(guest->You()).records.size() == 1;
  }));
  CHECK(atLate.at(guest->You()).records == std::vector<std::uint64_t>{42});
  CHECK(atLate.at(host->You()).records == std::vector<std::uint64_t>{5});

  // The guest vanishes: what showed on it goes with it, everywhere.
  const auto gone = guest->You();
  guest->Leave();
  REQUIRE(Pump({host.get(), guest.get(), late.get()}, [&](std::size_t, const auto &) {
    return !host->StatusVisualsOf().contains(gone) && !late->StatusVisualsOf().contains(gone);
  }));
}

TEST_CASE("an NPC's hit reactions reach the guests' proxies; only the host sends them") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcSpawn({.npc = 6, .record = 1});
  host->SendNpcSpawn({.npc = 8, .record = 1});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  std::vector<proto::NpcReaction> heard;
  bool sent = false, hostHeard = false;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    if (guest->IsJoined() && !sent) {
      sent = true;
      // An NPC never announced (9) is dropped; a guest owns no NPC.
      host->SendNpcReaction({.npc = 9, .type = proto::kReactionDeath});
      host->SendNpcReaction(
          {.npc = 7, .by = guest->You(), .type = 5, .direction = 3, .angle = 12.f});
      host->SendNpcReaction({.npc = 7, .type = proto::kReactionDeath, .way = {0.f, 1.f, 0.f}});
      guest->SendNpcReaction({.npc = 7, .type = 3});
      // One gone away is nobody's to speak for: dropped.
      host->SendNpcGone({.npc = 6, .reason = proto::kGoneAway});
      host->SendNpcReaction({.npc = 6, .type = proto::kReactionRagdoll});
      // The game plays a death after Npcs.reds said it dead: the body's
      // owner says it still (presence-reactions-host, b32: every death and
      // ragdoll of a guest's kill was dropped).
      host->SendNpcGone({.npc = 8, .reason = proto::kGoneDead});
      host->SendNpcReaction({.npc = 8, .type = proto::kReactionDeath});
    }
    for (const auto &event : events) {
      if (const auto *r = std::get_if<events::HostNpcReaction>(&event); r && i == 1)
        heard.push_back(r->reaction);
      hostHeard |= i == 0 && Has<events::HostNpcReaction>(events);
    }
    return heard.size() == 3;
  }));
  // Reliable and in order: the knockdown, then the death, then the dead one's.
  CHECK(heard[0].type == 5);
  CHECK(heard[0].by == guest->You());
  CHECK(heard[0].angle == 12.f);
  CHECK(heard[1].type == proto::kReactionDeath);
  CHECK(heard[1].way == proto::Vec3{0.f, 1.f, 0.f});
  CHECK(heard[2].npc == 8);
  CHECK(heard[2].type == proto::kReactionDeath);
  CHECK_FALSE(hostHeard);
}

TEST_CASE("a body's rest is said by its corpse's owner alone, for the games that show it") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  std::vector<proto::CorpsePose> heard;
  bool sent = false, hostHeard = false;
  const Seen watch = [&](std::size_t i, const auto &events) {
    if (guest->IsJoined() && !sent) {
      sent = true;
      host->SendNpcGone({.npc = 7, .reason = proto::kGoneDead});
      // The guest speaks for no body of the host's; ours: said.
      const std::vector<proto::RagdollBody> bodies{
          {.offset = {0, 0, 90}, .rotation = {0, 0, 0, 32767}}};
      CHECK_FALSE(
          guest->SendCombat(proto::CorpsePose{.npc = 7, .position = {9, 9, 9}, .bodies = bodies}));
      CHECK(host->SendCombat(proto::CorpsePose{.npc = 7, .position = {1, 2, 3}, .bodies = bodies}));
    }
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        if (const auto *rest = std::get_if<proto::CorpsePose>(&combat->message)) {
          if (i == 1)
            heard.push_back(*rest);
          else
            hostHeard = true;
        }
  };
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    watch(i, events);
    return !heard.empty();
  }));
  PumpFor({host.get(), guest.get()}, 200ms, watch);
  REQUIRE(heard.size() == 1);
  CHECK(heard[0].position == proto::Vec3{1, 2, 3});
  CHECK(heard[0].bodies.at(0).offset[2] == 90);
  CHECK_FALSE(hostHeard);

  // A game that joins after it fell was never told of the NPC: its body's
  // rest is not for it (sim-fuzz, 2026-11-29: a rejoined guest heard one).
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(late, error);
  REQUIRE(Pump({host.get(), guest.get(), late.get()},
               [&](std::size_t, const auto &) { return late->IsJoined(); }));
  bool lateHeard = false;
  heard.clear();
  const std::vector<proto::RagdollBody> again{{.offset = {0, 0, 80}, .rotation = {0, 0, 0, 32767}}};
  CHECK(host->SendCombat(proto::CorpsePose{.npc = 7, .position = {1, 2, 4}, .bodies = again}));
  PumpFor({host.get(), guest.get(), late.get()}, 300ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event);
          combat && std::holds_alternative<proto::CorpsePose>(combat->message)) {
        if (i == 1)
          heard.push_back(std::get<proto::CorpsePose>(combat->message));
        else if (i == 2)
          lateHeard = true;
      }
  });
  CHECK(heard.size() == 1);
  CHECK_FALSE(lateHeard);
}

TEST_CASE("a body's rest goes to the games that knew its NPC alive, not a later joiner") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  // Dead before anyone joins: the joiner never hears of npc 7.
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcGone({.npc = 7, .reason = proto::kGoneDead});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  const std::vector<proto::RagdollBody> bodies{
      {.offset = {0, 0, 90}, .rotation = {0, 0, 0, 32767}}};
  bool sent = false, heard = false;
  const Seen watch = [&](std::size_t i, const auto &events) {
    if (guest->IsJoined() && !sent) {
      sent = true;
      // Still ours to speak for, said to nobody that knew it.
      CHECK(host->SendCombat(proto::CorpsePose{.npc = 7, .position = {1, 2, 3}, .bodies = bodies}));
    }
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        heard |= i == 1 && std::holds_alternative<proto::CorpsePose>(combat->message);
  };
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    watch(i, events);
    return sent;
  }));
  PumpFor({host.get(), guest.get()}, 300ms, watch);
  CHECK_FALSE(heard);
}

TEST_CASE("a boss's state is its owner's word, once per change, kept for a late joiner") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  const proto::BossState first{.npc = 7, .health = 0.8f, .effects = {11, 12}, .spots = {100, 60}};
  // Before anyone joined: kept for whoever comes; an NPC nobody runs: refused.
  CHECK(host->SendCombat(first));
  CHECK_FALSE(host->SendCombat(proto::BossState{.npc = 9, .health = 1.f}));
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  std::vector<proto::BossState> heard;
  bool sent = false, hostHeard = false;
  const Seen watch = [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        if (const auto *boss = std::get_if<proto::BossState>(&combat->message)) {
          if (i == 1)
            heard.push_back(*boss);
          else
            hostHeard = true;
        }
    if (heard.size() == 1 && !sent) {
      sent = true;
      // A repeat is said already; the guest speaks for no boss of the host's.
      CHECK(host->SendCombat(first));
      CHECK_FALSE(guest->SendCombat(
          proto::BossState{.npc = 7, .health = 0.1f, .effects = {13}, .spots = {0, 0}}));
      CHECK(host->SendCombat(
          proto::BossState{.npc = 7, .health = 0.45f, .effects = {12, 14}, .spots = {100, 0}}));
    }
  };
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    watch(i, events);
    return heard.size() >= 2;
  }));
  PumpFor({host.get(), guest.get()}, 200ms, watch);
  REQUIRE(heard.size() == 2);
  CHECK(heard[0] == first);
  CHECK(heard[1].effects == std::vector<std::uint64_t>{12, 14});
  CHECK(heard[1].spots == std::vector<std::uint8_t>{100, 0});
  CHECK(guest->BossStates().at(7) == heard[1]);
  CHECK_FALSE(hostHeard);
  // Gone with its NPC.
  host->SendNpcGone({.npc = 7, .reason = proto::kGoneDead});
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return !guest->BossStates().contains(7); }));
  CHECK_FALSE(host->BossStates().contains(7));
}

TEST_CASE("an NPC's attitudes are its owner's word, once per change, kept for a late joiner") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  // Our V neutral, player 2 hostile, the rest unknown.
  const proto::NpcAttitude hostile{.npc = 7, .towards = 0xFFF9};
  // Before anyone joined: kept for whoever comes; one whose spawn is still on
  // its way: said right after it.
  CHECK(host->SendCombat(hostile));
  CHECK_FALSE(host->SendCombat(proto::NpcAttitude{.npc = 8, .towards = 0xFFF5}));
  host->SendNpcSpawn({.npc = 8, .record = 1});
  CHECK(host->NpcAttitudes().at(8).towards == 0xFFF5);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  std::vector<proto::NpcAttitude> heard;
  bool sent = false, hostHeard = false;
  const Seen watch = [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        if (const auto *attitude = std::get_if<proto::NpcAttitude>(&combat->message)) {
          if (i == 0)
            hostHeard = true;
          else if (attitude->npc == 7)
            heard.push_back(*attitude);
        }
    if (heard.size() == 1 && !sent) {
      sent = true;
      // A repeat is said already; the guest speaks for no NPC of the host's.
      CHECK(host->SendCombat(hostile));
      CHECK_FALSE(guest->SendCombat(proto::NpcAttitude{.npc = 7, .towards = 0xFFFA}));
      // It calms down.
      CHECK(host->SendCombat(proto::NpcAttitude{.npc = 7, .towards = 0xFFF5}));
    }
  };
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    watch(i, events);
    return heard.size() >= 2;
  }));
  PumpFor({host.get(), guest.get()}, 200ms, watch);
  REQUIRE(heard.size() == 2);
  CHECK(heard[0] == hostile);
  CHECK(heard[1].towards == 0xFFF5);
  CHECK(guest->NpcAttitudes().at(7) == heard[1]);
  CHECK(guest->NpcAttitudes().at(8).towards == 0xFFF5);
  CHECK_FALSE(hostHeard);
  // Gone with its NPC.
  host->SendNpcGone({.npc = 7, .reason = proto::kGoneDead});
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return !guest->NpcAttitudes().contains(7); }));
  CHECK_FALSE(host->NpcAttitudes().contains(7));
}

TEST_CASE("an NPC's rarity is its owner's word, once per change, kept for a late joiner") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  const proto::NpcRarity normal{.npc = 7, .rarity = 3, .hitShapeArmor = 1.1f};
  // Before anyone joined: kept for whoever comes; one whose spawn is still on
  // its way: said right after it; no rarity: refused.
  CHECK(host->SendCombat(normal));
  CHECK_FALSE(host->SendCombat(proto::NpcRarity{.npc = 8, .rarity = 0}));
  CHECK_FALSE(host->SendCombat(proto::NpcRarity{.npc = 7, .rarity = 8}));
  host->SendNpcSpawn({.npc = 8, .record = 1});
  CHECK(host->NpcRarities().at(8).rarity == 0);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  std::vector<proto::NpcRarity> heard;
  bool sent = false, hostHeard = false;
  const Seen watch = [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        if (const auto *rarity = std::get_if<proto::NpcRarity>(&combat->message)) {
          if (i == 0)
            hostHeard = true;
          else if (rarity->npc == 7)
            heard.push_back(*rarity);
        }
    if (heard.size() == 1 && !sent) {
      sent = true;
      // A repeat is said already; the guest speaks for no NPC of the host's.
      CHECK(host->SendCombat(normal));
      CHECK_FALSE(guest->SendCombat(proto::NpcRarity{.npc = 7, .rarity = 6}));
      // Its body's rarity changed (the engine set it after its spawn).
      CHECK(host->SendCombat(proto::NpcRarity{.npc = 7, .rarity = 5, .hitShapeArmor = 1.15f}));
    }
  };
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    watch(i, events);
    return heard.size() >= 2;
  }));
  PumpFor({host.get(), guest.get()}, 200ms, watch);
  REQUIRE(heard.size() == 2);
  CHECK(heard[0] == normal);
  CHECK(heard[1].rarity == 5);
  CHECK(guest->NpcRarities().at(7) == heard[1]);
  CHECK(guest->NpcRarities().at(8).rarity == 0);
  CHECK_FALSE(hostHeard);
  // Gone with its NPC.
  host->SendNpcGone({.npc = 7, .reason = proto::kGoneDead});
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return !guest->NpcRarities().contains(7); }));
  CHECK_FALSE(host->NpcRarities().contains(7));
}

TEST_CASE("who left an NPC defeated is its owner's word, to the games that show it, once") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  std::vector<proto::NpcDefeat> heard;
  bool sent = false, hostHeard = false;
  const Seen watch = [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        if (const auto *defeat = std::get_if<proto::NpcDefeat>(&combat->message)) {
          if (i == 0)
            hostHeard = true;
          else
            heard.push_back(*defeat);
        }
    if (!sent && guest->You() != proto::kNoPlayer && guest->SharedNpcs().contains(7)) {
      sent = true;
      // Nobody's, an NPC we do not run, one of the host's said by the guest:
      // refused. The guest's hit: said.
      CHECK_FALSE(host->SendCombat(proto::NpcDefeat{.npc = 7}));
      CHECK_FALSE(host->SendCombat(proto::NpcDefeat{.npc = 9, .by = guest->You()}));
      CHECK_FALSE(guest->SendCombat(proto::NpcDefeat{.npc = 7, .by = guest->You()}));
      CHECK(host->SendCombat(proto::NpcDefeat{.npc = 7, .by = guest->You()}));
    }
  };
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    watch(i, events);
    return !heard.empty();
  }));
  PumpFor({host.get(), guest.get()}, 200ms, watch);
  REQUIRE(heard.size() == 1);
  CHECK(heard[0] == proto::NpcDefeat{.npc = 7, .by = guest->You()});
  CHECK_FALSE(hostHeard);
}

TEST_CASE("an NPC's scripted kill of a V goes to that V's game alone") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  std::vector<proto::ScriptedKill> heard;
  bool sent = false, hostHeard = false;
  const Seen watch = [&](std::size_t i, const auto &events) {
    if (guest->IsJoined() && guest->You() != proto::kNoPlayer && !sent) {
      sent = true;
      // Our own V's is our game's; a guest speaks for no NPC of the host's.
      CHECK_FALSE(host->SendCombat(proto::ScriptedKill{.player = host->You(), .npc = 7}));
      CHECK_FALSE(guest->SendCombat(proto::ScriptedKill{.player = host->You(), .npc = 7}));
      CHECK(host->SendCombat(
          proto::ScriptedKill{.player = guest->You(), .npc = 7, .position = {1.f, 2.f, 3.f}}));
    }
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        if (const auto *kill = std::get_if<proto::ScriptedKill>(&combat->message)) {
          if (i == 1)
            heard.push_back(*kill);
          else
            hostHeard = true;
        }
  };
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    watch(i, events);
    return !heard.empty();
  }));
  PumpFor({host.get(), guest.get()}, 200ms, watch);
  REQUIRE(heard.size() == 1);
  CHECK(heard[0].position == proto::Vec3{1.f, 2.f, 3.f});
  CHECK(heard[0].player == guest->You());
  CHECK_FALSE(hostHeard);
}

TEST_CASE("an NPC's voice lines reach the linked games' proxies, one an NPC at a time") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcSpawn({.npc = 8, .record = 1});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  std::vector<proto::NpcVoice> heard;
  bool sent = false, hostHeard = false;
  const Seen watch = [&](std::size_t i, const auto &events) {
    if (guest->IsJoined() && !sent) {
      sent = true;
      // An NPC never announced (9), a line with no context, the second line
      // of one NPC within the gap, and a guest's line about the host's NPC:
      // none goes.
      host->SendNpcVoice({.npc = 9, .context = 1});
      host->SendNpcVoice({.npc = 7});
      host->SendNpcVoice({.npc = 7, .context = 0x51, .delayMs = 250});
      host->SendNpcVoice({.npc = 7, .context = 0x52});
      host->SendNpcVoice({.npc = 8, .context = 0x53, .flags = proto::kVoiceInVehicle});
      guest->SendNpcVoice({.npc = 7, .context = 0x54});
    }
    for (const auto &event : events) {
      if (const auto *v = std::get_if<events::HostNpcVoice>(&event); v && i == 1)
        heard.push_back(v->voice);
      hostHeard |= i == 0 && Has<events::HostNpcVoice>(events);
    }
  };
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    watch(i, events);
    return heard.size() >= 2;
  }));
  // Nothing else comes: what was refused is not sent later.
  PumpFor({host.get(), guest.get()}, 300ms, watch);
  REQUIRE(heard.size() == 2);
  CHECK(heard[0] == proto::NpcVoice{.npc = 7, .context = 0x51, .delayMs = 250});
  CHECK(heard[1] == proto::NpcVoice{.npc = 8, .context = 0x53, .flags = proto::kVoiceInVehicle});
  CHECK_FALSE(hostHeard);
}

TEST_CASE("enemy scaling: the host's rule reaches every game, late joiners too, said once") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(a, error);
  std::map<std::size_t, std::vector<proto::Rules>> heard;
  const auto collect = [&](std::size_t i, const std::vector<SessionEvent> &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        if (const auto *rules = std::get_if<proto::Rules>(&combat->message))
          heard[i].push_back(*rules);
  };
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return a->Players().size() == 2;
  }));
  // Nothing said yet: no scaling on the guest (its own NPCs stay vanilla).
  CHECK_FALSE(scaling::RuleOf(a->Rules()).on);
  // The host's tandem.ini: on, 85 % per extra player; said twice, heard once.
  const auto rules = scaling::WithRule(proto::Rules{}, true, 0.85f);
  CHECK(host->SendCombat(rules));
  CHECK(host->SendCombat(rules));
  PumpFor({host.get(), a.get()}, 200ms, collect);
  REQUIRE(heard[1].size() == 1);
  CHECK(heard[1][0].enemyHealth == 85);
  CHECK(scaling::RuleOf(a->Rules()).on);
  CHECK(scaling::RuleOf(a->Rules()).health == doctest::Approx(0.85f));
  CHECK(scaling::For(3, scaling::RuleOf(a->Rules())).health == doctest::Approx(2.7f));
  // A guest cannot set the session's rules.
  CHECK_FALSE(a->SendCombat(scaling::WithRule(proto::Rules{}, false, 0.6f)));
  // Friendly fire changes alone: the scaling stays.
  CHECK(host->SendCombat(
      proto::Rules{.flags = static_cast<std::uint8_t>(rules.flags | proto::kRuleFriendlyFire),
                   .enemyHealth = 85}));
  PumpFor({host.get(), a.get()}, 200ms, collect);
  REQUIRE(heard[1].size() == 2);
  CHECK(combat::FriendlyFire(a->Rules()));
  CHECK(scaling::RuleOf(a->Rules()).on);

  // A late joiner hears them as they stand.
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(b, error);
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    collect(i, events);
    return b->Players().size() == 3 && !heard[2].empty();
  }));
  CHECK(heard[2].back().enemyHealth == 85);
  CHECK(scaling::RuleOf(b->Rules()).on);
  // Off: every game stops scaling.
  CHECK(host->SendCombat(scaling::WithRule(host->Rules(), false, 0.85f)));
  PumpFor({host.get(), a.get(), b.get()}, 200ms, collect);
  CHECK_FALSE(scaling::RuleOf(a->Rules()).on);
  CHECK_FALSE(scaling::RuleOf(b->Rules()).on);
  CHECK(scaling::For(4, scaling::RuleOf(b->Rules())).None());
}

TEST_CASE("connections that never say Hello do not keep the session's places") {
  // Anyone who reaches the port can connect: five connections that only
  // ping held every place of a host (kMaxGuests and the spares) for as long
  // as they liked, nobody could join, and the host was told nothing.
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"Vee"}, port, error,
                             {.timeout = 2000ms, .takeover = 400ms, .helloWait = 300ms});
  REQUIRE_MESSAGE(host, error);
  std::vector<std::unique_ptr<net::Session>> strangers;
  for (std::size_t i = 0; i < kMaxGuests + kSpareConnections; ++i) {
    strangers.push_back(net::Session::Connect("127.0.0.1", port, error, 2000ms));
    REQUIRE_MESSAGE(strangers.back(), error);
  }
  std::size_t connected = 0, closed = 0;
  const auto turn = [&] {
    host->Update(1ms);
    for (auto &stranger : strangers)
      for (const auto &event : stranger->Poll(0ms)) {
        connected += event.kind == net::Event::Kind::Connected;
        closed += event.kind == net::Event::Kind::Disconnected;
      }
  };
  auto deadline = std::chrono::steady_clock::now() + test::Patience(3s);
  while (connected < strangers.size() && std::chrono::steady_clock::now() < deadline)
    turn();
  REQUIRE(connected == strangers.size());
  // Every place is taken: each is closed once its Hello is overdue...
  deadline = std::chrono::steady_clock::now() + test::Patience(3s);
  while (host->StrangersDropped() < strangers.size() && std::chrono::steady_clock::now() < deadline)
    turn();
  CHECK(host->StrangersDropped() == strangers.size());
  CHECK(host->Players().size() == 1);
  // ...and a guest joins.
  auto guest = Endpoint::Join({"Jackie"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  deadline = std::chrono::steady_clock::now() + test::Patience(3s);
  while (!guest->IsJoined() && std::chrono::steady_clock::now() < deadline) {
    turn();
    guest->Update(1ms);
  }
  CHECK(guest->IsJoined());
  CHECK(host->Players().size() == 2);
  // A welcomed guest is nobody's stranger: it stays past the wait.
  deadline = std::chrono::steady_clock::now() + 600ms;
  while (std::chrono::steady_clock::now() < deadline) {
    turn();
    guest->Update(1ms);
  }
  CHECK(guest->IsJoined());
  CHECK(host->StrangersDropped() == strangers.size());
  CHECK(closed <= strangers.size());
}

namespace {
// Liveness with a grace time (session.md, "Away"), scaled down as kFast.
constexpr Timing kGrace{.timeout = 1000ms, .takeover = 400ms, .grace = 1500ms};

// The away events one endpoint reported: (player, away).
struct AwaySeen {
  std::vector<std::pair<proto::PlayerId, bool>> away;
  std::vector<proto::PlayerId> left;
  void Note(const std::vector<SessionEvent> &events) {
    for (const auto &event : events) {
      if (const auto *a = std::get_if<events::PlayerAway>(&event))
        away.emplace_back(a->player.id, a->away);
      if (const auto *l = std::get_if<events::PlayerLeft>(&event))
        left.push_back(l->player);
    }
  }
};
} // namespace

TEST_CASE("three players: a guest nothing comes from is silent on every screen, then away") {
  const auto port = NextPort();
  std::string error;
  const Timing timing{.timeout = 3'000ms, .takeover = 800ms, .silent = 1'000ms, .grace = 5'000ms};
  auto host = Endpoint::Host({"host"}, port, error, timing);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, timing);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, timing);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return host->Players().size() == 3 && a->IsJoined() && b->IsJoined() &&
           b->Players().size() == 3;
  }));
  const auto id = a->You();
  // As the net thread and the simulated games: what changed, told.
  SilentWatch watch;
  const auto tell = [&] { watch.Pass(*host, net::NowUs()); };
  CHECK(b->SilentPlayers().empty());
  // A guest cannot tell it: nothing happens.
  b->TellSilent(id, true);
  CHECK(b->SilentPlayers().empty());

  // a freezes, its process alive: no message, no acknowledgement.
  bool heard = false;
  REQUIRE(Pump({host.get(), b.get()}, [&](std::size_t, const auto &) {
    tell();
    heard = b->SilentPlayers() == std::vector{id};
    return heard;
  }));
  CHECK(host->Players().size() == 3);
  CHECK_FALSE(b->IsAway(id));
  // Someone who joins now is told nothing, and waits for nothing.
  auto c = Endpoint::Join({"c"}, "127.0.0.1", port, error, timing);
  REQUIRE(c);
  // a runs again: heard, everywhere.
  REQUIRE(Pump({host.get(), a.get(), b.get(), c.get()}, [&](std::size_t, const auto &) {
    tell();
    return c->IsJoined() && b->SilentPlayers().empty() && host->SilentPlayers().empty();
  }));
  CHECK(c->SilentPlayers().empty());

  // Gone for good: silent, then away, which ends the silence.
  a.reset();
  bool silent = false;
  REQUIRE(Pump(
      {host.get(), b.get(), c.get()},
      [&](std::size_t, const auto &) {
        tell();
        silent = silent || b->SilentPlayers() == std::vector{id};
        return b->IsAway(id) && c->IsAway(id);
      },
      1ms, 8s));
  CHECK(silent);
  CHECK(b->SilentPlayers().empty());
  CHECK(c->SilentPlayers().empty());

  // The host itself silent: each guest's own rule says everyone.
  REQUIRE(Pump({b.get()}, [&](std::size_t, const auto &) {
    // (a is away: nobody waits for it any more.)
    return b->SilentPlayers() == std::vector{host->You(), c->You()};
  }));
}

TEST_CASE("a namesake never takes the place of a silent or an away player; its own game does") {
  // Both called "V" (tandem.ini's default), each with its game's token.
  const Identity first{.name = "V", .seat = 0x1111}, second{.name = "V", .seat = 0x2222};
  for (const bool away : {false, true}) {
    CAPTURE(away);
    const auto timing = away ? kGrace : kFast;
    const auto port = NextPort();
    std::string error;
    auto host = Endpoint::Host({"host"}, port, error, timing);
    auto a = Endpoint::Join(first, "127.0.0.1", port, error, timing);
    REQUIRE((host && a));
    REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
    const auto id = a->You();
    a.reset(); // its game crashed
    bool returned = false;
    const Seen watch = [&](std::size_t i, const auto &events) {
      returned |= i == 0 && (Has<events::PlayerReturned>(events));
    };
    if (away)
      REQUIRE(Pump({host.get()}, [&](std::size_t, const auto &) { return host->IsAway(id); }));
    else
      PumpFor({host.get()}, timing.takeover + 100ms, watch);

    auto other = Endpoint::Join(second, "127.0.0.1", port, error, timing);
    REQUIRE(other);
    REQUIRE(Pump({host.get(), other.get()}, [&](std::size_t i, const auto &events) {
      watch(i, events);
      return other->IsJoined();
    }));
    CHECK(other->You() != id);
    CHECK_FALSE(returned);
    CHECK(host->Players().contains(id));
    CHECK(host->Players().at(other->You()).name == "V (2)");

    auto back = Endpoint::Join(first, "127.0.0.1", port, error, timing);
    REQUIRE(back);
    REQUIRE(Pump({host.get(), other.get(), back.get()},
                 [&](std::size_t, const auto &) { return back->IsJoined(); }));
    CHECK(back->You() == id);
    CHECK(host->Players().size() == 3);
  }
}

TEST_CASE("a guest silent past the timeout is away, then back under its id, its name kept") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kGrace);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kGrace);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kGrace);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return host->Players().size() == 3 && a->IsJoined() && b->IsJoined();
  }));
  const auto id = a->You();
  // Its V is down as its line goes.
  const auto lifeOf = [&](const Endpoint &game) -> std::optional<proto::Life> {
    for (const auto &vitals : game.OthersHere())
      if (vitals.player == id)
        return vitals.life;
    return std::nullopt; // not among those here
  };
  a->SetLocalVitals({.life = proto::Life::Down});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) {
    return lifeOf(*host) == proto::Life::Down && lifeOf(*b) == proto::Life::Down;
  }));

  // No goodbye: away at the timeout, everywhere, not gone.
  a.reset();
  AwaySeen atHost, atB;
  const Seen watch = [&](std::size_t i, const auto &events) {
    (i == 0 ? atHost : atB).Note(events);
  };
  REQUIRE(Pump({host.get(), b.get()}, [&](std::size_t i, const auto &events) {
    watch(i, events);
    // Down, then not here: never up in between (said "back up" on every screen).
    CHECK(lifeOf(i == 0 ? *host : *b) != proto::Life::Up);
    return !atHost.away.empty() && !atB.away.empty();
  }));
  CHECK_FALSE(lifeOf(*host));
  CHECK_FALSE(lifeOf(*b));
  CHECK(atHost.away.front() == std::pair{id, true});
  CHECK(atB.away.front() == std::pair{id, true});
  CHECK(host->IsAway(id));
  CHECK(b->IsAway(id));
  CHECK(host->Players().size() == 3); // its place kept
  CHECK(atHost.left.empty());

  // Back within the grace time: the same id, said back to the others.
  auto back = Endpoint::Join({"a"}, "127.0.0.1", port, error, kGrace);
  REQUIRE(back);
  REQUIRE(Pump({host.get(), b.get(), back.get()}, [&](std::size_t i, const auto &events) {
    if (i < 2)
      watch(i, events);
    return back->IsJoined() && atB.away.size() == 2;
  }));
  CHECK(back->You() == id);
  CHECK(atHost.away.back() == std::pair{id, false});
  CHECK(atB.away.back() == std::pair{id, false});
  CHECK_FALSE(host->IsAway(id));
  CHECK_FALSE(b->IsAway(id));
  CHECK(host->Players().at(id).name == "a");
  // Its game says its life again: down still.
  back->SetLocalVitals({.life = proto::Life::Down});
  CHECK(Pump({host.get(), b.get(), back.get()}, [&](std::size_t i, const auto &events) {
    if (i < 2)
      watch(i, events);
    return lifeOf(*host) == proto::Life::Down && lifeOf(*b) == proto::Life::Down;
  }));

  // Past the old grace time: nobody saw it leave.
  PumpFor({host.get(), b.get(), back.get()}, kGrace.grace, watch);
  CHECK(atHost.left.empty());
  CHECK(atB.left.empty());
  CHECK(host->Players().size() == 3);
}

TEST_CASE("an away player not back within the grace time leaves; a joiner hears who is away") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kGrace);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kGrace);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
    return host->Players().size() == 2 && a->IsJoined();
  }));
  const auto id = a->You();
  a.reset();
  AwaySeen atHost, atLate;
  REQUIRE(Pump({host.get()}, [&](std::size_t, const auto &events) {
    atHost.Note(events);
    return !atHost.away.empty();
  }));
  const auto awayAt = std::chrono::steady_clock::now();

  // Someone joins meanwhile: it hears that a is away (its body is not built).
  auto late = Endpoint::Join({"late"}, "127.0.0.1", port, error, kGrace);
  REQUIRE(late);
  REQUIRE(Pump({host.get(), late.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atLate.Note(events);
    else
      atHost.Note(events);
    return late->IsJoined() && late->IsAway(id);
  }));
  CHECK(atLate.away == std::vector{std::pair{id, true}});

  // The grace time ends: it leaves, for everyone.
  REQUIRE(Pump(
      {host.get(), late.get()},
      [&](std::size_t i, const auto &events) {
        (i == 0 ? atHost : atLate).Note(events);
        return !atHost.left.empty() && !atLate.left.empty();
      },
      1ms, 3s));
  const auto took = SecondsSince(awayAt);
  MESSAGE("away player left " << took << " s after it went away (grace 1.5 s)");
  CHECK(took > 1.2);
  CHECK(atHost.left == std::vector{id});
  CHECK(atLate.left == std::vector{id});
  CHECK_FALSE(host->IsAway(id));
  CHECK_FALSE(late->IsAway(id));
  CHECK(host->Players().size() == 2);
}

TEST_CASE("a joiner takes an away player's slot in a full session; one under its name returns") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kGrace);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kGrace);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kGrace);
  auto c = Endpoint::Join({"c"}, "127.0.0.1", port, error, kGrace);
  REQUIRE((host && a && b && c));
  REQUIRE(Pump({host.get(), a.get(), b.get(), c.get()}, [&](std::size_t, const auto &) {
    return host->Players().size() == 4 && a->IsJoined() && b->IsJoined() && c->IsJoined();
  }));
  const auto id = a->You();
  a.reset();
  AwaySeen atHost;
  REQUIRE(Pump({host.get(), b.get(), c.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0)
      atHost.Note(events);
    return host->IsAway(id);
  }));

  // Someone new: the only slot is a's, so a leaves now and d is in.
  auto d = Endpoint::Join({"d"}, "127.0.0.1", port, error, kGrace);
  REQUIRE(d);
  REQUIRE(Pump({host.get(), b.get(), c.get(), d.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0)
      atHost.Note(events);
    return d->IsJoined();
  }));
  CHECK(atHost.left == std::vector{id});
  CHECK_FALSE(host->IsAway(id));
  CHECK(host->Players().size() == 4);
  CHECK(d->You() != id);
}

TEST_CASE("a host that takes fewer players refuses the next one in words") {
  const auto port = NextPort();
  std::string error;
  Timing two = kFast;
  two.guests = 1; // max_players = 2
  auto host = Endpoint::Host({"host"}, port, error, two);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE(b);
  const auto refused = EndOf({host.get(), a.get(), b.get()}, 2);
  CHECK(refused.value_or("(still waiting)") == "refused: " + std::string(kSessionFullByHost));
  CHECK(host->Players().size() == 2);
}

TEST_CASE("a host joined by address is probed: online while it hosts, offline once it is gone") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  REQUIRE_MESSAGE(host, error);
  auto online = std::async(std::launch::async,
                           [port] { return net::Session::Probe("127.0.0.1", port, 1500ms); });
  while (online.wait_for(0ms) != std::future_status::ready)
    host->Update(1ms);
  CHECK(online.get());
  // The probe said nothing: nobody joined, nobody was refused.
  PumpFor({host.get()}, 100ms);
  CHECK(host->Players().size() == 1);
  host.reset();
  const auto start = std::chrono::steady_clock::now();
  CHECK_FALSE(net::Session::Probe("127.0.0.1", port, 500ms));
  CHECK(SecondsSince(start) < 1.5);
}

TEST_CASE("a body its owner cannot read: asked of who shows it, answered to the owner alone") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 7, .record = 1});
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(a, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(b, error);
  const std::vector<proto::RagdollBody> bodies{
      {.offset = {0, 0, 90}, .rotation = {0, 0, 0, 32767}}};
  REQUIRE(Pump({host.get(), a.get(), b.get()},
               [&](std::size_t, const auto &) { return a->IsJoined() && b->IsJoined(); }));
  PumpFor({host.get(), a.get(), b.get()}, 200ms, [](std::size_t, const auto &) {});
  host->SendNpcGone({.npc = 7, .reason = proto::kGoneDead});
  // Its owner answers nobody, and only its owner asks.
  CHECK_FALSE(host->SendCombat(proto::CorpseSeen{.npc = 7, .bodies = bodies}));
  CHECK_FALSE(a->SendCombat(proto::CorpseSeen{.npc = 7}));
  CHECK(host->SendCombat(proto::CorpseSeen{.npc = 7}));
  int asked = 0;
  std::vector<proto::CorpseSeen> answers;
  bool astray = false;
  PumpFor({host.get(), a.get(), b.get()}, 500ms, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *combat = std::get_if<events::Combat>(&event))
        if (const auto *seen = std::get_if<proto::CorpseSeen>(&combat->message)) {
          if (i == 0) {
            answers.push_back(*seen);
          } else if (seen->bodies.empty()) {
            ++asked;
            auto &game = i == 1 ? a : b;
            CHECK(game->SendCombat(
                proto::CorpseSeen{.npc = 7, .position = {float(i), 0, 0}, .bodies = bodies}));
          } else {
            astray = true;
          }
        }
  });
  CHECK(asked == 2);
  CHECK_FALSE(astray);
  REQUIRE(answers.size() == 2);
  // Each in its own name, stamped by the host.
  for (const auto &seen : answers)
    CHECK(seen.player == (seen.position.x == 1.f ? a->You() : b->You()));
}
