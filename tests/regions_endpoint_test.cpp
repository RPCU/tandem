// Per-player regions through real endpoints over loopback UDP
// (docs/architecture/regions.md): any game owns NPCs, linked players show
// them, requests reach the owner, ownership hands over when the owner
// leaves, under loss too, and an owner that vanishes leaves heirs.

#include "ports.hpp"
#include "referee_expect.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/sim/virtual_clock.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <functional>
#include <sstream>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
using regions::MakeNpcId;
using test::NextPort;

constexpr Timing kQuick{
    .timeout = 1000ms, .takeover = 400ms, .digest = 100ms, .resyncCooldown = 200ms};
// For a test that runs one game alone a while (another's endpoint not
// updated): nobody is taken for gone meanwhile.
constexpr Timing kPatient{
    .timeout = 5000ms, .takeover = 400ms, .digest = 100ms, .resyncCooldown = 200ms};

// What one game does with its endpoint's events: the proxies it shows, the
// NPCs it runs, and its answers to hand-overs (as Npcs.reds gives them).
struct Game {
  Endpoint *endpoint{};
  std::set<proto::NpcId> proxies, running;
  std::map<proto::NpcId, proto::NpcHandoverState> took;
  std::map<proto::NpcId, proto::Vec3> where;   // the NPCs we run
  std::map<proto::NpcId, proto::Vec3> shownAt; // where each proxy was spawned
  std::map<proto::NpcId, std::uint64_t> looks; // each proxy's look, as last said
  int relooks{};                               // a proxy's new look said
  std::map<proto::NpcId, std::uint8_t> scales; // NpcScale heard (enemy scaling)
  int scaleWords{};
  std::vector<proto::NpcId> asked;
  int duplicateSpawns{}, strayGones{}, hits{}, strikes{}, effects{}, hacks{}, actions{}, replies{},
      noises{}, playerHits{}, cues{}, shotsAt{}, shotHits{}, states{}, lost{}, playerHacks{},
      areaHits{}, npcWords{}, kills{};
  bool refuse{}, fail{};
  // holdActions: an action asked of our NPC is not answered (our game is
  // busy); the test answers for it.
  bool holdActions{};
  std::vector<proto::NpcAction> heldActions;
  // holdGives: an ask to give is not answered (our game is busy); the test
  // answers for it (gives).
  bool holdGives{};
  std::vector<proto::NpcId> gives;
  // late: a take is not answered (our game is behind a loading screen); the
  // test answers for it (held).
  bool late{};
  std::vector<proto::NpcId> held;
  std::vector<proto::PlayerId> linked;
  std::set<proto::PlayerId> everLinked; // every player a RegionsChanged named
  proto::PlayerId leader{};
  std::map<proto::NpcId, float> levels; // the owners' NpcLevel
  std::vector<proto::Defended> defended;
  std::vector<proto::NpcStrike> struck; // every strike heard
  float giveHealth{0.4f};
  // The ledger (regions.md §14): the placed NPCs said, the deaths heard.
  std::map<proto::NpcId, std::uint64_t> placed;
  std::vector<proto::NpcDeath> deaths;
  std::vector<proto::WorldRewound> rewinds; // the host's save loads heard
  // Each NpcGone heard of a proxy, in order (npcs.md, "Outcomes").
  std::map<proto::NpcId, std::vector<std::uint8_t>> gones;
  std::vector<proto::TrafficLights> lights; // the other games' traffic lights

  void Announce(std::uint32_t counter, proto::Vec3 at = {}) {
    const auto npc = MakeNpcId(endpoint->You(), counter);
    running.insert(npc);
    endpoint->SendNpcSpawn({.npc = npc, .record = 100 + counter, .position = at});
    endpoint->SendNpcHealth({.npc = npc, .health = 1.f});
    Move(npc, at);
  }
  void Move(proto::NpcId npc, proto::Vec3 at) {
    where[npc] = at;
    endpoint->SendNpcStates({.npcs = {{.npc = npc, .position = at}}});
  }

  void See(const std::vector<SessionEvent> &events) {
    for (const auto &event : events) {
      if (const auto *spawn = std::get_if<events::HostNpcSpawn>(&event)) {
        const auto &said = spawn->spawn;
        const auto look = looks.find(said.npc);
        // One shown already, in a new look: its owner's game changed it.
        if (proxies.contains(said.npc) && look != looks.end() && look->second != said.appearance)
          ++relooks;
        else {
          duplicateSpawns += proxies.insert(said.npc).second ? 0 : 1;
          shownAt[said.npc] = said.position;
        }
        looks[said.npc] = said.appearance;
      } else if (const auto *gone = std::get_if<events::HostNpcGone>(&event)) {
        gones[gone->gone.npc].push_back(gone->gone.reason);
        strayGones += proxies.erase(gone->gone.npc) > 0 ? 0 : 1;
      } else if (const auto *s = std::get_if<events::HostNpcStates>(&event))
        states += static_cast<int>(s->states.npcs.size());
      else if (std::holds_alternative<events::NpcHitBy>(event))
        ++hits;
      else if (const auto *combat = std::get_if<events::Combat>(&event)) {
        strikes += std::holds_alternative<proto::NpcStrike>(combat->message) ? 1 : 0;
        if (const auto *strike = std::get_if<proto::NpcStrike>(&combat->message))
          struck.push_back(*strike);
        areaHits += std::holds_alternative<proto::AreaHit>(combat->message) ? 1 : 0;
        kills += std::holds_alternative<proto::ScriptedKill>(combat->message) ? 1 : 0;
        if (const auto *level = std::get_if<proto::NpcLevel>(&combat->message))
          levels[level->npc] = level->level;
        if (const auto *defence = std::get_if<proto::Defended>(&combat->message))
          defended.push_back(*defence);
        if (const auto *place = std::get_if<proto::NpcPlaced>(&combat->message))
          placed[place->npc] = place->entity;
        if (const auto *death = std::get_if<proto::NpcDeath>(&combat->message))
          deaths.push_back(*death);
        if (const auto *rewound = std::get_if<proto::WorldRewound>(&combat->message))
          rewinds.push_back(*rewound);
        if (const auto *said = std::get_if<proto::TrafficLights>(&combat->message))
          lights.push_back(*said);
        npcWords += std::holds_alternative<proto::NpcWound>(combat->message) ||
                            std::holds_alternative<proto::NpcPoise>(combat->message) ||
                            std::holds_alternative<proto::NpcScale>(combat->message)
                        ? 1
                        : 0;
        if (const auto *scale = std::get_if<proto::NpcScale>(&combat->message)) {
          scales[scale->npc] = scale->players;
          ++scaleWords;
        }
      } else if (std::holds_alternative<events::HostPlayerHack>(event))
        ++playerHacks;
      // What an owner says about its NPC to the games that show it.
      else if (std::holds_alternative<events::HostNpcAnims>(event) ||
               std::holds_alternative<events::HostNpcHold>(event) ||
               std::holds_alternative<events::HostNpcShot>(event) ||
               std::holds_alternative<events::HostNpcHealth>(event) ||
               std::holds_alternative<events::HostNpcStatus>(event) ||
               std::holds_alternative<events::HostNpcHackState>(event) ||
               std::holds_alternative<events::HostActorPose>(event))
        ++npcWords;
      else if (std::holds_alternative<events::NpcEffectBy>(event))
        ++effects;
      else if (std::holds_alternative<events::NpcHackBy>(event))
        ++hacks;
      else if (const auto *action = std::get_if<events::NpcActionBy>(&event)) {
        ++actions;
        if (holdActions) {
          heldActions.push_back(action->action);
          continue;
        }
        endpoint->SendNpcActionReply(
            action->action.player,
            {.npc = action->action.npc, .kind = action->action.kind, .accepted = true});
      } else if (std::holds_alternative<events::NpcActionAnswered>(event))
        ++replies;
      else if (std::holds_alternative<events::NoiseBy>(event))
        ++noises;
      else if (std::holds_alternative<events::HitByNpc>(event))
        ++playerHits;
      else if (std::holds_alternative<events::HostNpcCue>(event))
        ++cues;
      else if (std::holds_alternative<events::ShotAtUs>(event))
        ++shotsAt;
      else if (std::holds_alternative<events::ShotHitBy>(event))
        ++shotHits;
      else if (const auto *regions = std::get_if<events::RegionsChanged>(&event)) {
        linked = regions->linked;
        leader = regions->leader;
        everLinked.insert(linked.begin(), linked.end());
      } else if (const auto *give = std::get_if<events::NpcGive>(&event)) {
        asked.push_back(give->npc);
        if (holdGives) {
          gives.push_back(give->npc);
          continue;
        }
        if (refuse) {
          endpoint->RefuseNpc(give->npc);
          continue;
        }
        // Brain off, the body stays as a proxy.
        running.erase(give->npc);
        proxies.insert(give->npc);
        endpoint->GiveNpc({.npc = give->npc,
                           .to = give->to,
                           .position = where[give->npc],
                           .health = giveHealth,
                           .flags = proto::kHandoverCombat,
                           .target = give->to,
                           .effects = {{.record = 77, .remaining = 3.f}}});
      } else if (const auto *take = std::get_if<events::NpcTake>(&event)) {
        if (late) {
          held.push_back(take->state.npc);
          continue;
        }
        if (fail) {
          proxies.erase(take->state.npc);
          endpoint->AdoptNpc(take->state.npc, false);
          continue;
        }
        // The proxy wakes up.
        proxies.erase(take->state.npc);
        running.insert(take->state.npc);
        took[take->state.npc] = take->state;
        where[take->state.npc] = take->state.position;
        endpoint->AdoptNpc(take->state.npc, true);
      } else if (const auto *owner = std::get_if<events::NpcOwnerChanged>(&event)) {
        if (owner->was == endpoint->You() && running.erase(owner->npc) > 0) {
          // Taken from us without our giving it (our world was rebuilt).
          ++lost;
        }
      }
    }
  }
};

struct Session {
  std::unique_ptr<Endpoint> host, a, b;
  Game h, ga, gb;

  std::vector<Game *> Games() {
    std::vector<Game *> out{&h};
    if (a)
      out.push_back(&ga);
    if (b)
      out.push_back(&gb);
    return out;
  }

  bool Until(const std::function<bool()> &done, std::chrono::milliseconds limit = 3s) {
    const auto deadline = std::chrono::steady_clock::now() + test::Patience(limit);
    while (std::chrono::steady_clock::now() < deadline) {
      for (auto *game : Games())
        game->See(game->endpoint->Update(1ms));
      if (done())
        return true;
    }
    return false;
  }
  void For(std::chrono::milliseconds time) {
    Until([] { return false; }, time);
  }
};

void Place(Endpoint &endpoint, float x) { endpoint.SendLocalState({.position = {x, 0.f, 0.f}}); }

std::unique_ptr<Session> Start(bool three = false, Timing timing = kQuick) {
  const auto port = NextPort();
  std::string error;
  auto s = std::make_unique<Session>();
  s->host = Endpoint::Host({"host"}, port, error, timing);
  s->a = Endpoint::Join({"a"}, "127.0.0.1", port, error, timing);
  REQUIRE((s->host && s->a));
  if (three) {
    s->b = Endpoint::Join({"b"}, "127.0.0.1", port, error, timing);
    REQUIRE(s->b);
  }
  s->h.endpoint = s->host.get();
  s->ga.endpoint = s->a.get();
  s->gb.endpoint = s->b.get();
  REQUIRE(s->Until([&] {
    return s->a->Players().size() == (three ? 3u : 2u) && (!three || s->b->Players().size() == 3u);
  }));
  return s;
}

std::set<proto::NpcId> Keys(const std::map<proto::NpcId, proto::NpcSpawn> &npcs) {
  std::set<proto::NpcId> out;
  for (const auto &[id, spawn] : npcs)
    out.insert(id);
  return out;
}
} // namespace

TEST_CASE("a guest runs NPCs of its own: the host and the other guest show them as proxies") {
  auto s = Start(true);
  s->ga.Announce(1);
  s->ga.Announce(2);
  const auto one = MakeNpcId(s->a->You(), 1), two = MakeNpcId(s->a->You(), 2);
  REQUIRE(s->Until([&] { return s->h.proxies.size() == 2 && s->gb.proxies.size() == 2; }));
  CHECK(s->host->NpcOwner(one) == s->a->You());
  CHECK(s->b->NpcOwner(two) == s->a->You());
  CHECK(s->a->OwnsNpc(one));
  CHECK_FALSE(s->host->OwnsNpc(one));
  CHECK(Keys(s->host->ProxiedNpcs()) == std::set<proto::NpcId>{one, two});
  CHECK(s->a->ProxiedNpcs().empty());
  // Its states reach both, never itself.
  REQUIRE(s->Until([&] { return s->h.states >= 2 && s->gb.states >= 2; }));
  CHECK(s->ga.states == 0);

  // The host's own NPC next to them: everyone's ids stay apart.
  s->h.Announce(1);
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(1) && s->gb.proxies.size() == 3; }));
  CHECK(s->a->NpcOwner(1) == s->host->You());

  // Its death reaches both.
  s->a->SendNpcGone({.npc = one, .reason = proto::kGoneDead, .killer = s->b->You()});
  REQUIRE(s->Until([&] { return !s->h.proxies.contains(one) && !s->gb.proxies.contains(one); }));
  CHECK(s->host->NpcOwner(one) == proto::kNoPlayer);
  CHECK(s->h.duplicateSpawns + s->ga.duplicateSpawns + s->gb.duplicateSpawns == 0);
}

TEST_CASE("an owner's new look for its NPC reaches the games that show it, once") {
  auto s = Start(true);
  s->ga.Announce(1);
  s->h.Announce(1);
  const auto theirs = MakeNpcId(s->a->You(), 1), hosts = MakeNpcId(s->host->You(), 1);
  REQUIRE(s->Until([&] {
    return s->h.proxies.contains(theirs) && s->gb.proxies.size() == 2 &&
           s->ga.proxies.contains(hosts);
  }));
  // Their games changed the looks (a boss's stage): each said twice.
  for (int i = 0; i < 2; ++i) {
    s->a->SendNpcSpawn({.npc = theirs, .record = 101, .appearance = 0xB0});
    s->host->SendNpcSpawn({.npc = hosts, .record = 101, .appearance = 0xC0});
  }
  REQUIRE(s->Until([&] { return s->h.relooks == 1 && s->gb.relooks == 2 && s->ga.relooks == 1; }));
  s->For(400ms); // digests and resyncs: no repeat
  CHECK(s->h.relooks + s->ga.relooks + s->gb.relooks == 4);
  CHECK(s->gb.looks[theirs] == 0xB0);
  CHECK(s->ga.looks[hosts] == 0xC0);
  // Kept for whoever shows them later.
  CHECK(s->host->ProxiedNpcs().at(theirs).appearance == 0xB0);
  CHECK(s->b->ProxiedNpcs().at(hosts).appearance == 0xC0);
  CHECK(s->h.duplicateSpawns + s->ga.duplicateSpawns + s->gb.duplicateSpawns == 0);
}

TEST_CASE("an NPC's outcome moves on as its owner says, never back: every game shows it") {
  // Knocked out, killed where it lay, its body gone; another disposed of
  // dead. The host's and a guest's NPCs, shown by the two other games.
  auto s = Start(true);
  s->h.Announce(1);
  s->ga.Announce(1);
  s->h.Announce(2);
  const auto hosts = MakeNpcId(s->host->You(), 1), guests = MakeNpcId(s->a->You(), 1),
             corpse = MakeNpcId(s->host->You(), 2);
  REQUIRE(s->Until([&] {
    return s->ga.proxies.contains(hosts) && s->gb.proxies.contains(hosts) &&
           s->h.proxies.contains(guests) && s->gb.proxies.contains(guests) &&
           s->gb.proxies.contains(corpse);
  }));
  for (auto [owner, npc] : {std::pair{s->host.get(), hosts}, std::pair{s->a.get(), guests}}) {
    owner->SendNpcGone({.npc = npc, .reason = proto::kGoneKnockedOut, .killer = owner->You()});
    owner->SendNpcGone({.npc = npc, .reason = proto::kGoneDead, .killer = owner->You()});
    // Said again, or back to a knock-out: nothing more.
    owner->SendNpcGone({.npc = npc, .reason = proto::kGoneDead, .killer = owner->You()});
    owner->SendNpcGone({.npc = npc, .reason = proto::kGoneKnockedOut, .killer = owner->You()});
    owner->SendNpcGone({.npc = npc, .reason = proto::kGoneAway});
  }
  s->host->SendNpcGone({.npc = corpse, .reason = proto::kGoneDead});
  s->host->SendNpcGone({.npc = corpse, .reason = proto::kGoneDisposed});
  const std::vector<std::uint8_t> moved{proto::kGoneKnockedOut, proto::kGoneDead, proto::kGoneAway};
  const std::vector<std::uint8_t> disposed{proto::kGoneDead, proto::kGoneDisposed};
  REQUIRE(s->Until([&] {
    return s->ga.gones[hosts].size() == 3 && s->gb.gones[hosts].size() == 3 &&
           s->h.gones[guests].size() == 3 && s->gb.gones[guests].size() == 3 &&
           s->gb.gones[corpse].size() == 2;
  }));
  s->For(150ms);
  CHECK(s->ga.gones[hosts] == moved);
  CHECK(s->gb.gones[hosts] == moved);
  CHECK(s->h.gones[guests] == moved);
  CHECK(s->gb.gones[guests] == moved);
  CHECK(s->gb.gones[corpse] == disposed);
}

TEST_CASE("a body goes from the game that parts from its owner, the host's as a guest's") {
  // An owner's word that its NPC's body went reaches only the games linked
  // with it: a game that walks away drops the body with its owner's NPCs, or
  // it would lie there for the rest of the session.
  auto s = Start();
  s->h.Announce(1);
  s->ga.Announce(1);
  const auto hosts = MakeNpcId(s->host->You(), 1), guests = MakeNpcId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(hosts) && s->h.proxies.contains(guests); }));
  s->host->SendNpcGone({.npc = hosts, .reason = proto::kGoneDead, .killer = s->host->You()});
  s->a->SendNpcGone({.npc = guests, .reason = proto::kGoneDead, .killer = s->a->You()});
  REQUIRE(
      s->Until([&] { return s->ga.gones[hosts].size() == 1 && s->h.gones[guests].size() == 1; }));
  Place(*s->host, 0);
  Place(*s->a, 1000);
  REQUIRE(
      s->Until([&] { return s->ga.gones[hosts].size() == 2 && s->h.gones[guests].size() == 2; }));
  const std::vector<std::uint8_t> left{proto::kGoneDead, proto::kGoneAway};
  CHECK(s->ga.gones[hosts] == left);
  CHECK(s->h.gones[guests] == left);
  // Their owners clear them, unheard; back together, nothing comes back
  // and nothing goes twice.
  s->host->SendNpcGone({.npc = hosts, .reason = proto::kGoneAway});
  s->a->SendNpcGone({.npc = guests, .reason = proto::kGoneAway});
  s->For(300ms);
  Place(*s->a, 0);
  REQUIRE(s->Until([&] { return s->a->LinkedWith(1) && s->host->LinkedWith(s->a->You()); }));
  s->For(300ms);
  CHECK(s->ga.gones[hosts] == left);
  CHECK(s->h.gones[guests] == left);
}

TEST_CASE("a save loaded inside the session: the loader's NPCs and bodies go, nobody inherits") {
  // The host's death screen reloads a checkpoint: its old world's NPCs (one
  // alive near the guest, one dead) are not in the new one, and its new
  // scripts know none of them. The guest's own NPC stays. Before, they stood
  // frozen on the guest's screen for good.
  auto s = Start();
  s->h.Announce(1);
  s->h.Announce(2);
  s->ga.Announce(1);
  const auto alive = MakeNpcId(s->host->You(), 1), body = MakeNpcId(s->host->You(), 2),
             guests = MakeNpcId(s->a->You(), 1);
  REQUIRE(s->Until([&] {
    return s->ga.proxies.contains(alive) && s->ga.proxies.contains(body) &&
           s->h.proxies.contains(guests);
  }));
  s->host->SendNpcGone({.npc = body, .reason = proto::kGoneDead, .killer = s->host->You()});
  REQUIRE(s->Until([&] { return s->ga.gones[body].size() == 1; }));
  s->host->OurWorldAnew();
  REQUIRE(
      s->Until([&] { return !s->ga.proxies.contains(alive) && s->ga.gones[body].size() == 2; }));
  CHECK(s->ga.gones[alive] == std::vector<std::uint8_t>{proto::kGoneAway});
  CHECK(s->ga.gones[body].back() == proto::kGoneAway);
  CHECK(s->host->NpcOwner(alive) == proto::kNoPlayer);
  CHECK_FALSE(s->a->OwnsNpc(alive));
  CHECK(s->ga.lost == 0);
  CHECK(s->host->CorpseOwners().count(body) == 0);
  // The guest's own NPC is untouched; the host's next id is announced.
  CHECK(s->a->OwnsNpc(guests));
  s->h.Announce(3);
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(MakeNpcId(s->host->You(), 3)); }));
  s->For(300ms);
  CHECK(s->h.proxies.contains(guests));
}

TEST_CASE("a save loaded inside the session: the others' NPCs are told again to the new world") {
  // The loader's scripts are new: they know none of the proxies the old ones
  // kept, and an owner says a health or a seat only when it changes. Told
  // nothing, a partner's wounded driver came back from the record alone, at
  // full health and out of its seat, in the road where its car drove.
  for (const bool host : {true, false}) {
    CAPTURE(host);
    auto s = Start();
    auto &owner = host ? s->ga : s->h;
    auto &loader = host ? s->h : s->ga;
    owner.Announce(1);
    const auto npc = MakeNpcId(owner.endpoint->You(), 1);
    REQUIRE(s->Until([&] { return loader.proxies.contains(npc); }));
    owner.endpoint->SendNpcHealth({.npc = npc, .health = 0.3f});
    owner.endpoint->SendNpcSeat({.npc = npc, .owner = owner.endpoint->You(), .seat = 42});
    REQUIRE(s->Until([&] {
      const auto &healths = loader.endpoint->NpcHealths();
      const auto it = healths.find(npc);
      return it != healths.end() && it->second.health == 0.3f;
    }));
    s->For(300ms);

    loader.proxies.clear(); // its new world
    loader.endpoint->OurWorldAnew();
    if (!host) // (as net_thread.cpp does)
      loader.endpoint->AskResync(proto::kDomainNpcs);
    // What its new scripts hear, in order: a word on an NPC they show no
    // proxy of is lost on them.
    bool spawn = false, health = false, seat = false;
    const auto until = std::chrono::steady_clock::now() + 1s;
    while (!(spawn && health && seat) && std::chrono::steady_clock::now() < until) {
      const auto events = loader.endpoint->Update(1ms);
      for (const auto &event : events) {
        if (const auto *said = std::get_if<events::HostNpcSpawn>(&event))
          spawn = spawn || said->spawn.npc == npc;
        else if (const auto *share = std::get_if<events::HostNpcHealth>(&event))
          health = health || (spawn && share->health.npc == npc && share->health.health == 0.3f);
        else if (const auto *place = std::get_if<events::HostNpcSeat>(&event))
          seat = seat || (spawn && place->seat.npc == npc && place->seat.seat == 42);
      }
      loader.See(events);
      owner.See(owner.endpoint->Update(1ms));
    }
    CHECK(spawn);
    CHECK(health);
    CHECK(seat);
    CHECK(loader.duplicateSpawns == 0);
  }
}

TEST_CASE("a save loaded inside the session: the others' bodies are shown again where they lie") {
  // No record lists a body, no resync says it, and its owner says it once, as
  // it falls: after our load it was missing on our screen alone.
  for (const bool host : {true, false}) {
    CAPTURE(host);
    auto s = Start();
    auto &owner = host ? s->ga : s->h;
    auto &loader = host ? s->h : s->ga;
    const auto you = owner.endpoint->You();
    const auto dead = MakeNpcId(you, 1), out = MakeNpcId(you, 2), left = MakeNpcId(you, 3),
               ours = MakeNpcId(loader.endpoint->You(), 1);
    for (const std::uint32_t n : {1, 2, 3})
      owner.Announce(n);
    loader.Announce(1);
    REQUIRE(s->Until([&] {
      return loader.proxies.contains(dead) && loader.proxies.contains(out) &&
             loader.proxies.contains(left) && owner.proxies.contains(ours);
    }));
    REQUIRE(owner.endpoint->SendCombat(proto::NpcPlaced{.npc = dead, .entity = 0xABCDE}));
    s->For(200ms);
    owner.endpoint->SendNpcGone(
        {.npc = dead, .reason = proto::kGoneDead, .killer = you, .flags = proto::kGoneNoPool});
    owner.endpoint->SendNpcGone({.npc = out, .reason = proto::kGoneKnockedOut, .killer = you});
    owner.endpoint->SendNpcGone({.npc = left, .reason = proto::kGoneDead, .killer = you});
    loader.endpoint->SendNpcGone(
        {.npc = ours, .reason = proto::kGoneDead, .killer = loader.endpoint->You()});
    const proto::CorpsePose rest{
        .npc = dead,
        .position = {4.f, 5.f, 6.f},
        .yaw = 1.f,
        .bodies = {{.rotation = {0, 0, 0, 32767}}}}; // (a unit turn: the referee checks it)
    REQUIRE(owner.endpoint->SendCombat(rest));
    REQUIRE(s->Until([&] {
      return loader.gones[dead].size() == 1 && loader.gones[out].size() == 1 &&
             loader.gones[left].size() == 1;
    }));
    // One of them went meanwhile.
    owner.endpoint->SendNpcGone({.npc = left, .reason = proto::kGoneAway});
    REQUIRE(s->Until([&] { return loader.gones[left].size() == 2; }));
    s->For(300ms);

    loader.endpoint->OurWorldAnew();
    if (!host)
      loader.endpoint->AskResync(proto::kDomainNpcs);
    std::map<proto::NpcId, std::vector<std::string>> told;
    proto::Vec3 where;
    std::uint8_t flags = 0;
    const auto until = std::chrono::steady_clock::now() + 700ms;
    while (std::chrono::steady_clock::now() < until) {
      for (const auto &event : loader.endpoint->Update(1ms)) {
        if (const auto *said = std::get_if<events::HostNpcSpawn>(&event)) {
          told[said->spawn.npc].push_back("spawn");
          if (said->spawn.npc == dead)
            where = said->spawn.position;
        } else if (const auto *gone = std::get_if<events::HostNpcGone>(&event)) {
          told[gone->gone.npc].push_back(gone->retold ? "again" : "gone");
          if (gone->gone.npc == dead)
            flags = gone->gone.flags;
        } else if (const auto *word = std::get_if<events::Combat>(&event)) {
          if (const auto *lies = std::get_if<proto::CorpsePose>(&word->message))
            told[lies->npc].push_back("rest");
          else if (const auto *placed = std::get_if<proto::NpcPlaced>(&word->message))
            told[placed->npc].push_back("placed");
        }
      }
      owner.See(owner.endpoint->Update(1ms));
    }
    using V = std::vector<std::string>;
    CHECK(told[dead] == V{"spawn", "placed", "again", "rest"}); // in that order, once
    CHECK(told[out] == V{"spawn", "again"});
    CHECK(told[left].empty());
    CHECK(told[ours].empty());
    CHECK(where == rest.position);
    CHECK(flags == proto::kGoneNoPool);
  }
}

TEST_CASE("a save loaded inside the session lets go of the others' NPCs our V held") {
  // An owner keeps a grapple or a carry until its let-go, or until the
  // holder's puppet goes (Takedowns.reds HostKeep): a loader's puppet stays,
  // and its new scripts hold nothing to let go of. A takedown or a finisher
  // ends with its animation.
  for (const bool host : {true, false}) {
    CAPTURE(host);
    auto s = Start();
    auto &owner = host ? s->ga : s->h;
    auto &loader = host ? s->h : s->ga;
    const auto us = loader.endpoint->You();
    const auto id = [&](std::uint32_t counter) {
      return MakeNpcId(owner.endpoint->You(), counter);
    };
    using How = proto::NpcHoldKind;
    const std::vector<std::pair<proto::PlayerId, How>> holds{
        {us, How::Grappled},
        {us, How::Carried},
        {us, How::Takedown},
        {us, How::Finisher},
        {owner.endpoint->You(), How::Grappled}};
    for (std::uint32_t i = 0; i < holds.size(); ++i)
      owner.Announce(i + 1);
    REQUIRE(s->Until([&] { return loader.proxies.size() == holds.size(); }));
    for (std::uint32_t i = 0; i < holds.size(); ++i)
      owner.endpoint->SendNpcHold(
          {.npc = id(i + 1), .player = holds[i].first, .how = holds[i].second});
    REQUIRE(s->Until([&] { return loader.endpoint->NpcHolds().size() == holds.size(); }));
    owner.holdActions = true;
    loader.proxies.clear(); // its new world
    loader.endpoint->OurWorldAnew();
    s->For(300ms);
    // Asked of the owner's game in our V's name, once each; nothing else.
    std::map<proto::NpcId, proto::NpcActionKind> asked;
    for (const auto &action : owner.heldActions) {
      CHECK(action.player == us);
      asked[action.npc] = action.kind;
    }
    CHECK(owner.heldActions.size() == 2);
    CHECK(asked[id(1)] == proto::NpcActionKind::Release);
    CHECK(asked[id(2)] == proto::NpcActionKind::Drop);
  }
}

TEST_CASE("a body dropped on parting from its owner is not spoken of to that game again") {
  // sim-fuzz --players 4, seed 7019: a guest that parted from the host let
  // the body of the host's knocked out NPC go; linked again, it heard that
  // body's reaction (authority.not-shared). Witnesses no more.
  auto s = Start();
  s->h.Announce(1);
  const auto npc = MakeNpcId(s->host->You(), 1);
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(npc); }));
  s->host->SendNpcGone({.npc = npc, .reason = proto::kGoneKnockedOut, .killer = s->host->You()});
  REQUIRE(s->Until([&] { return s->ga.gones[npc].size() == 1; }));
  Place(*s->host, 0);
  Place(*s->a, 1000);
  REQUIRE(s->Until([&] { return s->ga.gones[npc].size() == 2; }));
  Place(*s->a, 0);
  REQUIRE(s->Until([&] { return s->a->LinkedWith(1) && s->host->LinkedWith(s->a->You()); }));
  s->For(200ms);
  // The host's body is killed where it lies, ragdolls: words for its witnesses.
  s->host->SendNpcGone({.npc = npc, .reason = proto::kGoneDead, .killer = s->host->You()});
  s->host->SendNpcReaction({.npc = npc, .type = 7});
  s->For(300ms);
  const std::vector<std::uint8_t> left{proto::kGoneKnockedOut, proto::kGoneAway};
  CHECK(s->ga.gones[npc] == left);
}

TEST_CASE("only the owner speaks for an NPC") {
  auto s = Start(true);
  s->h.Announce(5);
  s->ga.Announce(1);
  const auto theirs = MakeNpcId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->gb.proxies.size() == 2; }));
  // b cannot announce in a's range, kill a's NPC, or move the host's.
  s->b->SendNpcSpawn({.npc = MakeNpcId(s->a->You(), 9), .record = 1});
  s->b->SendNpcGone({.npc = theirs, .reason = proto::kGoneDead});
  s->b->SendNpcHealth({.npc = 5, .health = 0.f});
  s->b->SendNpcGone({.npc = 5});
  s->For(300ms);
  CHECK(s->host->SharedNpcs().size() == 2);
  CHECK(s->h.proxies == std::set<proto::NpcId>{theirs});
  CHECK(s->ga.proxies == std::set<proto::NpcId>{5});
  CHECK(s->host->NpcOwner(theirs) == s->a->You());
}

TEST_CASE("hits, effects, hacks, actions and shots reach the NPC's owner, whoever it is") {
  auto s = Start(true);
  s->h.Announce(5);
  s->ga.Announce(1);
  const auto guests = MakeNpcId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->gb.proxies.size() == 2 && s->h.proxies.size() == 1; }));

  // b on a's NPC: through the host, to a only.
  s->b->SendNpcHit({.npc = guests, .damage = 10.f});
  s->b->SendCombat(proto::NpcStrike{.npc = guests, .damage = 5.f});
  s->b->SendNpcEffect({.npc = guests, .effects = {1}});
  s->b->SendNpcHack({.npc = guests, .action = 3});
  s->b->SendNpcAction({.npc = guests, .kind = proto::NpcActionKind::Grab});
  REQUIRE(s->Until([&] {
    return s->ga.hits == 1 && s->ga.strikes == 1 && s->ga.effects == 1 && s->ga.hacks == 1 &&
           s->ga.actions == 1 && s->gb.replies == 1;
  }));
  CHECK(s->h.hits + s->h.strikes + s->h.effects + s->h.hacks + s->h.actions == 0);

  // The host on a's NPC: straight to a; a's answer comes back to the host.
  s->host->SendNpcHit({.npc = guests, .damage = 10.f});
  CHECK(s->host->SendCombat(proto::NpcStrike{.npc = guests, .damage = 5.f}));
  s->host->SendNpcAction({.npc = guests, .kind = proto::NpcActionKind::Takedown});
  REQUIRE(s->Until([&] { return s->ga.hits == 2 && s->ga.strikes == 2 && s->h.replies == 1; }));
  // The host's hit on its own NPC is its game's business.
  CHECK_FALSE(s->host->SendCombat(proto::NpcStrike{.npc = 5, .damage = 5.f}));

  // Guests on the host's NPC: as before.
  s->a->SendCombat(proto::NpcStrike{.npc = 5, .damage = 5.f});
  s->b->SendNpcAction({.npc = 5, .kind = proto::NpcActionKind::Grab});
  REQUIRE(s->Until([&] { return s->h.strikes == 1 && s->h.actions == 1 && s->gb.replies == 2; }));
  CHECK(s->ga.replies == 0);

  // a's NPC hits, cues and shoots at the host's V and b's: each to its game.
  CHECK(s->a->SendPlayerHit({.player = s->host->You(), .npc = guests, .physical = 5.f}));
  CHECK(s->a->SendPlayerHit({.player = s->b->You(), .npc = guests, .physical = 5.f}));
  s->a->SendNpcCue({.npc = guests, .player = s->b->You(), .cue = proto::NpcCueKind::CombatStart});
  CHECK(s->a->SendNpcShotAt({.player = s->host->You(), .npc = guests}));
  REQUIRE(s->Until([&] {
    return s->h.playerHits == 1 && s->gb.playerHits == 1 && s->gb.cues == 1 && s->h.shotsAt == 1;
  }));
  // ...and nobody speaks for an NPC that is not theirs.
  CHECK_FALSE(s->b->SendPlayerHit({.player = s->host->You(), .npc = guests}));
  CHECK_FALSE(s->b->SendNpcShotAt({.player = s->host->You(), .npc = guests}));
  // The shot the host's game simulated hit its V: a hears it.
  s->host->SendShotHit({.npc = guests});
  s->b->SendNoise({.stim = 1});
  REQUIRE(s->Until([&] { return s->ga.shotHits == 1 && s->ga.noises == 1 && s->h.noises == 1; }));
  CHECK(s->gb.noises == 0);
}

// docs/architecture/combat.md, "Hits between NPCs".
TEST_CASE("an NPC's strike on another game's NPC reaches its owner, named by its attacker") {
  auto s = Start(true);
  s->h.Announce(5);
  s->ga.Announce(1);
  const auto guests = MakeNpcId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->gb.proxies.size() == 2 && s->h.proxies.size() == 1; }));
  const auto byNpc = [](proto::NpcId npc, proto::NpcId attacker) {
    return proto::NpcStrike{
        .npc = npc, .damage = 6.f, .flags = proto::kStrikeByNpc, .attacker = attacker};
  };
  // a's ganger shoots the host's: to the host, in a's name.
  CHECK(s->a->SendCombat(byNpc(5, guests)));
  // The host's shoots a's: straight to a.
  CHECK(s->host->SendCombat(byNpc(guests, 5)));
  REQUIRE(s->Until([&] { return s->h.strikes == 1 && s->ga.strikes == 1; }));
  REQUIRE(s->h.struck.size() == 1);
  CHECK(s->h.struck[0].attacker == guests);
  CHECK(s->h.struck[0].player == s->a->You());
  CHECK((s->h.struck[0].flags & proto::kStrikeByNpc) != 0);
  CHECK(s->ga.struck.back().attacker == 5);
  CHECK(s->ga.struck.back().player == s->host->You());
  // Never in another game's NPC's name, never on one of its own NPCs, never
  // an attacker without the flag, nor an NPC striking itself.
  CHECK_FALSE(s->b->SendCombat(byNpc(5, guests)));
  CHECK_FALSE(s->a->SendCombat(byNpc(guests, 5)));
  CHECK_FALSE(s->a->SendCombat(proto::NpcStrike{.npc = 5, .damage = 6.f, .attacker = guests}));
  CHECK_FALSE(s->host->SendCombat(byNpc(5, 5)));
  // One with no session id of its own strikes all the same.
  CHECK(s->b->SendCombat(byNpc(guests, 0)));
  REQUIRE(s->Until([&] { return s->ga.strikes == 2; }));
  CHECK(s->ga.struck.back().attacker == 0);
  CHECK(s->ga.struck.back().player == s->b->You());
  // The host's turret shoots a's NPC (a device names its entity, no
  // attacker); a's car of no session id runs into the host's NPC.
  CHECK(s->host->SendCombat(proto::NpcStrike{
      .npc = guests, .damage = 4.f, .flags = proto::kStrikeByDevice, .source = 0xC0FFEE}));
  CHECK(s->a->SendCombat(
      proto::NpcStrike{.npc = 5, .damage = 60.f, .flags = proto::kStrikeByVehicle}));
  REQUIRE(s->Until([&] { return s->ga.strikes == 3 && s->h.strikes == 2; }));
  CHECK(s->ga.struck.back().source == 0xC0FFEE);
  CHECK((s->h.struck.back().flags & proto::kStrikeByVehicle) != 0);
  // ...never a device with an attacker, nor a vehicle a's game does not run.
  CHECK_FALSE(s->host->SendCombat(proto::NpcStrike{
      .npc = guests, .flags = proto::kStrikeByDevice, .attacker = 5, .source = 0xC0FFEE}));
  CHECK_FALSE(s->a->SendCombat(proto::NpcStrike{
      .npc = 5, .flags = proto::kStrikeByVehicle, .source = proto::MakeTrafficId(1, 9)}));
  // a's ganger sets the host's NPC alight: its effect, named by it; b may
  // not name it.
  const auto effectsBefore = s->h.effects;
  s->b->SendNpcEffect({.npc = 5, .effects = {0x11}, .by = proto::kStrikeByNpc, .attacker = guests});
  s->a->SendNpcEffect({.npc = 5, .effects = {0x11}, .by = proto::kStrikeByNpc, .attacker = guests});
  REQUIRE(s->Until([&] { return s->h.effects == effectsBefore + 1; }));
  s->For(200ms);
  CHECK(s->h.effects == effectsBefore + 1);
}

TEST_CASE("an NPC's attitudes are its owner's word, through the host to who shows it") {
  auto s = Start(true);
  s->h.Announce(5);
  s->ga.Announce(1);
  const auto guests = MakeNpcId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->gb.proxies.size() == 2 && s->h.proxies.size() == 1; }));
  // a's NPC: neutral to player 1, hostile to 2 and 3; the host's neutral to all three.
  const proto::NpcAttitude provoked{.npc = guests, .towards = 0xFFE9};
  CHECK(s->a->SendCombat(provoked));
  CHECK(s->host->SendCombat(proto::NpcAttitude{.npc = 5, .towards = 0xFFD5}));
  REQUIRE(s->Until([&] {
    return s->host->NpcAttitudes().contains(guests) && s->b->NpcAttitudes().contains(guests) &&
           s->a->NpcAttitudes().contains(5) && s->b->NpcAttitudes().contains(5);
  }));
  CHECK(s->b->NpcAttitudes().at(guests) == provoked);
  CHECK(s->a->NpcAttitudes().at(5).towards == 0xFFD5);
  // Nobody else speaks for it, nor for the host's.
  CHECK_FALSE(s->b->SendCombat(proto::NpcAttitude{.npc = guests, .towards = 0}));
  CHECK_FALSE(s->b->SendCombat(proto::NpcAttitude{.npc = 5, .towards = 0}));
  CHECK_FALSE(s->host->SendCombat(proto::NpcAttitude{.npc = guests, .towards = 0}));
  // It calms down: the change reaches every game that shows it.
  CHECK(s->a->SendCombat(proto::NpcAttitude{.npc = guests, .towards = 0xFFD5}));
  REQUIRE(s->Until([&] {
    return s->b->NpcAttitudes().at(guests).towards == 0xFFD5 &&
           s->host->NpcAttitudes().at(guests).towards == 0xFFD5;
  }));
}

TEST_CASE("an NPC's level is its owner's word; a V's block of its attack goes to the owner") {
  auto s = Start(true);
  s->h.Announce(5);
  s->ga.Announce(1);
  const auto guests = MakeNpcId(s->a->You(), 1);
  const auto host = s->host->You(), a = s->a->You(), b = s->b->You();
  REQUIRE(s->Until([&] { return s->gb.proxies.size() == 2 && s->h.proxies.size() == 1; }));

  // a scales its own NPC (Levels.reds): the host and b give their proxies
  // the same, and the host keeps it for whoever comes next.
  CHECK(s->a->SendCombat(proto::NpcLevel{.npc = guests, .level = 12.5f}));
  CHECK(s->host->SendCombat(proto::NpcLevel{.npc = 5, .level = 30.f}));
  REQUIRE(s->Until([&] {
    return s->h.levels.contains(guests) && s->gb.levels.contains(guests) &&
           s->ga.levels.contains(5) && s->gb.levels.contains(5);
  }));
  CHECK(s->h.levels[guests] == 12.5f);
  CHECK(s->gb.levels[5] == 30.f);
  CHECK_FALSE(s->ga.levels.contains(guests)); // its own word, not echoed
  CHECK_FALSE(s->h.levels.contains(5));
  CHECK(s->host->NpcLevels().at(guests).level == 12.5f);
  // Nobody else speaks for it, nor for the host's.
  CHECK_FALSE(s->b->SendCombat(proto::NpcLevel{.npc = guests, .level = 1.f}));
  CHECK_FALSE(s->b->SendCombat(proto::NpcLevel{.npc = 5, .level = 1.f}));
  CHECK_FALSE(s->host->SendCombat(proto::NpcLevel{.npc = guests, .level = 1.f}));
  // The same level again changes nothing.
  CHECK(s->a->SendCombat(proto::NpcLevel{.npc = guests, .level = 12.5f}));
  s->For(200ms);
  CHECK(s->h.levels[guests] == 12.5f);
  CHECK(s->b->NpcLevels().at(guests).level == 12.5f);

  // a's NPC strikes b, the host's strikes a (what the blocks below answer).
  CHECK(s->a->SendPlayerHit({.player = b, .npc = guests, .physical = 5.f}));
  CHECK(s->host->SendPlayerHit({.player = a, .npc = 5, .physical = 5.f}));
  s->For(200ms);
  // Blocks and parries of a's NPC's attacks: to a, from the host and from b.
  CHECK(s->host->SendCombat(proto::Defended{.npc = guests, .how = proto::DefendKind::Blocked}));
  CHECK(s->b->SendCombat(proto::Defended{.npc = guests, .how = proto::DefendKind::Parried}));
  // Of the host's NPC: to the host, as before; a's own: its game's business.
  CHECK(s->a->SendCombat(proto::Defended{.npc = 5, .how = proto::DefendKind::Blocked}));
  CHECK_FALSE(s->a->SendCombat(proto::Defended{.npc = guests, .how = proto::DefendKind::Blocked}));
  CHECK_FALSE(s->host->SendCombat(proto::Defended{.npc = 5, .how = proto::DefendKind::Blocked}));
  REQUIRE(s->Until([&] { return s->ga.defended.size() == 2 && s->h.defended.size() == 1; }));
  s->For(200ms);
  CHECK(s->gb.defended.empty());
  REQUIRE(s->ga.defended.size() == 2);
  std::set<proto::PlayerId> by{s->ga.defended[0].player, s->ga.defended[1].player};
  CHECK(by == std::set<proto::PlayerId>{host, b});
  CHECK(s->h.defended[0].player == a);
  CHECK(s->h.defended[0].npc == 5);
}

TEST_CASE("an owner's word on its NPC reaches only the games that show it") {
  // The host and a linked; b just past the link distance from the host
  // (kLinkOut), farther still from a: it shows nobody's NPCs.
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 100);
  Place(*s->b, -(regions::kLinkOut + 5.f));
  const auto a = s->a->You(), b = s->b->You();
  s->h.Announce(1, {10.f, 0.f, 0.f});
  s->ga.Announce(1, {100.f, 0.f, 0.f});
  const auto theirs = MakeNpcId(a, 1);
  REQUIRE(s->Until([&] {
    return s->b->Apart() && !s->host->LinkedWith(b) && s->ga.proxies.contains(1) &&
           s->h.proxies.contains(theirs);
  }));
  REQUIRE(s->Until([&] { return s->gb.proxies.empty(); }));
  s->host->SendCombat(proto::Rules{.flags = proto::kRuleFriendlyFire});
  s->For(100ms);
  const auto quiet = s->gb.npcWords;

  // Everything each owner says about its NPC, to b and to everyone.
  const auto speak = [&](Endpoint &owner, proto::NpcId npc, proto::PlayerId to) {
    owner.SendPlayerHit({.player = to, .npc = npc, .physical = 5.f});
    owner.SendNpcCue({.npc = npc, .player = to, .cue = proto::NpcCueKind::CombatStart});
    owner.SendNpcShotAt({.player = to, .npc = npc});
    owner.SendPlayerHack({.player = to, .npc = npc, .action = 1});
    owner.SendNpcShot({.npc = npc});
    owner.SendNpcAnims({.npcs = {{.npc = npc, .stance = 1}}});
    owner.SendNpcHold({.npc = npc, .player = to});
    owner.SendNpcHold({.npc = npc});
    owner.SendCombat(proto::NpcWound{.npc = npc, .part = 1, .wound = 1});
    owner.SendCombat(proto::NpcPoise{.npc = npc, .poise = 0.5f});
    owner.SendNpcHealth({.npc = npc, .health = 0.9f});
    owner.SendCombat(proto::NpcScale{.npc = npc, .players = 2});
    owner.SendCombat(proto::ScriptedKill{.player = to, .npc = npc, .position = {1.f, 2.f, 3.f}});
  };
  speak(*s->host, 1, b);
  speak(*s->a, theirs, b);
  // The same aimed at the games that do show them: these arrive.
  speak(*s->host, 1, a);
  speak(*s->a, theirs, 1);
  REQUIRE(s->Until([&] {
    return s->ga.playerHits == 1 && s->ga.cues == 1 && s->ga.shotsAt == 1 &&
           s->ga.playerHacks == 1 && s->ga.kills == 1 && s->h.playerHits == 1 && s->h.cues == 1 &&
           s->h.shotsAt == 1 && s->h.playerHacks == 1 && s->h.kills == 1;
  }));
  // A V's own hit on another V is not an NPC's: it reaches its target's game.
  CHECK(s->a->SendCombat(proto::AreaHit{.player = b, .physical = 5.f}));
  REQUIRE(s->Until([&] { return s->gb.areaHits == 1; }));
  s->For(200ms);
  CHECK(s->gb.playerHits == 0);
  CHECK(s->gb.cues == 0);
  CHECK(s->gb.shotsAt == 0);
  CHECK(s->gb.playerHacks == 0);
  CHECK(s->gb.kills == 0); // a scripted kill by an NPC b's game never showed
  CHECK(s->gb.npcWords == quiet);
  CHECK(s->gb.scales.empty());
  // The scale reached the games that show the NPC.
  CHECK(s->ga.scales[1] == 2);
  CHECK(s->h.scales[theirs] == 2);
  CHECK(s->gb.proxies.empty());
  CHECK(s->gb.duplicateSpawns == 0);
}

TEST_CASE("traffic lights are an owner's word: for the games linked with it, never back") {
  // The host and a linked; b apart.
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 100);
  Place(*s->b, -(regions::kLinkOut + 5.f));
  const auto a = s->a->You(), b = s->b->You();
  REQUIRE(
      s->Until([&] { return s->b->Apart() && !s->host->LinkedWith(b) && s->host->LinkedWith(a); }));
  // In a name not its own: stamped by the host with a's.
  CHECK(s->a->SendCombat(proto::TrafficLights{
      .owner = 77, .full = true, .lights = {{.entity = 5, .color = proto::kLightRed}}}));
  CHECK(s->host->SendCombat(
      proto::TrafficLights{.lights = {{.entity = 6, .color = proto::kLightYellow}}}));
  // What the wire would refuse is not said.
  CHECK_FALSE(s->host->SendCombat(proto::TrafficLights{.lights = {{.entity = 0}}}));
  CHECK_FALSE(s->host->SendCombat(proto::TrafficLights{.lights = {{.entity = 6, .color = 3}}}));
  REQUIRE(s->Until([&] { return s->h.lights.size() == 1 && s->ga.lights.size() == 1; }));
  s->For(200ms);
  CHECK(s->h.lights.size() == 1);
  CHECK(s->h.lights[0].owner == a);
  CHECK(s->h.lights[0].full);
  CHECK(s->h.lights[0].lights == std::vector<proto::TrafficLight>{{.entity = 5, .color = 1}});
  CHECK(s->ga.lights.size() == 1); // the host's, never its own back
  CHECK(s->ga.lights[0].owner == s->host->You());
  CHECK(s->gb.lights.empty()); // apart: nobody's
}

TEST_CASE("players apart share no NPC; meeting shows both sets; parting drops them again") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 1000);
  REQUIRE(s->Until([&] { return !s->a->LinkedWith(1) && !s->host->LinkedWith(s->a->You()); }));
  CHECK(s->ga.linked.empty());

  s->h.Announce(1);
  s->ga.Announce(1, {1000.f, 0.f, 0.f});
  const auto theirs = MakeNpcId(s->a->You(), 1);
  s->For(400ms);
  CHECK(s->h.proxies.empty());
  CHECK(s->ga.proxies.empty());
  CHECK(s->a->ProxiedNpcs().empty());
  CHECK(s->host->ProxiedNpcs().empty());
  // The record is whole all the same, and each runs its own.
  CHECK(s->host->SharedNpcs().size() == 2);
  CHECK(s->a->OwnsNpc(theirs));
  // Nothing was asked again for it: the digests agree on "nothing to show".
  CHECK(s->a->Checks().Requests() == 0);

  // The guest comes over.
  Place(*s->a, 100);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(theirs) && s->ga.proxies.contains(1); }));
  CHECK(s->ga.linked == std::vector<proto::PlayerId>{1});
  CHECK(s->h.linked == std::vector<proto::PlayerId>{s->a->You()});
  // Sticky: nobody's NPC moved by meeting.
  CHECK(s->a->OwnsNpc(theirs));
  CHECK(s->host->OwnsNpc(1));

  // ...and leaves again.
  Place(*s->a, 1000);
  REQUIRE(s->Until([&] { return s->h.proxies.empty() && s->ga.proxies.empty(); }));
  CHECK(s->a->OwnsNpc(theirs));
  CHECK(s->h.strayGones + s->ga.strayGones == 0);
  CHECK(s->h.duplicateSpawns + s->ga.duplicateSpawns == 0);
  s->For(400ms);
  CHECK(s->a->Checks().Requests() == 0);
}

TEST_CASE("a link shows an owner's NPCs where they are, not where it announced them") {
  // regions-meet: a guest announced its NPCs 400 m out and walked up with
  // them. Linked with nobody, it sent no states, so the link showed them
  // from the spawn's place: the host's game ignored a spawn beyond 250 m and
  // its consistency check made the proxies 2.5 s later.
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->b, 0);
  Place(*s->a, 1000);
  const auto a = s->a->You();
  REQUIRE(s->Until([&] { return s->a->Apart() && !s->host->LinkedWith(a); }));
  s->ga.Announce(1, {1000.f, 0.f, 0.f});
  const auto theirs = MakeNpcId(a, 1);
  REQUIRE(s->Until([&] { return s->host->SharedNpcs().contains(theirs); }));

  // It walks to 400 m with its NPC, still apart, its game saying where the
  // NPC is ten times a second: the host's record follows, nobody shows it.
  Place(*s->a, 400);
  REQUIRE(s->Until(
      [&] {
        s->ga.Move(theirs, {405.f, 0.f, 0.f});
        return s->host->SharedNpcs().at(theirs).position.x == doctest::Approx(405.f);
      },
      3s));
  CHECK(s->a->Apart());
  CHECK(s->h.proxies.empty());
  CHECK(s->gb.proxies.empty());
  CHECK(s->h.states == 0);
  CHECK(s->gb.states == 0);

  // Linked: the host's game and b show it where it was last said to be.
  Place(*s->a, 100);
  REQUIRE(
      s->Until([&] { return s->h.proxies.contains(theirs) && s->gb.proxies.contains(theirs); }));
  CHECK(s->h.shownAt[theirs].x == doctest::Approx(405.f));
  CHECK(s->gb.shownAt[theirs].x == doctest::Approx(405.f));
  CHECK(s->h.duplicateSpawns + s->gb.duplicateSpawns == 0);
}

TEST_CASE("a lost Regions is healed by the players digest: the owner's states flow again") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 1000);
  s->ga.Announce(1, {1000.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->a->Apart() && !s->host->LinkedWith(s->a->You()); }));
  // The guest comes over while everything the host says is lost: the link
  // forms on the host, and its Regions never arrives. Links do not change
  // again: only the digest can tell the guest.
  s->host->SetFaults({.drop = 1.0});
  Place(*s->a, 100);
  REQUIRE(s->Until([&] { return s->host->LinkedWith(s->a->You()); }));
  s->For(50ms);
  s->host->SetFaults({});
  CHECK(s->a->Apart());
  REQUIRE(s->Until([&] { return s->a->LinkedWith(1); }));
  CHECK(s->a->Checks().Requests() >= 1);
  // Linked in its own view, the owner sends its NPC's states again.
  const auto theirs = MakeNpcId(s->a->You(), 1);
  const auto before = s->h.states;
  s->ga.Move(theirs, {120.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->h.states > before; }));
  CHECK(s->host->SharedNpcs().at(theirs).position.x == doctest::Approx(120.f));
}

TEST_CASE("every game knows who runs the area around each player (traffic's AreaOwner)") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 1000);
  const auto a = s->a->You();
  REQUIRE(
      s->Until([&] { return s->a->Apart() && s->a->OwnsArea() && s->host->AreaOwner(a) == a; }));
  CHECK(s->host->OwnsArea());
  CHECK(s->a->AreaOwner(1) == 1u);

  // Deep in the host's region: the host's game runs the world there, in
  // every game's view.
  Place(*s->a, 30);
  REQUIRE(s->Until([&] { return !s->a->OwnsArea() && s->host->AreaOwner(a) == 1u; }));
  CHECK(s->a->AreaOwner(a) == 1u);
  CHECK(s->host->OwnsArea());
  // A step back out, still within the radius: no change (hysteresis).
  Place(*s->a, 55);
  s->For(600ms);
  CHECK_FALSE(s->a->OwnsArea());
  // Out of it: its own again.
  Place(*s->a, 70);
  REQUIRE(s->Until([&] { return s->a->OwnsArea() && s->host->AreaOwner(a) == a; }));
}

TEST_CASE("three players in a row: links are pairwise") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 120);
  Place(*s->b, 240);
  s->h.Announce(1);
  s->ga.Announce(1, {120.f, 0.f, 0.f});
  s->gb.Announce(1, {240.f, 0.f, 0.f});
  const auto as = MakeNpcId(s->a->You(), 1), bs = MakeNpcId(s->b->You(), 1);
  REQUIRE(s->Until([&] {
    return s->h.proxies == std::set<proto::NpcId>{as} &&
           s->ga.proxies == std::set<proto::NpcId>{1, bs} &&
           s->gb.proxies == std::set<proto::NpcId>{as};
  }));
}

TEST_CASE("an NPC is handed over when its owner walks away from it: host to guest and back") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 40);
  s->h.Announce(1, {30.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(1); }));
  s->For(400ms);
  CHECK(s->h.asked.empty()); // both near: nothing moves

  // The host walks off; the guest stays 10 m from the NPC.
  Place(*s->host, -60);
  REQUIRE(s->Until([&] { return s->ga.running.contains(1) && s->host->NpcOwner(1) == 2u; }));
  CHECK(s->a->OwnsNpc(1));
  CHECK_FALSE(s->host->OwnsNpc(1));
  // No pop: the giver keeps its body as a proxy, the receiver's proxy woke up.
  CHECK(s->h.proxies == std::set<proto::NpcId>{1});
  CHECK(s->ga.proxies.empty());
  CHECK(s->h.running.empty());
  // The state came with it.
  const auto &state = s->ga.took.at(1);
  CHECK(state.health == doctest::Approx(0.4f));
  CHECK(state.target == s->a->You());
  CHECK(state.from == s->host->You());
  CHECK((state.flags & proto::kHandoverCombat) != 0);
  REQUIRE(state.effects.size() == 1);
  CHECK(state.effects[0].record == 77);
  REQUIRE(s->Until([&] { return s->host->Handovers() == 1; }));

  // The new owner's states and death are now the word on it.
  s->ga.Move(1, {31.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->h.states > 0; }));
  // The old owner's are not.
  s->host->SendNpcHealth({.npc = 1, .health = 0.f});
  s->host->SendNpcGone({.npc = 1, .reason = proto::kGoneDead});
  s->For(200ms);
  CHECK(s->host->SharedNpcs().contains(1));

  // And back: the guest walks off, the host returns.
  Place(*s->host, 20);
  s->For(300ms);
  Place(*s->a, 140);
  REQUIRE(s->Until([&] { return s->h.running.contains(1) && s->a->NpcOwner(1) == 1u; }));
  CHECK(s->host->OwnsNpc(1));
  CHECK(s->ga.proxies == std::set<proto::NpcId>{1});
  CHECK(s->h.duplicateSpawns + s->ga.duplicateSpawns == 0);
  CHECK(s->h.strayGones + s->ga.strayGones == 0);
}

TEST_CASE("a give sent again after the guest took the NPC and gave it on is not taken twice") {
  auto s = Start(false, kPatient);
  Place(*s->host, 0);
  Place(*s->a, 40);
  s->h.Announce(1, {30.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(1); }));
  const auto pump = [&](
                        Game &game, std::chrono::milliseconds time,
                        const std::function<bool()> &done = [] { return false; }) {
    const auto until = std::chrono::steady_clock::now() + time;
    while (std::chrono::steady_clock::now() < until && !done())
      game.See(game.endpoint->Update(1ms));
    return done();
  };
  // The host walks off: it gives the NPC to a (its state on the way).
  Place(*s->host, -60);
  REQUIRE(pump(s->h, 3s, [&] { return s->host->NpcOwner(1) == s->a->You(); }));
  pump(s->h, 50ms); // (its state leaves at the host's next service)
  // a's game takes it; its answer is slow (the host does not hear it yet),
  // so the host sends its give again a second later, which a has not heard.
  REQUIRE(pump(s->ga, 2s, [&] { return s->ga.running.contains(1); }));
  pump(s->h, 1500ms);
  // a gives the NPC on at once: the host's V came back to it, and keeps it.
  Place(*s->host, 25);
  s->ga.running.erase(1);
  s->ga.proxies.insert(1);
  s->a->GiveNpc({.npc = 1, .to = s->host->You(), .position = {30.f, 0.f, 0.f}});
  REQUIRE(s->Until([&] { return s->h.running.contains(1) && s->host->OwnsNpc(1); }));
  s->For(500ms);
  // The give heard again was the old one: a runs nothing (taken, two games
  // ran one NPC).
  CHECK_FALSE(s->a->OwnsNpc(1));
  CHECK_FALSE(s->ga.running.contains(1));
  CHECK(s->host->NpcOwner(1) == s->host->You());
}

TEST_CASE("a taker's game that answers a give after its retries: unanswered by its endpoint, "
          "and its late refusal ends the NPC") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 40);
  s->h.Announce(1, {30.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(1); }));
  // a's game is behind a loading screen: the give is not answered.
  s->ga.late = true;
  Place(*s->host, -60);
  REQUIRE(s->Until([&] { return s->ga.held.size() == 1; }));
  // Sent again a second later, three times: a's endpoint says nothing in
  // its game's place (it said "accepted", then its game refused: nobody
  // ran the NPC while the host passed it every request for it).
  s->For(4500ms);
  CHECK(s->ga.held.size() == 1);
  CHECK(s->host->NpcOwner(1) == s->a->You());
  // Its game refuses, late: the NPC goes for everyone, as a refusal in time.
  s->ga.late = false;
  s->ga.proxies.erase(1);
  s->a->AdoptNpc(1, false);
  REQUIRE(s->Until([&] { return !s->host->SharedNpcs().contains(1); }));
  CHECK(s->host->NpcOwner(1) == proto::kNoPlayer);
  s->For(300ms);
  CHECK_FALSE(s->h.proxies.contains(1));
  CHECK(s->h.strayGones + s->ga.strayGones == 0);
}

TEST_CASE("a hand-over between two guests, seen by the host") {
  auto s = Start(true);
  Place(*s->host, 20);
  Place(*s->a, 0);
  Place(*s->b, 40);
  s->ga.Announce(1, {35.f, 0.f, 0.f});
  const auto npc = MakeNpcId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->gb.proxies.contains(npc) && s->h.proxies.contains(npc); }));
  // a leaves; the host (20 m... 15 m from it) outranks b: the host takes it.
  Place(*s->a, -70);
  REQUIRE(s->Until([&] { return s->h.running.contains(npc); }));
  CHECK(s->host->OwnsNpc(npc));
  REQUIRE(s->Until([&] { return s->b->NpcOwner(npc) == 1u && s->a->NpcOwner(npc) == 1u; }));
  CHECK(s->gb.proxies.contains(npc));
  // The host leaves too: b is the one left near it.
  Place(*s->host, -60);
  REQUIRE(s->Until([&] { return s->gb.running.contains(npc); }));
  REQUIRE(s->Until([&] { return s->a->NpcOwner(npc) == s->b->You(); }));
  CHECK(s->h.duplicateSpawns + s->ga.duplicateSpawns + s->gb.duplicateSpawns == 0);
}

TEST_CASE("an owner may refuse a hand-over; pinned NPCs are never asked for") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 40);
  s->h.refuse = true;
  s->h.Announce(1, {30.f, 0.f, 0.f});
  s->h.Announce(2, {30.f, 0.f, 0.f});
  s->host->PinNpc(2);
  REQUIRE(s->Until([&] { return s->ga.proxies.size() == 2; }));
  Place(*s->host, -60);
  REQUIRE(s->Until([&] { return !s->h.asked.empty(); }));
  s->For(600ms);
  // Asked once for the first (then left alone for a while), never for the pinned.
  CHECK(s->h.asked == std::vector<proto::NpcId>{1});
  CHECK(s->host->OwnsNpc(1));
  CHECK(s->host->OwnsNpc(2));
  CHECK(s->ga.running.empty());

  // A guest's pin reaches the host's arbitration too.
  s->ga.Announce(1, {35.f, 0.f, 0.f});
  const auto theirs = MakeNpcId(s->a->You(), 1);
  s->a->PinNpc(theirs);
  Place(*s->host, 30);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(theirs); }));
  Place(*s->a, 130);
  s->For(800ms);
  CHECK(s->ga.asked.empty());
  CHECK(s->a->OwnsNpc(theirs));
}

TEST_CASE("a taker that parts from the owner mid-hand-over keeps its copy only until it ends") {
  // sim-fuzz --players 4, seed 7018: a guest about to take another's NPCs
  // moved away before the owner answered; the host's resync of its NPCs let
  // it keep them (being handed to it), and nothing said when the hand-over
  // ended (refused, or never answered) that they were gone: shown for 6 s,
  // until the digests asked again. Digests slow here: only that word heals.
  constexpr Timing kSlowDigests{
      .timeout = 5000ms, .takeover = 400ms, .digest = 60'000ms, .resyncCooldown = 60'000ms};
  auto s = Start(true, kSlowDigests);
  Place(*s->host, 1000);
  Place(*s->a, 0);
  Place(*s->b, 40);
  s->ga.holdGives = true;
  s->ga.Announce(1, {35.f, 0.f, 0.f});
  s->ga.Announce(2, {36.f, 0.f, 0.f});
  const auto refused = MakeNpcId(s->a->You(), 1), silent = MakeNpcId(s->a->You(), 2);
  REQUIRE(s->Until([&] { return s->gb.proxies.size() == 2; }));
  // a walks off: the host asks it to give both to b, the one near them.
  Place(*s->a, -60);
  REQUIRE(s->Until([&] { return s->ga.gives.size() >= 2; }));
  // b goes far before a answers: no longer linked with a, but being handed
  // both, it keeps them.
  Place(*s->b, 400);
  REQUIRE(s->Until([&] { return !s->b->LinkedWith(s->a->You()); }));
  s->For(300ms);
  CHECK(s->b->SharedNpcs().contains(refused));
  CHECK(s->b->SharedNpcs().contains(silent));
  // a's game refuses the first: b hears it is gone.
  s->a->RefuseNpc(refused);
  REQUIRE(s->Until([&] { return !s->b->SharedNpcs().contains(refused); }, 1500ms));
  CHECK_FALSE(s->gb.proxies.contains(refused));
  // The second is never answered: given up after the retries, gone for b too.
  REQUIRE(s->Until([&] { return !s->b->SharedNpcs().contains(silent); }, 6s));
  CHECK_FALSE(s->gb.proxies.contains(silent));
  // Both still a's.
  CHECK(s->a->OwnsNpc(refused));
  CHECK(s->a->OwnsNpc(silent));
  CHECK(s->gb.strayGones == 0);
}

TEST_CASE("a strike on a body or a pick up reaches the body's owner, though another announced it") {
  // sim-fuzz --players 4, seed 7018: the host routed a strike on a knocked
  // out NPC to the game that announced it, not to its heir: a body that
  // could not be killed where it lay, nor carried, by another player.
  auto s = Start(true);
  Place(*s->host, 20);
  Place(*s->a, 0);
  Place(*s->b, 40);
  s->ga.Announce(1, {35.f, 0.f, 0.f});
  const auto npc = MakeNpcId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->gb.proxies.contains(npc) && s->h.proxies.contains(npc); }));
  // a walks off and the host too: b takes it.
  Place(*s->a, -70);
  Place(*s->host, -60);
  REQUIRE(s->Until([&] { return s->gb.running.contains(npc) && s->host->NpcOwner(npc) == 3u; }));
  REQUIRE(s->Until([&] { return s->a->NpcOwner(npc) == s->b->You(); }));
  s->For(300ms);
  // b knocks it out: a body, still b's.
  s->b->SendNpcGone({.npc = npc, .reason = proto::kGoneKnockedOut, .killer = s->b->You()});
  REQUIRE(s->Until([&] { return !s->h.proxies.contains(npc) && !s->ga.proxies.contains(npc); }));
  const auto strikes = s->gb.strikes, hits = s->gb.hits, actions = s->gb.actions;
  const auto aStrikes = s->ga.strikes, aHits = s->ga.hits, aActions = s->ga.actions;
  // a and the host hit it, strike it, pick it up: b's game hears each (the
  // host's own strike too: pass 6, it asked the record, which no longer
  // holds a body, and said nothing).
  s->a->SendNpcHit({.npc = npc, .damage = 5.f});
  s->a->SendCombat(proto::NpcStrike{.npc = npc, .damage = 5.f});
  s->host->SendNpcHit({.npc = npc, .damage = 5.f});
  CHECK(s->host->SendCombat(proto::NpcStrike{.npc = npc, .damage = 5.f}));
  s->a->SendNpcAction({.npc = npc, .kind = proto::NpcActionKind::PickUp});
  REQUIRE(s->Until([&] {
    return s->gb.hits == hits + 2 && s->gb.strikes == strikes + 2 && s->gb.actions == actions + 1;
  }));
  // ...and b's answer to the pick up reaches a.
  REQUIRE(s->Until([&] { return s->ga.replies == 1; }));
  // Never the game that announced it.
  s->For(200ms);
  CHECK(s->ga.strikes == aStrikes);
  CHECK(s->ga.hits == aHits);
  CHECK(s->ga.actions == aActions);
}

TEST_CASE("a receiver that cannot run the NPC: it goes for everyone, never left ownerless") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 40);
  s->ga.fail = true;
  s->h.Announce(1, {30.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(1); }));
  Place(*s->host, -60);
  REQUIRE(s->Until([&] { return s->host->NpcOwner(1) == proto::kNoPlayer; }));
  REQUIRE(s->Until([&] { return s->a->NpcOwner(1) == proto::kNoPlayer; }));
  CHECK(s->host->SharedNpcs().empty());
  CHECK(s->a->SharedNpcs().empty());
}

// peer-regions, CI run 51522221230: a guest beside the host under a loss of a
// quarter heard the host's pairs before the roster that names the host, and
// never the roster's players' group: nothing differed any more, so no resync
// came, and its game went on alone.
TEST_CASE("a guest is told whom it is linked with, whatever of the join is lost") {
  test::ExpectReferee({"oneshot.seq-repeated", "digest.resync-loop"});
  const auto seeds = tandem::sim::TimeIsReal() ? 2u : 200u;
  std::string alone;
  for (std::uint32_t seed = 1; seed <= seeds; ++seed) {
    const auto port = NextPort();
    std::string error;
    Session s;
    s.host = Endpoint::Host({"host"}, port, error, kPatient);
    s.a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kPatient);
    REQUIRE((s.host && s.a));
    s.h.endpoint = s.host.get();
    s.ga.endpoint = s.a.get();
    s.host->SetFaults({.drop = 0.25, .seed = seed});
    s.a->SetFaults({.drop = 0.25, .seed = seed + 1000});
    const auto stand = [&](float guestX, std::chrono::milliseconds time) {
      const auto until = std::chrono::steady_clock::now() + time;
      while (std::chrono::steady_clock::now() < until) {
        Place(*s.host, 0);
        Place(*s.a, guestX);
        s.For(30ms);
      }
    };
    stand(6, 3s);
    s.host->SetFaults({});
    s.a->SetFaults({});
    stand(6, 1500ms);
    CAPTURE(seed);
    CHECK(s.a->Linked() == std::vector{s.host->You()});
    if (s.ga.linked != s.a->Linked())
      alone += std::to_string(seed) + " ";
  }
  CHECK(alone == "");
}

TEST_CASE("hand-overs go through although a third of everything is lost") {
  // Lost and doubled on purpose: states twice, resyncs that a lossy link undoes.
  test::ExpectReferee({"oneshot.seq-repeated", "digest.resync-loop"});
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 40);
  for (std::uint32_t i = 1; i <= 12; ++i)
    s->h.Announce(i, {30.f, 0.f, 0.f});
  for (std::uint32_t i = 1; i <= 12; ++i)
    s->ga.Announce(i, {35.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.proxies.size() == 12 && s->h.proxies.size() == 12; }));

  s->host->SetFaults({.drop = 0.33, .dup = 0.33, .seed = 5});
  s->a->SetFaults({.drop = 0.33, .dup = 0.33, .seed = 9});
  // The host leaves its twelve with the guest (its place, sent again and
  // again as a game does: a state can be lost).
  const auto walk = [&](float hostX, float guestX, std::chrono::milliseconds time) {
    const auto until = std::chrono::steady_clock::now() + time;
    while (std::chrono::steady_clock::now() < until) {
      Place(*s->host, hostX);
      Place(*s->a, guestX);
      s->For(30ms);
    }
  };
  walk(-60, 40, 4s);
  s->host->SetFaults({});
  s->a->SetFaults({});
  walk(-60, 40, 300ms);

  // Whatever was lost on the way, both agree on who runs each NPC, every
  // NPC has exactly one game running it, and nobody shows what is not there.
  // On a failure: who each game says runs each NPC, and what each runs.
  const auto describe = [&] {
    std::ostringstream out;
    auto all = Keys(s->host->SharedNpcs());
    for (const auto &[npc, spawn] : s->a->SharedNpcs())
      all.insert(npc);
    for (const auto npc : all)
      out << "\nnpc " << npc << ": owner " << s->host->NpcOwner(npc) << " (host), "
          << s->a->NpcOwner(npc) << " (guest); runs: host " << s->h.running.contains(npc)
          << ", guest " << s->ga.running.contains(npc) << "; in the record of: host "
          << s->host->SharedNpcs().contains(npc) << ", guest " << s->a->SharedNpcs().contains(npc);
    return out.str();
  };
  INFO(describe());
  REQUIRE(s->Until(
      [&] {
        for (const auto &[npc, spawn] : s->host->SharedNpcs()) {
          const auto owner = s->host->NpcOwner(npc);
          if (s->a->NpcOwner(npc) != owner)
            return false;
          const bool hostRuns = s->h.running.contains(npc), guestRuns = s->ga.running.contains(npc);
          if (hostRuns == guestRuns || hostRuns != (owner == 1u))
            return false;
        }
        return Keys(s->a->SharedNpcs()) == Keys(s->host->SharedNpcs());
      },
      6s));
  // Most were handed over (a hand-over given up after its retries leaves
  // the NPC with its owner, or lets it go: never with two or none).
  std::size_t moved = 0;
  for (std::uint32_t i = 1; i <= 12; ++i)
    moved += s->a->OwnsNpc(i) ? 1 : 0;
  CHECK(moved >= 6);
  CHECK(s->ga.took.size() >= moved);
  // The guest's own never moved: its V stayed with them.
  for (std::uint32_t i = 1; i <= 12; ++i)
    if (s->host->SharedNpcs().contains(MakeNpcId(2, i)))
      CHECK(s->host->NpcOwner(MakeNpcId(2, i)) == 2u);
}

TEST_CASE("an owner that vanishes: the players near its NPCs inherit them, the rest go") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 30);
  Place(*s->b, 100);
  const auto owner = s->a->You();
  s->ga.Announce(1, {10.f, 0.f, 0.f});   // next to the host
  s->ga.Announce(2, {90.f, 0.f, 0.f});   // next to b only
  s->ga.Announce(3, {30.f, 300.f, 0.f}); // near nobody
  s->ga.Announce(4, {10.f, 0.f, 0.f});   // a quest NPC of its own: pinned
  s->a->SendNpcHealth({.npc = MakeNpcId(owner, 1), .health = 0.6f});
  s->a->PinNpc(MakeNpcId(owner, 4));
  REQUIRE(s->Until([&] { return s->h.proxies.size() == 4 && s->gb.proxies.size() == 4; }));
  s->For(150ms);

  s->a.reset(); // no goodbye
  REQUIRE(
      s->Until([&] { return s->host->Players().size() == 2 && s->b->Players().size() == 2; }, 4s));
  const auto one = MakeNpcId(owner, 1), two = MakeNpcId(owner, 2);
  REQUIRE(s->Until([&] { return s->h.running.contains(one) && s->gb.running.contains(two); }));
  CHECK(s->host->Inherited() == 2);
  // The heir got what the session knew of it.
  const auto &state = s->h.took.at(one);
  CHECK((state.flags & proto::kHandoverInherited) != 0);
  CHECK((state.flags & proto::kHandoverBlind) != 0);
  CHECK(state.health == doctest::Approx(0.6f));
  CHECK(state.target == proto::kNoPlayer);
  // Everyone agrees, and the rest is gone for everyone.
  REQUIRE(s->Until([&] {
    return s->b->NpcOwner(one) == 1u && s->host->NpcOwner(two) == s->b->You() &&
           s->host->SharedNpcs().size() == 2 && s->b->SharedNpcs().size() == 2;
  }));
  CHECK(s->h.proxies == std::set<proto::NpcId>{two});
  CHECK(s->gb.proxies == std::set<proto::NpcId>{one});
  CHECK(s->h.duplicateSpawns + s->gb.duplicateSpawns == 0);
  CHECK(s->h.strayGones + s->gb.strayGones == 0);
}

TEST_CASE("a game back under its player id after a crash gives ids past its old run's") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 30);
  Place(*s->b, 100);
  const auto owner = s->a->You();
  // The guests' Welcomes said no floor: nothing was held under their ids.
  CHECK(s->a->WelcomeFloors() == regions::IdFloors{});
  s->ga.Announce(7, {10.f, 0.f, 0.f});
  s->ga.Announce(41, {90.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->h.proxies.size() == 2 && s->gb.proxies.size() == 2; }));
  // Gone, it still counts: its id may live on in a record somewhere.
  s->a->SendNpcGone({.npc = MakeNpcId(owner, 41), .reason = proto::kGoneDead});
  s->For(150ms);

  // Killed with no goodbye; back before its link times out, as the same
  // player (a fresh game: PlayerReturned), its heirs running what it ran.
  s->a.reset();
  s->ga.endpoint = nullptr;
  s->For(kQuick.takeover + 100ms);
  std::string error;
  s->a = Endpoint::Join({"a"}, "127.0.0.1", s->host->LocalPort(), error, kQuick);
  REQUIRE(s->a);
  s->ga = Game{};
  s->ga.endpoint = s->a.get();
  REQUIRE(s->Until([&] { return s->a->IsJoined(); }));
  REQUIRE(s->a->You() == owner);
  // Its new run's counters start past every id its old run gave.
  CHECK(s->a->WelcomeFloors().npc == 41u);
  CHECK(regions::NextNpcCounter(regions::SeedCounter(0, s->a->WelcomeFloors().npc)) == 42u);
  CHECK(s->b->WelcomeFloors() == regions::IdFloors{});
}

TEST_CASE("an owner whose world is rebuilt leaves its NPCs to who stays; the host's too") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 30);
  s->ga.Announce(1, {10.f, 0.f, 0.f});
  s->ga.Announce(2, {30.f, 400.f, 0.f});
  const auto one = MakeNpcId(s->a->You(), 1), two = MakeNpcId(s->a->You(), 2);
  REQUIRE(s->Until([&] { return s->h.proxies.size() == 2; }));

  // The guest fast travels: the host, next to the first, takes it over.
  s->a->BumpEpoch(proto::kEpochFastTravel);
  REQUIRE(s->Until([&] { return s->h.running.contains(one) && s->ga.lost == 1; }));
  CHECK(s->host->OwnsNpc(one));
  CHECK(s->a->NpcOwner(one) == 1u);
  // The one nobody is near stays its own: its game says what became of it.
  CHECK(s->a->OwnsNpc(two));
  s->a->SendNpcGone({.npc = two});
  REQUIRE(s->Until([&] { return s->h.proxies.empty(); }));
  CHECK(s->ga.running == std::set<proto::NpcId>{two});
  s->ga.running.clear();

  // The host fast travels with one NPC of its own next to the guest.
  s->h.Announce(7, {28.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(7); }));
  s->host->BumpEpoch(proto::kEpochFastTravel);
  REQUIRE(s->Until([&] { return s->ga.running.contains(7) && s->ga.running.contains(one); }));
  CHECK(s->a->OwnsNpc(7));
  CHECK(s->h.lost == 2);
  CHECK(s->h.running.empty());
}

// sim-fuzz --players 3, seed 804063: the guest asked to act on the host's
// NPC; the host's world was rebuilt (a fast travel) in the frame the request
// came, before its game answered, and the guest inherited the NPC: the host's
// answer reached the game that now runs it.
TEST_CASE("the host's answer to an action on an NPC it gave away since is not said") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 30);
  s->h.Announce(7, {28.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(7); }));
  s->h.holdActions = true;
  s->a->SendNpcAction({.npc = 7, .kind = proto::NpcActionKind::Grab});
  REQUIRE(s->Until([&] { return !s->h.heldActions.empty(); }));
  const auto asked = s->h.heldActions.front();
  CHECK(asked.player == s->a->You());

  s->host->BumpEpoch(proto::kEpochFastTravel);
  CHECK_FALSE(s->host->OwnsNpc(7));
  s->host->SendNpcActionReply(asked.player,
                              {.npc = asked.npc, .kind = asked.kind, .accepted = true});
  REQUIRE(s->Until([&] { return s->ga.running.contains(7); }));
  s->For(300ms);
  CHECK(s->ga.replies == 0);
  CHECK(s->a->OwnsNpc(7));

  // Its own NPC, still its game's: answered as ever.
  s->h.Announce(8, {31.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(8); }));
  s->h.heldActions.clear();
  s->a->SendNpcAction({.npc = 8, .kind = proto::NpcActionKind::Grab});
  REQUIRE(s->Until([&] { return !s->h.heldActions.empty(); }));
  s->host->SendNpcActionReply(asked.player, {.npc = 8, .kind = asked.kind, .accepted = true});
  REQUIRE(s->Until([&] { return s->ga.replies == 1; }));
}

// sim-fuzz --players 4, seed 6004: a guest whose world was rebuilt before an
// inherited NPC's state reached it took it into its new world; the host,
// hearing of the rebuild first (its Epoch was sent before its answer), took
// the NPC from it for a third game, and two games ran it until it heard.
TEST_CASE("an heir whose world is rebuilt before it answers keeps what it takes into the new one") {
  auto s = Start(true);
  Place(*s->host, -100); // linked with both, too far to inherit
  Place(*s->a, 30);
  Place(*s->b, 35);
  s->gb.Announce(1, {32.f, 0.f, 0.f});
  const auto npc = MakeNpcId(s->b->You(), 1);
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(npc) && s->h.proxies.contains(npc); }));
  // b's world is rebuilt: a, beside the NPC, inherits it; a's game is
  // rebuilding its own world as the state comes, and answers after.
  s->ga.late = true;
  s->b->BumpEpoch(proto::kEpochFastTravel);
  s->gb.running.erase(npc);
  REQUIRE(s->Until([&] { return s->ga.held.size() == 1; }));
  s->a->BumpEpoch(proto::kEpochFastTravel);
  s->ga.late = false;
  s->ga.proxies.erase(npc);
  s->ga.running.insert(npc);
  s->a->AdoptNpc(npc, true);
  s->For(500ms);
  // Its new world runs it, and nobody else.
  CHECK(s->host->NpcOwner(npc) == s->a->You());
  CHECK(s->a->OwnsNpc(npc));
  CHECK(s->ga.running.contains(npc));
  CHECK(s->ga.lost == 0);
  CHECK_FALSE(s->gb.running.contains(npc));
  CHECK_FALSE(s->h.running.contains(npc));
}

// sim-fuzz (a regroup's travel beside the host): the old owner's game said
// the NPCs went as the host inherited them; its endpoint forgot them while
// the host's word on them still reached it, until a resync.
TEST_CASE("an heir's NPC that its old owner said went is shown to that owner again") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 30);
  s->ga.Announce(1, {10.f, 0.f, 0.f});
  const auto npc = MakeNpcId(s->a->You(), 1);
  CHECK(s->a->SendCombat(proto::NpcLevel{.npc = npc, .level = 12.f}));
  REQUIRE(s->Until([&] { return s->h.proxies.contains(npc) && s->h.levels.contains(npc); }));
  // The guest's world is rebuilt where it stands: the host inherits the NPC,
  // and the guest's game, before it hears, says it went.
  s->a->BumpEpoch(proto::kEpochFastTravel);
  s->a->SendNpcGone({.npc = npc, .reason = proto::kGoneAway});
  s->ga.running.erase(npc);
  CHECK_FALSE(s->a->SharedNpcs().contains(npc));
  REQUIRE(s->Until([&] { return s->h.running.contains(npc); }));
  // Still linked: the guest shows the host's NPC, its record whole again,
  // its level too.
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(npc) && s->ga.levels.contains(npc); }));
  CHECK(s->ga.levels.at(npc) == 12.f);
  CHECK(s->a->SharedNpcs().contains(npc));
  CHECK(s->a->NpcOwner(npc) == 1u);
  CHECK(s->host->OwnsNpc(npc));
  CHECK(s->a->ProxiedNpcs().contains(npc));
}

TEST_CASE("an old owner that missed the word on its NPC's new owner stops running it") {
  // The old owner speaks for an NPC it no longer runs, on purpose: the host drops it.
  test::ExpectReferee({"authority.not-owner"});
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 30);
  s->ga.Announce(1, {10.f, 0.f, 0.f});
  const auto npc = MakeNpcId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(npc); }));
  // The guest's world is rebuilt: the host, next to the NPC, inherits it,
  // and its word to the guest is lost.
  s->host->SetFaults({.drop = 1.0});
  s->a->BumpEpoch(proto::kEpochFastTravel);
  REQUIRE(s->Until([&] { return s->h.running.contains(npc); }));
  s->For(50ms);
  s->host->SetFaults({});
  CHECK(s->ga.running.contains(npc)); // two brains for now
  REQUIRE(s->Until([&] { return !s->ga.running.contains(npc); }));
  CHECK(s->a->NpcOwner(npc) == 1u);
  CHECK(s->ga.lost == 1);
  CHECK(s->host->OwnsNpc(npc));
}

TEST_CASE("the host's record of a guest's NPCs is healed when a spawn or a removal was lost") {
  auto s = Start();
  // Everything the guest says is lost for a moment: two spawns never arrive.
  s->a->SetFaults({.drop = 1.0});
  s->ga.Announce(1);
  s->ga.Announce(2);
  s->For(100ms);
  s->a->SetFaults({});
  s->ga.Announce(3);
  const auto id = [&](std::uint32_t i) { return MakeNpcId(s->a->You(), i); };
  REQUIRE(s->Until([&] { return s->h.proxies == std::set<proto::NpcId>{id(1), id(2), id(3)}; }));
  // A removal lost the same way.
  s->a->SetFaults({.drop = 1.0});
  s->a->SendNpcGone({.npc = id(2)});
  s->For(100ms);
  s->a->SetFaults({});
  REQUIRE(s->Until([&] { return s->h.proxies == std::set<proto::NpcId>{id(1), id(3)}; }));
  CHECK(s->host->SharedNpcs().size() == 2);
  CHECK(s->h.duplicateSpawns == 0);
}

TEST_CASE("a late joiner sees who owns what, and only what is near it") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 40);
  s->h.Announce(1, {30.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(1); }));
  Place(*s->host, -60);
  REQUIRE(s->Until([&] { return s->a->OwnsNpc(1); }));

  std::string error;
  s->b = Endpoint::Join({"b"}, "127.0.0.1", s->host->LocalPort(), error, kQuick);
  REQUIRE(s->b);
  s->gb.endpoint = s->b.get();
  // Linked once its first state places it near (regions.md §7).
  REQUIRE(s->Until([&] { return s->b->IsJoined(); }));
  Place(*s->b, 20);
  REQUIRE(s->Until([&] { return s->gb.proxies.contains(1); }));
  // Handed over before it came: it learns the owner with the NPC.
  CHECK(s->b->NpcOwner(1) == s->a->You());
  // Far from everyone once its place is known: nothing left to show.
  Place(*s->b, 5000);
  REQUIRE(s->Until([&] { return s->gb.proxies.empty() && s->gb.linked.empty(); }));
  s->For(400ms);
  CHECK(s->b->Checks().Requests() == 0);
}

TEST_CASE("a player joining far away is linked with nobody from the start: nothing shown") {
  // wheels-guest-area, 2026-11-22: a joiner 400 m away was linked at its
  // join (its place unknown), 3 of its cars were spawned as proxies, and it
  // was unlinked 0.25 s later.
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 20);
  s->h.Announce(1, {10.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(1); }));
  REQUIRE(s->Until([&] { return s->h.linked.size() == 1; }));

  std::string error;
  s->b = Endpoint::Join({"far"}, "127.0.0.1", s->host->LocalPort(), error, kQuick);
  REQUIRE(s->b);
  s->gb.endpoint = s->b.get();
  // Its game places its V and announces its NPCs the moment it is in.
  bool placed = false;
  REQUIRE(s->Until([&] {
    if (!placed && s->b->IsJoined()) {
      Place(*s->b, 400);
      s->gb.Announce(1, {400.f, 0.f, 0.f});
      placed = true;
    }
    return placed;
  }));
  const auto far = s->b->You(), theirs = MakeNpcId(far, 1);
  REQUIRE(s->Until([&] { return s->host->SharedNpcs().contains(theirs); }));
  s->For(800ms); // a few passes of the host's arbitration
  CHECK_FALSE(s->host->LinkedWith(far));
  CHECK_FALSE(s->h.everLinked.contains(far));
  CHECK_FALSE(s->ga.everLinked.contains(far));
  CHECK(s->gb.everLinked.empty());
  CHECK_FALSE(s->h.shownAt.contains(theirs));
  CHECK_FALSE(s->ga.shownAt.contains(theirs));
  CHECK(s->gb.shownAt.empty());

  // It comes near: linked, both sets shown.
  Place(*s->b, 30);
  REQUIRE(s->Until([&] { return s->gb.proxies.contains(1) && s->h.proxies.contains(theirs); }));
  CHECK(s->host->LinkedWith(far));
  CHECK(s->h.duplicateSpawns + s->gb.duplicateSpawns == 0);
}

TEST_CASE("a joiner placed between the link's two distances is not linked: no guess") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 0);
  REQUIRE(s->Until([&] { return s->h.linked.size() == 1; }));
  std::string error;
  s->b = Endpoint::Join({"b"}, "127.0.0.1", s->host->LocalPort(), error, kQuick);
  REQUIRE(s->b);
  s->gb.endpoint = s->b.get();
  REQUIRE(s->Until([&] { return s->b->IsJoined(); }));
  Place(*s->b, regions::kLinkIn + 20.f);
  s->For(600ms);
  CHECK_FALSE(s->host->LinkedWith(s->b->You()));
  CHECK(s->gb.everLinked.empty());
  Place(*s->b, regions::kLinkIn - 20.f);
  REQUIRE(s->Until([&] { return s->host->LinkedWith(s->b->You()); }));
}

TEST_CASE("a joiner that never says where it is is linked after the wait, as before") {
  auto timing = kQuick;
  timing.placeWait = 1500ms;
  auto s = Start(false, timing);
  Place(*s->host, 0);
  Place(*s->a, 20);
  s->h.Announce(1, {10.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(1); }));
  std::string error;
  s->b = Endpoint::Join({"nowhere"}, "127.0.0.1", s->host->LocalPort(), error, timing);
  REQUIRE(s->b);
  s->gb.endpoint = s->b.get();
  REQUIRE(s->Until([&] { return s->b->IsJoined(); }));
  s->For(300ms);
  CHECK(s->gb.proxies.empty());
  // A game standing nowhere (a mock player): with everyone, as a player
  // whose place is unknown.
  REQUIRE(s->Until([&] { return s->gb.proxies.contains(1); }, 4s));
  CHECK(s->host->LinkedWith(s->b->You()));
}

TEST_CASE("grouped or apart: one fact per player, and a region held for a gig") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 1000);
  Place(*s->b, 20);
  REQUIRE(s->Until([&] { return s->a->Apart() && !s->b->Apart() && !s->host->Apart(); }));
  // Apart, a player leads itself; grouped, the host leads.
  CHECK(s->a->RegionLeader() == s->a->You());
  CHECK(s->b->RegionLeader() == 1u);
  CHECK(s->host->RegionLeader() == 1u);
  REQUIRE(s->Until([&] { return s->ga.leader == s->a->You() && s->gb.leader == 1u; }));

  // The far guest starts a gig of its own world and holds its region; it
  // has NPCs of that gig around it.
  s->a->SetRegionHold(true);
  s->ga.Announce(1, {1000.f, 0.f, 0.f});
  const auto npc = MakeNpcId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->host->RegionHolders().contains(s->a->You()); }));
  REQUIRE(s->Until([&] { return s->b->RegionHolders().contains(s->a->You()); }));

  // The host arrives: it is the helper. The holder leads the group, the
  // host's world waits; the holder's NPCs are shown, as proxies.
  Place(*s->host, 990);
  Place(*s->b, 5000);
  REQUIRE(s->Until([&] {
    return s->h.leader == s->a->You() && s->ga.leader == s->a->You() && s->h.proxies.contains(npc);
  }));
  CHECK(s->host->RegionLeader() == s->a->You());

  // The holder walks to the next room, 90 m on; the host stays by the NPC:
  // no hand-over while the gig runs.
  Place(*s->a, 1100);
  s->ga.Move(npc, {1000.f, 0.f, 0.f});
  s->For(800ms);
  CHECK(s->ga.asked.empty());
  CHECK(s->a->OwnsNpc(npc));

  // The gig is over: the host leads again, and the NPC left behind is its.
  s->a->SetRegionHold(false);
  REQUIRE(s->Until([&] { return s->h.leader == 1u && s->ga.leader == 1u; }));
  REQUIRE(s->Until([&] { return s->host->OwnsNpc(npc); }));

  // A holder that vanishes holds nothing.
  s->a->SetRegionHold(true);
  REQUIRE(s->Until([&] { return s->b->RegionHolders().contains(s->a->You()); }));
  s->a.reset();
  REQUIRE(s->Until(
      [&] { return s->b->RegionHolders().empty() && s->host->RegionHolders().empty(); }, 4s));
}

TEST_CASE("an NPC's scale: its owner's word, to everyone who sees it, kept, and the heir's next") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 40);
  Place(*s->b, 20);
  // Said before the spawn reached the endpoint (another queue in the game):
  // kept, and said right after it.
  const auto theirs = MakeNpcId(s->a->You(), 1);
  CHECK_FALSE(s->a->SendCombat(proto::NpcScale{.npc = theirs, .players = 2}));
  s->ga.Announce(1, {35.f, 0.f, 0.f});
  s->h.Announce(1, {30.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->h.scales.contains(theirs) && s->gb.scales.contains(theirs); }));
  CHECK(s->h.scales[theirs] == 2);
  CHECK(s->ga.scales.empty()); // never its own back

  // The host's own: to both guests; a repeat is said once.
  CHECK(s->host->SendCombat(proto::NpcScale{.npc = 1, .players = 3}));
  CHECK(s->host->SendCombat(proto::NpcScale{.npc = 1, .players = 3}));
  REQUIRE(s->Until([&] { return s->ga.scales[1] == 3 && s->gb.scales[1] == 3; }));
  s->For(200ms);
  CHECK(s->ga.scaleWords == 1);
  // Only the owner speaks for it.
  CHECK_FALSE(s->b->SendCombat(proto::NpcScale{.npc = 1, .players = 1}));
  CHECK_FALSE(s->host->SendCombat(proto::NpcScale{.npc = theirs, .players = 4}));
  s->For(200ms);
  CHECK(s->ga.scales[1] == 3);
  CHECK(s->h.scales[theirs] == 2);
  // Every game keeps what it knows, the same: the digests agree.
  CHECK(s->host->NpcScales().at(1).players == 3);
  CHECK(s->b->NpcScales().at(1).players == 3);
  CHECK(s->b->NpcScales().at(theirs).players == 2);

  // A late joiner hears the scales with the NPCs.
  s->a->Leave();
  s->a.reset();
  s->ga.endpoint = nullptr;
  REQUIRE(s->Until([&] { return s->host->Players().size() == 2; }));
  std::string error;
  s->a = Endpoint::Join({"late"}, "127.0.0.1", s->host->LocalPort(), error, kQuick);
  REQUIRE(s->a);
  s->ga = Game{};
  s->ga.endpoint = s->a.get();
  REQUIRE(s->Until([&] { return s->a->IsJoined(); }));
  Place(*s->a, 25);
  REQUIRE(s->Until([&] { return s->ga.scales.contains(1); }));
  CHECK(s->ga.scales[1] == 3);

  // Gone: nobody keeps it.
  s->host->SendNpcGone({.npc = 1, .reason = proto::kGoneDead});
  REQUIRE(s->Until([&] { return !s->b->NpcScales().contains(1); }));
  CHECK_FALSE(s->a->NpcScales().contains(1));
  s->For(400ms);
  CHECK(s->b->Checks().Requests() == 0);
}

TEST_CASE("a handed-over NPC keeps its scale until its new owner says its own") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 40);
  s->h.Announce(1, {30.f, 0.f, 0.f});
  CHECK(s->host->SendCombat(proto::NpcScale{.npc = 1, .players = 2}));
  REQUIRE(s->Until([&] { return s->ga.scales[1] == 2; }));
  // The host walks off: the guest runs it, at the share of health it had.
  Place(*s->host, -60);
  REQUIRE(s->Until([&] { return s->a->OwnsNpc(1); }));
  CHECK(s->ga.took.at(1).health == doctest::Approx(0.4f));
  CHECK(s->a->NpcScales().at(1).players == 2);
  // The old owner's word no longer counts; the new owner's does.
  CHECK_FALSE(s->host->SendCombat(proto::NpcScale{.npc = 1, .players = 4}));
  CHECK(s->a->SendCombat(proto::NpcScale{.npc = 1, .players = 1}));
  REQUIRE(s->Until([&] { return s->h.scales[1] == 1; }));
  CHECK(s->host->NpcScales().at(1).players == 1);
}

// ---- the death ledger (docs/architecture/regions.md §14) ----

namespace {
constexpr std::uint64_t kGuard = 0x1111'2222'3333'4444ull, kGanger = 0x5555'6666'7777'8888ull,
                        kClerk = 0x9999'AAAA'BBBB'CCCCull;

// One of `game`'s NPCs, placed in the world under `entity`.
proto::NpcId Placed(Game &game, std::uint32_t counter, std::uint64_t entity, proto::Vec3 at) {
  game.Announce(counter, at);
  const auto npc = MakeNpcId(game.endpoint->You(), counter);
  CHECK(game.endpoint->SendCombat(proto::NpcPlaced{.npc = npc, .entity = entity}));
  return npc;
}
} // namespace

TEST_CASE("a placed NPC is named to the players that see it, early or late, by its owner only") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 20);
  Place(*s->b, 1000);
  REQUIRE(s->Until([&] { return s->b->Apart() && s->host->LinkedWith(s->a->You()); }));
  // Said before its spawn (the game's two queues): kept, said right after it.
  const auto early = MakeNpcId(s->a->You(), 1);
  CHECK_FALSE(s->a->SendCombat(proto::NpcPlaced{.npc = early, .entity = kGuard}));
  s->ga.Announce(1, {20.f, 0.f, 0.f});
  CHECK(s->a->PlacedNpcs().contains(early));
  const auto ganger = Placed(s->ga, 2, kGanger, {22.f, 0.f, 0.f});
  CHECK(s->a->SendCombat(proto::NpcPlaced{.npc = ganger, .entity = kGanger})); // said once
  // Not ours to say: another's NPC, an NPC nobody shares, a death.
  CHECK_FALSE(s->host->SendCombat(proto::NpcPlaced{.npc = ganger, .entity = kGanger}));
  CHECK_FALSE(s->a->SendCombat(proto::NpcPlaced{.npc = 99, .entity = 5}));
  CHECK_FALSE(s->a->SendCombat(proto::NpcDeath{.npc = ganger, .entity = kGanger}));
  REQUIRE(s->Until([&] { return s->h.placed.size() == 2; }));
  s->For(100ms);
  CHECK(s->h.placed.at(early) == kGuard);
  CHECK(s->h.placed.at(ganger) == kGanger);
  CHECK(s->host->PlacedNpcs().size() == 2);
  // The player apart sees neither the NPCs nor their names.
  CHECK(s->gb.placed.empty());
  CHECK(s->b->PlacedNpcs().empty());
  // It comes over: the names come with the NPCs.
  Place(*s->b, 40);
  REQUIRE(s->Until([&] { return s->gb.placed.size() == 2 && s->gb.proxies.size() == 2; }));
  CHECK(s->gb.placed.at(ganger) == kGanger);
  // One that leaves range takes its name with it.
  s->a->SendNpcGone({.npc = early, .reason = proto::kGoneAway});
  REQUIRE(s->Until([&] {
    return !s->host->PlacedNpcs().contains(early) && !s->b->PlacedNpcs().contains(early);
  }));
  CHECK(s->host->Deaths().Empty());
}

TEST_CASE("a placed entity names one live NPC of a game, the one handed over included") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 40);
  // One community entry: two NPCs of the host's world under one placed id.
  const auto first = Placed(s->h, 1, kGuard, {30.f, 0.f, 0.f});
  s->h.Announce(2, {31.f, 0.f, 0.f});
  const auto second = MakeNpcId(s->host->You(), 2);
  CHECK_FALSE(s->host->SendCombat(proto::NpcPlaced{.npc = second, .entity = kGuard}));
  CHECK(s->host->SendCombat(proto::NpcPlaced{.npc = second, .entity = kGanger})); // another: free
  // The guest's own copy of the person (its game announced it) is a twin,
  // not taken: named, and it gives way once linked (section 3).
  const auto twin = Placed(s->ga, 1, kGuard, {41.f, 0.f, 0.f});
  CHECK(s->a->PlacedNpcs().contains(twin));
  s->a->SendNpcGone({.npc = twin, .reason = proto::kGoneAway});
  // The host walks off: the guest runs the first; the host's next NPC of
  // that entry is still not named under it (seat-moves, 2026-12-22: npc 570
  // handed over, npc 582 named after it, the referee's ids.reused).
  Place(*s->host, -60);
  REQUIRE(s->Until([&] { return s->a->OwnsNpc(first); }));
  s->h.Announce(3, {-58.f, 0.f, 0.f});
  const auto third = MakeNpcId(s->host->You(), 3);
  CHECK_FALSE(s->host->SendCombat(proto::NpcPlaced{.npc = third, .entity = kGuard}));
  // Said before its spawn: dropped as it comes too.
  const auto early = MakeNpcId(s->host->You(), 4);
  CHECK_FALSE(s->host->SendCombat(proto::NpcPlaced{.npc = early, .entity = kGuard}));
  s->h.Announce(4, {-57.f, 0.f, 0.f});
  CHECK_FALSE(s->host->PlacedNpcs().contains(early));
  // The first gone: its entity is free for the next.
  s->a->SendNpcGone({.npc = first, .reason = proto::kGoneAway});
  REQUIRE(s->Until([&] { return !s->host->SharedNpcs().contains(first); }));
  CHECK(s->host->SendCombat(proto::NpcPlaced{.npc = third, .entity = kGuard}));
  CHECK(s->host->PlacedNpcs().at(third).entity == kGuard);
}

TEST_CASE("a placed NPC a player kills alone is dead for everyone, wherever they are") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 1000);
  Place(*s->b, 2000);
  REQUIRE(s->Until([&] { return s->a->Apart() && s->b->Apart() && s->host->Apart(); }));
  // The host, alone: a guard at its post, a ganger, and a passer-by of the
  // crowd (never said placed).
  const auto guard = Placed(s->h, 1, kGuard, {5.f, 0.f, 0.f});
  const auto ganger = Placed(s->h, 2, kGanger, {6.f, 0.f, 0.f});
  s->h.Announce(3, {7.f, 0.f, 0.f});
  s->h.Move(guard, {9.f, 2.f, 0.f}); // it fought, and fell there
  s->host->SendNpcGone({.npc = guard, .reason = proto::kGoneDead, .killer = s->host->You()});
  s->host->SendNpcGone({.npc = 3, .reason = proto::kGoneDead, .killer = s->host->You()});
  REQUIRE(s->Until([&] {
    return s->a->Deaths().Has(kGuard) && s->b->Deaths().Has(kGuard) && !s->h.deaths.empty();
  }));
  s->For(150ms);
  // Once each, the host's own game included; the crowd's death is nobody's.
  for (auto *game : s->Games()) {
    REQUIRE(game->deaths.size() == 1);
    const auto &death = game->deaths.front();
    CHECK(death.entity == kGuard);
    CHECK(death.npc == 0);
    CHECK(death.by == s->host->You());
    CHECK(death.order == 1);
    CHECK(death.timeUs != 0);
    CHECK(death.record == 101);
    CHECK(death.position == proto::Vec3{9.f, 2.f, 0.f});
    CHECK(death.flags == 0);
  }
  // The guests never saw the NPC: nothing else of it reached them.
  CHECK(s->ga.proxies.empty());
  CHECK(s->ga.placed.empty());

  // A guest, alone: knocked out counts (it never gets up), and its later
  // death, where it lay, turns it into a death for everyone (never back).
  const auto clerk = Placed(s->ga, 1, kClerk, {1001.f, 0.f, 0.f});
  s->a->SendNpcGone({.npc = clerk, .reason = proto::kGoneKnockedOut, .killer = s->a->You()});
  REQUIRE(s->Until([&] { return s->b->Deaths().Has(kClerk) && s->ga.deaths.size() == 2; }));
  for (auto *game : s->Games()) {
    REQUIRE(game->deaths.size() == 2);
    CHECK(game->deaths.back().order == 2);
    CHECK(game->deaths.back().flags == proto::kDeathKnockedOut);
  }
  s->a->SendNpcGone({.npc = clerk, .reason = proto::kGoneDead, .killer = s->a->You()});
  REQUIRE(s->Until([&] {
    return std::ranges::all_of(s->Games(), [](auto *game) { return game->deaths.size() == 3; });
  }));
  s->a->SendNpcGone({.npc = clerk, .reason = proto::kGoneKnockedOut, .killer = s->a->You()});
  s->For(150ms);
  for (auto *game : s->Games()) {
    REQUIRE(game->deaths.size() == 3);
    CHECK(game->deaths.back().entity == kClerk);
    CHECK(game->deaths.back().by == s->a->You());
    CHECK(game->deaths.back().order == 3);
    CHECK(game->deaths.back().flags == 0);
    CHECK(game->deaths.back().position == proto::Vec3{1001.f, 0.f, 0.f});
    CHECK(game->endpoint->Deaths().Find(kClerk)->flags == 0);
  }
  // One that only leaves range is not dead.
  s->host->SendNpcGone({.npc = ganger, .reason = proto::kGoneAway});
  s->For(150ms);
  CHECK(s->host->Deaths().Size() == 2);
  CHECK_FALSE(s->a->Deaths().Has(kGanger));
  // Everyone's ledger is the host's.
  CHECK(s->a->Deaths().Digest() == s->host->Deaths().Digest());
  CHECK(s->b->Deaths().Digest() == s->host->Deaths().Digest());
}

TEST_CASE("a late joiner hears every death of the session, in order, once") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 1000);
  REQUIRE(s->Until([&] { return s->a->Apart(); }));
  const auto guard = Placed(s->h, 1, kGuard, {5.f, 0.f, 0.f});
  const auto clerk = Placed(s->ga, 1, kClerk, {1001.f, 0.f, 0.f});
  s->For(50ms);
  s->host->SendNpcGone({.npc = guard, .reason = proto::kGoneDead});
  REQUIRE(s->Until([&] { return s->a->Deaths().Has(kGuard); }));
  s->a->SendNpcGone({.npc = clerk, .reason = proto::kGoneDead, .killer = s->a->You()});
  REQUIRE(s->Until([&] { return s->host->Deaths().Size() == 2; }));
  std::string error;
  s->b = Endpoint::Join({"late"}, "127.0.0.1", s->host->LocalPort(), error, kQuick);
  REQUIRE_MESSAGE(s->b, error);
  s->gb.endpoint = s->b.get();
  REQUIRE(s->Until([&] { return s->b->IsJoined() && s->gb.deaths.size() == 2; }));
  s->For(400ms); // a few digests: nothing is asked again, nothing said twice
  REQUIRE(s->gb.deaths.size() == 2);
  CHECK(s->gb.deaths[0].entity == kGuard);
  CHECK(s->gb.deaths[1].entity == kClerk);
  CHECK(s->gb.deaths[1].by == s->a->You());
  CHECK(s->b->Deaths().Digest() == s->host->Deaths().Digest());
  CHECK(s->ga.deaths.size() == 2);
}

TEST_CASE("a death the host's word of was lost is healed by the world digest") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 1000);
  REQUIRE(s->Until([&] { return s->a->Apart(); }));
  const auto guard = Placed(s->h, 1, kGuard, {5.f, 0.f, 0.f});
  const auto ganger = Placed(s->h, 2, kGanger, {6.f, 0.f, 0.f});
  s->For(50ms);
  // Everything the host says is lost while its V kills the guard.
  s->host->SetFaults({.drop = 1.0});
  s->host->SendNpcGone({.npc = guard, .reason = proto::kGoneDead});
  s->For(50ms);
  s->host->SetFaults({});
  CHECK(s->host->Deaths().Has(kGuard));
  CHECK_FALSE(s->a->Deaths().Has(kGuard));
  // Two digests that differ, then the world again: the death with it.
  REQUIRE(s->Until([&] { return s->a->Deaths().Has(kGuard); }));
  CHECK(s->a->Checks().Requests() >= 1);
  REQUIRE(s->ga.deaths.size() == 1);
  // The next one arrives as usual, and the resync told nothing twice.
  s->host->SendNpcGone({.npc = ganger, .reason = proto::kGoneDead});
  REQUIRE(s->Until([&] { return s->ga.deaths.size() == 2; }));
  s->For(300ms);
  CHECK(s->ga.deaths.size() == 2);
  CHECK(s->a->Deaths().Digest() == s->host->Deaths().Digest());
}

TEST_CASE("the ledger outlives its reporter; an heir's kill of a placed NPC is the heir's") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 30);
  Place(*s->b, 1000);
  REQUIRE(s->Until([&] { return s->b->Apart() && s->host->LinkedWith(s->a->You()); }));
  const auto owner = s->a->You();
  const auto guard = Placed(s->ga, 1, kGuard, {10.f, 0.f, 0.f});
  const auto clerk = Placed(s->ga, 2, kClerk, {12.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->h.proxies.size() == 2 && s->h.placed.size() == 2; }));
  s->a->SendNpcGone({.npc = guard, .reason = proto::kGoneDead, .killer = owner});
  REQUIRE(s->Until([&] { return s->b->Deaths().Has(kGuard); }));
  s->For(100ms);

  s->a.reset(); // no goodbye
  REQUIRE(
      s->Until([&] { return s->host->Players().size() == 2 && s->b->Players().size() == 2; }, 4s));
  // Its kill stays in the ledger, under its name.
  REQUIRE(s->host->Deaths().Find(kGuard) != nullptr);
  CHECK(s->host->Deaths().Find(kGuard)->by == owner);
  CHECK(s->b->Deaths().Has(kGuard));
  // The host inherited the clerk next to it, name and all: its death there
  // is the host's report.
  REQUIRE(s->Until([&] { return s->h.running.contains(clerk); }));
  CHECK(s->host->PlacedNpcs().contains(clerk));
  s->host->SendNpcGone({.npc = clerk, .reason = proto::kGoneDead, .killer = s->host->You()});
  REQUIRE(s->Until([&] { return s->b->Deaths().Has(kClerk); }));
  CHECK(s->b->Deaths().Find(kClerk)->by == s->host->You());
  CHECK(s->b->Deaths().Find(kClerk)->order == 2);
}

TEST_CASE("a ledger death's body at rest reaches the games that lay its body later, by its "
          "entity") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 30);
  Place(*s->b, 1000);
  REQUIRE(s->Until([&] { return s->b->Apart() && s->host->LinkedWith(s->a->You()); }));
  const auto guard = Placed(s->ga, 1, kGuard, {10.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->h.proxies.size() == 1 && s->h.placed.size() == 1; }));
  s->a->SendNpcGone({.npc = guard, .reason = proto::kGoneDead, .killer = s->a->You()});
  REQUIRE(s->Until([&] { return s->b->Deaths().Has(kGuard); }));
  // Its owner's body comes to rest: kept with the ledger by its entity, and
  // told to b, which never saw the NPC (it lays the death's body itself).
  const std::vector<proto::RagdollBody> bodies{
      {.offset = {0, 0, 10}, .rotation = {0, 0, 0, 32767}}};
  CHECK(s->a->SendCombat(
      proto::CorpsePose{.npc = guard, .position = {10.f, 0.f, 0.2f}, .bodies = bodies}));
  REQUIRE(s->Until([&] { return s->b->DeathPoses().contains(kGuard); }));
  CHECK(s->host->DeathPoses().at(kGuard).position.z == doctest::Approx(0.2f));
  CHECK(s->b->DeathPoses().at(kGuard).bodies == bodies);
  // A body that is no ledger death's (an NPC never placed) is told nowhere.
  s->ga.Announce(2, {12.f, 0.f, 0.f});
  const auto thug = MakeNpcId(s->a->You(), 2);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(thug); }));
  s->a->SendNpcGone({.npc = thug, .reason = proto::kGoneDead, .killer = s->a->You()});
  CHECK(s->a->SendCombat(
      proto::CorpsePose{.npc = thug, .position = {12.f, 0.f, 0.f}, .bodies = bodies}));
  s->For(200ms);
  CHECK(s->host->DeathPoses().size() == 1);
}

TEST_CASE("the host's save load forgets every death before it, everywhere; a later kill is new") {
  // The host dies mid-fight and reloads (#709): its new world runs again
  // every NPC the session saw die before, its own kills and a guest's (a
  // quest's enemy with no quest mark, handed to the guest and killed there:
  // by the guest, as here). Before, its new world kept the guest's kills
  // buried, every guest kept its kills (a vendor dead there, alive on the
  // host), and a new kill of one of its own was no new entry.
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 1000);
  REQUIRE(s->Until([&] { return s->a->Apart(); }));
  const auto guard = Placed(s->h, 1, kGuard, {5.f, 0.f, 0.f});
  const auto clerk = Placed(s->ga, 1, kClerk, {1001.f, 0.f, 0.f});
  s->For(50ms);
  s->host->SendNpcGone({.npc = guard, .reason = proto::kGoneDead, .killer = s->host->You()});
  s->a->SendNpcGone({.npc = clerk, .reason = proto::kGoneDead, .killer = s->a->You()});
  REQUIRE(s->Until([&] { return s->a->Deaths().Size() == 2 && s->h.deaths.size() == 2; }));
  CHECK_FALSE(s->host->Rewound().has_value());

  s->host->OurWorldAnew();
  REQUIRE(s->Until([&] { return !s->ga.rewinds.empty() && !s->h.rewinds.empty(); }));
  const proto::WorldRewound first{.loads = 1, .deaths = 2};
  CHECK(s->h.rewinds == std::vector{first}); // our own game hears it too
  CHECK(s->ga.rewinds == std::vector{first});
  CHECK(s->host->Rewound() == first);
  CHECK(s->a->Rewound() == first);
  CHECK(s->host->Deaths().Empty());
  CHECK(s->a->Deaths().Empty());

  // The guard, run again by the host's new world (a new id), killed again
  // by the guest's hand on it: a new entry, numbered after the forgotten.
  const auto again = Placed(s->h, 10, kGuard, {5.f, 0.f, 0.f});
  s->For(50ms);
  s->host->SendNpcGone({.npc = again, .reason = proto::kGoneDead, .killer = s->a->You()});
  REQUIRE(s->Until([&] { return s->a->Deaths().Has(kGuard); }));
  CHECK(s->a->Deaths().Find(kGuard)->order == 3);
  CHECK(s->h.deaths.back().order == 3);

  // A late joiner hears the load before the ledger, then only what is left;
  // a few digests later nothing is asked again or said twice.
  std::string error;
  s->b = Endpoint::Join({"late"}, "127.0.0.1", s->host->LocalPort(), error, kQuick);
  REQUIRE_MESSAGE(s->b, error);
  s->gb.endpoint = s->b.get();
  REQUIRE(s->Until([&] { return s->b->IsJoined() && s->gb.deaths.size() == 1; }));
  s->For(400ms);
  CHECK(s->gb.rewinds == std::vector{first});
  REQUIRE(s->gb.deaths.size() == 1);
  CHECK(s->gb.deaths[0].order == 3);
  CHECK(s->b->Deaths().Digest() == s->host->Deaths().Digest());
  CHECK(s->a->Deaths().Digest() == s->host->Deaths().Digest());
  CHECK(s->ga.rewinds.size() == 1);
  CHECK(s->ga.deaths.size() == 3);

  // A second load forgets the new death too.
  s->host->OurWorldAnew();
  const proto::WorldRewound second{.loads = 2, .deaths = 3};
  REQUIRE(s->Until([&] { return s->ga.rewinds.size() == 2 && s->gb.rewinds.size() == 2; }));
  CHECK(s->ga.rewinds.back() == second);
  CHECK(s->a->Deaths().Empty());
  CHECK(s->b->Deaths().Empty());
}

TEST_CASE("a host's save load whose word was lost is healed by the world digest") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 1000);
  REQUIRE(s->Until([&] { return s->a->Apart(); }));
  const auto guard = Placed(s->h, 1, kGuard, {5.f, 0.f, 0.f});
  s->For(50ms);
  s->host->SendNpcGone({.npc = guard, .reason = proto::kGoneDead});
  REQUIRE(s->Until([&] { return s->a->Deaths().Has(kGuard); }));
  // Everything the host says is lost while it loads.
  s->host->SetFaults({.drop = 1.0});
  s->host->OurWorldAnew();
  s->For(50ms);
  s->host->SetFaults({});
  CHECK(s->host->Deaths().Empty());
  CHECK(s->a->Deaths().Has(kGuard));
  // The digests differ (the load's count, the ledger): the world again, the
  // load first.
  REQUIRE(s->Until([&] { return !s->a->Deaths().Has(kGuard) && s->a->Rewound().has_value(); }));
  CHECK(s->a->Checks().Requests() >= 1);
  REQUIRE(s->ga.rewinds.size() == 1);
  CHECK(s->ga.rewinds[0].loads == 1);
  s->For(300ms);
  CHECK(s->ga.rewinds.size() == 1);
  CHECK(s->a->Deaths().Digest() == s->host->Deaths().Digest());
}
