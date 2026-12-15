// Bosses' rules without the game (docs/architecture/bosses.md): what a boss
// is, which of its effects carry its phases, when its owner says them, when
// a proxy wears them, its weak spots, the boss bar, whom it fought.

#include "tandem/bosses.hpp"
#include "tandem/records.hpp"

#include <doctest/doctest.h>

#include <array>
#include <cstdint>
#include <span>
#include <string_view>
#include <vector>

using namespace tandem;
using bosses::Kind;
using bosses::Spot;

TEST_CASE("bosses: a boss's kind is its type first, then its rarity") {
  CHECK(bosses::KindOf(false, false, false, false) == Kind::None);
  CHECK(bosses::KindOf(false, false, true, false) == Kind::Boss);
  CHECK(bosses::KindOf(false, false, false, true) == Kind::MaxTac);
  // A Chimera or a Cerberus is a boss by rarity too ("kind:chimera: none",
  // 2026-11-29): its type wins.
  CHECK(bosses::KindOf(true, false, true, false) == Kind::Chimera);
  CHECK(bosses::KindOf(false, true, true, false) == Kind::Cerberus);
  CHECK(bosses::KindOf(false, false, true, true) == Kind::Boss);
  CHECK(bosses::Name(Kind::None).empty());
  CHECK(bosses::Name(Kind::Boss) == "boss");
  CHECK(bosses::Name(Kind::Chimera) == "chimera");
  CHECK(bosses::Name(Kind::Cerberus) == "cerberus");
  CHECK(bosses::Name(Kind::MaxTac) == "maxtac");
}

TEST_CASE("bosses: the effects mirrored are those its phases read, not what travels otherwise") {
  // A phase marker, an invulnerable window, a stance: Misc and the like.
  CHECK(bosses::Mirrors({.type = "Misc"}));
  CHECK(bosses::Mirrors({.type = "Invulnerable"}));
  CHECK(bosses::Mirrors({.type = ""}));
  // Quickhacks and the hack's own mark, daemons, what stops an upload: their
  // own messages (NpcStatus, NpcHackState).
  CHECK_FALSE(bosses::Mirrors({.beingHacked = true, .type = "Misc"}));
  CHECK_FALSE(bosses::Mirrors({.quickhack = true, .type = "Misc"}));
  CHECK_FALSE(bosses::Mirrors({.daemon = true, .type = "Misc"}));
  CHECK_FALSE(bosses::Mirrors({.interrupts = true, .type = "Misc"}));
  // A damage tick's (its hits travel) or a death's (NpcGone).
  for (const auto type : {"Bleeding", "Burning", "Electrocuted", "Poisoned", "Kill", "SoftKill"})
    CHECK_FALSE(bosses::Mirrors({.type = type}));
  // Names compared whole.
  CHECK(bosses::Mirrors({.type = "BurningX"}));
}

TEST_CASE("bosses: sets and lists compared as the owner compares what it said") {
  const std::vector<std::uint64_t> ab{1, 2}, ba{2, 1}, a{1}, none;
  CHECK(bosses::SameSet(ab, ba));
  CHECK(bosses::SameSet(none, none));
  CHECK_FALSE(bosses::SameSet(ab, a));
  CHECK_FALSE(bosses::SameSet(a, std::vector<std::uint64_t>{3}));
  const std::vector<std::int32_t> s{100, 50}, t{50, 100};
  CHECK(bosses::SameInts(s, s));
  CHECK_FALSE(bosses::SameInts(s, t)); // weak spots in order
  CHECK_FALSE(bosses::SameInts(s, std::vector<std::int32_t>{100}));
}

TEST_CASE("bosses: the owner says its boss's state on change, and again every 2 s") {
  const std::vector<std::uint64_t> phase1{11}, phase2{11, 22};
  const std::vector<std::int32_t> spots{100, 100}, broken{100, 0};
  auto said = bosses::SayState(phase1, phase1, spots, spots, 10.0f, 9.0f);
  CHECK_FALSE(said.say);
  CHECK_FALSE(said.changed);
  said = bosses::SayState(phase1, phase1, spots, spots, 11.0f, 9.0f);
  CHECK(said.say);
  CHECK_FALSE(said.changed);
  said = bosses::SayState(phase2, phase1, spots, spots, 9.5f, 9.0f);
  CHECK(said.say);
  CHECK(said.changed);
  said = bosses::SayState(phase1, phase1, broken, spots, 9.5f, 9.0f);
  CHECK(said.say);
  CHECK(said.changed);
  // The first word: nothing said yet (sent at 0).
  said = bosses::SayState({}, {}, {}, {}, 0.5f, 0.0f);
  CHECK_FALSE(said.say);
  said = bosses::SayState({}, {}, {}, {}, 2.0f, 0.0f);
  CHECK(said.say);
}

TEST_CASE("bosses: a proxy wears its owner's word at the same health, or half a second on") {
  // Its health is the word's: at once.
  CHECK(bosses::WearReady(0.5f, 0.5f, 10.0f, 10.0f));
  CHECK(bosses::WearReady(0.5f, 0.51f, 10.0f, 10.0f));
  // Not yet: its own listener crosses the phase first.
  CHECK_FALSE(bosses::WearReady(0.5f, 0.6f, 10.0f, 10.0f));
  CHECK_FALSE(bosses::WearReady(0.5f, 0.6f, 10.4f, 10.0f));
  CHECK(bosses::WearReady(0.5f, 0.6f, 10.5f, 10.0f));
  // No health said (a new body of a boss heard before): at once.
  CHECK(bosses::WearReady(-1.0f, 0.9f, 10.0f, 10.0f));
}

TEST_CASE("bosses: a proxy's weak spots no higher than its owner's") {
  CHECK(bosses::SpotFor(-1, 100.0f, false) == Spot::Keep); // not said
  CHECK(bosses::SpotFor(0, 100.0f, true) == Spot::Keep);   // already dead here
  CHECK(bosses::SpotFor(0, 100.0f, false) == Spot::Break);
  CHECK(bosses::SpotFor(0, 0.0f, false) == Spot::Break);
  CHECK(bosses::SpotFor(40, 80.0f, false) == Spot::Lower);
  CHECK(bosses::SpotFor(40, 40.5f, false) == Spot::Keep); // within half a point
  CHECK(bosses::SpotFor(40, 40.6f, false) == Spot::Lower);
  CHECK(bosses::SpotFor(40, 20.0f, false) == Spot::Keep); // lower here: its own hits
}

TEST_CASE("bosses: the boss bar on our HUD for a boss fighting near our V, hostile to it") {
  CHECK(bosses::BarWanted(true, 30.0f, true, false));
  CHECK(bosses::BarWanted(true, 100.0f, true, false));
  CHECK_FALSE(bosses::BarWanted(true, 100.5f, true, false));
  CHECK_FALSE(bosses::BarWanted(false, 30.0f, true, false));
  CHECK_FALSE(bosses::BarWanted(true, 30.0f, false, false));
  CHECK_FALSE(bosses::BarWanted(true, 30.0f, true, true)); // Chimera.HideBossHealthBar
}

TEST_CASE("bosses: a boss's bar ends on its death or once it is gone, as vanilla's") {
  using bosses::Bar;
  // Alive: BarWanted, said once.
  CHECK(bosses::BarFor(false, false, true, true, 30.0f, true, false) == Bar::Ask);
  CHECK(bosses::BarFor(true, false, true, true, 30.0f, true, false) == Bar::Keep);
  CHECK(bosses::BarFor(true, false, true, false, 30.0f, true, false) ==
        Bar::End);                                                               // out of the fight
  CHECK(bosses::BarFor(true, false, true, true, 30.0f, true, true) == Bar::End); // hidden
  CHECK(bosses::BarFor(false, false, true, false, 30.0f, true, false) == Bar::Keep);
  // Dead or gone: the bar we asked ends, even mid-fight in its last state.
  CHECK(bosses::BarFor(true, false, false, true, 30.0f, true, false) == Bar::End);
  CHECK(bosses::BarFor(true, false, false, false, 0.0f, false, false) == Bar::End);
  // One we never asked (or already ended) is left alone: nothing to end.
  CHECK(bosses::BarFor(false, false, false, true, 30.0f, true, false) == Bar::Keep);
  CHECK(bosses::BarFor(false, false, false, false, 0.0f, false, false) == Bar::Keep);
  // ...unless our HUD holds its bar all the same (vanilla's, asked by our V's
  // damage on it: boss-oda 2026-12-01, the proxy's bar up after its death).
  CHECK(bosses::BarFor(false, true, false, false, 0.0f, false, false) == Bar::End);
  CHECK(bosses::BarFor(true, true, false, true, 30.0f, true, false) == Bar::End);
  // Alive, a held bar changes nothing: BarWanted still decides.
  CHECK(bosses::BarFor(false, true, true, false, 30.0f, true, false) == Bar::Keep);
  CHECK(bosses::BarFor(false, true, true, true, 30.0f, true, false) == Bar::Ask);
}

TEST_CASE("bosses: our V hurt near the nearest boss in a fight") {
  CHECK_FALSE(bosses::Hurt(-1.0f, 50.0f));
  CHECK_FALSE(bosses::Hurt(80.0f, 79.6f));
  CHECK(bosses::Hurt(80.0f, 79.4f));
  CHECK_FALSE(bosses::Hurt(80.0f, 90.0f));
  const std::vector<bool> fighting{false, true, true, true};
  const std::array distances{1.0f, 50.0f, 20.0f, 20.0f};
  CHECK(bosses::NearestFighting(fighting, distances) == 2); // the first of a tie
  const std::array far{70.0f, 60.0f, 61.0f, 99.0f};
  CHECK(bosses::NearestFighting(fighting, far) == -1);
  CHECK(bosses::NearestFighting({}, {}) == -1);
}

TEST_CASE("bosses: whom it fought most, and who broke a weak spot") {
  const std::array<std::uint32_t, 3> players{1, 2, 3};
  CHECK(bosses::MainTarget(players, std::array{1.0f, 4.5f, 4.5f}) == 2);
  CHECK(bosses::MainTarget(players, std::array{0.0f, 0.0f, 0.0f}) == 0);
  CHECK(bosses::MainTarget({}, {}) == 0);
  CHECK(bosses::SpotCredit(2, 15.0f, 6.0f));
  CHECK_FALSE(bosses::SpotCredit(2, 16.0f, 6.0f));
  CHECK_FALSE(bosses::SpotCredit(0, 7.0f, 6.0f));
}

TEST_CASE("bosses: a boss's phase is its highest PhaseN effect") {
  using records::Id;
  CHECK(bosses::PhaseOf(std::array{Id("BaseStatusEffect.Invulnerable")}) == 0);
  CHECK(bosses::PhaseOf(std::array{Id("AdamSmasher.Phase1")}) == 1);
  CHECK(bosses::PhaseOf(std::array{Id("AdamSmasher.Phase3"), Id("AdamSmasher.Phase2")}) == 3);
  CHECK(bosses::PhaseOf(std::array{Id("Chimera.Phase2"), Id("Chimera.ChimeraForcePhase3")}) == 2);
  // An id as the game holds it: the TweakDB's offset above its name's hash.
  CHECK(bosses::PhaseOf(std::array{Id("Royce.Phase2") | (std::uint64_t{0x123} << 40)}) == 2);
  CHECK(bosses::PhaseOf(std::span<const std::uint64_t>{}) == 0);
}

TEST_CASE("bosses: what the bosses' own AI asks of the player, asked of a remote V") {
  CHECK(bosses::InSmasherView(29.9f));
  CHECK(bosses::InSmasherView(-29.9f));
  CHECK_FALSE(bosses::InSmasherView(30.0f));
  CHECK(bosses::CerberusDetects(99.95f));
  CHECK_FALSE(bosses::CerberusDetects(99.90f));
  CHECK(bosses::CloakedSeen(true, 1.0f));
  CHECK_FALSE(bosses::CloakedSeen(true, 0.9f));
  CHECK_FALSE(bosses::CloakedSeen(false, 100.0f));
}

TEST_CASE("A boss's AI events: each one once, however many components heard it; repeats kept") {
  using bosses::AiHeard;
  constexpr std::uint64_t kBoss = 1, kOther = 2, kCerberus = 10, kScanner = 11;
  constexpr std::uint64_t kFlare = 100, kStop = 101;
  // Hears them in order, keeps the new ones: what Combat queues in a tick.
  const auto queued = [](const std::vector<AiHeard> &heard) {
    std::vector<std::uint64_t> out;
    for (std::size_t i = 0; i < heard.size(); ++i)
      if (bosses::NewAiEvent(std::span(heard).first(i), heard[i]))
        out.push_back(heard[i].name);
    return out;
  };
  // One event, both components: once.
  CHECK(queued({{kBoss, kCerberus, kFlare}, {kBoss, kScanner, kFlare}}) ==
        std::vector<std::uint64_t>{kFlare});
  // Cerberus's burst, each heard by both components, in either order: each once, in order.
  CHECK(queued({{kBoss, kCerberus, kFlare},
                {kBoss, kCerberus, kStop},
                {kBoss, kScanner, kFlare},
                {kBoss, kScanner, kStop}}) == std::vector<std::uint64_t>{kFlare, kStop});
  // The behaviour repeated it within the tick: both times (one component
  // heard it twice), however the copies interleave.
  CHECK(queued({{kBoss, kCerberus, kFlare},
                {kBoss, kScanner, kFlare},
                {kBoss, kCerberus, kFlare},
                {kBoss, kScanner, kFlare}}) == std::vector<std::uint64_t>{kFlare, kFlare});
  CHECK(queued({{kBoss, kCerberus, kFlare}, {kBoss, kCerberus, kFlare}}) ==
        std::vector<std::uint64_t>{kFlare, kFlare});
  // Another boss's event of the same name is its own.
  CHECK(queued({{kBoss, kCerberus, kFlare}, {kOther, kCerberus, kFlare}}) ==
        std::vector<std::uint64_t>{kFlare, kFlare});
}

TEST_CASE("A boss's AI event its behaviour repeats is a pulse: a late proxy does not play it") {
  bosses::PulseBook book;
  constexpr std::uint64_t cerberus = 7, oda = 8, flare = 100, blades = 200;
  // Cerberus's eye flare every 130 ms: the first is no pulse, the next are.
  CHECK_FALSE(book.Heard(cerberus, flare, 1'000'000));
  CHECK(book.Heard(cerberus, flare, 1'130'000));
  CHECK(book.Heard(cerberus, flare, 1'260'000));
  // Oda's blades, once each change: a state. Another NPC's flare is its own.
  CHECK_FALSE(book.Heard(oda, blades, 1'300'000));
  CHECK_FALSE(book.Heard(oda, flare, 1'300'000));
  CHECK_FALSE(book.Heard(oda, blades, 5'000'000));
  // A flare after a long quiet is no pulse again.
  CHECK_FALSE(book.Heard(cerberus, flare, 3'000'000));
  // Stale entries go past kMaxPulses.
  for (std::uint64_t name = 1; name <= bosses::kMaxPulses + 10; ++name)
    book.Heard(cerberus, 1000 + name, 10'000'000 + name * 10'000);
  CHECK(book.Size() <= bosses::kMaxPulses + 1);
  // A proxy that follows plays every new count; one that comes late, no pulse.
  CHECK(bosses::PlaysAiEvent(false, true));
  CHECK(bosses::PlaysAiEvent(false, false));
  CHECK(bosses::PlaysAiEvent(true, false));
  CHECK_FALSE(bosses::PlaysAiEvent(true, true));
}
