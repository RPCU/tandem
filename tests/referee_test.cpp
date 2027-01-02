// The referee's rules, fed by hand, and a clean session over loopback that
// breaks none (docs/architecture/sim.md).

#include "ports.hpp"
#include "tandem/hostworld.hpp"
#include "tandem/regions.hpp"
#include "tandem/sim/coverage.hpp"
#include "tandem/sim/names.hpp"
#include "tandem/sim/referee.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <limits>
#include <set>

using namespace std::chrono_literals;
using namespace tandem;
using sim::Referee;

namespace {
constexpr std::uint64_t kSecond = 1'000'000;

// The rules broken so far, in order.
std::vector<std::string> Rules(Referee &referee, bool hints = false) {
  std::vector<std::string> out;
  for (const auto &finding : referee.Take())
    if (finding.hint == hints)
      out.push_back(finding.rule);
  return out;
}

bool Broke(Referee &referee, std::string_view rule, bool hint = false) {
  const auto rules = Rules(referee, hint);
  return std::ranges::find(rules, rule) != rules.end();
}

// A guest's referee, welcomed as player 2 by host 1, with a roster.
// `silence`: a host that stops sending digests is told too.
Referee Guest(bool silence = false, std::uint64_t now = kSecond, std::uint64_t onePostUs = 0) {
  Referee::Options options;
  options.limits.onePostUs = onePostUs;
  if (!silence)
    options.limits.digestSilenceUs = 1'000'000 * kSecond;
  Referee referee(false, options);
  referee.Received(0, proto::Welcome{.you = 2, .host = 1}, now);
  referee.Received(1, proto::Roster{{{1, "host", {}}, {2, "us", {}}, {3, "other", {}}}}, now);
  return referee;
}

// A host's referee with guests 2 and 3.
Referee Host(std::uint64_t now = kSecond) {
  Referee referee(true);
  referee.Sent(2, proto::Welcome{.you = 2, .host = 1}, now);
  referee.Sent(3, proto::Welcome{.you = 3, .host = 1}, now);
  referee.Sent(0, proto::Roster{{{1, "us", {}}, {2, "a", {}}, {3, "b", {}}}}, now);
  return referee;
}
} // namespace

TEST_CASE("referee: an owner's word on an NPC goes only to the games that show it") {
  auto referee = Guest();
  referee.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  referee.Received(1, proto::PlayerHit{.player = 2, .npc = 7, .physical = 1.f}, kSecond);
  CHECK(Rules(referee).empty());
  // It leaves our view (a link broke, its region's edge): what was in
  // flight may still land...
  referee.Received(1, proto::NpcGone{.npc = 7, .reason = proto::kGoneAway}, 2 * kSecond);
  referee.Received(1, proto::NpcShotAt{.player = 2, .npc = 7, .timeUs = 1}, 2 * kSecond + 500'000);
  CHECK(Rules(referee).empty());
  // ...then nothing its owner says to one V about it is for us.
  const auto later = 4 * kSecond;
  referee.Received(1, proto::PlayerHit{.player = 2, .npc = 7, .physical = 2.f}, later);
  referee.Received(1, proto::NpcCue{.npc = 7, .player = 2, .cue = proto::NpcCueKind::CombatStart},
                   later);
  referee.Received(1, proto::NpcShotAt{.player = 2, .npc = 7, .timeUs = 2}, later);
  referee.Received(1, proto::PlayerHack{.player = 2, .npc = 7, .action = 1}, later);
  referee.Received(1, proto::NpcAnims{.npcs = {{.npc = 7}}}, later);
  CHECK(Rules(referee) == std::vector<std::string>(5, "authority.not-shared"));
  // Back in our view (the link formed again): its word is ours again.
  referee.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, 5 * kSecond);
  referee.Received(1, proto::PlayerHit{.player = 2, .npc = 7, .physical = 3.f}, 5 * kSecond);
  // A corpse's word is not checked (wounds, holds follow a death).
  referee.Received(1, proto::NpcGone{.npc = 7, .reason = proto::kGoneDead}, 6 * kSecond);
  referee.Received(1, proto::NpcAnims{.npcs = {{.npc = 7}}}, 8 * kSecond);
  CHECK(Rules(referee).empty());
  // The host letting go of one of ours (nobody could take it over, or our
  // set named one its record no longer holds) is not another's word on it.
  const auto ours = regions::MakeNpcId(2, 1);
  referee.Sent(1, proto::NpcSpawn{.npc = ours, .record = 2}, 9 * kSecond);
  referee.Received(1, proto::NpcGone{.npc = ours, .reason = proto::kGoneAway}, 9 * kSecond);
  CHECK(Rules(referee).empty());
}

TEST_CASE("referee: a region of a V's shape has one target, never none") {
  auto referee = Host();
  referee.Received(2, proto::Appearance{.revision = 1, .shape = {{1, 2}, {3, 2}}}, kSecond);
  CHECK(Rules(referee).empty());
  referee.Received(2, proto::Appearance{.revision = 2, .shape = {{1, 2}, {1, 3}}}, kSecond);
  referee.Received(2, proto::Appearance{.revision = 3, .shape = {{1, 0}}}, kSecond);
  CHECK(Rules(referee) == std::vector<std::string>(2, "value.range"));
}

TEST_CASE("referee: drawn arms are of an arm cyberware the V wears") {
  auto referee = Host();
  referee.Received(2, proto::Appearance{.revision = 1, .drawnArms = 1, .drawn = {{1, 2}}}, kSecond);
  referee.Received(2, proto::Appearance{.revision = 2, .drawnArms = 4}, kSecond); // not read
  CHECK(Rules(referee).empty());
  referee.Received(2, proto::Appearance{.revision = 3, .drawn = {{1, 2}}}, kSecond);
  referee.Received(2, proto::Appearance{.revision = 4, .drawnArms = 5}, kSecond);
  CHECK(Rules(referee) == std::vector<std::string>(2, "value.range"));
  // A style's colours: of arms it has, two of them.
  auto colours = Host();
  colours.Received(
      2, proto::Appearance{.revision = 1, .drawnArms = 2, .armColours = proto::kArmColoursOn | 7},
      kSecond);
  CHECK(Rules(colours).empty());
  colours.Received(2, proto::Appearance{.revision = 2, .armColours = proto::kArmColoursOn},
                   kSecond);
  colours.Received(2, proto::Appearance{.revision = 3, .drawnArms = 2, .armColours = 7}, kSecond);
  CHECK(Rules(colours) == std::vector<std::string>(2, "value.range"));
}

TEST_CASE("referee: an NPC's variant is one of a look") {
  auto referee = Host();
  const auto npc = regions::MakeNpcId(2, 1);
  referee.Received(2, proto::NpcSpawn{.npc = npc, .record = 1, .appearance = 5, .variant = 6},
                   kSecond);
  CHECK_FALSE(Broke(referee, "value.range"));
  referee.Received(2, proto::NpcSpawn{.npc = npc + 1, .record = 1, .variant = 6}, kSecond);
  CHECK(Broke(referee, "value.range"));
}

TEST_CASE("referee: every owner sends its NPCs' motion, numbered and within its rate") {
  auto host = Host();
  // A guest's NPCs go compact too (protocol 21), several messages a tick.
  const auto ours = regions::MakeNpcId(2, 1);
  for (std::uint32_t seq = 1; seq <= 4; ++seq)
    host.Received(2, proto::NpcMotion{.seq = seq, .npcs = {{.npc = ours}}}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::NpcMotion{.seq = 4, .npcs = {{.npc = ours}}}, kSecond);
  CHECK(Broke(host, "oneshot.seq-repeated"));
  auto flood = Host();
  for (std::uint32_t seq = 1; seq <= 1000; ++seq)
    flood.Received(2, proto::NpcMotion{.seq = seq}, kSecond + seq * 1000);
  CHECK(Broke(flood, "rate.over-budget"));
}

TEST_CASE("referee: a quest interaction is a guest's question and the host's answer to it") {
  auto host = Host();
  host.Received(2, proto::QuestInteract{.target = 9, .seq = 1, .player = 2}, kSecond);
  CHECK(Rules(host).empty());
  // A guest never answers, and asks in its own name only.
  host.Received(2, proto::QuestInteract{.target = 9, .verdict = proto::kInteractPerformed},
                kSecond);
  host.Received(3, proto::QuestInteract{.target = 9, .seq = 2, .player = 2}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only", "authority.not-yours"});
  auto guest = Guest();
  guest.Received(
      1, proto::QuestInteract{.target = 9, .player = 2, .verdict = proto::kInteractHostOnly},
      kSecond);
  CHECK(Rules(guest).empty());
  // The host never asks us, and never tells us another's answer.
  guest.Received(1, proto::QuestInteract{.target = 9, .player = 2}, kSecond);
  guest.Received(
      1, proto::QuestInteract{.target = 9, .player = 3, .verdict = proto::kInteractLocal}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.guest-only", "authority.misdelivered"});
}

TEST_CASE("referee: a guest may not say what is the host's") {
  auto referee = Host();
  referee.Received(2, proto::NpcSpawn{.npc = 7}, kSecond);
  referee.Received(2, proto::World{}, kSecond);
  referee.Received(2, proto::QuestReward{.reward = 1}, kSecond);
  referee.Received(2, proto::NpcHold{.npc = 7, .player = 2}, kSecond);
  CHECK(Rules(referee) == std::vector<std::string>{"authority.not-owner", "authority.host-only",
                                                   "authority.host-only", "authority.not-owner"});
  // Since regions a guest runs NPCs of its own, in its range of ids.
  const auto ours = regions::MakeNpcId(2, 1);
  referee.Received(2, proto::NpcSpawn{.npc = ours, .record = 3}, kSecond);
  referee.Received(2, proto::NpcHealth{.npc = ours, .health = 0.5f}, kSecond);
  referee.Received(2, proto::NpcStrike{.npc = ours, .damage = 1.f}, kSecond);
  CHECK(Rules(referee).empty());
  referee.Received(3, proto::NpcHealth{.npc = ours, .health = 0.4f}, kSecond);
  referee.Received(3, proto::NpcSpawn{.npc = regions::MakeNpcId(2, 2)}, kSecond);
  CHECK(Rules(referee) == std::vector<std::string>(2, "authority.not-owner"));
  // ...until the host gives it to another.
  referee.Sent(0, proto::NpcOwner{.npc = ours, .owner = 3}, kSecond);
  referee.Received(3, proto::NpcHealth{.npc = ours, .health = 0.4f}, kSecond);
  // (Its old owner's word may cross a move it never gave, as long as its
  // resends take: Referee::CrossingUs, 5 s.)
  referee.Received(2, proto::NpcHealth{.npc = ours, .health = 0.3f}, kSecond + 500'000);
  CHECK(Rules(referee).empty());
  referee.Received(2, proto::NpcHealth{.npc = ours, .health = 0.3f}, 7 * kSecond);
  CHECK(Rules(referee) == std::vector<std::string>{"authority.not-owner"});
  // ...nor speak for another player.
  referee.Received(2, proto::PlayerState{.player = 3, .seq = 1}, kSecond);
  referee.Received(2, proto::Vitals{.player = 1, .life = proto::Life::Down}, kSecond);
  CHECK(Rules(referee) == std::vector<std::string>(2, "authority.not-yours"));
  // Its own name, or none, is fine.
  referee.Received(2, proto::PlayerState{.player = 2, .seq = 2}, kSecond);
  referee.Received(2, proto::Held{}, kSecond);
  CHECK(Rules(referee).empty());
}

TEST_CASE("referee: a shared vehicle's word is its owner's, wherever it was handed") {
  // Host side: a guest speaks for the vehicles its game runs only.
  auto host = Host();
  const auto theirs = proto::MakeTrafficId(2, 1);
  host.Received(2, proto::TrafficSpawn{.id = theirs, .record = 5}, kSecond);
  host.Received(2, proto::TrafficStatus{.id = theirs, .health = 0.5f}, kSecond);
  host.Received(2, proto::Chase{.vehicle = theirs, .target = 3}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(3, proto::TrafficStatus{.id = theirs, .health = 0.f}, kSecond);
  host.Received(3, proto::TrafficGone{.id = theirs}, kSecond);
  host.Received(3, proto::TrafficSpawn{.id = proto::MakeTrafficId(2, 2)}, kSecond);
  host.Received(3, proto::TrafficHandoverState{.id = theirs, .to = 1}, kSecond);
  host.Received(3, proto::VehicleDamage{.vehicle = proto::StreetCar(theirs)}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>(5, "authority.not-owner"));
  // Who runs it, and the ask to give it away, are the host's to say.
  host.Received(2, proto::TrafficOwnership{.id = theirs, .owner = 2}, kSecond);
  host.Received(2, proto::TrafficHandover{.id = theirs, .to = 3}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>(2, "authority.host-only"));
  // Handed to player 3: its word from now on, 2's no longer.
  host.Received(2, proto::TrafficHandoverState{.id = theirs, .to = 3}, kSecond);
  host.Sent(0, proto::TrafficOwnership{.id = theirs, .owner = 3}, kSecond);
  host.Received(3, proto::TrafficStatus{.id = theirs, .health = 0.4f}, kSecond);
  host.Received(2, proto::TrafficStatus{.id = theirs, .health = 0.3f}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});

  // Guest side: requests and hand-overs reach us only for what we run.
  auto guest = Guest();
  const auto ours = proto::MakeTrafficId(2, 1), hosts = proto::MakeTrafficId(1, 1);
  guest.Sent(1, proto::TrafficSpawn{.id = ours}, kSecond);
  guest.Received(1, proto::TrafficHit{.id = ours, .damage = 1.f}, kSecond);
  guest.Received(1, proto::TrafficClaim{.id = ours}, kSecond);
  guest.Received(1, proto::TrafficHandover{.id = ours, .to = 1}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::TrafficHit{.id = hosts, .damage = 1.f}, kSecond);
  guest.Received(1, proto::TrafficHandover{.id = hosts, .to = 3}, kSecond);
  guest.Received(1, proto::TrafficStatus{.id = ours, .health = 0.f}, kSecond);
  guest.Received(1, proto::TrafficHandoverState{.id = hosts, .to = 3}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner", "authority.not-owner",
                                                 "authority.not-owner", "authority.misdelivered"});
  // The host's vehicle handed to us: ours from its state on.
  guest.Received(1, proto::TrafficHandoverState{.id = hosts, .from = 1, .to = 2}, kSecond);
  guest.Received(1, proto::TrafficHit{.id = hosts, .damage = 1.f}, kSecond);
  guest.Received(1, proto::TrafficStatus{.id = hosts, .health = 0.f}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: a hand-over asked of us crosses our gift, or the host's taking, of the car") {
  // sim-fuzz --players 4 (2026-12-14): the host passes on a request for a
  // vehicle we just gave away, or that it took from us, until it hears.
  auto guest = Guest();
  const auto given = proto::MakeTrafficId(2, 1), taken = proto::MakeTrafficId(2, 2);
  guest.Sent(1, proto::TrafficSpawn{.id = given}, kSecond);
  guest.Sent(1, proto::TrafficSpawn{.id = taken}, kSecond);
  guest.Sent(1, proto::TrafficHandoverState{.id = given, .from = 2, .to = 3}, kSecond);
  guest.Received(1, proto::TrafficHandover{.id = given, .to = 1}, 2 * kSecond);
  guest.Received(1, proto::TrafficOwnership{.id = taken, .owner = 1}, 2 * kSecond);
  guest.Received(1, proto::TrafficHandover{.id = taken, .to = 3}, 3 * kSecond);
  CHECK(Rules(guest).empty());
  // Long after the host took it: the host's own now.
  guest.Received(1, proto::TrafficHandover{.id = taken, .to = 3}, 9 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});
  // seed 7024: the host's car, handed to us; our game let it go as the host
  // asked us to hand it on (they cross), its record gone with our word.
  const auto hosts = proto::MakeTrafficId(1, 1);
  guest.Received(1, proto::TrafficSpawn{.id = hosts}, 10 * kSecond);
  guest.Received(1, proto::TrafficHandoverState{.id = hosts, .from = 1, .to = 2}, 10 * kSecond);
  guest.Sent(1, proto::TrafficHandoverDone{.id = hosts, .accepted = true}, 10 * kSecond);
  guest.Sent(1, proto::TrafficGone{.id = hosts}, 12 * kSecond);
  guest.Received(1, proto::TrafficHandover{.id = hosts, .to = 4}, 12 * kSecond + 100'000);
  CHECK(Rules(guest).empty());
  // Long after, a hand-over asked of us for it is not ours to give.
  guest.Received(1, proto::TrafficHandover{.id = hosts, .to = 4}, 20 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: a request for an NPC crosses our refusal of it") {
  // sim-fuzz --players 4, seed 7010: our game, slow to take the host's NPC,
  // refused it; a request the host had passed on before it heard came after.
  auto guest = Guest();
  const proto::NpcId npc = regions::MakeNpcId(1, 4);
  guest.Received(1, proto::NpcSpawn{.npc = npc, .record = 1}, kSecond);
  guest.Received(1, proto::NpcHandoverState{.npc = npc, .from = 1, .to = 2}, kSecond);
  guest.Sent(1, proto::NpcHandoverDone{.npc = npc, .accepted = false}, 2 * kSecond);
  guest.Received(1, proto::NpcStrike{.npc = npc, .damage = 1.f}, 2 * kSecond + 100'000);
  CHECK(Rules(guest).empty());
  // Long after, the host's NPC is the host's.
  guest.Received(1, proto::NpcStrike{.npc = npc, .damage = 1.f}, 9 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: an NPC that changed hands twice in a moment: each old owner's word crosses") {
  // sim-fuzz --players 4, seed 7021: the worlds of players 2 and 3 rebuilt one
  // after the other, player 2's NPC inherited by 3, then by 4; player 2's
  // word on a quickhack of it, sent before it heard of either, came after.
  auto host = Host();
  const proto::NpcId npc = regions::MakeNpcId(2, 11);
  const auto inherits = [&](proto::PlayerId from, proto::PlayerId to, std::uint64_t atUs) {
    host.Sent(0, proto::NpcOwner{.npc = npc, .owner = to}, atUs);
    host.Sent(to,
              proto::NpcHandoverState{
                  .npc = npc, .from = from, .to = to, .flags = proto::kHandoverInherited},
              atUs);
  };
  host.Received(2, proto::NpcSpawn{.npc = npc, .record = 1}, kSecond);
  inherits(2, 3, 2 * kSecond);
  inherits(3, 4, 2 * kSecond + 140'000);
  host.Received(2, proto::NpcHackState{.npc = npc}, 2 * kSecond + 145'000);
  host.Received(3, proto::NpcGone{.npc = npc, .reason = proto::kGoneAway}, 2 * kSecond + 146'000);
  CHECK(Rules(host).empty());
  SUBCASE("long after, it is player 4's alone") {
    host.Received(2, proto::NpcHackState{.npc = npc}, 60 * kSecond);
    CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});
  }
  SUBCASE("a game that never ran it, in that very moment") {
    host.Received(5, proto::NpcHackState{.npc = npc}, 2 * kSecond + 147'000);
    CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});
  }
}

TEST_CASE("referee: whom a gang's anger drew in is one it is hostile to") {
  auto host = Host();
  const proto::NpcId npc = regions::MakeNpcId(3, 1);
  host.Received(3, proto::NpcSpawn{.npc = npc, .record = 1}, kSecond);
  host.Sent(3, proto::NpcHandover{.npc = npc, .to = 1}, kSecond);
  host.Received(
      3, proto::NpcHandoverState{.npc = npc, .from = 3, .to = 1, .hostileTo = 3, .drawnIn = 1},
      2 * kSecond);
  CHECK(Rules(host).empty());
  host.Received(
      3, proto::NpcHandoverState{.npc = npc, .from = 3, .to = 1, .hostileTo = 2, .drawnIn = 1},
      3 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: a give answered twice moves nothing the second time") {
  // sim-fuzz --players 4, seed 507225: the host asked player 3 for its NPC
  // again (the first answer slow on a lossy link), took it on the first
  // answer, its world was rebuilt and player 2 inherited the NPC; then the
  // second answer came. The endpoint drops it (OnGiven): player 2 runs it.
  auto host = Host();
  const proto::NpcId npc = regions::MakeNpcId(3, 1);
  host.Received(3, proto::NpcSpawn{.npc = npc, .record = 1}, kSecond);
  host.Sent(3, proto::NpcHandover{.npc = npc, .to = 1}, kSecond);
  host.Sent(3, proto::NpcHandover{.npc = npc, .to = 1}, 2 * kSecond);
  host.Received(3, proto::NpcHandoverState{.npc = npc, .from = 3, .to = 1}, 3 * kSecond);
  host.Sent(0, proto::NpcOwner{.npc = npc, .owner = 1}, 3 * kSecond);
  host.Sent(
      2,
      proto::NpcHandoverState{.npc = npc, .from = 1, .to = 2, .flags = proto::kHandoverInherited},
      3 * kSecond);
  host.Received(3, proto::NpcHandoverState{.npc = npc, .from = 3, .to = 1}, 4 * kSecond);
  CHECK(Rules(host).empty());
  // Long after: player 2's word on it is its own.
  host.Received(2, proto::NpcVoice{.npc = npc, .context = 1}, 9 * kSecond);
  host.Received(2, proto::NpcGone{.npc = npc}, 9 * kSecond);
  CHECK(Rules(host).empty());
}

TEST_CASE("referee: a refused car goes back to its giver; a request crossing the refusal is not "
          "ours to refuse") {
  // The endpoint gives a refused vehicle back to its giver (traffic.md,
  // RefuseTraffic), not to the host; what the host passed on for it before
  // our refusal reached it crosses that refusal, as for an NPC.
  auto guest = Guest();
  const auto theirs = proto::MakeTrafficId(3, 1);
  guest.Received(1, proto::TrafficHandoverState{.id = theirs, .from = 3, .to = 2}, kSecond);
  guest.Sent(1, proto::TrafficHandoverDone{.id = theirs, .accepted = false}, 2 * kSecond);
  guest.Received(1, proto::TrafficHit{.id = theirs, .damage = 1.f}, 2 * kSecond + 100'000);
  guest.Received(1, proto::TrafficHandover{.id = theirs, .to = 1}, 2 * kSecond + 100'000);
  CHECK(Rules(guest).empty());
  // Long after: its giver's, by our record too.
  guest.Received(1, proto::TrafficHit{.id = theirs, .damage = 1.f}, 9 * kSecond);
  auto findings = guest.Take();
  std::erase_if(findings, [](const sim::Finding &finding) { return finding.hint; });
  REQUIRE(findings.size() == 1);
  CHECK(findings[0].rule == "authority.not-owner");
  CHECK(findings[0].text.find("which player 3 runs") != std::string::npos);
}

TEST_CASE("referee: a car that changed hands twice in a moment: each old owner's word crosses") {
  // sim-fuzz --players 4, seed 7024: speedrunners' worlds rebuilt one after
  // another; each old owner's "gone" came after the next move.
  auto host = Host();
  const auto car = proto::MakeTrafficId(3, 4);
  host.Received(3, proto::TrafficSpawn{.id = car, .record = 5}, kSecond);
  host.Sent(0, proto::TrafficOwnership{.id = car, .owner = 1}, 2 * kSecond);
  host.Sent(0, proto::TrafficOwnership{.id = car, .owner = 2}, 2 * kSecond + 100'000);
  host.Received(3, proto::TrafficGone{.id = car}, 2 * kSecond + 300'000);
  CHECK(Rules(host).empty());
  // Long after, a word from a game that ran it once is not its to say.
  host.Received(3, proto::TrafficStatus{.id = car, .health = 0.5f}, 9 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: a car's give said again after the car went elsewhere moves nothing") {
  // sim-fuzz --mix, seed 30459: player 3's car asked for player 2 four times
  // over a cut of player 3's link; player 2's world was rebuilt meanwhile, and
  // the first answer went to player 4, whose word on the car follows.
  auto host = Host();
  const auto car = proto::MakeTrafficId(3, 1);
  host.Sent(4, proto::Welcome{.you = 4, .host = 1}, kSecond);
  host.Sent(0, proto::Roster{{{1, "us", {}}, {2, "a", {}}, {3, "b", {}}, {4, "c", {}}}}, kSecond);
  const auto give = proto::TrafficHandoverState{.id = car, .from = 3, .to = 2};
  host.Received(3, proto::TrafficSpawn{.id = car, .record = 5}, kSecond);
  host.Sent(3, proto::TrafficHandover{.id = car, .to = 2}, 2 * kSecond);
  host.Received(3, give, 6 * kSecond);
  host.Sent(3, proto::TrafficOwnership{.id = car, .owner = 4}, 6 * kSecond);
  host.Received(3, give, 6 * kSecond + 20'000);
  host.Received(4, proto::TrafficStatus{.id = car, .health = 0.5f}, 6 * kSecond + 60'000);
  CHECK(Rules(host).empty());
  // Player 2 never had it: its word on it is not its own.
  host.Received(2, proto::TrafficStatus{.id = car, .health = 0.4f}, 16 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: an old owner's reliable word on a car crosses an inheritance as late as its "
          "resends") {
  // sim-fuzz --players 4, seed 1105119: player 4's world rebuilt (a fast
  // travel), it said its car went; the host, hearing its Epoch first, gave
  // the car to player 3 (MoveTraffic, inherited). The "gone", lost and sent
  // again on a chaos link, came 3.04 s after the move: the host drops it.
  // (Here player 3 is the old owner, player 2 its heir.)
  auto host = Host();
  const auto car = proto::MakeTrafficId(3, 1);
  host.Received(3, proto::TrafficSpawn{.id = car, .record = 5}, kSecond);
  host.Sent(3, proto::TrafficOwnership{.id = car, .owner = 2}, 2 * kSecond);
  host.Sent(2,
            proto::TrafficHandoverState{
                .id = car, .from = 3, .to = 2, .handover = proto::kHandoverInherited},
            2 * kSecond);
  host.Received(3, proto::TrafficGone{.id = car}, 5 * kSecond + 40'000);
  // Its heir's word on it is its own: the dropped "gone" took nothing away.
  host.Received(2, proto::TrafficHandoverDone{.id = car, .accepted = true}, 5 * kSecond + 100'000);
  host.Received(2, proto::TrafficStatus{.id = car, .health = 0.5f}, 5 * kSecond + 100'000);
  CHECK(Rules(host).empty());
  // Past any resend, the old owner's word is not its to say; flagged, it
  // takes nothing from the heir either.
  host.Received(3, proto::TrafficGone{.id = car}, 9 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});
  host.Received(2, proto::TrafficStatus{.id = car, .health = 0.4f}, 9 * kSecond);
  CHECK(Rules(host).empty());
}

TEST_CASE("referee: a car of our old session is not ours until our new game has it") {
  // sim-fuzz --players 4, seed 6019: back under our id, told that a car of our
  // old game's range chases nobody (its target left) before the list of cars.
  const auto car = proto::MakeTrafficId(2, 2);
  auto guest = Guest();
  guest.Received(1, proto::Chase{.vehicle = car}, kSecond);
  CHECK(Rules(guest).empty());
  // Announced by our game, it is.
  guest.Sent(1, proto::TrafficSpawn{.id = car}, 2 * kSecond);
  guest.Received(1, proto::Chase{.vehicle = car}, 3 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: a frozen driver's car says its last state again, whole") {
  auto guest = Guest();
  proto::VehicleState car{.player = 1, .seq = 7, .timeUs = kSecond, .velocity = {20.f, 0.f, 0.f}};
  guest.Received(1, car, kSecond);
  guest.Received(1, car, kSecond + 300'000);
  guest.Received(1, car, kSecond + 350'000);
  CHECK(Rules(guest).empty());
  // At once, or of a car that stands: sent twice.
  auto twice = Guest();
  twice.Received(1, car, kSecond);
  twice.Received(1, car, kSecond + 5'000);
  CHECK(Rules(twice) == std::vector<std::string>{"oneshot.seq-repeated"});
  auto stood = Guest();
  auto still = car;
  still.velocity = {};
  stood.Received(1, still, kSecond);
  stood.Received(1, still, kSecond + 300'000);
  CHECK(Rules(stood) == std::vector<std::string>{"oneshot.seq-repeated"});
  // Up to 2 s after the freeze began, and a link's delay: one said on and on
  // (a save's load, 13 s of it) is a repeat like any other.
  guest.Received(1, car, kSecond + 2'400'000);
  CHECK(Rules(guest).empty());
  auto load = Guest();
  load.Received(1, car, kSecond);
  load.Received(1, car, kSecond + 2'600'000);
  CHECK(Rules(load) == std::vector<std::string>{"oneshot.seq-repeated"});
  // The same number on another state is a repeat like any other.
  car.position.x = 3.f;
  guest.Received(1, car, kSecond + 2'450'000);
  CHECK(Rules(guest) == std::vector<std::string>{"oneshot.seq-repeated"});
}

TEST_CASE("referee: a game back under its old id numbers its streams from 1") {
  // sim-fuzz --players 3, seed 603047: its last run had sent one Cue.
  auto guest = Guest();
  guest.Received(1, proto::Cue{.player = 3, .seq = 1, .kind = proto::CueKind::Trace}, kSecond);
  guest.Received(1, proto::Roster{{{1, "host", {}}, {2, "us", {}}}}, 2 * kSecond);
  guest.Received(1, proto::Roster{{{1, "host", {}}, {2, "us", {}}, {3, "other", {}}}}, 3 * kSecond);
  guest.Received(1, proto::Cue{.player = 3, .seq = 1, .kind = proto::CueKind::Trace}, 4 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::Cue{.player = 3, .seq = 1, .kind = proto::CueKind::Trace}, 5 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"oneshot.seq-repeated"});
}

TEST_CASE("referee: a game back under its old id before its link timed out counts from 1") {
  // sim-fuzz --players 4, seed 7021: the host's takeover kept it in the
  // roster; its new game's join epoch is the only word of it.
  auto guest = Guest();
  guest.Received(1, proto::Epoch{.player = 3, .epoch = 1, .reason = proto::kEpochJoin}, kSecond);
  guest.Received(1, proto::Cue{.player = 3, .seq = 1, .kind = proto::CueKind::Trace}, 2 * kSecond);
  guest.Received(1, proto::Epoch{.player = 3, .epoch = 2, .reason = proto::kEpochFastTravel},
                 3 * kSecond);
  guest.Received(1, proto::Epoch{.player = 3, .epoch = 1, .reason = proto::kEpochJoin},
                 4 * kSecond);
  guest.Received(1, proto::Cue{.player = 3, .seq = 1, .kind = proto::CueKind::Trace}, 5 * kSecond);
  CHECK(Rules(guest).empty());
  // A repeat of its new game's own is one.
  guest.Received(1, proto::Cue{.player = 3, .seq = 1, .kind = proto::CueKind::Trace}, 6 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"oneshot.seq-repeated"});
}

TEST_CASE("referee: a game back under its old id counts from 1 for one that never heard it join") {
  // sim-fuzz --players 4, seed 5011 (--players 3, seed 4012): we joined
  // after its join epochs; it vanished and took its place back.
  auto guest = Guest();
  guest.Received(1, proto::Cue{.player = 3, .seq = 1, .kind = proto::CueKind::Trace}, kSecond);
  guest.Received(1, proto::Epoch{.player = 3, .epoch = 1, .reason = proto::kEpochJoin},
                 2 * kSecond);
  guest.Received(1, proto::Cue{.player = 3, .seq = 1, .kind = proto::CueKind::Trace}, 3 * kSecond);
  CHECK(Rules(guest).empty());
}

TEST_CASE("referee: a network is breached once while the record says so") {
  auto guest = Guest();
  const proto::Breach first{.player = 3, .entity = 0xacce, .cls = 7, .flags = proto::kBreachApply};
  auto second = first;
  second.player = 1;
  guest.Received(1, first, kSecond);
  guest.Received(1, second, 2 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"oneshot.breach-twice"});
  // The host's save loaded inside the session (sim-fuzz seeds 602055,
  // 603031, 605033): its new world's word on the access point, unbreached,
  // or its record sent anew, and a breach is granted again.
  guest.Received(1, proto::DeviceState{.entity = 0xacce, .cls = 7, .how = proto::kDeviceQuiet},
                 3 * kSecond);
  guest.Received(1, first, 4 * kSecond);
  guest.Received(1, proto::DeviceSet{1}, 5 * kSecond);
  guest.Received(1, second, 6 * kSecond);
  CHECK(Rules(guest).empty());
}

TEST_CASE("referee: our death of an NPC crossing the host's move of it to an heir") {
  // sim-fuzz --players 4, seed 405007: our world rebuilt (Epoch) and our NPC
  // died in the same frame; the host gave it to an heir on our Epoch,
  // dropped the death that came after and showed us the heir's NPC.
  auto guest = Guest();
  const proto::NpcId ours = regions::MakeNpcId(2, 4);
  guest.Sent(1, proto::NpcSpawn{.npc = ours, .record = 1}, kSecond);
  guest.Sent(1, proto::NpcGone{.npc = ours, .reason = proto::kGoneDead, .killer = 3}, 2 * kSecond);
  guest.Received(1, proto::NpcOwner{.npc = ours, .owner = 3}, 2 * kSecond + 100'000);
  guest.Received(1, proto::NpcSpawn{.npc = ours, .record = 1}, 2 * kSecond + 100'000);
  CHECK(Rules(guest).empty());
  // The host's own NPC, dead by its word, shown again: never.
  const proto::NpcId hosts = regions::MakeNpcId(1, 4);
  guest.Received(1, proto::NpcSpawn{.npc = hosts, .record = 1}, 3 * kSecond);
  guest.Received(1, proto::NpcGone{.npc = hosts, .reason = proto::kGoneDead}, 3 * kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = hosts, .record = 1}, 4 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.reused"});
}

TEST_CASE(
    "referee: an NPC we took, that died, and refused when given again, may come back an heir's") {
  // sim-fuzz --mix, seed 30002: the host's NPC, given to us twice over a cut
  // of our link; we took it, it died, our world was rebuilt, and the second
  // gift was refused. The host gave it to an heir before our death of it came.
  const auto npc = regions::MakeNpcId(1, 2);
  const auto given =
      proto::NpcHandoverState{.npc = npc, .from = 1, .to = 2, .flags = proto::kHandoverInherited};
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = npc, .record = 1}, kSecond);
  guest.Received(1, given, 2 * kSecond);
  guest.Sent(1, proto::NpcHandoverDone{.npc = npc, .accepted = true}, 2 * kSecond);
  guest.Sent(1, proto::NpcGone{.npc = npc, .reason = proto::kGoneDead}, 2 * kSecond);
  guest.Received(1, given, 2 * kSecond + 3'000);
  guest.Sent(1, proto::NpcHandoverDone{.npc = npc, .accepted = false}, 2 * kSecond + 3'000);
  guest.Received(1, proto::NpcOwner{.npc = npc, .owner = 3}, 2 * kSecond + 300'000);
  guest.Received(1, proto::NpcSpawn{.npc = npc, .record = 1}, 2 * kSecond + 300'000);
  CHECK(Rules(guest).empty());
}

TEST_CASE("referee: an NPC first heard of gone, then shown, is not another NPC") {
  // sim-fuzz --players 3, seed 803011: our game back under its old id (a
  // fresh referee); the host gave the NPCs of our old run to player 3, told
  // us they were away (we were not linked with 3), then showed them on the
  // link's resync.
  auto guest = Guest();
  const proto::NpcId oldRun = regions::MakeNpcId(2, 1);
  guest.Received(1, proto::Regions{.revision = 1, .pairs = {1, 1, 2, 2, 3, 3}}, kSecond);
  guest.Received(1, proto::NpcOwner{.npc = oldRun, .owner = 3}, kSecond);
  guest.Received(1, proto::NpcGone{.npc = oldRun, .reason = proto::kGoneAway}, kSecond);
  guest.Received(1, proto::Regions{.revision = 2, .pairs = {1, 1, 2, 2, 3, 3, 2, 3}},
                 kSecond + 100'000);
  guest.Received(1, proto::NpcSpawn{.npc = oldRun, .record = 7}, kSecond + 100'000);
  CHECK(Rules(guest).empty());
  // Announced once, the same id as another record: reused.
  guest.Received(1, proto::NpcGone{.npc = oldRun, .reason = proto::kGoneAway}, 2 * kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = oldRun, .record = 8}, 3 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.reused"});
}

TEST_CASE("referee: a request for an NPC that left the record goes to its announcer") {
  // sim-fuzz --players 4, seed 604010: the host inherited player 2's NPC,
  // let it go (its NpcSet to player 2 left it out), then passed player 2 a
  // quickhack another player had started on it (Endpoint::RouteToOwner: an
  // NPC the record does not hold is its announcer's); player 2's game
  // answered that the upload failed.
  auto guest = Guest();
  const proto::NpcId ours = regions::MakeNpcId(2, 2);
  guest.Sent(1, proto::NpcSpawn{.npc = ours, .record = 1}, kSecond);
  guest.Sent(1, proto::NpcGone{.npc = ours, .reason = proto::kGoneAway}, 2 * kSecond);
  guest.Received(1, proto::NpcOwner{.npc = ours, .owner = 1}, 2 * kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = ours, .record = 1}, 2 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NpcSet{}, 3 * kSecond);
  guest.Received(1, proto::NpcHack{.player = 3, .npc = ours, .action = 5}, 9 * kSecond);
  CHECK(Rules(guest).empty());
  // One the host still holds, and runs, is not ours to be asked about.
  const proto::NpcId hosts = regions::MakeNpcId(1, 3);
  guest.Received(1, proto::NpcSpawn{.npc = hosts, .record = 1}, 9 * kSecond);
  guest.Received(1, proto::NpcHack{.player = 3, .npc = hosts, .action = 5}, 9 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});

  // The host's side: the announcer's answer.
  auto host = Host();
  host.Received(2, proto::NpcSpawn{.npc = ours, .record = 1}, kSecond);
  host.Sent(2, proto::NpcOwner{.npc = ours, .owner = 1}, 2 * kSecond);
  host.Sent(3, proto::NpcGone{.npc = ours, .reason = proto::kGoneAway}, 3 * kSecond);
  host.Received(
      2,
      proto::NpcHackState{.npc = ours, .player = 3, .action = 5, .step = proto::HackStep::Failed},
      9 * kSecond);
  CHECK(Rules(host).empty());
}

TEST_CASE("referee: an inheritance some players see as a gone: the old owner's word crosses it") {
  // sim-fuzz --players 3, seed 300008: player 3's world rebuilt (a fast
  // travel), the host its heir (InheritTrafficOf). Player 2, who does not
  // see the host's cars, was told the car went; player 3 that the host runs
  // it. Player 3's own gone, sent before it heard, came after both.
  auto host = Host();
  const auto car = proto::MakeTrafficId(1, 2);
  host.Sent(0, proto::TrafficSpawn{.id = car, .record = 5}, kSecond);
  host.Sent(3, proto::TrafficHandoverState{.id = car, .from = 1, .to = 3}, kSecond);
  host.Received(3, proto::TrafficStatus{.id = car, .health = 0.5f}, 2 * kSecond);
  CHECK(Rules(host).empty());
  host.Sent(2, proto::TrafficGone{.id = car}, 3 * kSecond);
  host.Sent(3, proto::TrafficOwnership{.id = car, .owner = 1}, 3 * kSecond);
  host.Received(3, proto::TrafficGone{.id = car}, 3 * kSecond + 50'000);
  CHECK(Rules(host).empty());
  // Long after, player 3 speaks for it no more.
  host.Received(3, proto::TrafficStatus{.id = car, .health = 0.5f}, 9 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: the host frees for us what a player that left held of ours") {
  // sim-fuzz --players 3, seed 4103: player 3 carried an NPC our game runs
  // and left; the host freed it for every game, ours too.
  auto guest = Guest();
  const proto::NpcId ours = regions::MakeNpcId(2, 1);
  guest.Sent(1, proto::NpcSpawn{.npc = ours, .record = 1}, kSecond);
  guest.Sent(1, proto::NpcHold{.npc = ours, .player = 3, .how = proto::NpcHoldKind::Carried},
             kSecond);
  guest.Received(1, proto::NpcHold{.npc = ours}, 2 * kSecond);
  CHECK(Rules(guest).empty());
  // Anything else the host would say of our NPC's hold is ours to say.
  guest.Received(1, proto::NpcHold{.npc = ours, .player = 3, .how = proto::NpcHoldKind::Carried},
                 3 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: a revive crosses the host's word that a V back from a crash is up") {
  // sim-fuzz --players 4, seed 7019: player 2 went down, its game crashed
  // and came back under its id; player 4's revive, started before it heard
  // the host's word that 2 is up, came after the host welcomed 2 back.
  auto host = Host();
  host.Received(2, proto::Vitals{.player = 2, .life = proto::Life::Down}, kSecond);
  host.Sent(2, proto::Welcome{.you = 2, .host = 1}, 20 * kSecond);
  host.Sent(0, proto::Vitals{.player = 2, .revision = 2}, 20 * kSecond);
  host.Received(3, proto::Revive{.player = 3, .target = 2, .step = proto::ReviveStep::Start},
                20 * kSecond + 500'000);
  CHECK(Rules(host).empty());
  // Long after, a revive of a V that is up.
  host.Received(3, proto::Revive{.player = 3, .target = 2, .step = proto::ReviveStep::Start},
                30 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.revive-not-down"});
}

TEST_CASE("referee: a hand-over asked for our id's former game crosses our return") {
  // sim-fuzz --real-time --players 3, seed 4022: player 3's NPCs asked for
  // player 2, whose game crashed and came back before they were given: its
  // new game was told of none of them, and refuses them.
  const proto::NpcId npc = regions::MakeNpcId(3, 11);
  proto::NpcHandoverState give{.npc = npc, .from = 3, .to = 2};
  auto guest = Guest();
  SUBCASE("a moment after our welcome: refused, then gone") {
    guest.Received(1, give, kSecond + 45'000);
    guest.Sent(1, proto::NpcHandoverDone{.npc = npc, .accepted = false}, kSecond + 45'000);
    guest.Received(1, proto::NpcGone{.npc = npc, .reason = proto::kGoneAway}, kSecond + 330'000);
    CHECK(Rules(guest).empty());
  }
  SUBCASE("inherited: the host's own word, for our game as it is") {
    give.flags = proto::kHandoverInherited;
    guest.Received(1, give, kSecond + 45'000);
    CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc"});
  }
  SUBCASE("long after: an NPC we should have been told of") {
    guest.Received(1, give, 20 * kSecond);
    CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc"});
  }
}

TEST_CASE("referee: the host's ask for an NPC crosses our word that it went") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  guest.Received(1, proto::NpcHandoverState{.npc = 7, .from = 1, .to = 2}, 10 * kSecond);
  guest.Sent(1, proto::NpcHandoverDone{.npc = 7, .accepted = true}, 10 * kSecond);
  guest.Sent(1, proto::NpcGone{.npc = 7, .reason = proto::kGoneAway}, 10 * kSecond);
  // (Said again before our answer reached the host: we have it no more.)
  guest.Received(1, proto::NpcHandoverState{.npc = 7, .from = 1, .to = 2}, 10 * kSecond);
  guest.Sent(1, proto::NpcHandoverDone{.npc = 7, .accepted = false}, 10 * kSecond);
  guest.Received(1, proto::NpcHandover{.npc = 7, .to = 3}, 10 * kSecond + 200'000);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NpcHandover{.npc = 7, .to = 3}, 20 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: a word said while a link was cut may be later by the cut, on no other link") {
  // Player 2's V is up at 20 s; player 3, whose link is cut for 4 s, heard
  // nothing of it and starts a revive meanwhile (sim-fuzz seed 20077).
  const auto revive = [](proto::PlayerId by) {
    return proto::Revive{.player = by, .target = 2, .step = proto::ReviveStep::Start};
  };
  const auto play = [&](bool cut) {
    auto host = Host();
    host.Received(2, proto::Vitals{.player = 2, .life = proto::Life::Down}, kSecond);
    std::uint32_t seq = 0;
    for (auto at = 15 * kSecond; at < 20 * kSecond; at += 500'000)
      host.Received(3, proto::PlayerState{.seq = ++seq}, at);
    host.Received(2, proto::Vitals{.player = 2, .revision = 2}, 20 * kSecond);
    for (auto at = 20 * kSecond; !cut && at < 24 * kSecond; at += 500'000)
      host.Received(3, proto::PlayerState{.seq = ++seq}, at);
    for (const auto at : {24 * kSecond, 25 * kSecond})
      host.Received(3, proto::PlayerState{.seq = ++seq}, at);
    host.Received(3, revive(3), 25 * kSecond + 100'000);
    return Rules(host);
  };
  CHECK(play(true).empty());
  CHECK(play(false) == std::vector<std::string>{"authority.revive-not-down"});
  // Long after the cut its words are in time again.
  auto host = Host();
  host.Received(2, proto::Vitals{.player = 2, .life = proto::Life::Down}, kSecond);
  host.Received(2, proto::Vitals{.player = 2, .revision = 2}, 2 * kSecond);
  std::uint32_t seq = 0;
  for (auto at = 2 * kSecond; at <= 10 * kSecond; at += 500'000)
    if (at <= 4 * kSecond || at >= 6 * kSecond)
      host.Received(3, proto::PlayerState{.seq = ++seq}, at);
  host.Received(3, revive(3), 10 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.revive-not-down"});

  // A view we no longer look through: ours to see for as long as our word
  // on it may take, the cut on top (seed 10219).
  enum class Link { Whole, Ours, Theirs };
  const auto views = [](Link cut, std::uint64_t lastUs) {
    auto guest = Guest();
    guest.Sent(1, proto::Link{.player = 2, .revision = 1, .mode = proto::LinkMode::Everyone},
               kSecond);
    guest.Received(1, proto::Link{.player = 3, .revision = 1, .mode = proto::LinkMode::Everyone},
                   kSecond);
    guest.Sent(1,
               proto::Activity{.player = 2,
                               .kind = proto::ActivityKind::Remote,
                               .device = 3,
                               .entry = static_cast<std::uint32_t>(proto::RemoteSort::Optics)},
               10 * kSecond);
    std::uint32_t seq = 0;
    const auto view = [&](std::uint64_t at) {
      guest.Received(
          1,
          proto::OpticsView{
              .player = 3,
              .camera = {.play = 1, .seq = ++seq, .position = {1.f, 2.f, 3.f}, .fov = 70.f}},
          at);
    };
    for (auto at = 10 * kSecond; at <= 20 * kSecond; at += 500'000)
      view(at);
    guest.Sent(1, proto::Activity{.player = 2}, 20 * kSecond);
    for (auto at = 20 * kSecond + 500'000; cut != Link::Ours && at < 24 * kSecond; at += 500'000)
      view(at);
    if (cut == Link::Theirs) { // as the host says of it: silent for 3 s by the first word
      guest.Received(1, proto::PlayerSilent{.player = 3, .silent = 1}, 23 * kSecond + 500'000);
      guest.Received(1, proto::PlayerSilent{.player = 3, .silent = 0}, 23 * kSecond + 900'000);
    }
    for (auto at = 24 * kSecond; at <= lastUs; at += 500'000)
      view(at);
    const auto rules = Rules(guest);
    return std::set<std::string>(rules.begin(), rules.end());
  };
  CHECK(views(Link::Ours, 25 * kSecond + 500'000).empty());
  CHECK(views(Link::Theirs, 25 * kSecond + 500'000).empty());
  CHECK(views(Link::Whole, 25 * kSecond + 500'000) == std::set<std::string>{"optics.unwatched"});
  CHECK(views(Link::Ours, 28 * kSecond) == std::set<std::string>{"optics.unwatched"});

  // The roster that names a new player lost with the link: owed once it is
  // back, not while it is cut (seed 50119).
  const auto stranger = [](bool cut) {
    auto guest = Guest();
    std::uint32_t seq = 0;
    for (auto at = 10 * kSecond; at <= 12 * kSecond; at += 250'000)
      guest.Received(1, proto::PlayerState{.player = 1, .seq = ++seq}, at);
    guest.Received(1, proto::HitTaken{.player = 3, .by = proto::HitBy::Player, .attacker = 4},
                   12 * kSecond);
    for (auto at = 12 * kSecond; !cut && at <= 15 * kSecond; at += 250'000)
      guest.Received(1, proto::PlayerState{.player = 1, .seq = ++seq}, at);
    guest.Tick(15 * kSecond);
    return Rules(guest);
  };
  CHECK(stranger(true).empty());
  CHECK(stranger(false) == std::vector<std::string>{"ids.unknown-player"});
}

// Pings said twice a second and heard at once when the link is back (seed
// 5023), beside a guest that does ask as often as that.
TEST_CASE("referee: pings held up by a cut are no flood, as many without one are") {
  const auto play = [](bool cut) {
    auto host = Host();
    std::uint32_t seq = 0;
    for (auto now = 10 * kSecond; now <= 15 * kSecond; now += 250'000)
      if (!cut || now <= 11 * kSecond || now == 15 * kSecond)
        host.Received(2, proto::PlayerState{.player = 2, .seq = ++seq}, now);
    for (int i = 0; i < 25; ++i)
      host.Received(2, proto::Ping{.sentUs = 11 * kSecond + 160'000ull * i}, 15 * kSecond);
    return Rules(host);
  };
  CHECK(play(true).empty());
  CHECK(play(false) == std::vector<std::string>{"rate.over-budget"});
}

// The other rules a cut had made red (sim-fuzz seeds 20077, 20413, 50377): the
// same word, 5.5 s late, on a link that was cut for 4 s and on one that was not.
TEST_CASE("referee: what a cut held up comes within a reliable word's lag of its end") {
  // sim-fuzz --mix, seed 110685: we stopped looking through player 3's eyes
  // while our link was cut; its views came until 3.1 s after the cut.
  const auto play = [](bool cut, std::uint64_t untilUs) {
    auto guest = Guest();
    guest.Sent(1, proto::Link{.player = 2, .revision = 1, .mode = proto::LinkMode::Everyone},
               kSecond);
    guest.Received(1, proto::Link{.player = 3, .revision = 1, .mode = proto::LinkMode::Everyone},
                   kSecond);
    guest.Sent(1,
               proto::Activity{.player = 2,
                               .kind = proto::ActivityKind::Remote,
                               .device = 3,
                               .entry = static_cast<std::uint32_t>(proto::RemoteSort::Optics)},
               5 * kSecond);
    if (cut)
      guest.NoteCut(true, 10 * kSecond);
    guest.Sent(1, proto::Activity{.player = 2}, 11 * kSecond);
    if (cut)
      guest.NoteCut(false, 14 * kSecond);
    std::uint32_t seq = 0;
    for (auto at = 14 * kSecond; at <= untilUs; at += 250'000)
      guest.Received(
          1,
          proto::OpticsView{
              .player = 3,
              .camera = {.play = 1, .seq = ++seq, .position = {1.f, 2.f, 3.f}, .fov = 70.f}},
          at);
    const auto rules = Rules(guest);
    return std::set<std::string>(rules.begin(), rules.end());
  };
  CHECK(play(true, 18 * kSecond).empty());
  CHECK(play(false, 18 * kSecond) == std::set<std::string>{"optics.unwatched"});
  CHECK(play(true, 22 * kSecond) == std::set<std::string>{"optics.unwatched"});
}

TEST_CASE("referee: a guest's word that it saw our epoch may be late by the cut, no more") {
  // sim-fuzz --mix, seed 75973: said in the frame of its Welcome, 1 ms before
  // its link was cut, heard 7.7 s after our epoch.
  const auto play = [](bool cut, std::uint64_t untilUs) {
    auto host = Host();
    host.Sent(
        0, proto::Epoch{.player = 1, .epoch = 2, .seenHost = 2, .reason = proto::kEpochFastTravel},
        kSecond);
    if (cut)
      host.NoteCut(true, 3 * kSecond);
    if (cut)
      host.NoteCut(false, 7 * kSecond);
    std::uint32_t seq = 0;
    for (auto at = 7 * kSecond; at <= untilUs; at += 250'000) {
      host.Received(3, proto::PlayerState{.seq = ++seq}, at);
      host.Tick(at);
    }
    return Rules(host);
  };
  using Found = std::vector<std::string>;
  CHECK(play(true, 9 * kSecond).empty());
  CHECK(play(false, 9 * kSecond) == Found{"epoch.unacknowledged"});
  CHECK(play(true, 13 * kSecond) == Found{"epoch.unacknowledged"});
}

TEST_CASE("referee: an early word on an NPC shown and gone again in one poll is answered") {
  // sim-fuzz --mix, seed 61083: our own NPC, gone, inherited by the host; its
  // twitch came before the spawn that shows it, and a resync let it go in the
  // spawn's own poll: 2 s later the twitch was still held against the host.
  const auto play = [](bool shown) {
    auto guest = Guest();
    const auto npc = regions::MakeNpcId(2, 2);
    guest.Sent(1, proto::NpcSpawn{.npc = npc, .record = 1}, kSecond);
    guest.Sent(1, proto::NpcGone{.npc = npc, .reason = proto::kGoneAway}, 4 * kSecond);
    guest.Received(1, proto::NpcReaction{.npc = npc, .type = 1}, 7 * kSecond);
    guest.Tick(7 * kSecond);
    guest.Received(1, proto::NpcOwner{.npc = npc, .owner = 1}, 7 * kSecond + 300'000);
    if (shown)
      guest.Received(1, proto::NpcSpawn{.npc = npc, .record = 1}, 7 * kSecond + 300'000);
    guest.Received(1, proto::NpcGone{.npc = npc, .reason = proto::kGoneAway},
                   7 * kSecond + 300'000);
    guest.Tick(10 * kSecond);
    return Rules(guest);
  };
  CHECK(play(true).empty());
  CHECK(play(false) == std::vector<std::string>{"authority.not-shared"});
}

TEST_CASE("referee: a cut it is told of holds words up, however short the speech before it") {
  // sim-fuzz --mix, seed 20823: the link cut 0.6 s after the join, a body's
  // cast lost just before; the body and its cast came 5.4 s apart.
  const auto play = [](bool told, std::uint64_t castUs) {
    auto guest = Guest();
    const auto theirs = regions::MakeNpcId(1, 1);
    guest.Received(1, proto::NpcSpawn{.npc = theirs, .record = 1}, kSecond);
    guest.Received(
        1,
        proto::ListenRig{.player = 1, .rig = {.npc = theirs, .part = proto::kRigFace, .bones = 4}},
        kSecond + 500'000);
    if (told)
      guest.NoteCut(true, kSecond + 600'000);
    if (told)
      guest.NoteCut(false, 5 * kSecond + 900'000);
    std::uint32_t seq = 0;
    for (auto at = 5 * kSecond + 900'000; at < castUs; at += 100'000) {
      guest.Received(1, proto::PlayerState{.player = 1, .seq = ++seq}, at);
      guest.Tick(at);
    }
    return Rules(guest);
  };
  using Found = std::vector<std::string>;
  CHECK(play(true, 7 * kSecond).empty());
  CHECK(play(false, 7 * kSecond) == Found{"listen.not-cast"});
  CHECK(play(true, 12 * kSecond) == Found{"listen.not-cast"}); // never cast
}

TEST_CASE("referee: strikes, turrets and listen-in bodies late by a cut, and late without one") {
  // Our guest hears the host from 10 s to `untilUs`, but from 20 to 24 s when
  // its link is cut; `at` runs at each step.
  const auto hears = [](Referee &guest, bool cut, std::uint64_t untilUs, const auto &at) {
    std::uint32_t seq = 0;
    for (auto now = 10 * kSecond; now <= untilUs; now += 500'000) {
      at(now);
      if (!cut || now <= 20 * kSecond || now >= 24 * kSecond)
        guest.Received(1, proto::PlayerState{.player = 1, .seq = ++seq}, now);
    }
  };
  using Found = std::vector<std::string>;
  for (const bool cut : {true, false}) {
    CAPTURE(cut);
    // An NPC of ours went at 20 s; a strike on it another made meanwhile.
    auto struck = Guest();
    const auto npc = regions::MakeNpcId(3, 1);
    struck.Received(1, proto::NpcSpawn{.npc = npc, .record = 1}, kSecond);
    struck.Received(1, proto::NpcHandoverState{.npc = npc, .from = 3, .to = 2}, 10 * kSecond);
    struck.Sent(1, proto::NpcHandoverDone{.npc = npc, .accepted = true}, 10 * kSecond);
    hears(struck, cut, 25 * kSecond + 500'000, [&](std::uint64_t now) {
      if (now == 20 * kSecond)
        struck.Received(1, proto::NpcOwner{.npc = npc, .owner = 3}, now);
    });
    struck.Received(1, proto::NpcStrike{.player = 3, .npc = npc, .damage = 1.f},
                    25 * kSecond + 500'000);
    CHECK(Rules(struck) == (cut ? Found{} : Found{"authority.not-owner"}));

    // A turret we claim from 20 s on; the host's word that it is another's.
    auto held = Guest();
    hears(held, cut, 25 * kSecond + 500'000, [&](std::uint64_t now) {
      if (now >= 20 * kSecond)
        held.Sent(1, proto::TurretHands{.entity = 7}, now);
    });
    held.Received(1, proto::TurretHands{.player = 3, .entity = 7}, 25 * kSecond + 500'000);
    CHECK(Rules(held) == (cut ? Found{} : Found{"authority.turret-two-hands"}));

    // A body of a listen-in scene, its cast lost.
    auto bodies = Guest();
    bodies.Received(1, proto::NpcSpawn{.npc = 8, .record = 1}, kSecond);
    bodies.Received(1,
                    proto::ListenScene{.player = 3,
                                       .play = 1,
                                       .scene = 0x51,
                                       .flags = proto::kListenStaged,
                                       .actors = {{.npc = 8, .flags = 0}}},
                    kSecond);
    hears(bodies, cut, 25 * kSecond + 500'000, [&](std::uint64_t now) {
      proto::ListenPose pose{.player = 3, .npc = 9};
      pose.frame.seq = 9;
      pose.frame.key = 4;
      if (now == 20 * kSecond)
        bodies.Received(1, pose, now);
    });
    bodies.Tick(25 * kSecond + 500'000);
    const auto found = Rules(bodies);
    CHECK(std::ranges::contains(found, std::string("listen.not-cast")) == !cut);
  }
}

TEST_CASE("referee: a revive crosses the host's word that a V that lay down left") {
  // sim-fuzz party seed 7019 (#744): player 2 went down, vanished and was
  // timed out; player 3's revive, started while 2 still lay down on its
  // screen, reached the host 0.8 s after 2 left (a lossy link).
  auto host = Host();
  host.Received(2, proto::Vitals{.player = 2, .life = proto::Life::Down}, kSecond);
  host.Sent(0, proto::Roster{{{1, "us", {}}, {3, "b", {}}}}, 20 * kSecond);
  host.Received(3, proto::Revive{.player = 3, .target = 2, .step = proto::ReviveStep::Start},
                20 * kSecond + 800'000);
  CHECK(Rules(host).empty());
  // Long after, a revive of a V that is gone and never lay down since.
  host.Received(3, proto::Revive{.player = 3, .target = 2, .step = proto::ReviveStep::Start},
                30 * kSecond);
  CHECK(Broke(host, "authority.revive-not-down"));
}

TEST_CASE("referee: a quickhack on a shared vehicle is a player's, passed on, never back") {
  auto guest = Guest();
  const auto hosts = proto::MakeTrafficId(1, 1);
  guest.Received(1,
                 proto::TrafficHack{
                     .player = 3, .id = hosts, .hack = proto::CarHack::ForceBrakes, .seconds = 8.f},
                 kSecond);
  CHECK(Rules(guest).empty());
  // Our own back, an unnamed vehicle, a length below nothing.
  guest.Received(1, proto::TrafficHack{.player = 2, .id = hosts}, kSecond);
  guest.Received(1, proto::TrafficHack{.player = 3}, kSecond);
  guest.Received(1, proto::TrafficHack{.player = 3, .id = hosts, .seconds = -1.f}, kSecond);
  CHECK(Rules(guest) ==
        std::vector<std::string>{"authority.own-state-back", "value.range", "value.range"});
  // Host: a guest says it in its own name.
  auto host = Host();
  host.Received(2, proto::TrafficHack{.player = 2, .id = hosts, .hack = proto::CarHack::Accelerate},
                kSecond);
  CHECK(Rules(host).empty());
}

TEST_CASE("referee: a device's quickhack is a player's, passed on once, never back") {
  auto guest = Guest();
  const proto::DeviceHack tv{.player = 3,
                             .entity = 0x77,
                             .cls = 0x88,
                             .kind = proto::DeviceHackKind::Distraction,
                             .seconds = 10.f,
                             .startUs = kSecond};
  guest.Received(1, tv, kSecond);
  CHECK(Rules(guest).empty());
  // Our own back; the host's own while player 3's holds it; a kind past the last.
  auto ours = tv;
  ours.player = 2;
  ours.startUs = 12 * kSecond;
  guest.Received(1, ours, 12 * kSecond);
  auto second = tv;
  second.player = 1;
  second.startUs = 3 * kSecond;
  guest.Received(1, second, 3 * kSecond);
  auto unknown = tv;
  unknown.kind = static_cast<proto::DeviceHackKind>(9);
  unknown.startUs = 13 * kSecond;
  guest.Received(1, unknown, 13 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back",
                                                 "authority.device-held", "value.range"});
  // Once it ran out, anyone's again.
  auto later = tv;
  later.player = 1;
  later.startUs = 40 * kSecond;
  guest.Received(1, later, 40 * kSecond);
  CHECK(Rules(guest).empty());
  // One started as another's ran out, heard (so judged by the host) after
  // it did: a resend late on a lossy link (seed 5019).
  auto held = tv;
  held.startUs = 60 * kSecond;
  guest.Received(1, held, 60 * kSecond, 60 * kSecond);
  auto late = tv;
  late.player = 1;
  late.startUs = 68 * kSecond;
  guest.Received(1, late, 71 * kSecond, 71 * kSecond);
  CHECK(Rules(guest).empty());
  // ...but one the host passed on while the other's held it is told.
  auto early = tv;
  early.startUs = 100 * kSecond;
  late.startUs = 102 * kSecond;
  guest.Received(1, early, 100 * kSecond, 100 * kSecond);
  guest.Received(1, late, 103 * kSecond, 103 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.device-held"});
  // Host: a guest says it in its own name.
  auto host = Host();
  auto asked = tv;
  asked.player = 2;
  host.Received(2, asked, kSecond);
  CHECK(Rules(host).empty());
  asked.player = 3;
  host.Received(2, asked, 2 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours"});
}

TEST_CASE("referee: the session's rules are the host's, each flag one of the protocol's") {
  auto guest = Guest();
  // Every rule on, stealth scaling among them (v45).
  guest.Received(1, proto::Rules{.flags = proto::kRuleFlags}, kSecond);
  guest.Received(1, proto::Rules{.flags = proto::kRuleStealthScaling}, kSecond);
  guest.Received(1, proto::Rules{.enemyDamage = proto::kMaxEnemyDamage}, kSecond);
  CHECK(Rules(guest).empty());
  // Enemies that hit nobody, or for more than the menu goes to (v57).
  auto soft = Guest();
  soft.Received(1, proto::Rules{.enemyDamage = 0}, kSecond);
  CHECK(Rules(soft) == std::vector<std::string>{"value.range"});
  auto hard = Guest();
  hard.Received(1, proto::Rules{.enemyDamage = proto::kMaxEnemyDamage + 1}, kSecond);
  CHECK(Rules(hard) == std::vector<std::string>{"value.range"});
  // A flag of no version.
  guest.Received(1, proto::Rules{.flags = 8}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: an NPC's hit says it is an enemy's, a V's area hit never") {
  auto guest = Guest();
  guest.Received(1, proto::PlayerHit{.player = 2, .physical = 1.f, .flags = proto::kHitByEnemy},
                 kSecond);
  guest.Received(1, proto::AreaHit{.from = 1, .player = 2, .flags = proto::kHitCannotKill},
                 kSecond);
  guest.Received(1, proto::AreaHit{.from = 1, .player = 2, .flags = proto::kHitSameShot}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::PlayerHit{.player = 2, .physical = 1.f, .flags = 128}, kSecond);
  guest.Received(1, proto::AreaHit{.from = 1, .player = 2, .flags = proto::kHitByEnemy}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range", "value.range"});
}

TEST_CASE("referee: a car's paint is its owner's word, passed on, never back") {
  auto guest = Guest();
  guest.Received(1,
                 proto::CarPaint{.player = 3,
                                 .vehicle = 9,
                                 .flags = proto::kPaintPrimary | proto::kPaintLights,
                                 .primaryR = 255,
                                 .lightsHue = 120.f},
                 kSecond);
  guest.Received(1, proto::CarPaint{.player = 3}, kSecond); // back to stock paint
  CHECK(Rules(guest).empty());
  // Our own back, a player nobody knows, a flag of no version, a second
  // colour without a first, a hue that is no number.
  guest.Received(1, proto::CarPaint{.player = 2}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  guest.Received(1, proto::CarPaint{.player = 9}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-player"});
  guest.Received(1, proto::CarPaint{.player = 3, .vehicle = 9, .flags = 32}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1, proto::CarPaint{.player = 3, .vehicle = 9, .flags = proto::kPaintSecondary},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1,
                 proto::CarPaint{.player = 3,
                                 .vehicle = 9,
                                 .flags = proto::kPaintLights,
                                 .lightsHue = std::numeric_limits<float>::quiet_NaN()},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.not-finite"});
  // Host: a guest says it in its own name, never in another's.
  auto host = Host();
  host.Received(2, proto::CarPaint{.player = 2, .vehicle = 9, .flags = proto::kPaintPrimary},
                kSecond);
  CHECK(Rules(host).empty());
}

TEST_CASE("referee: a summoned car is its owner's word, passed on, never back") {
  auto guest = Guest();
  guest.Received(
      1,
      proto::OwnCar{
          .player = 3, .vehicle = 9, .flags = proto::kOwnCarMoving, .position = {10.f, 20.f, 3.f}},
      kSecond);
  guest.Received(1, proto::OwnCar{.player = 3, .vehicle = 9, .position = {4.f, 2.f, 3.f}},
                 kSecond);                                // parked
  guest.Received(1, proto::OwnCar{.player = 3}, kSecond); // gone
  CHECK(Rules(guest).empty());
  // Our own back, a player nobody knows, a flag of no version, no car with
  // a place, a place that is no number.
  guest.Received(1, proto::OwnCar{.player = 2, .vehicle = 9}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  guest.Received(1, proto::OwnCar{.player = 9, .vehicle = 9}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-player"});
  guest.Received(1, proto::OwnCar{.player = 3, .vehicle = 9, .flags = 8}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1, proto::OwnCar{.player = 3, .flags = proto::kOwnCarMoving}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1,
                 proto::OwnCar{.player = 3,
                               .vehicle = 9,
                               .position = {std::numeric_limits<float>::quiet_NaN(), 0.f, 0.f}},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.not-finite"});
  // Host: a guest says it in its own name.
  auto host = Host();
  host.Received(2, proto::OwnCar{.player = 2, .vehicle = 9, .flags = proto::kOwnCarMoving},
                kSecond);
  CHECK(Rules(host).empty());
}

TEST_CASE("referee: a car driven remotely is its driver's own") {
  const auto remote = sim::CName("tandemRemote");
  auto guest = Guest();
  guest.Received(1, proto::Seat{.player = 3, .vehicle = 9, .seat = remote, .owner = 3}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::Seat{.player = 3, .vehicle = 9, .seat = remote, .owner = 1}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.vehicle-not-yours"});
  auto host = Host();
  host.Received(2, proto::Seat{.player = 2, .vehicle = 9, .seat = remote, .owner = 2}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::Seat{.player = 2, .vehicle = 9, .seat = remote, .owner = 3}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.vehicle-not-yours"});
}

TEST_CASE("referee: a player's car and its activity go with it") {
  const auto camera = static_cast<std::uint32_t>(proto::RemoteSort::Camera);
  auto guest = Guest();
  guest.Received(1, proto::Roster{{{1, "host", {}}, {2, "us", {}}}}, 2 * kSecond); // 3 left
  // No car out and nothing to do: what a leaver is.
  guest.Received(1, proto::OwnCar{.player = 3}, 2 * kSecond);
  guest.Received(1, proto::Activity{.player = 3}, 2 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::OwnCar{.player = 3, .vehicle = 9}, 2 * kSecond);
  guest.Received(1,
                 proto::Activity{.player = 3, .kind = proto::ActivityKind::Remote, .entry = camera},
                 2 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"stuck.after-leave", "stuck.after-leave"});
  // Back in the session: its own again.
  guest.Received(1, proto::Roster{{{1, "host", {}}, {2, "us", {}}, {3, "other", {}}}}, 3 * kSecond);
  guest.Received(1, proto::OwnCar{.player = 3, .vehicle = 9}, 3 * kSecond);
  CHECK(Rules(guest).empty());
}

TEST_CASE("referee: a V's pair with an NPC is a workspot's, one it names") {
  auto guest = Guest();
  guest.Received(1,
                 proto::Activity{.player = 1,
                                 .kind = proto::ActivityKind::Workspot,
                                 .flags = proto::kActivityAnchored | proto::kActivityPaired,
                                 .workspot = 0x511d8ea2cd40c016ull},
                 kSecond);
  CHECK(Rules(guest).empty());
  // On a bed, or in a workspot it does not name; a flag this version lacks.
  guest.Received(1,
                 proto::Activity{.player = 1,
                                 .kind = proto::ActivityKind::Sleep,
                                 .flags = proto::kActivityPaired,
                                 .workspot = 4},
                 kSecond);
  guest.Received(1,
                 proto::Activity{.player = 1,
                                 .kind = proto::ActivityKind::Workspot,
                                 .flags = proto::kActivityPaired},
                 kSecond);
  guest.Received(
      1,
      proto::Activity{
          .player = 1, .kind = proto::ActivityKind::Workspot, .flags = 16, .workspot = 4},
      kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range", "value.range", "value.range"});
}

TEST_CASE("referee: a death's no-pool flag is a death's, and known") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 5, .record = 9}, kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = 6, .record = 9}, kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 9}, kSecond);
  // A takedown's death: no pool on any copy.
  guest.Received(1,
                 proto::NpcGone{.npc = 5, .reason = proto::kGoneDead, .flags = proto::kGoneNoPool},
                 kSecond);
  CHECK(Rules(guest).empty());
  // On a knock-out, or a flag this version does not know.
  guest.Received(
      1, proto::NpcGone{.npc = 6, .reason = proto::kGoneKnockedOut, .flags = proto::kGoneNoPool},
      kSecond);
  guest.Received(1, proto::NpcGone{.npc = 7, .reason = proto::kGoneDead, .flags = 2}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range", "value.range"});
}

TEST_CASE("referee: a boss's word is its living NPC's; an AI event comes with its count") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 5, .record = 9}, kSecond);
  guest.Received(1, proto::BossState{.npc = 5, .health = 0.5f}, kSecond);
  guest.Received(1, proto::ScriptedKill{.player = 2, .npc = 5, .position = {1.f, 2.f, 3.f}},
                 kSecond);
  guest.Received(1, proto::NpcAnims{.npcs = {proto::NpcAnim{.npc = 5, .aiEvent = 77, .aiSeq = 1}}},
                 kSecond);
  CHECK(Rules(guest).empty());
  // An AI event without its count, a count without its event.
  guest.Received(1, proto::NpcAnims{.npcs = {proto::NpcAnim{.npc = 5, .aiEvent = 77}}}, kSecond);
  guest.Received(1, proto::NpcAnims{.npcs = {proto::NpcAnim{.npc = 5, .aiSeq = 2}}}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range", "value.range"});
  // Knocked out, it still has its state; dead, nothing more.
  guest.Received(1, proto::NpcGone{.npc = 5, .reason = proto::kGoneKnockedOut}, kSecond);
  guest.Received(1, proto::BossState{.npc = 5, .health = 0.1f}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NpcGone{.npc = 5, .reason = proto::kGoneDead}, kSecond);
  guest.Received(1, proto::BossState{.npc = 5}, kSecond);
  guest.Received(1, proto::ScriptedKill{.player = 2, .npc = 5}, kSecond);
  CHECK(Rules(guest) ==
        std::vector<std::string>{"authority.dead-npc-acts", "authority.dead-npc-acts"});
  // Host: a guest's boss kills another V, never its own (its game did it).
  auto host = Host();
  const auto theirs = regions::MakeNpcId(2, 1);
  host.Received(2, proto::NpcSpawn{.npc = theirs, .record = 9}, kSecond);
  host.Received(2, proto::ScriptedKill{.player = 3, .npc = theirs}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::ScriptedKill{.player = 2, .npc = theirs}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.own-state-back"});
}

TEST_CASE("referee: a turret we hold is ours: the host passes no other hands on it") {
  auto guest = Guest();
  // Said every 0.8 s from 1 s on.
  std::uint64_t at = kSecond;
  for (; at <= 5 * kSecond; at += 800'000)
    guest.Sent(1, proto::TurretHands{.entity = 7}, at);
  // Within a reliable message's lag (5 s) another may have been first (its
  // refusal of ours on its way, late on a lossy link).
  guest.Received(1, proto::TurretHands{.player = 3, .entity = 7}, 5 * kSecond);
  CHECK(Rules(guest).empty());
  for (; at <= 6 * kSecond + 600'000; at += 800'000)
    guest.Sent(1, proto::TurretHands{.entity = 7}, at);
  guest.Received(1, proto::TurretHands{.player = 3, .entity = 7}, at - 700'000);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.turret-two-hands"});
  // Let go, or refused: another's to take.
  guest.Sent(1, proto::TurretHands{.entity = 7, .flags = proto::kHandsLetGo}, 7 * kSecond);
  guest.Received(1, proto::TurretHands{.player = 3, .entity = 7}, 7 * kSecond);
  for (at = 8 * kSecond; at <= 14 * kSecond; at += 800'000)
    guest.Sent(1, proto::TurretHands{.entity = 8}, at);
  guest.Received(1, proto::TurretBusy{.entity = 8, .holder = 3}, 14 * kSecond);
  guest.Received(1, proto::TurretHands{.player = 3, .entity = 8}, 14 * kSecond);
  CHECK(Rules(guest).empty());
}

TEST_CASE("referee: the host's running open-world pin is never done too") {
  auto guest = Guest();
  guest.Received(1,
                 proto::OpenWorldDone{.player = 1,
                                      .markers = {3, 5},
                                      .active = {{.marker = 9, .position = {1.f, 2.f, 3.f}}}},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1,
                 proto::OpenWorldDone{.player = 1,
                                      .markers = {3, 5, 9},
                                      .active = {{.marker = 9, .position = {1.f, 2.f, 3.f}}}},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"story.active-done"});
}

TEST_CASE("referee: an open-world activity done stays done; one host, one card") {
  auto guest = Guest();
  guest.Received(1, proto::OpenWorldDone{.player = 1, .markers = {3, 5}}, kSecond);
  guest.Received(1, proto::OpenWorldDone{.player = 1, .markers = {3, 5, 8}}, kSecond);
  guest.Received(1, proto::HostCard{.id = {1, 2}}, kSecond);
  guest.Received(1, proto::HostCard{.id = {1, 2}}, kSecond); // a resync's: the same
  CHECK(Rules(guest).empty());
  // One undone: suspect (a hint), not a breach.
  guest.Received(1, proto::OpenWorldDone{.player = 1, .markers = {3, 8}}, kSecond);
  guest.Received(1, proto::HostCard{.id = {1, 3}}, kSecond);
  const auto findings = guest.Take();
  std::vector<std::pair<std::string, bool>> rules;
  for (const auto &finding : findings)
    rules.emplace_back(finding.rule, finding.hint);
  CHECK(rules == std::vector<std::pair<std::string, bool>>{{"story.undone", true},
                                                           {"ids.host-card-changed", false}});
}

TEST_CASE("referee: a remote view is its player's word, as its game leaves it") {
  const auto car = static_cast<std::uint32_t>(proto::RemoteSort::Vehicle);
  const auto camera = static_cast<std::uint32_t>(proto::RemoteSort::Camera);
  auto guest = Guest();
  guest.Received(1,
                 proto::Activity{.player = 3,
                                 .kind = proto::ActivityKind::Remote,
                                 .device = 5,
                                 .entry = car,
                                 .anchor = {10.f, 20.f, 3.f},
                                 .traffic = 0x01000004u},
                 kSecond);
  guest.Received(1, proto::Activity{.player = 3}, kSecond);
  CHECK(Rules(guest).empty());
  // A camera that names a car, a remote view that holds its body, a
  // workspot that names a car, a view that is no place.
  guest.Received(
      1,
      proto::Activity{
          .player = 3, .kind = proto::ActivityKind::Remote, .entry = camera, .traffic = 4},
      kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1,
                 proto::Activity{.player = 3,
                                 .kind = proto::ActivityKind::Remote,
                                 .flags = proto::kActivityAnchored,
                                 .entry = camera},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1,
                 proto::Activity{.player = 3, .kind = proto::ActivityKind::Workspot, .traffic = 4},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1,
                 proto::Activity{.player = 3,
                                 .kind = proto::ActivityKind::Remote,
                                 .entry = camera,
                                 .anchor = {std::numeric_limits<float>::quiet_NaN(), 0.f, 0.f}},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.not-finite"});
  // Host: a guest says its own, never another's.
  auto host = Host();
  host.Received(2,
                proto::Activity{.player = 2, .kind = proto::ActivityKind::Remote, .entry = camera},
                kSecond);
  CHECK(Rules(host).empty());
}

TEST_CASE("referee: a device's fire is the host's turret's, what a copy sees a guest's") {
  using Kind = proto::DeviceFireKind;
  auto host = Host();
  // A guest says its copy of a turret has its own V, and what broke in its game.
  host.Received(2, proto::DeviceFire{.entity = 7, .kind = Kind::Seen, .player = 2}, kSecond);
  host.Received(2, proto::DeviceFire{.entity = 7, .kind = Kind::Lost}, kSecond);
  host.Received(2, proto::Fracture{.player = 2, .at = {1.f, 2.f, 3.f}, .timeUs = kSecond}, kSecond);
  CHECK(Rules(host).empty());
  // Never what the turret shoots at, nor in another player's name.
  host.Received(2, proto::DeviceFire{.entity = 7, .kind = Kind::Shot, .timeUs = 1}, kSecond);
  host.Received(2, proto::DeviceFire{.entity = 7, .kind = Kind::Aim}, kSecond);
  host.Received(2, proto::DeviceFire{.entity = 7, .kind = Kind::Seen, .player = 3}, kSecond);
  host.Received(2, proto::Fracture{.player = 3, .timeUs = kSecond}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only", "authority.host-only",
                                                "authority.not-yours", "authority.not-yours"});
  host.Received(2,
                proto::Fracture{.player = 2,
                                .at = {std::numeric_limits<float>::quiet_NaN(), 0.f, 0.f},
                                .timeUs = kSecond},
                kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"value.not-finite"});
  // A break says when it was, on the host clock: never unsaid, never ahead
  // of it; a record's is long past.
  host.Received(2, proto::Fracture{.player = 2}, kSecond, 100 * kSecond);
  host.Received(2, proto::Fracture{.player = 2, .timeUs = 110 * kSecond}, kSecond, 100 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"value.range", "value.range"});
  host.Received(2, proto::Fracture{.player = 2, .timeUs = 1}, kSecond, 100 * kSecond);
  CHECK(Rules(host).empty());

  auto guest = Guest();
  const proto::TargetRef us{proto::TargetKind::Player, 2};
  guest.Received(1, proto::DeviceFire{.entity = 7, .kind = Kind::Aim, .target = us}, kSecond);
  guest.Received(
      1, proto::DeviceFire{.entity = 7, .kind = Kind::Shot, .target = us, .timeUs = kSecond},
      kSecond);
  guest.Received(1, proto::DeviceFire{.entity = 7, .kind = Kind::Idle}, kSecond);
  guest.Received(1, proto::Fracture{.player = 3, .timeUs = kSecond}, kSecond);
  CHECK(Rules(guest).empty());
  // The host never passes on what a copy sees, a turret is named, a shot
  // stamped, its target a player of the session. Our own break comes back
  // (the session's record of breaks: devices.md), and is no fault.
  guest.Received(1, proto::DeviceFire{.entity = 7, .kind = Kind::Seen, .player = 3}, kSecond);
  guest.Received(1, proto::DeviceFire{.kind = Kind::Aim}, kSecond);
  guest.Received(1, proto::DeviceFire{.entity = 7, .kind = Kind::Shot}, kSecond);
  guest.Received(
      1,
      proto::DeviceFire{.entity = 7, .kind = Kind::Aim, .target = {proto::TargetKind::Player, 6}},
      kSecond);
  guest.Received(1, proto::Fracture{.player = 2, .timeUs = kSecond}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.guest-only", "value.range",
                                                 "value.range", "ids.unknown-player"});
}

TEST_CASE("referee: a guest apart from the host speaks for its turrets (v56)") {
  using Kind = proto::DeviceFireKind;
  const proto::TargetRef them{proto::TargetKind::Player, 3};
  // Players 2 and 3 linked together, apart from the host: 2's turrets fire
  // on its own word, which the host relays.
  auto host = Host();
  host.Sent(0, proto::Regions{.revision = 1, .pairs = {1, 1, 2, 2, 3, 3, 2, 3}}, kSecond);
  host.Received(2, proto::DeviceFire{.entity = 7, .kind = Kind::Aim, .player = 2, .target = them},
                2 * kSecond);
  host.Received(
      2,
      proto::DeviceFire{
          .entity = 7, .kind = Kind::Shot, .player = 2, .target = them, .timeUs = 2 * kSecond},
      2 * kSecond);
  CHECK(Rules(host).empty());
  // Linked with the host again: a word already on its way is no fault, a
  // later one is.
  host.Sent(0, proto::Regions{.revision = 2, .pairs = {1, 1, 2, 2, 3, 3, 1, 2, 1, 3, 2, 3}},
            10 * kSecond);
  host.Received(2, proto::DeviceFire{.entity = 7, .kind = Kind::Aim, .player = 2},
                10 * kSecond + kSecond / 2);
  CHECK(Rules(host).empty());
  // (Twice a reliable message's lag after the link: 10 s.)
  host.Received(2, proto::DeviceFire{.entity = 7, .kind = Kind::Aim, .player = 2}, 19 * kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::DeviceFire{.entity = 7, .kind = Kind::Aim, .player = 2}, 21 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only"});

  // We (2) and 3 apart from the host: 3's fire comes relayed, and another
  // V's copy seeing it is passed to us when we speak; our own fire never
  // comes back to us.
  auto guest = Guest();
  guest.Received(1, proto::Regions{.revision = 1, .pairs = {1, 1, 2, 2, 3, 3, 2, 3}}, kSecond);
  guest.Received(1, proto::DeviceFire{.entity = 7, .kind = Kind::Aim, .player = 3, .target = them},
                 2 * kSecond);
  guest.Received(1, proto::DeviceFire{.entity = 7, .kind = Kind::Seen, .player = 3}, 2 * kSecond);
  guest.Received(1, proto::DeviceFire{.entity = 7, .kind = Kind::Lost, .player = 3}, 2 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::DeviceFire{.entity = 7, .kind = Kind::Aim, .player = 2}, 2 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.turret-speaker"});
  // Linked with the host: the host speaks, and keeps a copy's word.
  guest.Received(1, proto::Regions{.revision = 2, .pairs = {1, 1, 2, 2, 3, 3, 1, 2, 1, 3, 2, 3}},
                 10 * kSecond);
  guest.Received(1, proto::DeviceFire{.entity = 7, .kind = Kind::Aim, .player = 3}, 21 * kSecond);
  guest.Received(1, proto::DeviceFire{.entity = 7, .kind = Kind::Seen, .player = 3}, 21 * kSecond);
  CHECK(Rules(guest) ==
        std::vector<std::string>{"authority.turret-speaker", "authority.guest-only"});
}

TEST_CASE("referee: a turret in a player's hands is that player's word") {
  auto host = Host();
  host.Received(2, proto::TurretHands{.player = 2, .entity = 7, .at = {1.f, 2.f, 3.f}}, kSecond);
  CHECK(Rules(host).empty());
  // Not in another's name, named, a real place.
  host.Received(2, proto::TurretHands{.player = 3, .entity = 7}, kSecond);
  host.Received(2, proto::TurretHands{.player = 2}, kSecond);
  host.Received(2,
                proto::TurretHands{.player = 2,
                                   .entity = 7,
                                   .at = {std::numeric_limits<float>::quiet_NaN(), 0.f, 0.f}},
                kSecond);
  CHECK(Rules(host) ==
        std::vector<std::string>{"authority.not-yours", "value.range", "value.not-finite"});

  auto guest = Guest();
  guest.Received(1, proto::TurretHands{.player = 3, .entity = 7, .flags = proto::kHandsFiring},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::TurretHands{.player = 2, .entity = 7}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
}

TEST_CASE("referee: a turret's refusal is the host's, for a claim of ours; a refused guest lets "
          "go") {
  // Guest: refused a turret we claimed, held by another player.
  auto guest = Guest();
  guest.Sent(1, proto::TurretHands{.entity = 7}, kSecond);
  guest.Received(1, proto::TurretBusy{.entity = 7, .holder = 3}, kSecond);
  CHECK(Rules(guest).empty());
  // Never claimed, held by nobody or by us, unnamed.
  guest.Received(1, proto::TurretBusy{.entity = 8, .holder = 3}, kSecond);
  guest.Received(1, proto::TurretBusy{.entity = 7}, kSecond);
  guest.Received(1, proto::TurretBusy{.entity = 7, .holder = 2}, kSecond);
  guest.Received(1, proto::TurretBusy{.holder = 3}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"reply.unasked", "value.range",
                                                 "authority.own-state-back", "value.range",
                                                 "reply.unasked"});

  // Host: a guest may not say it.
  auto host = Host();
  host.Received(2, proto::TurretBusy{.entity = 7, .holder = 3}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only"});
  // Refused again and again within a reliable message's lag (5 s: our
  // refusal may still be on its way): fine. Still claimed past it, its game
  // never let go; said once.
  for (std::uint64_t s = 1; s <= 6; ++s)
    host.Sent(2, proto::TurretBusy{.entity = 7, .holder = 3}, s * kSecond);
  CHECK(Rules(host).empty());
  host.Sent(2, proto::TurretBusy{.entity = 7, .holder = 3}, 7 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.turret-taken"});
  host.Sent(2, proto::TurretBusy{.entity = 7, .holder = 3}, 8 * kSecond);
  CHECK(Rules(host).empty());
  // A claim again after a pause is a new one.
  host.Sent(2, proto::TurretBusy{.entity = 7, .holder = 3}, 15 * kSecond);
  host.Sent(2, proto::TurretBusy{.entity = 7, .holder = 3}, 16 * kSecond);
  host.Sent(2, proto::TurretBusy{.entity = 7, .holder = 3}, 17 * kSecond);
  CHECK(Rules(host).empty());
}

TEST_CASE("referee: a scripted moment is the host's V's, spectating a guest's") {
  auto host = Host();
  host.Received(2, proto::StoryState{.player = 2, .tier = 1, .flags = proto::kStorySpectating},
                kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::StoryState{.player = 2, .tier = 2, .flags = proto::kStoryMoment},
                kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only"});

  auto guest = Guest();
  guest.Received(1, proto::StoryState{.player = 1, .tier = 2, .flags = proto::kStoryMoment},
                 kSecond);
  guest.Received(1, proto::StoryState{.player = 3, .tier = 1, .flags = proto::kStorySpectating},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::StoryState{.player = 3, .tier = 2, .flags = proto::kStoryMoment},
                 kSecond);
  guest.Received(1, proto::StoryState{.player = 1, .tier = 1, .flags = proto::kStorySpectating},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.host-only", "value.range"});

  // A moment to watch is the host's word too, and always a moment.
  auto watch = Guest();
  watch.Received(
      1,
      proto::StoryState{.player = 1, .tier = 5, .flags = proto::kStoryMoment | proto::kStoryWatch},
      kSecond);
  CHECK(Rules(watch).empty());
  watch.Received(1, proto::StoryState{.player = 1, .tier = 5, .flags = proto::kStoryWatch},
                 kSecond);
  CHECK(Rules(watch) == std::vector<std::string>{"value.range"});
  auto told = Host();
  told.Received(
      2,
      proto::StoryState{.player = 2, .tier = 5, .flags = proto::kStoryMoment | proto::kStoryWatch},
      kSecond);
  CHECK(Rules(told) == std::vector<std::string>{"authority.host-only"});
}

TEST_CASE("referee: fast travel blocked by the quest is the host's word") {
  auto guest = Guest();
  guest.Received(1, proto::StoryState{.player = 1, .tier = 1, .flags = proto::kStoryNoFastTravel},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::StoryState{.player = 3, .tier = 1, .flags = proto::kStoryNoFastTravel},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.host-only"});

  auto host = Host();
  host.Received(2, proto::StoryState{.player = 2, .tier = 1, .flags = proto::kStoryNoFastTravel},
                kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only"});
}

TEST_CASE("referee: a link request not taken goes to its asker only, in its decliner's name") {
  auto guest = Guest();
  guest.Received(1, proto::LinkDecline{.from = 3, .to = 2, .reason = proto::kLinkDeclineOther},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::LinkDecline{.from = 1, .to = 3, .reason = proto::kLinkDeclineOther},
                 kSecond);
  guest.Received(1, proto::LinkDecline{.from = 2, .to = 2, .reason = proto::kLinkDeclineOther},
                 kSecond);
  guest.Received(1, proto::LinkDecline{.from = 3, .to = 2, .reason = 9}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.misdelivered",
                                                 "authority.own-state-back", "value.range"});

  auto host = Host();
  host.Received(2, proto::LinkDecline{.to = 3, .reason = proto::kLinkDeclineOther}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::LinkDecline{.from = 3, .to = 1, .reason = proto::kLinkDeclineOther},
                kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours"});
}

TEST_CASE("referee: world prefabs are the host's world, story gates each player's own") {
  // A guest may not speak for the host's world.
  auto host = Host();
  host.Received(2, proto::WorldPrefabs{.player = 2, .prefabs = {0x10}}, kSecond);
  CHECK(Broke(host, "authority.host-only"));
  host.Received(2, proto::StoryGates{.player = 2, .flags = proto::kGateInWatson}, kSecond);
  CHECK(Rules(host).empty());

  auto guest = Guest();
  guest.Received(1, proto::WorldPrefabs{.player = 1, .prefabs = {0x10, 0x20}}, kSecond);
  guest.Received(1, proto::StoryGates{.player = 1, .flags = proto::kGateWatsonOpen}, kSecond);
  guest.Received(1, proto::StoryGates{.player = 3, .flags = proto::kGateInDogtown}, kSecond);
  CHECK(Rules(guest).empty());
  // Said to be another player's world; our own gates sent back to us.
  guest.Received(1, proto::WorldPrefabs{.player = 3, .prefabs = {0x10}}, kSecond);
  CHECK(Broke(guest, "authority.host-only"));
  guest.Received(1, proto::StoryGates{.player = 2, .flags = 0}, kSecond);
  CHECK(Broke(guest, "authority.own-state-back"));
}

TEST_CASE("referee: the host's world is the host's, its indices in the catalogue") {
  auto host = Host();
  host.Received(2, proto::HostWorld{.player = 2, .catalogue = hostworld::CatalogueHash()}, kSecond);
  CHECK(Broke(host, "authority.host-only"));

  auto guest = Guest();
  guest.Received(1,
                 proto::HostWorld{.player = 1,
                                  .catalogue = hostworld::CatalogueHash(),
                                  .facts = {{.index = 0, .value = 1}},
                                  .entries = {{.index = 1}}},
                 kSecond);
  // Another build's catalogue: its indices are its own.
  guest.Received(1,
                 proto::HostWorld{.player = 1,
                                  .catalogue = hostworld::CatalogueHash() + 1,
                                  .facts = {{.index = 60000, .value = 1}}},
                 kSecond);
  CHECK(Rules(guest).empty());
  // Said to be another player's world.
  guest.Received(1, proto::HostWorld{.player = 3, .catalogue = hostworld::CatalogueHash()},
                 kSecond);
  CHECK(Broke(guest, "authority.host-only"));
  // An index beyond our catalogue.
  auto range = Guest();
  range.Received(1,
                 proto::HostWorld{.player = 1,
                                  .catalogue = hostworld::CatalogueHash(),
                                  .facts = {{.index = 60000, .value = 1}}},
                 kSecond);
  CHECK_FALSE(Rules(range).empty());
}

TEST_CASE("referee: the host's world nodes are the host's, their indices in the catalogue") {
  auto host = Host();
  host.Received(2, proto::HostWorldNodes{.player = 2, .catalogue = hostworld::CatalogueHash()},
                kSecond);
  CHECK(Broke(host, "authority.host-only"));

  auto guest = Guest();
  guest.Received(1,
                 proto::HostWorldNodes{.player = 1,
                                       .catalogue = hostworld::CatalogueHash(),
                                       .nodes = {{.index = 0, .show = 1}},
                                       .variants = {{.index = 1}}},
                 kSecond);
  // Another build's catalogue: its indices are its own.
  guest.Received(1,
                 proto::HostWorldNodes{.player = 1,
                                       .catalogue = hostworld::CatalogueHash() + 1,
                                       .variants = {{.index = 60000, .show = 1}}},
                 kSecond);
  CHECK(Rules(guest).empty());
  // Said to be another player's world.
  guest.Received(1, proto::HostWorldNodes{.player = 3, .catalogue = hostworld::CatalogueHash()},
                 kSecond);
  CHECK(Broke(guest, "authority.host-only"));
  // An index beyond our catalogue's nodes.
  auto range = Guest();
  range.Received(1,
                 proto::HostWorldNodes{.player = 1,
                                       .catalogue = hostworld::CatalogueHash(),
                                       .nodes = {{.index = 60000, .show = 1}}},
                 kSecond);
  CHECK_FALSE(Rules(range).empty());
}

TEST_CASE("referee: open-world activities done are the host's world's") {
  // A guest may not speak for the host's world.
  auto host = Host();
  host.Received(2, proto::OpenWorldDone{.player = 2, .markers = {0x10}}, kSecond);
  CHECK(Broke(host, "authority.host-only"));

  auto guest = Guest();
  guest.Received(1, proto::OpenWorldDone{.player = 1, .markers = {0x10, 0x20}}, kSecond);
  guest.Received(1, proto::OpenWorldDone{.player = 1}, kSecond);
  CHECK(Rules(guest).empty());
  // Said to be another player's world.
  guest.Received(1, proto::OpenWorldDone{.player = 3, .markers = {0x10}}, kSecond);
  CHECK(Broke(guest, "authority.host-only"));
}

TEST_CASE("referee: the host may not say what only a guest asks") {
  auto referee = Guest();
  referee.Received(1, proto::ResyncRequest{1}, kSecond);
  referee.Received(1, proto::DeviceUse{}, kSecond);
  CHECK(Rules(referee) == std::vector<std::string>(2, "authority.guest-only"));
  // A request comes to us only for an NPC our game runs.
  referee.Received(1, proto::NpcStrike{.npc = 1}, kSecond);
  CHECK(Rules(referee) == std::vector<std::string>{"authority.not-owner"});
  referee.Sent(1, proto::NpcSpawn{.npc = regions::MakeNpcId(2, 1)}, kSecond);
  referee.Received(1, proto::NpcStrike{.npc = regions::MakeNpcId(2, 1)}, kSecond);
  referee.Received(1, proto::NpcHealth{.npc = regions::MakeNpcId(2, 1)}, kSecond);
  CHECK(Rules(referee) == std::vector<std::string>{"authority.not-owner"});
  // Our own state never comes back; what is another's is never ours to get.
  referee.Received(1, proto::Held{.player = 2}, kSecond);
  referee.Received(1, proto::PlayerHit{.player = 3}, kSecond);
  referee.Received(1, proto::Revive{.player = 3, .target = 3}, kSecond);
  CHECK(Rules(referee) == std::vector<std::string>{"authority.own-state-back",
                                                   "authority.misdelivered",
                                                   "authority.misdelivered"});
  // "You are no longer paused" goes to everyone when a player returns.
  referee.Received(1, proto::Pause{2, false}, kSecond);
  referee.Received(1, proto::TimeEffect{.player = 2}, kSecond);
  referee.Received(1, proto::Held{.player = 3}, kSecond);
  CHECK(Rules(referee).empty());
  referee.Received(1, proto::Welcome{.you = 2, .host = 1}, kSecond);
  CHECK(Broke(referee, "oneshot.welcome-twice"));
}

TEST_CASE("referee: a netrunner's hack done is its V's word, after its hack, to the owner") {
  auto host = Host();
  host.Sent(0, proto::NpcSpawn{.npc = 1, .record = 1}, kSecond);
  host.Sent(0, proto::NpcSpawn{.npc = 4, .record = 1}, kSecond);
  host.Sent(2, proto::PlayerHack{.player = 2, .npc = 1, .action = 5}, kSecond);
  host.Received(2, proto::HackDone{.player = 2, .npc = 1}, kSecond);
  CHECK(Rules(host).empty());
  // An NPC that never hacked it: unasked; in another's name: not its own.
  host.Received(2, proto::HackDone{.player = 2, .npc = 4}, kSecond);
  host.Received(2, proto::HackDone{.player = 3, .npc = 1}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"reply.unasked", "authority.not-yours"});
  // Passed to a guest only for an NPC its game runs.
  auto guest = Guest();
  guest.Received(1, proto::HackDone{.player = 3, .npc = 1}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: a weak spot's share and a trace's end go to the NPC's owner, sane") {
  auto host = Host();
  host.Sent(0, proto::NpcSpawn{.npc = 1, .record = 1}, kSecond);
  // (Its netrunner's trace on guest 2's V, which the trace's end answers.)
  host.Sent(2, proto::PlayerHack{.player = 2, .npc = 1, .flags = proto::kPlayerHackReveal},
            kSecond);
  host.Received(2, proto::WeakSpotHit{.player = 2, .npc = 1, .record = 9, .drain = 30.f}, kSecond);
  host.Received(2, proto::HackTraced{.player = 2, .npc = 1}, kSecond);
  CHECK(Rules(host).empty());
  // In nobody else's name; a named weak spot, a share of its health.
  host.Received(2, proto::HackTraced{.player = 3, .npc = 1}, kSecond);
  host.Received(2, proto::WeakSpotHit{.player = 2, .npc = 1, .drain = 30.f}, kSecond);
  host.Received(2, proto::WeakSpotHit{.player = 2, .npc = 1, .record = 9, .drain = 0.f}, kSecond);
  host.Received(
      2,
      proto::WeakSpotHit{
          .player = 2, .npc = 1, .record = 9, .drain = std::numeric_limits<float>::quiet_NaN()},
      kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours", "value.range", "value.range",
                                                "value.not-finite"});
  // Passed to a guest only for an NPC its game runs.
  auto guest = Guest();
  guest.Received(1, proto::HackTraced{.player = 3, .npc = 1}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});
  guest.Sent(1, proto::NpcSpawn{.npc = regions::MakeNpcId(2, 1)}, kSecond);
  guest.Received(
      1,
      proto::WeakSpotHit{.player = 3, .npc = regions::MakeNpcId(2, 1), .record = 9, .drain = 5.f},
      kSecond);
  CHECK(Rules(guest).empty());
  // An owner's health of an NPC with a flag this version does not know.
  guest.Received(1, proto::NpcSpawn{.npc = 1}, kSecond);
  guest.Received(1, proto::NpcHealth{.npc = 1, .health = 0.5f, .flags = proto::kNpcProtected},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NpcHealth{.npc = 1, .health = 0.5f, .flags = 4}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: ids nobody announced, ids used twice") {
  SUBCASE("a guest names an NPC the host never shared") {
    auto referee = Host();
    referee.Sent(0, proto::NpcSpawn{.npc = 5, .record = 10}, kSecond);
    referee.Received(2, proto::NpcStrike{.npc = 5, .damage = 10.f}, kSecond);
    CHECK(Rules(referee).empty());
    referee.Received(2, proto::NpcStrike{.npc = 6, .damage = 10.f}, kSecond);
    referee.Received(2, proto::NpcAction{.npc = 99, .kind = proto::NpcActionKind::Grab}, kSecond);
    CHECK(Rules(referee) == std::vector<std::string>(2, "ids.unknown-npc"));
    // An NPC that died is still a name both know (a late hit, a body).
    referee.Sent(0, proto::NpcGone{.npc = 5, .reason = proto::kGoneDead}, kSecond);
    referee.Received(2, proto::NpcAction{.npc = 5, .kind = proto::NpcActionKind::PickUp}, kSecond);
    CHECK(Rules(referee).empty());
    referee.Received(2, proto::Revive{.target = 9}, kSecond);
    referee.Received(2, proto::WorldItemTaken{.id = 4}, kSecond);
    CHECK(Rules(referee) == std::vector<std::string>{"ids.unknown-player", "ids.unknown-item"});
  }
  SUBCASE("the host reuses an NPC id, or talks of one it never announced") {
    auto referee = Guest();
    referee.Received(1, proto::NpcSpawn{.npc = 5, .record = 10}, kSecond);
    referee.Received(1, proto::NpcSpawn{.npc = 5, .record = 10}, kSecond); // a resync
    referee.Received(1, proto::NpcHealth{.npc = 5, .health = 0.5f}, kSecond);
    // Its new look (a boss's stage) is the same NPC.
    referee.Received(1, proto::NpcSpawn{.npc = 5, .record = 10, .appearance = 0x5A}, kSecond);
    CHECK(Rules(referee).empty());
    referee.Received(1, proto::NpcSpawn{.npc = 5, .record = 11}, kSecond);
    CHECK(Broke(referee, "ids.reused"));
    // Out of view and back (a link broke and formed again) is the same NPC.
    referee.Received(1, proto::NpcGone{.npc = 5, .reason = proto::kGoneAway}, kSecond);
    referee.Received(1, proto::NpcSpawn{.npc = 5, .record = 11}, kSecond);
    CHECK(Rules(referee).empty());
    referee.Received(1, proto::NpcGone{.npc = 5, .reason = proto::kGoneDead, .killer = 3}, kSecond);
    referee.Received(1, proto::NpcSpawn{.npc = 5, .record = 10}, kSecond);
    CHECK(Broke(referee, "ids.reused"));
    referee.Received(1, proto::NpcHealth{.npc = 8, .health = 0.5f}, kSecond);
    referee.Received(1, proto::NpcCue{.npc = 8, .player = 2, .cue = proto::NpcCueKind::CombatStart},
                     kSecond);
    referee.Received(1, proto::Held{.player = 7}, kSecond);
    CHECK(Rules(referee) ==
          std::vector<std::string>{"ids.unknown-npc", "ids.unknown-npc", "ids.unknown-player"});
    // Unreliable states may overtake the spawn they are about.
    referee.Received(1, proto::NpcStates{.seq = 1, .npcs = {{.npc = 12}}}, kSecond);
    referee.Received(1, proto::PlayerState{.player = 4, .seq = 1}, kSecond);
    CHECK(Rules(referee).empty());
  }
}

TEST_CASE("referee: one-shots that come twice") {
  auto referee = Guest();
  referee.Received(1, proto::QuestReward{.reward = 5, .quest = 9}, kSecond);
  referee.Received(1, proto::QuestReward{.reward = 5, .quest = 10}, kSecond);
  CHECK(Rules(referee).empty());
  referee.Received(1, proto::QuestReward{.reward = 5, .quest = 9}, 2 * kSecond);
  CHECK(Broke(referee, "oneshot.reward-twice"));

  referee.Received(1, proto::NpcSpawn{.npc = 5}, kSecond);
  referee.Received(1, proto::NpcGone{.npc = 5, .reason = proto::kGoneKnockedOut}, kSecond);
  referee.Received(1, proto::NpcGone{.npc = 5, .reason = proto::kGoneDead}, kSecond);
  referee.Received(1, proto::NpcGone{.npc = 5, .reason = proto::kGoneAway}, kSecond);
  CHECK(Rules(referee).empty());
  referee.Received(1, proto::NpcGone{.npc = 5, .reason = proto::kGoneDead}, kSecond);
  CHECK(Broke(referee, "oneshot.death-twice"));
  // An outcome never goes back: a dead (or disposed of) body is not
  // knocked out again, and a knock-out is said once.
  referee.Received(1, proto::NpcGone{.npc = 5, .reason = proto::kGoneKnockedOut}, kSecond);
  CHECK(Broke(referee, "authority.outcome-back"));
  referee.Received(1, proto::NpcSpawn{.npc = 6}, kSecond);
  referee.Received(1, proto::NpcGone{.npc = 6, .reason = proto::kGoneKnockedOut}, kSecond);
  CHECK(Rules(referee).empty());
  referee.Received(1, proto::NpcGone{.npc = 6, .reason = proto::kGoneKnockedOut}, kSecond);
  CHECK(Broke(referee, "oneshot.knockout-twice"));
  referee.Received(1, proto::NpcGone{.npc = 6, .reason = proto::kGoneDisposed}, kSecond);
  referee.Received(1, proto::NpcGone{.npc = 6, .reason = proto::kGoneKnockedOut}, kSecond);
  CHECK(Broke(referee, "authority.outcome-back"));

  referee.Received(1, proto::GameOver{1}, kSecond);
  referee.Received(1, proto::GameOver{1}, kSecond);
  CHECK(Broke(referee, "oneshot.gameover-twice"));

  // A state sent twice, or numbered backwards (ENet never delivers an older one).
  referee.Received(1, proto::PlayerState{.player = 3, .seq = 10}, kSecond);
  referee.Received(1, proto::PlayerState{.player = 3, .seq = 11}, kSecond);
  CHECK(Rules(referee).empty());
  referee.Received(1, proto::PlayerState{.player = 3, .seq = 11}, kSecond);
  CHECK(Broke(referee, "oneshot.seq-repeated"));

  // One stack, two takers.
  referee.Received(1, proto::WorldItem{.id = 3, .dropper = 3, .stacks = {{1, 0, 1}}}, kSecond);
  referee.Received(1, proto::WorldItemTaken{.id = 3, .stack = 0, .taker = 3}, kSecond);
  referee.Received(1, proto::WorldItemTaken{.id = 3, .stack = 0, .taker = 3}, kSecond);
  CHECK(Rules(referee).empty());
  referee.Received(1, proto::WorldItemTaken{.id = 3, .stack = 0, .taker = 1}, kSecond);
  CHECK(Broke(referee, "oneshot.item-taken-twice"));

  // The same hit, byte for byte, at once: a hint only (two pellets may match).
  const proto::PlayerHit hit{.player = 2, .npc = 5, .physical = 10.f};
  referee.Received(1, hit, 3 * kSecond);
  referee.Received(1, hit, 3 * kSecond + 1000);
  CHECK(Rules(referee).empty());
  CHECK(referee.Counts().at("oneshot.duplicate") == 1);

  auto host = Host();
  host.Received(2, proto::WorldItem{.token = 4, .stacks = {{1, 0, 1}}}, kSecond);
  host.Received(2, proto::WorldItem{.token = 5, .stacks = {{1, 0, 1}}}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::WorldItem{.token = 4, .stacks = {{1, 0, 1}}}, kSecond);
  CHECK(Broke(host, "oneshot.drop-twice"));
}

TEST_CASE("referee: a thrown object ends once (a knife may stick first)") {
  auto referee = Guest();
  // A knife of player 3: stuck in a wall, then picked up by its owner.
  referee.Received(1, proto::ThrowEnd{.player = 3, .id = 1, .how = proto::ThrowEndKind::Stuck},
                   kSecond);
  referee.Received(1, proto::ThrowEnd{.player = 3, .id = 1, .how = proto::ThrowEndKind::Gone},
                   2 * kSecond);
  // A grenade of player 3 and one of player 1 with the same number.
  referee.Received(1, proto::ThrowEnd{.player = 3, .id = 2, .how = proto::ThrowEndKind::Exploded},
                   kSecond);
  referee.Received(1, proto::ThrowEnd{.player = 1, .id = 2, .how = proto::ThrowEndKind::Exploded},
                   kSecond);
  CHECK(Rules(referee).empty());
  // The knife again, the grenade again: each a second end.
  referee.Received(1, proto::ThrowEnd{.player = 3, .id = 1, .how = proto::ThrowEndKind::Gone},
                   3 * kSecond);
  CHECK(Broke(referee, "oneshot.throw-end-twice"));
  referee.Received(1, proto::ThrowEnd{.player = 3, .id = 2, .how = proto::ThrowEndKind::Exploded},
                   3 * kSecond);
  CHECK(Broke(referee, "oneshot.throw-end-twice"));
  // A guest's own: stamped with its id by the host's referee.
  auto host = Host();
  host.Received(2, proto::ThrowEnd{.id = 7, .how = proto::ThrowEndKind::Stuck}, kSecond);
  host.Received(2, proto::ThrowEnd{.id = 7, .how = proto::ThrowEndKind::Stuck}, kSecond);
  CHECK(Broke(host, "oneshot.throw-end-twice"));
  // Numbers come back after a minute (a long session's counter): no finding.
  host.Received(3, proto::ThrowEnd{.id = 7, .how = proto::ThrowEndKind::Exploded}, kSecond);
  host.Received(3, proto::ThrowEnd{.id = 7, .how = proto::ThrowEndKind::Exploded}, 70 * kSecond);
  CHECK(Rules(host).empty());
}

TEST_CASE("referee: answers nobody asked for") {
  auto referee = Guest();
  referee.Received(1, proto::NpcSpawn{.npc = 5}, kSecond);
  referee.Sent(1, proto::NpcAction{.npc = 5, .kind = proto::NpcActionKind::Grab}, kSecond);
  referee.Received(1, proto::NpcActionReply{.npc = 5, .kind = proto::NpcActionKind::Grab}, kSecond);
  CHECK(Rules(referee).empty());
  referee.Received(1, proto::NpcActionReply{.npc = 5, .kind = proto::NpcActionKind::Grab}, kSecond);
  referee.Received(1, proto::WorldItem{.id = 3, .dropper = 3, .stacks = {{1, 0, 1}}}, kSecond);
  referee.Received(1, proto::WorldItemTaken{.id = 3, .stack = 0, .taker = 2}, kSecond);
  referee.Received(1, proto::Pong{.pingSentUs = 77}, kSecond);
  CHECK(Rules(referee) == std::vector<std::string>(3, "reply.unasked"));

  // A grab on an NPC the host said dead must be refused.
  referee.Received(1, proto::NpcGone{.npc = 5, .reason = proto::kGoneDead}, kSecond);
  referee.Sent(1, proto::NpcAction{.npc = 5, .kind = proto::NpcActionKind::Grab}, 3 * kSecond);
  referee.Received(1,
                   proto::NpcActionReply{.npc = 5,
                                         .kind = proto::NpcActionKind::Grab,
                                         .accepted = false,
                                         .reason = proto::kRefusedGone},
                   3 * kSecond);
  CHECK(Rules(referee).empty());
  referee.Sent(1, proto::NpcAction{.npc = 5, .kind = proto::NpcActionKind::Grab}, 4 * kSecond);
  referee.Received(
      1, proto::NpcActionReply{.npc = 5, .kind = proto::NpcActionKind::Grab, .accepted = true},
      4 * kSecond);
  CHECK(Broke(referee, "authority.accepted-on-dead"));
}

TEST_CASE("referee: epochs") {
  auto host = Host();
  // Our world is rebuilt: each guest owes its word that it saw it.
  host.Sent(0,
            proto::Epoch{.player = 1, .epoch = 2, .seenHost = 2, .reason = proto::kEpochFastTravel},
            kSecond);
  host.Received(2, proto::Epoch{.epoch = 1, .seenHost = 2}, kSecond + 1000);
  host.Received(3, proto::PlayerState{.seq = 1}, 9 * kSecond + kSecond / 2,
                9 * kSecond + kSecond / 2);
  host.Tick(10 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"epoch.unacknowledged"});
  CHECK(host.Counts().at("epoch.unacknowledged") == 1); // player 3 only
  host.Received(2, proto::Epoch{.epoch = 3, .seenHost = 2, .reason = proto::kEpochFastTravel},
                11 * kSecond);
  host.Received(2, proto::Epoch{.epoch = 2, .seenHost = 2, .reason = proto::kEpochFastTravel},
                12 * kSecond);
  host.Received(2, proto::Epoch{.epoch = 2, .seenHost = 5}, 12 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"epoch.backwards", "epoch.unknown"});

  auto guest = Guest();
  guest.Received(1, proto::Epoch{.player = 1, .epoch = 3}, kSecond);
  guest.Received(1, proto::Digest{.epoch = 2}, kSecond);
  CHECK(Broke(guest, "epoch.backwards"));
}

TEST_CASE("referee: a game whose link died as we rebuilt owes no word of our epoch") {
  // sim-fuzz --players 4, seed 7019: nothing heard of a guest since just
  // before our epoch, its leave seen 8 s later.
  auto host = Host();
  host.Received(3, proto::PlayerState{.seq = 1}, kSecond - 1000, kSecond - 1000);
  host.Sent(0,
            proto::Epoch{.player = 1, .epoch = 2, .seenHost = 2, .reason = proto::kEpochFastTravel},
            kSecond);
  host.Received(2, proto::Epoch{.epoch = 1, .seenHost = 2}, kSecond + 1000);
  host.Tick(10 * kSecond);
  CHECK(Rules(host).empty());
  // Talking again and still silent about it: told.
  host.Received(3, proto::PlayerState{.seq = 2}, 11 * kSecond, 11 * kSecond);
  host.Tick(11 * kSecond + 1000);
  CHECK(Rules(host) == std::vector<std::string>{"epoch.unacknowledged"});
}

TEST_CASE("referee: rates, sizes and values") {
  auto referee = Host();
  std::uint64_t now = kSecond;
  // 30 states a second: within budget.
  for (std::uint32_t i = 1; i <= 150; ++i, now += kSecond / 30)
    referee.Received(2, proto::PlayerState{.seq = i}, now, now);
  CHECK(Rules(referee).empty());
  // 300 a second: over it, said once.
  for (std::uint32_t i = 200; i <= 1200; ++i, now += kSecond / 300)
    referee.Received(2, proto::PlayerState{.seq = i}, now, now);
  CHECK(Rules(referee) == std::vector<std::string>{"rate.over-budget"});

  const float nan = std::numeric_limits<float>::quiet_NaN();
  referee.Received(3, proto::PlayerState{.seq = 1, .position = {nan, 0.f, 0.f}}, now, now);
  referee.Received(3, proto::NpcStrike{.npc = 1, .damage = -5.f}, now);
  CHECK(Rules(referee) ==
        std::vector<std::string>{"value.not-finite", "value.range", "ids.unknown-npc"});
  // A strike says known flags only (kStrikeLeftHand, v16: the off hand).
  referee.Received(3, proto::NpcStrike{.npc = 1, .damage = 5.f, .flags = proto::kStrikeLeftHand},
                   now);
  CHECK_FALSE(Broke(referee, "value.range"));
  // (1024 is kStrikeByNpc since v52, 2048 and 4096 a device's and a
  // vehicle's since v53: the first unknown flag is 8192.)
  referee.Received(3, proto::NpcStrike{.npc = 1, .damage = 5.f, .flags = 8192}, now);
  CHECK(Broke(referee, "value.range"));
  // A state made on another clock.
  referee.Received(3, proto::PlayerState{.seq = 2, .timeUs = now - 9 * kSecond}, now, now);
  CHECK(Broke(referee, "value.clock"));
  {
    // A reliable one may come late by its resends (sim-fuzz --players 4,
    // seed 7019: an NpcShotAt 3 s behind across two chaos links), never
    // early; past the session's timeout it was not resent, it was made late.
    const auto at = 20 * kSecond;
    auto late = Guest();
    late.Received(1, proto::NpcSpawn{.npc = 1}, kSecond);
    late.Received(1, proto::NpcShotAt{.player = 2, .npc = 1, .timeUs = at - 4 * kSecond}, at, at);
    CHECK_FALSE(Broke(late, "value.clock"));
    auto early = Guest();
    early.Received(1, proto::NpcSpawn{.npc = 1}, kSecond);
    early.Received(1, proto::NpcShotAt{.player = 2, .npc = 1, .timeUs = at + 4 * kSecond}, at, at);
    CHECK(Broke(early, "value.clock"));
    auto stale = Guest();
    stale.Received(1, proto::NpcSpawn{.npc = 1}, kSecond);
    stale.Received(1, proto::NpcShotAt{.player = 2, .npc = 1, .timeUs = at - 9 * kSecond}, at, at);
    CHECK(Broke(stale, "value.clock"));
  }

  for (int i = 0; i < 7; ++i)
    referee.Received(3, proto::ResyncRequest{proto::kDomainNpcs}, now + i * 1000);
  CHECK(referee.Counts().at("rate.over-budget") == 2);
  CHECK(referee.Counts().at("digest.resync-loop") == 1);

  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 1}, kSecond);
  guest.Received(1, proto::NpcHealth{.npc = 1, .health = 1.5f}, kSecond);
  CHECK(Broke(guest, "value.range"));

  // A smart gun's guided round says what it is in known flags only (v13).
  guest.Received(1,
                 proto::NpcShotAt{.player = 2,
                                  .npc = 1,
                                  .timeUs = kSecond,
                                  .flags = proto::kShotAtSmart | proto::kShotAtTracked},
                 kSecond, kSecond);
  CHECK(Rules(guest).empty());
  // A grab handed to us (v42): a known flag too.
  guest.Received(
      1,
      proto::NpcShotAt{.player = 2, .npc = 1, .timeUs = kSecond + 2, .flags = proto::kShotAtMelee},
      kSecond, kSecond);
  CHECK(Rules(guest).empty());
  // One its owner's sweep decided (v56): known, with the melee flag only.
  guest.Received(1,
                 proto::NpcShotAt{.player = 2,
                                  .npc = 1,
                                  .timeUs = kSecond + 3,
                                  .flags = proto::kShotAtMelee | proto::kShotAtLanded},
                 kSecond, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(
      1,
      proto::NpcShotAt{.player = 2, .npc = 1, .timeUs = kSecond + 4, .flags = proto::kShotAtLanded},
      kSecond, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1, proto::NpcShotAt{.player = 2, .npc = 1, .timeUs = kSecond + 1, .flags = 16},
                 kSecond, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  // A V's ricochet and its charge: a real place, a known step.
  guest.Received(1, proto::Cue{.player = 3, .seq = 1, .kind = proto::CueKind::Ricochet}, kSecond);
  guest.Received(1,
                 proto::Cue{.player = 3,
                            .seq = 2,
                            .kind = proto::CueKind::Charge,
                            .arg = proto::kChargeFull,
                            .at = {1.f, 0.f, 0.f}},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::Cue{.player = 3, .seq = 3, .kind = proto::CueKind::Charge, .arg = 9},
                 kSecond);
  guest.Received(
      1, proto::Cue{.player = 3, .seq = 4, .kind = proto::CueKind::Ricochet, .at = {nan, 0.f, 0.f}},
      kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range", "value.not-finite"});
  // Dual wielding (v16): a charge names its hand, the right or the left; the
  // left hand's hit is a strike with its flag, and no flag is unknown.
  guest.Received(1,
                 proto::Cue{.player = 3,
                            .seq = 5,
                            .kind = proto::CueKind::Charge,
                            .arg = proto::kChargeCharging,
                            .at = {0.5f, proto::kChargeLeftHand, 0.f}},
                 kSecond);
  guest.Received(1,
                 proto::Cue{.player = 3,
                            .seq = 6,
                            .kind = proto::CueKind::Trace,
                            .arg = proto::kTraceLeftHand,
                            .at = {1.f, 2.f, 3.f}},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1,
                 proto::Cue{.player = 3,
                            .seq = 7,
                            .kind = proto::CueKind::Charge,
                            .arg = proto::kChargeCharging,
                            .at = {0.5f, 2.f, 0.f}},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: a hit a V took is that V's game's word, on its body, by someone known") {
  const float nan = std::numeric_limits<float>::quiet_NaN();
  // Guest: another player's V was hit by a shared NPC, by us, by nobody known.
  auto guest = Guest();
  guest.Received(1,
                 proto::HitTaken{.player = 3,
                                 .by = proto::HitBy::Npc,
                                 .attacker = 7,
                                 .attackType = 10,
                                 .zone = 8,
                                 .offset = {0.f, 0.f, 0.5f},
                                 .direction = {1.f, 0.f, 0.f}},
                 kSecond);
  guest.Received(1, proto::HitTaken{.player = 3, .by = proto::HitBy::Player, .attacker = 2},
                 kSecond);
  guest.Received(1, proto::HitTaken{.player = 1}, kSecond);
  CHECK(Rules(guest).empty());
  // Never our own back; a player never in the session; off the body; no real way.
  guest.Received(1, proto::HitTaken{.player = 2}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  guest.Received(1, proto::HitTaken{.player = 3, .by = proto::HitBy::Player, .attacker = 6},
                 kSecond);
  // (An unreliable word may overtake the roster that brings its player:
  // told once no roster named it for 2 s.)
  CHECK(Rules(guest).empty());
  guest.Tick(kSecond + 2'500'000);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-player"});
  guest.Received(1, proto::HitTaken{.player = 3, .offset = {0.f, 9.f, 0.f}}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1, proto::HitTaken{.player = 3, .direction = {nan, 0.f, 0.f}}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.not-finite"});
  // An attacker named for nobody, a flag this version does not know.
  guest.Received(1, proto::HitTaken{.player = 3, .attacker = 7}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1, proto::HitTaken{.player = 3, .flags = 16}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});

  // Host: a guest tells its own V's hits, in its own name only.
  auto host = Host();
  host.Received(2, proto::HitTaken{.by = proto::HitBy::Player, .attacker = 3}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::HitTaken{.player = 3}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours"});
}

TEST_CASE("referee: resync requests are budgeted at the pace of the endpoint's digests") {
  // A test's timings, a digest every 100 ms: a guest may ask after each one
  // (7 in 10 s with a third of everything lost was called over budget, the
  // game's 6, in regions_endpoint_test).
  const auto port = test::NextPort();
  std::string error;
  auto host =
      Endpoint::Host({"host"}, port, error, Timing{.digest = 100ms, .resyncCooldown = 200ms});
  REQUIRE_MESSAGE(host, error);
  Referee referee(true);
  referee.Attach(*host);
  referee.Sent(2, proto::Welcome{.you = 2, .host = 1}, kSecond);
  referee.Sent(0, proto::Roster{{{1, "us", {}}, {2, "a", {}}}}, kSecond);
  auto now = kSecond;
  for (int i = 0; i < 100; ++i, now += kSecond / 10)
    referee.Received(2, proto::ResyncRequest{proto::kDomainNpcs}, now);
  CHECK_FALSE(referee.Counts().contains("rate.over-budget"));
  // Ten times faster than its digests come: over it.
  for (int i = 0; i < 300; ++i, now += kSecond / 100)
    referee.Received(2, proto::ResyncRequest{proto::kDomainNpcs}, now);
  CHECK(referee.Counts().contains("rate.over-budget"));
}

TEST_CASE("referee: a V's noises and its throws' paths: in its own name, sane, not a flood") {
  auto referee = Host();
  std::uint64_t now = kSecond;
  // Footsteps four times a second and a grenade's path beside them: fine.
  for (int i = 0; i < 12; ++i, now += kSecond / 4) {
    referee.Received(2, proto::Noise{.stim = 26}, now);
    referee.Received(
        2, proto::ThrowPath{.id = 1, .position = {1.f, 2.f, 3.f}, .velocity = {0.f, 8.f, 2.f}},
        now);
  }
  CHECK(Rules(referee).empty());
  // In another player's name; a speed nothing thrown has; not a stimulus.
  referee.Received(2, proto::ThrowPath{.player = 3, .id = 1}, now);
  CHECK(Rules(referee) == std::vector<std::string>{"authority.not-yours"});
  referee.Received(3, proto::ThrowPath{.id = 1, .velocity = {0.f, 900.f, 0.f}}, now);
  referee.Received(3, proto::Noise{.stim = 99}, now);
  const float nan = std::numeric_limits<float>::quiet_NaN();
  referee.Received(3, proto::ThrowPath{.id = 1, .position = {nan, 0.f, 0.f}}, now);
  CHECK(Rules(referee) ==
        std::vector<std::string>{"value.range", "value.range", "value.not-finite"});
  // A footstep every frame (ungated): over its budget, said once.
  for (int i = 0; i < 400; ++i, now += kSecond / 120)
    referee.Received(2, proto::Noise{.stim = 25}, now);
  CHECK(Rules(referee) == std::vector<std::string>{"rate.over-budget"});
}

TEST_CASE("referee: a waypoint, a tracked objective included, is its player's, a real place") {
  using Kind = proto::WaypointKind;
  auto host = Host();
  host.Received(2, proto::Waypoint{.player = 2, .kind = Kind::Objective, .position = {1, 2, 3}},
                kSecond);
  host.Received(3, proto::Waypoint{.kind = Kind::Pin, .position = {4, 5, 6}}, kSecond);
  host.Received(3, proto::Waypoint{.player = 3}, kSecond);
  CHECK(Rules(host).empty());
  // Not in another's name, a kind this version knows, a place that is one.
  host.Received(2, proto::Waypoint{.player = 3, .kind = Kind::Objective}, kSecond);
  host.Received(2, proto::Waypoint{.kind = static_cast<Kind>(4)}, kSecond);
  host.Received(2,
                proto::Waypoint{.kind = Kind::Objective,
                                .position = {std::numeric_limits<float>::quiet_NaN(), 0.f, 0.f}},
                kSecond);
  CHECK(Rules(host) ==
        std::vector<std::string>{"authority.not-yours", "value.range", "value.not-finite"});

  // The host's own objective and a guest's, relayed: anyone's may be shared.
  auto guest = Guest();
  guest.Received(1, proto::Waypoint{.player = 1, .kind = Kind::Objective, .position = {1, 2, 3}},
                 kSecond);
  guest.Received(1, proto::Waypoint{.player = 3, .kind = Kind::Objective, .position = {7, 8, 9}},
                 kSecond);
  CHECK(Rules(guest).empty());
}

TEST_CASE("referee: a hold of a player's old game ends when a new game of it comes back") {
  // Pass 5: a game back under its old id before its link timed out (the
  // host's takeover) kept its old game's grabs: the NPC stayed in a grab, or
  // on the puppet's shoulder, nobody's game would ever end.
  auto guest = Guest();
  guest.Received(1, proto::Epoch{.player = 3, .epoch = 1, .reason = proto::kEpochJoin}, kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = 1}, kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = 2}, kSecond);
  guest.Received(1, proto::NpcHold{.npc = 1, .player = 3, .how = proto::NpcHoldKind::Carried},
                 2 * kSecond);
  guest.Received(1, proto::NpcHold{.npc = 2, .player = 3, .how = proto::NpcHoldKind::Carried},
                 2 * kSecond);
  // Back: its join epoch again. The host frees npc 1 at once; npc 2 never.
  guest.Received(1, proto::NpcHold{.npc = 1}, 5 * kSecond);
  guest.Received(1, proto::Epoch{.player = 3, .epoch = 1, .reason = proto::kEpochJoin},
                 5 * kSecond);
  guest.Tick(6 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Tick(8 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"stuck.after-return"});
  // Its new game's own hold is its own.
  guest.Received(1, proto::NpcHold{.npc = 1, .player = 3, .how = proto::NpcHoldKind::Carried},
                 9 * kSecond);
  guest.Tick(12 * kSecond);
  CHECK(Rules(guest).empty());
}

TEST_CASE("referee: a leaver's last word may cross our join, not one long after") {
  // sim-fuzz --mix, seed 105644: we came as player 5 as player 3 left.
  const auto play = [](proto::PlayerId by, std::uint64_t atUs) {
    Referee::Options options;
    options.limits.digestSilenceUs = 1'000'000 * kSecond;
    Referee guest(false, options);
    guest.Received(0, proto::Welcome{.you = 5, .host = 1}, kSecond);
    guest.Received(1, proto::Roster{{{1, "host", {}}, {4, "other", {}}, {5, "us", {}}}}, kSecond);
    guest.Received(1, proto::Vitals{.player = by}, atUs);
    return Rules(guest);
  };
  CHECK(play(3, kSecond + 300'000).empty());
  CHECK(play(3, 9 * kSecond) == std::vector<std::string>{"ids.unknown-player"});
  CHECK(play(6, kSecond + 300'000) == std::vector<std::string>{"ids.unknown-player"});
}

TEST_CASE("referee: the host frees a leaver's hold as our word that the NPC died crosses it") {
  // sim-fuzz --mix, seed 95280: player 3 held our NPC; it died; the host,
  // which had not heard so yet, freed what player 3's old game held.
  const auto ours = regions::MakeNpcId(2, 1);
  const auto play = [&](std::uint64_t freedUs) {
    auto guest = Guest();
    guest.Sent(1, proto::NpcSpawn{.npc = ours, .record = 1}, kSecond);
    guest.Sent(1, proto::NpcHold{.npc = ours, .player = 3, .how = proto::NpcHoldKind::Carried},
               2 * kSecond);
    guest.Sent(1, proto::NpcGone{.npc = ours, .reason = proto::kGoneDead}, 3 * kSecond);
    guest.Sent(1, proto::NpcHold{.npc = ours}, 3 * kSecond);
    guest.Received(1, proto::NpcHold{.npc = ours}, freedUs);
    return Rules(guest);
  };
  CHECK(play(3 * kSecond + 60'000).empty());
  CHECK(play(12 * kSecond) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: states held and never released") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 1}, kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = 2}, kSecond);
  guest.Received(1, proto::NpcHold{.npc = 1, .player = 3, .how = proto::NpcHoldKind::Takedown},
                 kSecond);
  guest.Received(1, proto::NpcHold{.npc = 2, .player = 3, .how = proto::NpcHoldKind::Carried},
                 kSecond);
  guest.Received(
      1, proto::TimeEffect{.player = 1, .abilities = proto::kTimeSandevistan, .scale = 0.3f},
      kSecond);
  guest.Tick(20 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Tick(40 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"stuck.hold"});
  // The holder leaves: the host frees what it held at once.
  guest.Received(1, proto::Roster{{{1, "host", {}}, {2, "us", {}}}}, 50 * kSecond);
  guest.Tick(51 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Tick(53 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"stuck.after-leave"}); // the carried body
  guest.Tick(200 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"stuck.time-effect"});
  // Ended in time: nothing.
  guest.Received(
      1, proto::TimeEffect{.player = 3, .abilities = proto::kTimeSandevistan, .scale = 0.3f},
      200 * kSecond);
  guest.Received(1, proto::TimeEffect{.player = 3}, 210 * kSecond);
  guest.Tick(500 * kSecond);
  CHECK(Rules(guest).empty());

  auto host = Host();
  host.Received(2, proto::Vitals{.life = proto::Life::Down}, kSecond);
  host.Received(3, proto::Revive{.target = 2, .step = proto::ReviveStep::Start}, 2 * kSecond);
  host.Tick(20 * kSecond);
  CHECK(Rules(host).empty());
  host.Tick(40 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"stuck.revive"});
  // A V that is down holds no weapon; one that is up is not revived.
  host.Received(2, proto::Shot{.seq = 1, .effect = 16}, 41 * kSecond);
  host.Received(3, proto::Revive{.target = 1, .step = proto::ReviveStep::Start}, 41 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.revive-not-down"});
  // (Its shots ride another channel than its way up, which may come after
  // them, seed 6019: told when they go on a reliable word's lag.)
  host.Received(2, proto::Shot{.seq = 2, .effect = 16}, 44 * kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::Shot{.seq = 3, .effect = 16}, 46 * kSecond + 100'000);
  CHECK(Rules(host) == std::vector<std::string>{"authority.acting-while-down"});
  // Up again, its Vitals after its first shots: nothing.
  host.Received(2, proto::Vitals{.life = proto::Life::Up}, 50 * kSecond);
  host.Received(2, proto::Vitals{.life = proto::Life::Out}, 60 * kSecond);
  host.Received(2, proto::Shot{.seq = 4, .effect = 16}, 70 * kSecond);
  host.Received(2, proto::Vitals{.life = proto::Life::Up}, 70 * kSecond + 300'000);
  host.Received(2, proto::Shot{.seq = 5, .effect = 16}, 76 * kSecond);
  CHECK(Rules(host).empty());
}

TEST_CASE("referee: a vehicle moved from someone else's seat") {
  auto host = Host();
  host.Received(2, proto::Seat{.vehicle = 9, .seat = 1}, kSecond); // its own car
  host.Received(2, proto::VehicleState{.seq = 1}, 5 * kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::Seat{.vehicle = 9, .seat = 2, .owner = 3}, 6 * kSecond);
  host.Received(2, proto::VehicleState{.seq = 2}, 6 * kSecond + 1000); // still in flight
  CHECK(Rules(host).empty());
  // Its next seat (the Event channel) may come after the states that follow
  // it (the State channel): a Seat lost and sent again (seed 7024).
  host.Received(2, proto::VehicleState{.seq = 3}, 9 * kSecond);
  host.Received(2, proto::VehicleState{.seq = 4}, 10 * kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::Seat{.vehicle = 9, .seat = 1}, 10 * kSecond + 1000); // its own again
  host.Received(2, proto::VehicleState{.seq = 5}, 11 * kSecond);
  CHECK(Rules(host).empty());
  // ...but not for longer than a reliable word can lag.
  host.Received(2, proto::Seat{.vehicle = 9, .seat = 2, .owner = 3}, 12 * kSecond);
  host.Received(2, proto::VehicleState{.seq = 6}, 15 * kSecond);
  host.Received(2, proto::VehicleState{.seq = 7}, 19 * kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::VehicleState{.seq = 8}, 20 * kSecond + 1000);
  CHECK(Broke(host, "authority.vehicle-not-yours"));
}

TEST_CASE("referee: digests that never agree again") {
  auto guest = Guest(true);
  proto::Digest hosts{.epoch = 1, .npcs = 5}, ours{.epoch = 1, .npcs = 6};
  for (std::uint64_t t = 1; t <= 18; t += 3)
    guest.Received(1, hosts, t * kSecond, 0, &ours);
  CHECK(Rules(guest).empty());
  // Healed, then apart again: the clock starts anew.
  guest.Received(1, hosts, 20 * kSecond, 0, &hosts);
  for (std::uint64_t t = 21; t <= 39; t += 3)
    guest.Received(1, hosts, t * kSecond, 0, &ours);
  CHECK(Rules(guest).empty());
  guest.Received(1, hosts, 45 * kSecond, 0, &ours);
  CHECK(Rules(guest) == std::vector<std::string>{"digest.diverged"});
  // ...and a host that stops checking.
  guest.Tick(60 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Tick(70 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"rate.digest-silent"});
}

TEST_CASE("referee: a clean session over loopback breaks no rule") {
  const auto port = test::NextPort();
  std::string error;
  const Timing fast{.digest = 200ms, .resyncCooldown = 400ms};
  auto host = Endpoint::Host({"host"}, port, error, fast);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, fast);
  REQUIRE_MESSAGE(guest, error);
  Referee atHost(true), atGuest(false);
  atHost.Attach(*host);
  atGuest.Attach(*guest);

  const auto deadline = std::chrono::steady_clock::now() + 1500ms;
  auto nextSend = std::chrono::steady_clock::now();
  std::uint32_t tick = 0;
  bool spawned = false, asked = false, answered = false;
  while (std::chrono::steady_clock::now() < deadline) {
    // The host's game answers the guest's grab once it heard it (an answer
    // to nothing asked is not said).
    for (const auto &event : host->Update(1ms))
      if (const auto *by = std::get_if<events::NpcActionBy>(&event); by && !answered) {
        answered = true;
        host->SendNpcActionReply(by->action.player,
                                 {.npc = 1, .kind = proto::NpcActionKind::Grab, .accepted = true});
        host->SendNpcHold({.npc = 1, .player = 2, .how = proto::NpcHoldKind::Grappled});
        host->BumpEpoch(proto::kEpochFastTravel);
      }
    guest->Update(1ms);
    atHost.Tick();
    atGuest.Tick();
    // 50 states a second, as a game sends them.
    if (!guest->IsJoined() || std::chrono::steady_clock::now() < nextSend)
      continue;
    nextSend += 20ms;
    ++tick;
    if (!spawned) {
      spawned = true;
      host->SetWorld({.gameTimeSeconds = 3600});
      host->SendNpcSpawn({.npc = 1, .record = 7});
      host->SendNpcHealth({.npc = 1, .health = 1.f});
      host->SetLocalHeld({.right = 5});
      guest->SetLocalVitals({});
    }
    host->SendLocalState({.position = {static_cast<float>(tick), 0.f, 0.f}});
    guest->SendLocalState({.position = {0.f, static_cast<float>(tick), 0.f}});
    if (tick % 5 == 0)
      host->SendNpcStates({.npcs = {{.npc = 1}}});
    if (tick == 20 && !asked) {
      asked = true;
      guest->SendCombat(proto::NpcStrike{.npc = 1, .damage = 10.f});
      guest->SendNpcAction({.npc = 1, .kind = proto::NpcActionKind::Grab});
    }
  }
  REQUIRE(asked);
  REQUIRE(answered);
  for (auto *referee : {&atHost, &atGuest})
    for (const auto &finding : referee->Take())
      FAIL_CHECK(finding.Line());
  CHECK(atHost.Violations() == 0);
  CHECK(atGuest.Violations() == 0);

  // What the run touched, and what it never did.
  sim::Coverage coverage;
  coverage.Declare("npc.grab");
  coverage.Declare("npc.throw");
  coverage.Hit("npc.grab");
  coverage.Messages(atHost.SentCounts(), atHost.ReceivedCounts());
  CHECK(coverage.FeaturesHit() == 1);
  CHECK(coverage.Missed() == std::vector<std::string>{"npc.throw"});
  const auto never = coverage.NeverSeen();
  CHECK(std::ranges::find(never, "NpcStrike") == never.end());
  CHECK(std::ranges::find(never, "QuestReward") != never.end());
  CHECK(coverage.Report().size() == 5);
}

TEST_CASE("referee: every message has its speaker, and the other side may not say it") {
  constexpr auto kinds = std::variant_size_v<proto::Message>;
  const auto message = [](std::size_t index) {
    return [&]<std::size_t... I>(std::index_sequence<I...>) {
      proto::Message out;
      ((index == I
            ? (out = proto::Message(std::variant_alternative_t<I, proto::MessageVariant>{}), 0)
            : 0),
       ...);
      return out;
    }(std::make_index_sequence<kinds>{});
  };
  std::size_t hosts = 0, guests = 0;
  for (std::size_t i = 0; i < kinds; ++i) {
    CAPTURE(sim::MessageName(i));
    if (sim::SpeakerOf(i) == sim::Speaker::Host) {
      ++hosts;
      auto referee = Host();
      referee.Received(2, message(i), kSecond);
      CHECK(Broke(referee, "authority.host-only"));
    } else if (sim::SpeakerOf(i) == sim::Speaker::Guest) {
      ++guests;
      auto referee = Guest();
      referee.Received(1, message(i), kSecond);
      CHECK(Broke(referee, "authority.guest-only"));
    }
  }
  CHECK(hosts > 0);
  CHECK(guests > 0);
}

TEST_CASE("referee: an NPC seated in a shared world vehicle names the vehicle, not a player") {
  auto referee = Guest();
  referee.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  referee.Received(
      1, proto::NpcSeat{.npc = 7, .owner = proto::TrafficSeatOwner(proto::MakeTrafficId(1, 1))},
      kSecond);
  CHECK(Rules(referee).empty());
  // Its area owner must still be a player of the session.
  referee.Received(
      1, proto::NpcSeat{.npc = 7, .owner = proto::TrafficSeatOwner(proto::MakeTrafficId(9, 1))},
      kSecond);
  CHECK(Rules(referee) == std::vector<std::string>{"ids.unknown-player"});
}

TEST_CASE("referee: a scene's props, camera and rig poses are the host's, about what it shares") {
  auto host = Host();
  host.Received(2, proto::SceneProp{.play = 1, .prop = 1, .record = 5, .holder = 7}, kSecond);
  host.Received(2, proto::SceneCamera{.play = 1, .fov = 60.f}, kSecond);
  host.Received(2, proto::RigPose{.npc = 7, .bones = 4}, kSecond);
  host.Received(2, proto::RigTracks{.npc = 7, .tracks = 4}, kSecond);
  host.Received(2, proto::ScenePlace{.play = 1, .prop = 2, .entity = 5}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>(5, "authority.host-only"));

  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 10}, kSecond);
  guest.Received(1, proto::SceneProp{.play = 1, .prop = 1, .record = 5, .holder = 7}, kSecond);
  guest.Received(1, proto::SceneProp{.play = 1, .prop = 1, .record = 5, .holderPlayer = 3},
                 kSecond);
  guest.Received(1, proto::SceneProp{.play = 1, .prop = 1, .flags = proto::kPropGone}, kSecond);
  CHECK(Rules(guest).empty());
  // Held by an NPC nobody announced, by a player who never was.
  guest.Received(1, proto::SceneProp{.play = 1, .prop = 2, .record = 5, .holder = 99}, kSecond);
  guest.Received(1, proto::SceneProp{.play = 1, .prop = 3, .record = 5, .holderPlayer = 9},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc", "ids.unknown-player"});
  // A view that is not a number.
  guest.Received(1,
                 proto::SceneCamera{.play = 1,
                                    .position = {std::numeric_limits<float>::infinity(), 0.f, 0.f},
                                    .fov = 60.f},
                 kSecond);
  CHECK(Broke(guest, "value.not-finite"));
}

TEST_CASE("referee: a scene's section, grips and picture are the host's, in range, never early") {
  auto host = Host();
  host.Received(2, proto::SceneSection{.play = 1, .section = 5, .sinceUs = 1}, kSecond);
  host.Received(2, proto::SceneGrip{.play = 1, .prop = 1}, kSecond);
  host.Received(2, proto::SceneLook{.play = 1, .fade = proto::kFadeIn}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>(3, "authority.host-only"));

  auto guest = Guest();
  guest.Received(1, proto::SceneSection{.play = 1, .section = 5, .sinceUs = 1}, kSecond);
  guest.Received(1, proto::SceneGrip{.play = 1, .prop = 1, .offset = {0.05f, 0.f, 0.f}}, kSecond);
  guest.Received(1, proto::SceneLook{.play = 1, .fade = proto::kFadeOut, .fadeSeconds = 1.f},
                 kSecond);
  CHECK(Rules(guest).empty());
  // A grip beyond a hand; a turn that is not a number; a fade nobody knows.
  guest.Received(1, proto::SceneGrip{.play = 1, .prop = 1, .offset = {0.f, 0.f, 2.f}}, kSecond);
  CHECK(Broke(guest, "value.range"));
  guest.Received(
      1,
      proto::SceneGrip{.play = 1,
                       .prop = 1,
                       .rotation = {std::numeric_limits<float>::quiet_NaN(), 0.f, 0.f, 1.f}},
      kSecond);
  CHECK(Broke(guest, "value.not-finite"));
  guest.Received(1, proto::SceneLook{.play = 1, .fade = 7}, kSecond);
  CHECK(Broke(guest, "value.range"));
}

TEST_CASE("referee: the death ledger is stamped by the host, reported by an NPC's owner") {
  // A guest hears deaths the host stamped: once each, the order never changing.
  auto guest = Guest();
  const proto::NpcDeath first{.entity = 0xA, .record = 1, .by = 3, .order = 1, .timeUs = 5};
  guest.Received(1, first, kSecond);
  guest.Received(1, first, 2 * kSecond); // a resync says the same again
  CHECK(Rules(guest).empty());
  auto moved = first;
  moved.order = 2;
  guest.Received(1, moved, 3 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ledger.changed"});
  // A knock-out becomes a death once, stamped anew; never back.
  const proto::NpcDeath down{
      .entity = 0xD, .flags = proto::kDeathKnockedOut, .by = 3, .order = 4, .timeUs = 5};
  auto killed = down;
  killed.flags = 0;
  killed.order = 5;
  guest.Received(1, down, kSecond);
  guest.Received(1, killed, kSecond);
  guest.Received(1, killed, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, down, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ledger.changed"});
  // Never an unstamped report passed on. One by a player that left before
  // we joined is fine.
  guest.Received(1, proto::NpcDeath{.npc = 7, .entity = 0xB}, 3 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.guest-only"});
  guest.Received(1, proto::NpcDeath{.entity = 0xC, .by = 9, .order = 3}, 3 * kSecond);
  CHECK(Rules(guest).empty());

  // The host hears reports: of an NPC the sender runs, never stamped.
  auto host = Host();
  const auto theirs = regions::MakeNpcId(2, 1);
  host.Received(2, proto::NpcSpawn{.npc = theirs, .record = 1}, kSecond);
  host.Received(2, proto::NpcPlaced{.npc = theirs, .entity = 0xA}, kSecond);
  host.Received(2, proto::NpcDeath{.npc = theirs, .entity = 0xA}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(3, proto::NpcDeath{.npc = theirs, .entity = 0xA}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});
  host.Received(3, proto::NpcPlaced{.npc = theirs, .entity = 0xD}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});
  host.Received(2, first, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only"});
}

TEST_CASE("referee: a ledger death's body at rest is the host's, of a death the ledger holds") {
  auto guest = Guest();
  const proto::DeathPose pose{
      .entity = 0xA, .position = {1.f, 2.f, 3.f}, .bodies = {{.rotation = {0, 0, 0, 32767}}}};
  // Before its death: no such death of the ledger.
  guest.Received(1, pose, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ledger.unknown-pose"});
  guest.Received(1, proto::NpcDeath{.entity = 0xA, .record = 1, .by = 3, .order = 1}, kSecond);
  guest.Received(1, pose, 2 * kSecond);
  guest.Received(1, pose, 3 * kSecond); // a late join's, the same again
  CHECK(Rules(guest).empty());
  // A guest never says one.
  auto host = Host();
  host.Received(2, pose, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only"});
}

TEST_CASE("referee: the host's save load forgets the ledger before it; a later kill is new") {
  auto guest = Guest();
  const proto::NpcDeath first{.entity = 0xA, .record = 1, .by = 1, .order = 1, .timeUs = 5};
  const proto::NpcDeath second{.entity = 0xB, .record = 1, .by = 3, .order = 2, .timeUs = 6};
  guest.Received(1, first, kSecond);
  guest.Received(1, second, kSecond);
  guest.Received(1, proto::WorldRewound{.loads = 1, .deaths = 2}, 2 * kSecond);
  // Said again (a resync, a late join): the same load.
  guest.Received(1, proto::WorldRewound{.loads = 1, .deaths = 2}, 2 * kSecond);
  CHECK(Rules(guest).empty());
  // The NPC its new world runs again, killed again: a new number, no change.
  auto again = first;
  again.order = 3;
  again.by = 3;
  guest.Received(1, again, 3 * kSecond);
  CHECK(Rules(guest).empty());
  // A forgotten death said again; a load that goes back, or changes.
  guest.Received(1, second, 3 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ledger.forgotten"});
  guest.Received(1, proto::WorldRewound{.loads = 1, .deaths = 3}, 4 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ledger.rewound-back"});
  guest.Received(1, proto::WorldRewound{.loads = 2, .deaths = 1}, 4 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ledger.rewound-back"});
  // No load counted; never a guest's word.
  guest.Received(1, proto::WorldRewound{}, 4 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  auto host = Host();
  host.Received(2, proto::WorldRewound{.loads = 1}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only"});
}

TEST_CASE("referee: a street race is described, seated, ordered and paid by its starter only") {
  // A guest hears its host's race and another guest's progress in it.
  auto guest = Guest();
  guest.Received(1,
                 proto::Race{.player = 1,
                             .starter = 1,
                             .race = 1,
                             .kind = proto::RaceKind::Info,
                             .arg = proto::kRaceGrid,
                             .checkpoints = 4},
                 kSecond);
  guest.Received(1,
                 proto::Race{.player = 3,
                             .starter = 1,
                             .race = 1,
                             .kind = proto::RaceKind::Progress,
                             .checkpoint = 2,
                             .metres = 40.f},
                 kSecond);
  CHECK(Rules(guest).empty());
  // Another player's word on the host's race order: not its to say.
  guest.Received(
      1, proto::Race{.player = 3, .starter = 1, .race = 1, .kind = proto::RaceKind::Standings},
      kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(
      1, proto::Race{.player = 1, .starter = 1, .kind = proto::RaceKind::Progress, .metres = -1.f},
      kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  // The route: the starter's, whole or none.
  guest.Received(1,
                 proto::Race{.player = 1,
                             .starter = 1,
                             .race = 1,
                             .kind = proto::RaceKind::Route,
                             .arg = proto::kRaceRewardsBadlands,
                             .checkpoints = 2,
                             .points = {{1.f, 2.f, 3.f}, {4.f, 5.f, 6.f}}},
                 kSecond);
  guest.Received(
      1,
      proto::Race{
          .player = 1, .starter = 1, .race = 1, .kind = proto::RaceKind::Route, .checkpoints = 4},
      kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1,
                 proto::Race{.player = 3,
                             .starter = 1,
                             .race = 1,
                             .kind = proto::RaceKind::Route,
                             .checkpoints = 1,
                             .points = {{1.f, 2.f, 3.f}}},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1,
                 proto::Race{.player = 1,
                             .starter = 1,
                             .race = 1,
                             .kind = proto::RaceKind::Route,
                             .checkpoints = 3,
                             .points = {{1.f, 2.f, 3.f}}},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});

  // The host hears a guest join its race, in the guest's own name.
  auto host = Host();
  host.Received(2, proto::Race{.starter = 1, .race = 1, .kind = proto::RaceKind::Join, .arg = 1},
                kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::Race{.player = 3, .starter = 1, .kind = proto::RaceKind::Join, .arg = 1},
                kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours"});
  // A guest seating players in the host's race: refused.
  host.Received(2, proto::Race{.starter = 1, .to = 3, .kind = proto::RaceKind::Seat, .arg = 1},
                kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: traffic lights are another game's word, never ours back") {
  auto guest = Guest();
  guest.Received(
      1, proto::TrafficLights{.owner = 3, .lights = {{.entity = 9, .color = proto::kLightRed}}},
      kSecond);
  guest.Received(1, proto::TrafficLights{.owner = 1, .full = true}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::TrafficLights{.owner = 2}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  guest.Received(1, proto::TrafficLights{.owner = 9}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-player"});
  guest.Received(1, proto::TrafficLights{.owner = 3, .lights = {{.entity = 0}}}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: an NPC's voice line is its owner's word, about an NPC it shows us") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  guest.Received(1, proto::NpcVoice{.npc = 7, .context = 0x99}, kSecond);
  CHECK(Rules(guest).empty());
  // An NPC never announced; a line with no context.
  guest.Received(1, proto::NpcVoice{.npc = 8, .context = 0x99}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc"});
  guest.Received(1, proto::NpcVoice{.npc = 7}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  // A voice trigger with its variation; a variation on a context line.
  guest.Received(1,
                 proto::NpcVoice{.npc = 7,
                                 .context = 0x98,
                                 .flags = proto::kVoiceTrigger,
                                 .variation = 2,
                                 .variations = 5},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NpcVoice{.npc = 7, .context = 0x97, .variation = 2}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  // A dialog line the engine started on it (protocol 55); an expression
  // locVoiceoverExpression does not know.
  guest.Received(1,
                 proto::NpcVoice{.npc = 7,
                                 .context = 0x14CAC22F732B6000ULL,
                                 .flags = proto::kVoiceLine,
                                 .voContext = 1,
                                 .expression = 2},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(
      1, proto::NpcVoice{.npc = 7, .context = 0x96, .flags = proto::kVoiceLine, .expression = 40},
      kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  // Gone from our view: its owner's lines are for the games that show it.
  guest.Received(1, proto::NpcGone{.npc = 7, .reason = proto::kGoneAway}, 2 * kSecond);
  guest.Received(1, proto::NpcVoice{.npc = 7, .context = 0x99}, 5 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-shared"});

  // A guest speaks for its own NPCs only, and no faster than a voice can.
  auto host = Host();
  const auto ours = regions::MakeNpcId(2, 1);
  host.Received(2, proto::NpcSpawn{.npc = ours, .record = 1}, kSecond);
  host.Received(2, proto::NpcVoice{.npc = ours, .context = 0x99}, kSecond);
  CHECK(Rules(host).empty());
  const auto theirs = regions::MakeNpcId(3, 1);
  host.Received(2, proto::NpcVoice{.npc = theirs, .context = 0x99}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});
  for (std::uint64_t i = 0; i < 200; ++i)
    host.Received(2, proto::NpcVoice{.npc = ours, .context = 0x99}, kSecond + i * 1000);
  CHECK(Broke(host, "rate.over-budget"));
}

TEST_CASE("referee: listening in names its owner's scene, cast and V, never ours back") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  const proto::ListenScene scene{.player = 3,
                                 .play = 1,
                                 .scene = 0x51,
                                 .flags = proto::kListenStaged,
                                 .actors = {{.npc = 7, .flags = proto::kActorPosed}}};
  guest.Received(1, scene, kSecond);
  guest.Received(1, proto::ListenLine{.player = 3, .play = 1, .line = 0x61, .speaker = 7}, kSecond);
  guest.Received(1, proto::ListenLine{.player = 3, .play = 1, .line = 0x62, .speakerPlayer = 3},
                 kSecond);
  proto::ListenPose pose{.player = 3, .npc = 7};
  pose.frame.seq = 9;
  pose.frame.key = 4;
  guest.Received(1, pose, kSecond);
  // Its face too (protocol 36).
  guest.Received(
      1, proto::ListenRig{.player = 3, .rig = {.npc = 7, .part = proto::kRigFace, .bones = 4}},
      kSecond);
  guest.Received(
      1,
      proto::ListenTracks{.player = 3, .tracks = {.npc = 7, .part = proto::kRigFace, .tracks = 4}},
      kSecond);
  CHECK(Rules(guest).empty());
  // Our own scene back; a line of a play never heard; one for another
  // player's V; a speaker and a body not of the scene; a cast naming an NPC
  // never announced.
  auto ours = scene;
  ours.player = 2;
  guest.Received(1, ours, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  guest.Received(1, proto::ListenLine{.player = 3, .play = 4, .line = 0x63}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"listen.no-scene"});
  guest.Received(1, proto::ListenLine{.player = 3, .play = 1, .line = 0x64, .speakerPlayer = 1},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"listen.not-owner"});
  guest.Received(1, proto::NpcSpawn{.npc = 8, .record = 1}, kSecond);
  guest.Received(1, proto::ListenLine{.player = 3, .play = 1, .line = 0x65, .speaker = 8}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"listen.not-cast"});
  // A body rides another channel than the cast: one not of it is a finding
  // only when no word casts it within a reliable message's lag (5 s: its
  // cast is resent after a loss, each wait doubled; seed 610032's came 3.9 s
  // behind its first bodies).
  auto stray = pose;
  stray.npc = 8;
  guest.Received(1, stray, kSecond);
  CHECK(Rules(guest).empty());
  guest.Tick(kSecond + 1'100'000);
  CHECK(Rules(guest).empty());
  // (The host goes on talking: a host gone silent since may have quit with
  // the cast unsent, below.)
  const proto::NpcHealth word{.npc = 7, .health = 1.f};
  guest.Received(1, word, kSecond + 3'500'000);
  guest.Tick(kSecond + 4'100'000);
  CHECK(Rules(guest).empty());
  guest.Received(1, word, kSecond + 5'500'000);
  guest.Tick(kSecond + 5'100'000 + 1'000'000);
  CHECK(Rules(guest) == std::vector<std::string>{"listen.not-cast"});
  guest.Received(1, stray, 8 * kSecond);
  auto recast = scene;
  recast.actors.push_back({.npc = 8, .flags = proto::kActorPosed});
  guest.Received(1, recast, 12 * kSecond);
  guest.Tick(14 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, scene, kSecond);
  // A pick of the owner's hub names its V; one naming nobody is not its.
  guest.Received(1,
                 proto::ListenLine{.player = 3,
                                   .play = 1,
                                   .line = 0x8000'0001'0000'0301ULL,
                                   .speakerPlayer = 3,
                                   .flags = proto::kListenPicked,
                                   .text = "[Leave]"},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1,
                 proto::ListenLine{.player = 3,
                                   .play = 1,
                                   .line = 0x8000'0001'0000'0302ULL,
                                   .flags = proto::kListenPicked,
                                   .text = "[Leave]"},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"listen.not-owner"});
  auto unknown = scene;
  unknown.actors = {{.npc = 99}};
  guest.Received(1, unknown, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc"});
  // Over: a body a moment late is not a finding; long after, it is.
  guest.Received(1, proto::ListenScene{.player = 3, .play = 1}, 2 * kSecond);
  guest.Received(1, pose, 2 * kSecond + 300'000);
  CHECK(Rules(guest).empty());
  guest.Received(1, pose, 5 * kSecond);
  guest.Received(1, word, 10 * kSecond + 500'000);
  guest.Tick(11 * kSecond + 200'000);
  CHECK(Rules(guest) == std::vector<std::string>{"listen.not-cast"});
  // So is a face long after.
  guest.Received(
      1, proto::ListenRig{.player = 3, .rig = {.npc = 7, .part = proto::kRigFace, .bones = 4}},
      12 * kSecond);
  guest.Received(1, word, 17 * kSecond + 500'000);
  guest.Tick(18 * kSecond + 200'000);
  CHECK(Rules(guest) == std::vector<std::string>{"listen.not-cast"});

  // Host: a guest speaks for its own scene, in its own name.
  auto host = Host();
  const auto vendor = regions::MakeNpcId(2, 1);
  host.Received(2, proto::NpcSpawn{.npc = vendor, .record = 1}, kSecond);
  auto mine = scene;
  mine.player = 2;
  mine.actors = {{.npc = vendor}};
  host.Received(2, mine, kSecond);
  auto body = pose;
  body.player = 2;
  body.npc = vendor;
  host.Received(2, body, kSecond);
  host.Received(
      2, proto::ListenRig{.player = 2, .rig = {.npc = vendor, .part = proto::kRigFace, .bones = 4}},
      kSecond);
  CHECK(Rules(host).empty());
  auto named = mine;
  named.player = 3;
  host.Received(2, named, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours"});
}

TEST_CASE("referee: a listen-in body whose game went silent waits for its cast, or its return") {
  // sim-fuzz --players 4, seed 7019: a chaos guest's cast and goodbye were
  // lost on its last datagrams; its bodies came, its cast never, and it came
  // back under its id 4 s later.
  auto host = Host();
  const auto actor = regions::MakeNpcId(2, 1);
  host.Received(2, proto::NpcSpawn{.npc = actor, .record = 1}, kSecond);
  const auto face =
      proto::ListenRig{.player = 2, .rig = {.npc = actor, .part = proto::kRigFace, .bones = 4}};
  host.Received(2, face, 2 * kSecond);
  host.Tick(6 * kSecond);
  CHECK(Rules(host).empty());
  // Back under its id: its old game's bodies are nothing to it.
  host.Sent(2, proto::Welcome{.you = 2, .host = 1}, 7 * kSecond);
  host.Received(2, proto::Ping{}, 8 * kSecond);
  host.Tick(12 * kSecond);
  CHECK(Rules(host).empty());
  // A game that goes on talking and never casts its body is told.
  host.Received(2, face, 13 * kSecond);
  host.Received(2, proto::Ping{}, 14 * kSecond);
  host.Received(2, proto::Ping{}, 16 * kSecond + 500'000);
  host.Tick(17 * kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::Ping{}, 18 * kSecond + 500'000);
  host.Tick(19 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"listen.not-cast"});

  // A guest: the host relayed a body and quit, its cast to us and its
  // goodbye lost (seed 5019); nothing more comes from it.
  auto guest = Guest();
  const auto theirs = regions::MakeNpcId(3, 1);
  guest.Received(1, proto::NpcSpawn{.npc = theirs, .record = 1}, kSecond);
  guest.Received(
      1, proto::ListenRig{.player = 3, .rig = {.npc = theirs, .part = proto::kRigFace, .bones = 4}},
      2 * kSecond);
  guest.Tick(6 * kSecond);
  CHECK(Rules(guest).empty());
  // ...nor when its last datagrams land after the body, then nothing.
  guest.Received(
      1, proto::ListenRig{.player = 3, .rig = {.npc = theirs, .part = proto::kRigFace, .bones = 4}},
      2 * kSecond + 100'000);
  guest.Received(1, proto::NpcHealth{.npc = theirs, .health = 1.f}, 2 * kSecond + 200'000);
  guest.Tick(6 * kSecond);
  CHECK(Rules(guest).empty());
  // A host that goes on talking and never casts it is told.
  guest.Received(1, proto::NpcHealth{.npc = theirs, .health = 1.f}, 7 * kSecond);
  guest.Tick(7 * kSecond + 500'000);
  CHECK(Rules(guest) == std::vector<std::string>{"listen.not-cast"});
}

TEST_CASE("referee: the host's card is the host's word alone") {
  auto guest = Guest();
  proto::HostCard card;
  card.id[3] = 9;
  guest.Received(1, card, kSecond);
  CHECK(Rules(guest).empty());
  // Said by a guest: not its to say.
  auto host = Host();
  host.Received(2, card, kSecond);
  CHECK(Broke(host, "authority.host-only"));
  // No ID: out of range.
  guest.Received(1, proto::HostCard{}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: a body's rest is of an NPC we were told of, never ours back") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  guest.Received(1, proto::NpcGone{.npc = 7, .reason = proto::kGoneDead}, kSecond);
  const std::vector<proto::RagdollBody> bodies{
      {.offset = {0, 0, 10}, .rotation = {0, 0, 0, 32767}}};
  guest.Received(1, proto::CorpsePose{.npc = 7, .position = {1.f, 2.f, 3.f}, .bodies = bodies},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::CorpsePose{.npc = 8, .bodies = bodies}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc"});
  guest.Received(1, proto::CorpsePose{.npc = 7, .yaw = std::nanf(""), .bodies = bodies}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.not-finite"});
  // No bodies, or a body turned by no rotation.
  guest.Received(1, proto::CorpsePose{.npc = 7}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1, proto::CorpsePose{.npc = 7, .bodies = {{.offset = {1, 2, 3}}}}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  const auto ours = regions::MakeNpcId(2, 1);
  guest.Sent(1, proto::NpcSpawn{.npc = ours, .record = 2}, kSecond);
  guest.Received(1, proto::CorpsePose{.npc = ours, .bodies = bodies}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
}

TEST_CASE("referee: a boss's state is of an NPC we are shown, in range, its owner's word") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  guest.Received(
      1, proto::BossState{.npc = 7, .health = 0.5f, .effects = {3, 9}, .spots = {100, 0}}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::BossState{.npc = 8, .health = 0.5f}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc"});
  guest.Received(1, proto::BossState{.npc = 7, .health = std::nanf("")}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.not-finite"});
  // Effects out of order, a spot above 100.
  guest.Received(1, proto::BossState{.npc = 7, .effects = {9, 3}}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1, proto::BossState{.npc = 7, .spots = {120}}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  const auto ours = regions::MakeNpcId(2, 1);
  guest.Sent(1, proto::NpcSpawn{.npc = ours, .record = 2}, kSecond);
  guest.Received(1, proto::BossState{.npc = ours}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: who left an NPC defeated is said of a living NPC we were told of") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  guest.Received(1, proto::NpcDefeat{.npc = 7, .by = 2}, kSecond);
  guest.Received(1, proto::NpcDefeat{.npc = 7, .by = 1}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NpcDefeat{.npc = 8, .by = 2}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc"});
  guest.Received(1, proto::NpcDefeat{.npc = 7}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1, proto::NpcGone{.npc = 7, .reason = proto::kGoneDead}, kSecond);
  guest.Received(1, proto::NpcDefeat{.npc = 7, .by = 2}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.dead-npc-acts"});
}

TEST_CASE("referee: a scripted kill is of our V, by an NPC we were told of, somewhere") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  guest.Received(1, proto::ScriptedKill{.player = 2, .npc = 7, .position = {1.f, 2.f, 3.f}},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::ScriptedKill{.player = 3, .npc = 7}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.misdelivered"});
  guest.Received(1, proto::ScriptedKill{.player = 2, .npc = 8}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc"});
  guest.Received(1,
                 proto::ScriptedKill{.player = 2, .npc = 7, .position = {std::nanf(""), 0.f, 0.f}},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.not-finite"});
}

TEST_CASE("referee: an NPC's attitudes are of an NPC we are shown, never ours back") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  guest.Received(1, proto::NpcAttitude{.npc = 7, .towards = 0xFFF9}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NpcAttitude{.npc = 8, .towards = 0xFFF9}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc"});
  const auto ours = regions::MakeNpcId(2, 1);
  guest.Sent(1, proto::NpcSpawn{.npc = ours, .record = 2}, kSecond);
  guest.Received(1, proto::NpcAttitude{.npc = ours, .towards = 0xFFF9}, kSecond);
  CHECK_FALSE(Rules(guest).empty());
}

TEST_CASE("referee: an NPC's rarity is of an NPC we are shown, a rarity, never ours back") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  guest.Received(1, proto::NpcRarity{.npc = 7, .rarity = 0, .hitShapeArmor = 1.25f}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NpcRarity{.npc = 8, .rarity = 3}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc"});
  auto other = Guest();
  other.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  other.Received(1, proto::NpcRarity{.npc = 7, .rarity = 8}, kSecond); // Count: no rarity
  CHECK(Rules(other) == std::vector<std::string>{"value.range"});
  auto third = Guest();
  const auto ours = regions::MakeNpcId(2, 1);
  third.Sent(1, proto::NpcSpawn{.npc = ours, .record = 2}, kSecond);
  third.Received(1, proto::NpcRarity{.npc = ours, .rarity = 3}, kSecond);
  CHECK_FALSE(Rules(third).empty());
}

TEST_CASE("referee: what a game runs without is its own word, passed on, never back") {
  auto guest = Guest();
  guest.Received(
      1,
      proto::Degraded{
          .player = 3,
          .entries = {{.id = "looks"}, {.id = "vehicle move", .flags = proto::kDegradedChosen}}},
      kSecond);
  guest.Received(1, proto::Degraded{.player = 3}, kSecond); // nothing off any more
  CHECK(Rules(guest).empty());
  // Our own back, a player nobody knows, ids out of order, a flag of no
  // version, an id the registry never writes.
  guest.Received(1, proto::Degraded{.player = 2}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  guest.Received(1, proto::Degraded{.player = 9}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-player"});
  guest.Received(1,
                 proto::Degraded{.player = 3, .entries = {{.id = "vehicle move"}, {.id = "looks"}}},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1, proto::Degraded{.player = 3, .entries = {{.id = "looks", .flags = 8}}},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1, proto::Degraded{.player = 3, .entries = {{.id = "LOOKS"}}}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  // Host: a guest says it in its own name.
  auto host = Host();
  host.Received(2, proto::Degraded{.player = 2, .entries = {{.id = "looks"}}}, kSecond);
  CHECK(Rules(host).empty());
}

TEST_CASE("referee: a refused push is the answer to our own push, by another game") {
  auto guest = Guest();
  // Player 3's game cannot give our push on a node's broken instance.
  guest.Received(1,
                 proto::PropRefused{.owner = 3,
                                    .player = 2,
                                    .entity = 0x1c363955d8d86cfeULL,
                                    .part = 1,
                                    .reason = proto::PropRefusal::Broken},
                 kSecond);
  CHECK(Rules(guest).empty());
  // Its world took no word of our push in time (its V's death screen).
  guest.Received(1,
                 proto::PropRefused{
                     .owner = 3, .player = 2, .entity = 0xB1B1, .reason = proto::PropRefusal::Late},
                 kSecond);
  CHECK(Rules(guest).empty());
  // The host's own answer: our game speaks for it already (protocol 43).
  guest.Received(
      1,
      proto::PropRefused{
          .owner = 1, .player = 2, .entity = 0xB1B1, .reason = proto::PropRefusal::Yours},
      kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(
      1,
      proto::PropRefused{
          .owner = 1, .player = 2, .entity = 0xB1B1, .reason = static_cast<proto::PropRefusal>(4)},
      kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  // Another V's answer is not ours; our own refusal is never ours back.
  guest.Received(1, proto::PropRefused{.owner = 3, .player = 4, .entity = 0xB1B1}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.misdelivered"});
  guest.Received(1, proto::PropRefused{.owner = 2, .player = 2, .entity = 0xB1B1}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  // A guest refuses in its own name.
  auto host = Host();
  host.Received(2, proto::PropRefused{.owner = 2, .player = 1, .entity = 0xB1B1}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::PropRefused{.owner = 3, .player = 1, .entity = 0xB1B1}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours"});
}

TEST_CASE("referee: a prop's motion and push are another game's word, in its own name") {
  auto guest = Guest();
  const proto::PropEntry bin{.entity = 0xB1B1, .position = {1.f, 2.f, 3.f}};
  guest.Received(1, proto::PropStates{.owner = 3, .props = {bin}}, kSecond);
  guest.Received(1, proto::PropPush{.player = 3, .entity = 0xB1B1}, kSecond);
  // Our own rest comes back for the record: fine.
  guest.Received(1, proto::PropRest{.owner = 2, .entity = 0xB1B1}, kSecond);
  CHECK(Rules(guest).empty());
  // Our own motion or push back; a prop that is no placed entity.
  guest.Received(1, proto::PropStates{.owner = 2, .props = {bin}}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  guest.Received(1, proto::PropPush{.player = 2, .entity = 0xB1B1}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  guest.Received(1, proto::PropStates{.owner = 3, .props = {{.entity = 0}}}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  // A world node's body (its node's name, its instance up to 255): the same
  // words, the same rules.
  const proto::PropEntry bag{
      .entity = 0x42f1bed22723ba1cULL, .part = 255, .position = {1.f, 2.f, 3.f}};
  guest.Received(1, proto::PropStates{.owner = 3, .props = {bag}}, kSecond);
  guest.Received(1, proto::PropPush{.player = 3, .entity = bag.entity, .part = 255}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::PropPush{.player = 2, .entity = bag.entity, .part = 255}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});

  // A guest speaks in its own name, no faster than its game's rounds.
  auto host = Host();
  host.Received(2, proto::PropStates{.owner = 3, .props = {bin}}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours"});
  host.Received(2,
                proto::PropRest{.entity = 0xB1B1,
                                .position = {std::numeric_limits<float>::quiet_NaN(), 0.f, 0.f}},
                kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"value.not-finite"});
  for (std::uint64_t i = 0; i < 200; ++i)
    host.Received(2, proto::PropStates{.props = {bin}}, kSecond + i * 1000);
  CHECK(Broke(host, "rate.over-budget"));
}

TEST_CASE("referee: a player's kept word is numbered forward, one number one word") {
  auto guest = Guest();
  guest.Received(1, proto::Presence{.player = 3, .revision = 4, .health = 200}, kSecond);
  guest.Received(1, proto::Presence{.player = 3, .revision = 5, .health = 180}, kSecond);
  // A resync says the last again, as it was.
  guest.Received(1, proto::Presence{.player = 3, .revision = 5, .health = 180}, kSecond);
  // A game that starts again counts from 1; a leaver's "none" is 0.
  guest.Received(1, proto::Heat{.player = 3, .revision = 1, .stage = 2}, kSecond);
  guest.Received(1, proto::Heat{.player = 3, .revision = 0}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::Presence{.player = 3, .revision = 3, .health = 90}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"revision.backwards"});
  guest.Received(1, proto::Presence{.player = 3, .revision = 5, .health = 10}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"revision.reused"});
  // A player's car's damage is its own game's count; a shared vehicle's is
  // its area owner's (it changes hands).
  guest.Received(1, proto::VehicleDamage{.vehicle = 3, .revision = 7, .health = 0.5f}, kSecond);
  guest.Received(1, proto::VehicleDamage{.vehicle = 3, .revision = 6, .health = 0.6f}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"revision.backwards"});
  const auto street = proto::StreetCar(proto::MakeTrafficId(1, 5));
  guest.Received(1, proto::VehicleDamage{.vehicle = street, .revision = 7}, kSecond);
  guest.Received(1, proto::VehicleDamage{.vehicle = street, .revision = 3}, kSecond);
  CHECK(Rules(guest).empty());
  // A player who left and came back counts anew.
  guest.Received(1, proto::Roster{{{1, "host", {}}, {2, "us", {}}}}, 2 * kSecond);
  guest.Received(1, proto::Roster{{{1, "host", {}}, {2, "us", {}}, {3, "other", {}}}}, 3 * kSecond);
  guest.Received(1, proto::Presence{.player = 3, .revision = 2, .health = 255}, 3 * kSecond);
  CHECK(Rules(guest).empty());
}

TEST_CASE("referee: a block, a trace's end, a vendor's death answer what the host said") {
  auto host = Host();
  // The host's NPC hit guest 2: its block answers it, guest 3's does not.
  host.Sent(2, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  host.Sent(2, proto::PlayerHit{.player = 2, .npc = 7, .physical = 5.f}, kSecond);
  host.Received(2, proto::Defended{.npc = 7, .how = proto::DefendKind::Blocked}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(3, proto::Defended{.npc = 7, .how = proto::DefendKind::Parried}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"reply.unasked"});
  // ...nor one long after.
  host.Received(2, proto::Defended{.npc = 7, .how = proto::DefendKind::Blocked}, 9 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"reply.unasked"});
  // ...but over a cut of its link, by as much.
  auto whole = Host(), cut = Host();
  for (auto *one : {&whole, &cut}) {
    one->Sent(2, proto::NpcSpawn{.npc = 8, .record = 1}, 9 * kSecond);
    one->Sent(2, proto::PlayerHit{.player = 2, .npc = 8, .physical = 5.f}, 9 * kSecond);
  }
  cut.NoteCut(true, 9 * kSecond);
  cut.NoteCut(false, 13 * kSecond);
  for (auto *one : {&whole, &cut})
    one->Received(2, proto::Defended{.npc = 8, .how = proto::DefendKind::Blocked}, 15 * kSecond);
  CHECK(Rules(cut).empty());
  CHECK(Rules(whole) == std::vector<std::string>{"reply.unasked"});
  // A trace runs to its end on the V it was uploaded to.
  host.Sent(2, proto::PlayerHack{.player = 2, .npc = 7, .flags = proto::kPlayerHackReveal},
            10 * kSecond);
  host.Received(2, proto::HackTraced{.npc = 7}, 13 * kSecond);
  CHECK(Rules(host).empty());
  host.Received(3, proto::HackTraced{.npc = 7}, 13 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"reply.unasked"});
  // A vendor's death is the host's to derive; a V's own crime its own game's.
  host.Received(2, proto::NpcVendor{.entity = 0x77, .flags = proto::kVendorDead}, 14 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only"});
  host.Received(2, proto::Crime{.player = 2, .kind = proto::CrimeKind::Damage}, 14 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.own-state-back"});
  host.Received(2, proto::Crime{.player = 3, .kind = proto::CrimeKind::Witness}, 14 * kSecond);
  CHECK(Rules(host).empty());
  // A trace's upload alone is 60 s: its end just past that still answers
  // it (60.01 s in game, 2026-12-01), one long after does not.
  host.Received(2, proto::HackTraced{.npc = 7}, 70 * kSecond + 12'000);
  CHECK(Rules(host).empty());
  host.Received(2, proto::HackTraced{.npc = 7}, 101 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"reply.unasked"});
}

TEST_CASE("referee: a trade is numbered by its asker, applied as committed, told to its parties") {
  auto host = Host();
  const auto ours = proto::MakeTradeId(2, 1);
  host.Received(2, proto::Trade{.id = ours, .to = 3, .verb = proto::TradeVerb::Request}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(
      2, proto::Trade{.id = proto::MakeTradeId(3, 1), .to = 3, .verb = proto::TradeVerb::Request},
      kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours"});
  host.Received(2, proto::Trade{.id = ours, .to = 3, .verb = proto::TradeVerb::Applied}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"reply.unasked"});
  host.Sent(2,
            proto::TradeCommit{.id = ours,
                               .first = {.id = ours, .player = 2},
                               .second = {.id = ours, .player = 3}},
            kSecond);
  host.Received(2, proto::Trade{.id = ours, .to = 3, .verb = proto::TradeVerb::Applied}, kSecond);
  CHECK(Rules(host).empty());

  auto guest = Guest();
  const auto theirs = proto::MakeTradeId(3, 4);
  guest.Received(1,
                 proto::Trade{.id = theirs, .from = 3, .to = 2, .verb = proto::TradeVerb::Request},
                 kSecond);
  guest.Received(1, proto::TradeOffer{.id = theirs, .player = 3, .revision = 1, .money = 10},
                 kSecond);
  guest.Received(1,
                 proto::TradeCommit{.id = theirs,
                                    .first = {.id = theirs, .player = 3},
                                    .second = {.id = theirs, .player = 2}},
                 kSecond);
  CHECK(Rules(guest).empty());
  // Another pair's trade, and a commit between two others.
  guest.Received(1, proto::TradeOffer{.id = proto::MakeTradeId(1, 9), .player = 1, .revision = 1},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-trade"});
  guest.Received(1,
                 proto::TradeCommit{.id = theirs,
                                    .first = {.id = theirs, .player = 3},
                                    .second = {.id = theirs, .player = 1}},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.misdelivered"});
  // A request to another player is not ours to hear; a stack of nothing.
  guest.Received(
      1,
      proto::Trade{
          .id = proto::MakeTradeId(3, 5), .from = 3, .to = 1, .verb = proto::TradeVerb::Request},
      kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.misdelivered"});
  guest.Received(1,
                 proto::TradeOffer{.id = theirs,
                                   .player = 3,
                                   .revision = 2,
                                   .items = {{.item = {.record = 5, .quantity = 0}}}},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: a time skip's votes and end answer its asker's request") {
  auto guest = Guest();
  guest.Sent(1, proto::TimeSkip{.from = 2, .request = 1, .toSeconds = 3600}, kSecond);
  guest.Received(1, proto::TimeSkipVote{.from = 3, .asker = 2, .request = 1, .accepted = true},
                 kSecond);
  guest.Received(
      1, proto::TimeSkipResult{.asker = 2, .request = 1, .outcome = proto::SkipOutcome::Applied},
      kSecond);
  // Another's request, for our answer.
  guest.Received(1, proto::TimeSkip{.from = 3, .request = 7}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::TimeSkipVote{.from = 3, .asker = 2, .request = 2, .accepted = true},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"reply.unasked"});
  guest.Received(1, proto::TimeSkipVote{.from = 2, .asker = 3, .request = 7, .accepted = true},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.misdelivered"});
  guest.Received(1,
                 proto::TimeSkipResult{
                     .asker = 2, .request = 3, .outcome = proto::SkipOutcome::Lapsed, .by = 3},
                 kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"reply.unasked"});
  guest.Received(1, proto::TimeSkip{.from = 2, .request = 9}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  guest.Received(1, proto::TimeSkipVote{.from = 3, .asker = 2, .request = 1, .why = 99}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: a tag is outlined only for the players linked with its sender") {
  auto guest = Guest();
  guest.Sent(1, proto::Link{.player = 2, .revision = 1, .mode = proto::LinkMode::Everyone},
             kSecond);
  guest.Received(1, proto::Link{.player = 3, .revision = 1, .mode = proto::LinkMode::Everyone},
                 kSecond);
  const proto::Tag tag{.from = 3, .on = true, .targets = {{proto::TargetKind::Npc, 4}}};
  guest.Received(1, tag, 4 * kSecond);
  CHECK(Rules(guest).empty());
  // It stops consenting: its tag in flight lands, a later one may not.
  guest.Received(1, proto::Link{.player = 3, .revision = 2, .mode = proto::LinkMode::Off},
                 5 * kSecond);
  guest.Received(1, tag, 5 * kSecond + 500'000);
  CHECK(Rules(guest).empty());
  guest.Received(1, tag, 9 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-linked"});
  // A ping of a kind no version knows; our own ping back.
  guest.Received(1, proto::Mark{.from = 3, .id = 1, .kind = static_cast<proto::MarkKind>(42)},
                 9 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(1, proto::Mark{.from = 2, .id = 1, .kind = proto::MarkKind::Spot}, 9 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  // A tag of a traffic vehicle or a player's car (55) from a linked
  // player; a target kind no version knows.
  guest.Received(1, proto::Link{.player = 3, .revision = 3, .mode = proto::LinkMode::Everyone},
                 10 * kSecond);
  const proto::Tag cars{.from = 3,
                        .on = true,
                        .targets = {{proto::TargetKind::Traffic, 40}, {proto::TargetKind::Car, 2}}};
  guest.Received(1, cars, 13 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(
      1, proto::Tag{.from = 3, .on = true, .targets = {{static_cast<proto::TargetKind>(9), 1}}},
      13 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: a player's view goes only to those looking through its optics") {
  auto guest = Guest();
  guest.Sent(1, proto::Link{.player = 2, .revision = 1, .mode = proto::LinkMode::Everyone},
             kSecond);
  guest.Received(1, proto::Link{.player = 3, .revision = 1, .mode = proto::LinkMode::Everyone},
                 kSecond);
  std::uint32_t seq = 0;
  const auto view = [&](proto::PlayerId player) {
    return proto::OpticsView{
        .player = player,
        .camera = {.play = 1, .seq = ++seq, .position = {1.f, 2.f, 3.f}, .fov = 70.f}};
  };
  // Nobody's eyes asked: a view is not ours to see.
  guest.Received(1, view(3), 6 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"optics.unwatched"});
  proto::Activity looks{.player = 2,
                        .kind = proto::ActivityKind::Remote,
                        .device = 3,
                        .entry = static_cast<std::uint32_t>(proto::RemoteSort::Optics)};
  guest.Sent(1, looks, 6 * kSecond);
  guest.Received(1, view(3), 6 * kSecond + 100'000);
  CHECK(Rules(guest).empty());
  // Another player's eyes than those asked: in flight while our Activity may
  // still be on its way (a reliable message's lag), not once settled.
  guest.Received(1, view(1), 8 * kSecond);
  CHECK(Rules(guest).empty());
  // It stops consenting: a later view may not come.
  guest.Received(1, proto::Link{.player = 3, .revision = 2, .mode = proto::LinkMode::Off},
                 8 * kSecond);
  guest.Received(1, view(3), 8 * kSecond + 500'000);
  CHECK(Rules(guest).empty());
  guest.Received(1, view(3), 11 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-linked"});
  guest.Received(1, view(1), 12 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"optics.unwatched"});
  // Our own eyes back, a view of no camera.
  guest.Received(1, view(2), 12 * kSecond);
  CHECK(Broke(guest, "authority.own-state-back"));
  auto bad = view(3);
  bad.camera.fov = 0.f;
  guest.Received(1, bad, 12 * kSecond);
  CHECK(Broke(guest, "value.range"));
}

TEST_CASE("referee: an NPC's records name an NPC we know, a placed entity is one NPC") {
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = 8, .record = 1}, kSecond);
  guest.Received(1, proto::NpcLevel{.npc = 7, .level = 12.f}, kSecond);
  guest.Received(1, proto::NpcScale{.npc = 7, .players = 2}, kSecond);
  guest.Received(1, proto::NpcPlaced{.npc = 7, .entity = 0xE1}, kSecond);
  guest.Received(1, proto::NpcVendor{.npc = 7, .entity = 0xE1}, kSecond);
  guest.Received(1, proto::NpcReaction{.npc = 7, .by = 2, .type = 2}, kSecond);
  guest.Received(1, proto::NpcVendor{.entity = 0xE9, .flags = proto::kVendorDead}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NpcLevel{.npc = 9, .level = 12.f}, kSecond);
  // (A reliable one: a twitch, unreliable, may overtake its NPC's spawn
  // and is told only a reliable message's lag on, its host still talking.)
  guest.Received(1, proto::NpcReaction{.npc = 9, .type = 2}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc", "ids.unknown-npc"});
  guest.Received(1, proto::NpcReaction{.npc = 9, .type = proto::kReactionTwitch}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Tick(kSecond + 2'500'000);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NpcHealth{.npc = 7, .health = 0.5f}, 6'500'000);
  guest.Tick(7 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.unknown-npc"});
  guest.Received(1, proto::NpcLevel{.npc = 7, .level = 0.f}, kSecond);
  guest.Received(1, proto::NpcScale{.npc = 7, .players = 0}, kSecond);
  guest.Received(1, proto::NpcReaction{.npc = 7, .type = 40}, kSecond);
  guest.Received(1, proto::NpcLevel{.npc = 7, .level = 12.f, .health = -5.f}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>(4, "value.range"));
  // One placed entity, two living NPCs; once the first is gone, its twin may come.
  guest.Received(1, proto::NpcPlaced{.npc = 8, .entity = 0xE1}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.reused"});
  guest.Received(1, proto::NpcGone{.npc = 8, .reason = proto::kGoneAway}, kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = 10, .record = 1}, kSecond);
  guest.Received(1, proto::NpcPlaced{.npc = 10, .entity = 0xE1}, kSecond);
  CHECK(Rules(guest).empty());
}

TEST_CASE(
    "referee: two owners' twins of a placed NPC while apart, the lower one gives way linked") {
  // Players 1 and 3 apart (3 just joined: its own world), 2 linked with both.
  auto guest = Guest();
  guest.Received(1, proto::Regions{.revision = 1, .pairs = {1, 1, 2, 2, 3, 3, 1, 2, 2, 3}},
                 kSecond);
  constexpr proto::NpcId kHosts = 5, kThirds = (2u << 24) | 5u;
  guest.Received(1, proto::NpcSpawn{.npc = kHosts, .record = 1}, kSecond);
  guest.Received(1, proto::NpcPlaced{.npc = kHosts, .entity = 0xE2}, kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = kThirds, .record = 1}, kSecond);
  guest.Received(1, proto::NpcPlaced{.npc = kThirds, .entity = 0xE2}, kSecond);
  guest.Tick(10 * kSecond);
  CHECK(Rules(guest).empty());
  // Linked: player 3's copy gives way within the merge's time.
  guest.Received(1, proto::Regions{.revision = 2, .pairs = {1, 1, 2, 2, 3, 3, 1, 2, 1, 3, 2, 3}},
                 11 * kSecond);
  guest.Tick(12 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NpcGone{.npc = kThirds, .reason = proto::kGoneAway}, 12 * kSecond);
  guest.Tick(20 * kSecond);
  CHECK(Rules(guest).empty());
  // Twins of two linked owners that never merge.
  constexpr proto::NpcId kHosts2 = 6, kThirds2 = (2u << 24) | 6u;
  guest.Received(1, proto::NpcSpawn{.npc = kHosts2, .record = 1}, 21 * kSecond);
  guest.Received(1, proto::NpcPlaced{.npc = kHosts2, .entity = 0xE3}, 21 * kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = kThirds2, .record = 1}, 21 * kSecond);
  guest.Received(1, proto::NpcPlaced{.npc = kThirds2, .entity = 0xE3}, 21 * kSecond);
  guest.Tick(22 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Tick(26 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.reused"});
  // The host's handed to player 3, which runs its own of it: one of the two
  // gives way there in the same time; if none does, it is told.
  constexpr proto::NpcId kHosts3 = 7, kThirds3 = (2u << 24) | 7u;
  guest.Received(1, proto::NpcSpawn{.npc = kThirds3, .record = 1}, 40 * kSecond);
  guest.Received(1, proto::NpcPlaced{.npc = kThirds3, .entity = 0xE4}, 40 * kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = kHosts3, .record = 1}, 40 * kSecond);
  guest.Received(1, proto::NpcOwner{.npc = kHosts3, .owner = 3}, 40 * kSecond);
  guest.Received(1, proto::NpcPlaced{.npc = kHosts3, .entity = 0xE4}, 40 * kSecond);
  guest.Tick(41 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Tick(45 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.reused"});
}

TEST_CASE("referee: two members of one community entry at one post are one person twice") {
  // A guest linked with the host; three alike at a corner, each named under
  // an id of its own (regions::PlacedMember).
  auto guest = Guest(false, kSecond, 3 * kSecond);
  guest.Received(1, proto::Regions{.revision = 1, .pairs = {1, 1, 2, 2, 3, 3, 1, 2, 1, 3, 2, 3}},
                 kSecond);
  const auto placed = [&](proto::NpcId npc, std::uint64_t entity, float x, std::uint64_t atUs) {
    guest.Received(1, proto::NpcSpawn{.npc = npc, .record = 1, .position = {x, 0.f, 0.f}}, atUs);
    guest.Received(1, proto::NpcPlaced{.npc = npc, .entity = entity}, atUs);
  };
  constexpr std::uint64_t kEntry = 0xE0000;
  placed(5, kEntry, 0.f, kSecond);
  placed(6, kEntry + 1, 1.9f, kSecond);
  guest.Tick(9 * kSecond);
  CHECK(Rules(guest).empty()); // side by side: two people
  // The host's own copy streamed in again beside the one it took over, and
  // was announced: one owner, one person, two numbers.
  placed(7, kEntry + 2, 0.3f, 10 * kSecond);
  guest.Tick(12 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Tick(16 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"ids.one-person"});
  // Another game's, gone in time (a twin that gave way): nothing.
  constexpr proto::NpcId kThirds = (2u << 24) | 5u;
  placed(kThirds, kEntry + 3, 2.1f, 17 * kSecond);
  guest.Tick(18 * kSecond);
  guest.Received(1, proto::NpcGone{.npc = kThirds, .reason = proto::kGoneAway}, 19 * kSecond);
  guest.Tick(25 * kSecond);
  CHECK(Rules(guest).empty());
}

TEST_CASE("referee: levels, rules, visuals and links carry values their versions know") {
  auto host = Host();
  host.Received(2, proto::PlayerLevel{.level = 20}, kSecond);
  host.Received(2, proto::StatusVisuals{.revision = 1, .records = {1, 5, 9}}, kSecond);
  host.Received(2, proto::Link{.revision = 1, .mode = proto::LinkMode::Listed, .players = {1}},
                kSecond);
  host.Received(2, proto::Install{.build = "0.2.0"}, kSecond);
  host.Received(2,
                proto::Presence{.revision = 1,
                                .flags = proto::kPresenceNoticed | proto::kPresenceGuarded |
                                         proto::kPresenceRecord | proto::kPresenceCall},
                kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::PlayerLevel{.level = 0}, kSecond);
  host.Received(2, proto::StatusVisuals{.revision = 2, .records = {9, 5}}, kSecond);
  host.Received(2, proto::Link{.revision = 2, .mode = static_cast<proto::LinkMode>(7)}, kSecond);
  CHECK(Rules(host) ==
        std::vector<std::string>(3, "value.range")); // (every presence flag is known)

  auto guest = Guest();
  guest.Received(1, proto::Rules{.flags = proto::kRuleFriendlyFire}, kSecond);
  guest.Received(1, proto::SessionLevel{.level = 14, .players = 2}, kSecond);
  guest.Received(1, proto::Install{.build = "0.2.0"}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::Rules{.flags = 0x40}, kSecond);
  guest.Received(1, proto::SessionLevel{.level = 14, .players = 0}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>(2, "value.range"));
  guest.Received(1, proto::Install{.build = "0.2.0"}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"oneshot.install-twice"});
}

TEST_CASE("referee: a player's car is its own game's; a hit or bump on it goes to it alone") {
  auto host = Host();
  host.Received(2, proto::VehicleDamage{.vehicle = 2, .revision = 1, .health = 0.5f}, kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::VehicleDamage{.vehicle = 3, .revision = 1, .health = 0.5f}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});

  auto guest = Guest();
  guest.Received(1, proto::VehicleDamage{.vehicle = 3, .revision = 1}, kSecond);
  guest.Received(1, proto::VehicleHit{.player = 3, .vehicle = 2, .damage = 9.f}, kSecond);
  guest.Received(1, proto::VehicleBump{.player = 3, .other = 2}, kSecond);
  guest.Received(1, proto::MountedFire{.player = 3, .seq = 4, .vehicle = 3}, kSecond);
  guest.Received(1, proto::GunnerAim{.player = 3, .seq = 1, .vehicle = 1}, kSecond);
  guest.Received(1, proto::Gunner{.vehicle = 1, .gunner = 3, .revision = 1}, kSecond);
  guest.Received(1, proto::Chase{.vehicle = proto::MakeTrafficId(1, 2), .target = 2}, kSecond);
  // "No longer" for us when we come back, as a pause.
  guest.Received(1, proto::VehicleCombat{.player = 2}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::VehicleDamage{.vehicle = 2, .revision = 1}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back"});
  guest.Received(1, proto::VehicleHit{.player = 3, .vehicle = 1, .damage = 9.f}, kSecond);
  guest.Received(1, proto::VehicleBump{.player = 1, .other = 3}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>(2, "authority.misdelivered"));
  guest.Received(1, proto::MountedFire{.player = 3, .seq = 4, .vehicle = 3}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"oneshot.seq-repeated"});
  guest.Received(1, proto::GunnerAim{.player = 2, .seq = 9, .vehicle = 1}, kSecond);
  guest.Received(1, proto::Chase{.vehicle = proto::MakeTrafficId(1, 2), .target = 9}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.own-state-back", "ids.unknown-player"});
}

TEST_CASE(
    "referee: a vehicle's old owner's word may cross its hand-over; the record lets ours go") {
  auto host = Host();
  const auto car = proto::MakeTrafficId(2, 6);
  host.Received(2, proto::TrafficSpawn{.id = car, .record = 1}, kSecond);
  // Guest 2's world is rebuilt: we give its car to its heir (3), nobody
  // asked it; its game's word crosses that.
  host.Sent(3,
            proto::TrafficHandoverState{
                .id = car, .from = 2, .to = 3, .handover = proto::kHandoverInherited},
            2 * kSecond);
  host.Received(2, proto::TrafficStatus{.id = car, .health = 0.6f}, 2 * kSecond + 300'000);
  // Its give of it, answering an ask of before (seed 7011): crossed too.
  host.Received(2, proto::TrafficHandoverState{.id = car, .to = 4}, 2 * kSecond + 400'000);
  CHECK(Rules(host).empty());
  // Long after, it no longer speaks for it.
  host.Received(2, proto::TrafficStatus{.id = car, .health = 0.5f}, 9 * kSecond);
  host.Received(2, proto::TrafficHandoverState{.id = car, .to = 4}, 9 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>(2, "authority.not-owner"));

  // The host's record letting go of one of ours ("away", as an NPC's) is
  // not another's word on it; a status of it is.
  auto guest = Guest();
  const auto ours = proto::MakeTrafficId(2, 1);
  guest.Sent(1, proto::TrafficSpawn{.id = ours, .record = 1}, kSecond);
  guest.Received(1, proto::TrafficGone{.id = ours, .reason = proto::kTrafficAway}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::TrafficStatus{.id = ours, .health = 0.2f}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-owner"});
}

TEST_CASE("referee: a joiner's unreliable word may overtake the roster that brings it") {
  auto guest = Guest();
  // Player 4's shot's end, before the roster with player 4: not a finding
  // once the roster comes...
  guest.Received(1, proto::Cue{.player = 4}, kSecond);
  guest.Received(1,
                 proto::Roster{{{1, "host", {}}, {2, "us", {}}, {3, "other", {}}, {4, "new", {}}}},
                 kSecond + 200'000);
  guest.Tick(5 * kSecond);
  CHECK_FALSE(Broke(guest, "ids.unknown-player"));
  // ...and one of a player no roster ever names is, 2 s on.
  guest.Received(1, proto::Cue{.player = 9}, 5 * kSecond);
  guest.Tick(6 * kSecond);
  CHECK_FALSE(Broke(guest, "ids.unknown-player"));
  guest.Tick(8 * kSecond);
  CHECK(Broke(guest, "ids.unknown-player"));
}

TEST_CASE("referee: an NPC's old owner's word may cross a move it never gave") {
  auto host = Host();
  const auto npc = regions::MakeNpcId(2, 5);
  host.Received(2, proto::NpcSpawn{.npc = npc, .record = 1}, kSecond);
  // Guest 2's world is rebuilt: we inherit its NPC, nobody asked it; what
  // its game said of it as it let go (an upload failed) crosses that.
  host.Sent(0, proto::NpcOwner{.npc = npc, .owner = 1}, 2 * kSecond);
  host.Received(
      2, proto::NpcHackState{.npc = npc, .player = 3, .action = 7, .step = proto::HackStep::Failed},
      2 * kSecond + 100'000);
  CHECK_FALSE(Broke(host, "authority.not-owner"));
  // Long after, it no longer speaks for it.
  host.Received(
      2, proto::NpcHackState{.npc = npc, .player = 3, .action = 7, .step = proto::HackStep::Failed},
      9 * kSecond);
  CHECK(Broke(host, "authority.not-owner"));
}

TEST_CASE("referee: what another's game shows for our records is ours to hear") {
  auto guest = Guest();
  guest.Received(1, proto::Substitutes{.owner = 2, .seer = 3, .kinds = 1, .count = 2}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::Substitutes{.owner = 3, .seer = 1, .kinds = 1, .count = 2}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.misdelivered"});
  // A throw's end and path name a throw that was made (a late joiner may
  // hear an end without its start: a hint).
  guest.Received(1, proto::Throw{.player = 3, .id = 4}, kSecond);
  guest.Received(1, proto::ThrowEnd{.player = 3, .id = 4}, kSecond);
  CHECK(Rules(guest, true).empty());
  guest.Received(1, proto::ThrowPath{.player = 3, .id = 5}, kSecond);
  CHECK(Rules(guest, true) == std::vector<std::string>{"ids.unknown-throw"});
}

TEST_CASE("referee: the host's rain wetness is 0..1 or none") {
  auto guest = Guest();
  guest.Received(1, proto::World{.revision = 1, .rainMoisture = 0.5f, .rainPuddles = 1.f}, kSecond);
  guest.Received(1, proto::World{.revision = 2}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::World{.revision = 3, .rainPuddles = 1.5f}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  guest.Received(
      1, proto::World{.revision = 4, .rainMoisture = std::numeric_limits<float>::quiet_NaN()},
      kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.not-finite"});
  // Its change of weather: 0..1 of it done, over a time.
  guest.Received(1, proto::World{.revision = 5, .weatherBlend = 60.f, .weatherProgress = 0.5f},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::World{.revision = 6, .weatherProgress = 2.f}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: the objectives are the host's story, each once") {
  auto guest = Guest();
  guest.Received(1, proto::QuestObjectives{.player = 1, .counters = {{5, 2}}}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::QuestObjectives{.player = 3, .counters = {{5, 2}}}, kSecond);
  CHECK(Broke(guest, "authority.host-only"));
  auto again = Guest();
  again.Received(1, proto::QuestObjectives{.player = 1, .counters = {{5, 2}, {5, 3}}}, kSecond);
  CHECK(Rules(again) == std::vector<std::string>{"value.range"});
  auto host = Host();
  host.Received(2, proto::QuestObjectives{.player = 2}, kSecond);
  CHECK(Broke(host, "authority.host-only"));
}

TEST_CASE("referee: the story mark is the host's, its flags known") {
  auto guest = Guest();
  guest.Received(1, proto::StoryProgress{.player = 1, .mainDone = 9}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::StoryProgress{.player = 3, .mainDone = 9}, kSecond);
  CHECK(Broke(guest, "authority.host-only"));
  auto odd = Guest();
  odd.Received(1, proto::StoryProgress{.player = 1, .flags = 8}, kSecond);
  CHECK(Rules(odd) == std::vector<std::string>{"value.range"});
  auto host = Host();
  host.Received(2, proto::StoryProgress{.player = 2}, kSecond);
  CHECK(Broke(host, "authority.host-only"));
}

TEST_CASE("referee: a point of no return is the host's word, in a known way") {
  auto guest = Guest();
  guest.Received(1, proto::NoReturn{}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NoReturn{.how = proto::kNoReturnCheckpoint}, kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::NoReturn{.how = 9}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
  auto host = Host();
  host.Received(2, proto::NoReturn{}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only"});
}

// docs/architecture/combat.md, "Hits between NPCs".
TEST_CASE("referee: an NPC's strike is made by an NPC its striker's game runs") {
  const auto guests = regions::MakeNpcId(2, 1), others = regions::MakeNpcId(3, 1);
  const auto has = [](const std::vector<std::string> &rules, std::string_view rule) {
    return std::ranges::find(rules, rule) != rules.end();
  };
  auto host = Host();
  host.Sent(0, proto::NpcSpawn{.npc = 1, .record = 1}, kSecond);
  host.Received(2, proto::NpcSpawn{.npc = guests, .record = 1}, kSecond);
  host.Received(3, proto::NpcSpawn{.npc = others, .record = 1}, kSecond);
  // Guest 2's ganger shoots the host's.
  host.Received(
      2,
      proto::NpcStrike{.npc = 1, .damage = 6.f, .flags = proto::kStrikeByNpc, .attacker = guests},
      kSecond);
  // One with no session id of its own.
  host.Received(2, proto::NpcStrike{.npc = 1, .damage = 6.f, .flags = proto::kStrikeByNpc},
                kSecond);
  CHECK(Rules(host).empty());
  // In the name of guest 3's NPC: not guest 2's to say.
  host.Received(
      2,
      proto::NpcStrike{.npc = 1, .damage = 6.f, .flags = proto::kStrikeByNpc, .attacker = others},
      kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours"});
  // An attacker without the flag; an NPC that struck itself.
  host.Received(2, proto::NpcStrike{.npc = 1, .damage = 6.f, .attacker = guests}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"value.range"});
  host.Received(2,
                proto::NpcStrike{
                    .npc = guests, .damage = 6.f, .flags = proto::kStrikeByNpc, .attacker = guests},
                kSecond);
  CHECK(has(Rules(host), "value.range"));
  // Passed to the NPC's owner: in the striker's name, by its NPC.
  auto guest = Guest();
  guest.Sent(1, proto::NpcSpawn{.npc = guests, .record = 1}, kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = others, .record = 1}, kSecond);
  guest.Received(1, proto::NpcSpawn{.npc = 1, .record = 1}, kSecond);
  guest.Received(1,
                 proto::NpcStrike{.player = 3,
                                  .npc = guests,
                                  .damage = 6.f,
                                  .flags = proto::kStrikeByNpc,
                                  .attacker = others},
                 kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(
      1,
      proto::NpcStrike{
          .player = 3, .npc = guests, .damage = 6.f, .flags = proto::kStrikeByNpc, .attacker = 1},
      kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.not-yours"});
  // Gone from our view, then handed to the striker (sim-fuzz --mix, seed
  // 90762): the host tells the games that see its new owner.
  guest.Received(1, proto::NpcGone{.npc = 1, .reason = proto::kGoneAway}, kSecond);
  guest.Received(
      1,
      proto::NpcStrike{
          .player = 3, .npc = guests, .damage = 7.f, .flags = proto::kStrikeByNpc, .attacker = 1},
      2 * kSecond);
  CHECK(Rules(guest).empty());
  // A boss's AI event its behaviour repeats is a pulse; a pulse names an event.
  guest.Received(
      1,
      proto::NpcAnims{
          .npcs = {proto::NpcAnim{
              .npc = 1, .flags = proto::kNpcAnimAiPulse, .aiEvent = 0x1234, .aiSeq = 3}}},
      kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(
      1, proto::NpcAnims{.npcs = {proto::NpcAnim{.npc = 1, .flags = proto::kNpcAnimAiPulse}}},
      kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: a device's and a vehicle's strike, an NPC's effect, as their striker fits") {
  const auto guests = regions::MakeNpcId(2, 1), others = regions::MakeNpcId(3, 1);
  auto host = Host();
  host.Sent(0, proto::NpcSpawn{.npc = 1, .record = 1}, kSecond);
  host.Received(2, proto::NpcSpawn{.npc = guests, .record = 1}, kSecond);
  host.Received(3, proto::NpcSpawn{.npc = others, .record = 1}, kSecond);
  // A turret's shot (a device names no attacker); a car of guest 2's world,
  // its driver guest 2's NPC; a burning guest 2's NPC put on the host's.
  host.Received(2,
                proto::NpcStrike{
                    .npc = 1, .damage = 4.f, .flags = proto::kStrikeByDevice, .source = 0xC0FFEE},
                kSecond);
  host.Received(2,
                proto::NpcStrike{.npc = 1,
                                 .damage = 60.f,
                                 .flags = proto::kStrikeByVehicle | proto::kStrikeByNpc,
                                 .attacker = guests,
                                 .source = proto::MakeTrafficId(2, 5)},
                kSecond);
  host.Received(
      2,
      proto::NpcEffect{.npc = 1, .effects = {0x11}, .by = proto::kStrikeByNpc, .attacker = guests},
      kSecond);
  CHECK(Rules(host).empty());
  // Guest 3's car, guest 3's NPC: not guest 2's to name.
  host.Received(2,
                proto::NpcStrike{.npc = 1,
                                 .damage = 60.f,
                                 .flags = proto::kStrikeByVehicle,
                                 .source = proto::MakeTrafficId(3, 5)},
                kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours"});
  host.Received(
      2,
      proto::NpcEffect{.npc = 1, .effects = {0x11}, .by = proto::kStrikeByNpc, .attacker = others},
      kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-yours"});
  // A device with an attacker; an effect's attacker without its bit.
  host.Received(2,
                proto::NpcStrike{.npc = 1,
                                 .damage = 4.f,
                                 .flags = proto::kStrikeByDevice,
                                 .attacker = guests,
                                 .source = 0xC0FFEE},
                kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"value.range"});
  host.Received(2, proto::NpcEffect{.npc = 1, .effects = {0x11}, .attacker = guests}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"value.range"});
}

TEST_CASE("referee: a silent guest is the host's word, of another guest of the roster") {
  auto guest = Guest();
  guest.Received(1, proto::PlayerSilent{.player = 3}, 2 * kSecond);
  guest.Received(1, proto::PlayerSilent{.player = 3}, 2 * kSecond); // a repeat
  guest.Received(1, proto::PlayerSilent{.player = 3, .silent = 0}, 3 * kSecond);
  CHECK(Rules(guest).empty());
  // The host, ourselves, nobody of the roster.
  for (const proto::PlayerId player : {1u, 2u, 5u})
    guest.Received(1, proto::PlayerSilent{.player = player}, 3 * kSecond);
  CHECK(Rules(guest) ==
        std::vector<std::string>{"silent.broken", "silent.broken", "silent.broken"});
  auto host = Host();
  host.Received(2, proto::PlayerSilent{.player = 3}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only"});
}

TEST_CASE("referee: a guest's own gig is its word to the host alone") {
  auto host = Host();
  host.Received(2, proto::OwnGig{.player = 2, .quest = 7}, kSecond);
  host.Received(2, proto::OwnGig{.player = 2}, 2 * kSecond);
  CHECK(Rules(host).empty());
  auto guest = Guest();
  guest.Received(1, proto::OwnGig{.player = 3, .quest = 7}, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.guest-only"});
}

TEST_CASE("referee: a player away keeps its place, its words over until it is back") {
  const auto camera = static_cast<std::uint32_t>(proto::RemoteSort::Camera);
  auto guest = Guest();
  guest.Received(1, proto::PlayerAway{.player = 3}, 2 * kSecond);
  // Said again (a resync): nothing new. What an away player is: no car out,
  // doing nothing.
  guest.Received(1, proto::PlayerAway{.player = 3}, 2 * kSecond);
  guest.Received(1, proto::OwnCar{.player = 3}, 2 * kSecond);
  guest.Received(1, proto::Activity{.player = 3}, 2 * kSecond);
  CHECK(Rules(guest).empty());
  guest.Received(1, proto::OwnCar{.player = 3, .vehicle = 9}, 2 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"stuck.after-leave"});
  // Back: its new game's own again.
  guest.Received(1, proto::PlayerAway{.player = 3, .away = 0}, 3 * kSecond);
  guest.Received(1,
                 proto::Activity{.player = 3, .kind = proto::ActivityKind::Remote, .entry = camera},
                 3 * kSecond);
  CHECK(Rules(guest).empty());
  // Never the host, never ourselves, never a player outside the roster.
  guest.Received(1, proto::PlayerAway{.player = 1}, 3 * kSecond);
  guest.Received(1, proto::PlayerAway{.player = 2}, 3 * kSecond);
  guest.Received(1, proto::PlayerAway{.player = 5}, 3 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"away.broken", "away.broken", "away.broken"});
  // Never a guest's word.
  auto host = Host();
  host.Received(2, proto::PlayerAway{.player = 3}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.host-only"});
}

TEST_CASE("referee: a twitch whose spawn its host could not resend is not told") {
  // A guest back in the session lost the host's resync with the spawn in
  // it; the host twitched the NPC, then quit, its goodbye lost too
  // (sim-fuzz --players 3, seed 3012, 2026-12-23).
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  guest.Received(1, proto::NpcReaction{.npc = 9, .type = proto::kReactionTwitch}, 2 * kSecond);
  guest.Received(1, proto::NpcReaction{.npc = 9, .type = proto::kReactionTwitch}, 2'400'000);
  // Silent since: never told, however long.
  guest.Tick(9 * kSecond);
  guest.Tick(60 * kSecond);
  CHECK(Rules(guest).empty());
  // A host that goes on talking and never spawns it is told.
  auto talking = Guest();
  talking.Received(1, proto::NpcSpawn{.npc = 7, .record = 1}, kSecond);
  talking.Received(1, proto::NpcReaction{.npc = 9, .type = proto::kReactionTwitch}, 2 * kSecond);
  talking.Received(1, proto::NpcHealth{.npc = 7, .health = 0.5f}, 8 * kSecond);
  talking.Tick(8'500'000);
  CHECK(Rules(talking) == std::vector<std::string>{"ids.unknown-npc"});
}

TEST_CASE("referee: how a body lies is asked by its owner, answered once by another") {
  const std::vector<proto::RagdollBody> bodies{
      {.offset = {0, 0, 10}, .rotation = {0, 0, 0, 32767}}};
  auto host = Host();
  host.Sent(0, proto::NpcSpawn{.npc = 1, .record = 1}, kSecond);
  host.Sent(0, proto::NpcGone{.npc = 1, .reason = proto::kGoneDead}, kSecond);
  // Unasked; then asked, once each.
  host.Received(2, proto::CorpseSeen{.player = 2, .npc = 1, .bodies = bodies}, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"reply.unasked"});
  host.Sent(2, proto::CorpseSeen{.player = 1, .npc = 1}, kSecond);
  host.Received(2, proto::CorpseSeen{.player = 2, .npc = 1, .bodies = bodies}, 2 * kSecond);
  CHECK(Rules(host).empty());
  host.Received(2, proto::CorpseSeen{.player = 2, .npc = 1, .bodies = bodies}, 4 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"oneshot.corpse-seen-twice"});
  // A guest asks of its own NPCs alone.
  host.Received(2, proto::CorpseSeen{.player = 2, .npc = 1}, 5 * kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"authority.not-owner"});
  // Asked by the host of its NPC: a guest hears it.
  auto guest = Guest();
  guest.Received(1, proto::NpcSpawn{.npc = 1, .record = 1}, kSecond);
  guest.Received(1, proto::NpcGone{.npc = 1, .reason = proto::kGoneDead}, kSecond);
  guest.Received(1, proto::CorpseSeen{.player = 1, .npc = 1}, kSecond);
  CHECK(Rules(guest).empty());
}

TEST_CASE("referee: one loot: no claim on a thing no list names, nothing given twice") {
  const proto::LootKey box{proto::LootKind::Placed, 77};
  const proto::LootTaken one{.what = box, .item = {5, 1, 1}, .refused = 0, .taker = 2};
  auto host = Host();
  host.Received(2, one, kSecond);
  CHECK(Rules(host) == std::vector<std::string>{"ids.unknown-loot"});
  host.Sent(2, proto::LootList{.what = box, .stacks = {{.item = {5, 1, 1}}}}, kSecond);
  host.Received(2, one, kSecond);
  CHECK(Rules(host).empty());

  auto guest = Guest(); // player 2
  guest.Received(1, proto::LootList{.what = box, .stacks = {{.item = {5, 1, 1}}}}, kSecond);
  guest.Received(1, one, kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"reply.unasked"}); // we claimed nothing
  guest.Received(1, proto::LootList{.what = box, .stacks = {{.item = {5, 1, 1}}}}, 2 * kSecond);
  guest.Sent(1, one, 2 * kSecond);
  guest.Received(1, one, 2 * kSecond);
  CHECK(Rules(guest).empty());
  auto other = one;
  other.taker = 3;
  guest.Received(1, other, 3 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"oneshot.loot-taken-twice"});
  guest.Received(1, proto::LootList{.what = box, .flags = proto::kLootInsist}, 4 * kSecond);
  CHECK(Rules(guest) == std::vector<std::string>{"authority.loot-ask-back"});
}
