// NPCs' rules without the game (docs/architecture/npcs.md, regions.md): our
// crowd under a cover, which of our NPCs are announced or held back, what is
// said again, hand-overs, a proxy's spawn and seat, the consistency checks.

#include "tandem/npcs.hpp"

#include "tandem/endpoint.hpp"
#include "tandem/protocol.hpp"
#include "tandem/regions.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <limits>
#include <vector>

using namespace tandem;
using npcs::Admit;
using npcs::Crowd;
using npcs::Density;
using npcs::Spawn;

TEST_CASE("npcs: our crowd goes a second after a cover, and comes back once it is gone") {
  CHECK(npcs::QuietRange(false) == regions::kQuietIn);
  CHECK(npcs::QuietRange(true) == regions::kRadius);
  // Alone: nothing changes, nothing is timed.
  auto q = npcs::QuietStep(false, false, false, 0.0f, 0.0f, 10.0f);
  CHECK_FALSE(q.wait);
  CHECK(q.crowd == Crowd::Keep);
  CHECK(q.coveredSince == 0.0f);
  CHECK(q.unplacedSince == 0.0f);
  // Covered: timed from now, off a second later (not before).
  q = npcs::QuietStep(false, true, false, 0.0f, 0.0f, 10.0f);
  CHECK(q.coveredSince == 10.0f);
  CHECK(q.crowd == Crowd::Keep);
  q = npcs::QuietStep(false, true, false, 0.0f, 10.0f, 10.9f);
  CHECK(q.crowd == Crowd::Keep);
  q = npcs::QuietStep(false, true, false, 0.0f, 10.0f, 11.0f);
  CHECK(q.crowd == Crowd::Off);
  // Quiet: the timer is cleared; still covered, nothing to do.
  q = npcs::QuietStep(false, true, true, 0.0f, 10.0f, 12.0f);
  CHECK(q.coveredSince == 0.0f);
  CHECK(q.crowd == Crowd::Keep);
  // No longer covered: back on at once.
  q = npcs::QuietStep(false, false, true, 0.0f, 0.0f, 13.0f);
  CHECK(q.crowd == Crowd::On);
  // A clock that went back starts the timer again.
  q = npcs::QuietStep(false, true, false, 0.0f, 20.0f, 15.0f);
  CHECK(q.coveredSince == 15.0f);
  CHECK(q.crowd == Crowd::Keep);
}

TEST_CASE("npcs: a player that outranks us unplaced is waited for three seconds, then with us") {
  auto q = npcs::QuietStep(true, false, false, 0.0f, 4.0f, 10.0f);
  CHECK(q.wait);
  CHECK(q.unplacedSince == 10.0f);
  CHECK_FALSE(q.assumeTogether);
  // While it waits, the cover's timer is left as it was.
  CHECK(q.coveredSince == 4.0f);
  q = npcs::QuietStep(true, false, false, 10.0f, 0.0f, 12.9f);
  CHECK(q.wait);
  q = npcs::QuietStep(true, true, false, 10.0f, 0.0f, 13.0f);
  CHECK_FALSE(q.wait);
  CHECK(q.assumeTogether);
  CHECK(q.unplacedSince == 10.0f);
  CHECK(q.coveredSince == 13.0f);
  // Placed again: no longer timed.
  q = npcs::QuietStep(false, false, false, 10.0f, 0.0f, 14.0f);
  CHECK(q.unplacedSince == 0.0f);
  CHECK_FALSE(q.assumeTogether);
}

TEST_CASE("npcs: the crowd's density changes in steps of 0.05, the game's own from 0.95") {
  CHECK(npcs::DensityStep(0.0f, 1.0f) == Density::Keep); // no share given
  CHECK(npcs::DensityStep(0.98f, 1.0f) == Density::Keep);
  CHECK(npcs::DensityStep(0.5f, 1.0f) == Density::Set);
  CHECK(npcs::DensityStep(0.5f, 0.52f) == Density::Keep);
  CHECK(npcs::DensityStep(0.95f, 0.5f) == Density::Reset);
  CHECK(npcs::DensityStep(1.0f, 0.9f) == Density::Reset);
  CHECK(npcs::DensityStep(0.9f, 0.96f) == Density::Set);
}

TEST_CASE("npcs: the session's dead are looked for in our world, in a session, near a death") {
  CHECK(npcs::LedgerOn(true, 2, true, 1));
  CHECK_FALSE(npcs::LedgerOn(false, 2, true, 1)); // another world, or the NCART
  CHECK_FALSE(npcs::LedgerOn(true, 0, true, 1));  // the recorder, solo
  CHECK_FALSE(npcs::LedgerOn(true, 2, false, 1));
  CHECK_FALSE(npcs::LedgerOn(true, 2, true, 0));
  // Not one lying here, nor one of ours in a fight.
  CHECK(npcs::MayBury(false, false, false, false, true));
  CHECK(npcs::MayBury(false, false, false, true, false));
  CHECK_FALSE(npcs::MayBury(false, false, false, true, true));
  CHECK_FALSE(npcs::MayBury(true, false, false, false, false));
  CHECK_FALSE(npcs::MayBury(false, true, false, false, false));
  CHECK_FALSE(npcs::MayBury(false, false, true, false, false));
}

TEST_CASE(
    "npcs: a new NPC is looked at with room in the round, alive, nobody else's, within 100 m") {
  CHECK(npcs::Candidate(0, false, false, false, false, false, false, 100.0f));
  CHECK(npcs::Candidate(159, false, false, false, false, false, false, 10.0f));
  CHECK_FALSE(npcs::Candidate(160, false, false, false, false, false, false, 10.0f));
  CHECK_FALSE(npcs::Candidate(0, true, false, false, false, false, false, 10.0f));
  CHECK_FALSE(npcs::Candidate(0, false, true, false, false, false, false, 10.0f));
  CHECK_FALSE(npcs::Candidate(0, false, false, true, false, false, false, 10.0f));
  CHECK_FALSE(npcs::Candidate(0, false, false, false, true, false, false, 10.0f));
  CHECK_FALSE(npcs::Candidate(0, false, false, false, false, true, false, 10.0f));
  CHECK_FALSE(npcs::Candidate(0, false, false, false, false, false, true, 10.0f));
  CHECK_FALSE(npcs::Candidate(0, false, false, false, false, false, false, 100.01f));
}

TEST_CASE("npcs: an unlisted NPC is looked at when ours in the region, or a candidate near a V") {
  // unlisted(ours, candidate, distance, nearestOther, farTaken)
  using A = npcs::UnlistedAs;
  CHECK(npcs::Unlisted(true, false, 60.0f, -1.0f, 0) == A::Near);
  CHECK(npcs::Unlisted(true, false, 30.0f, -1.0f, 99) == A::Near);
  CHECK(npcs::Unlisted(true, false, 60.01f, -1.0f, 0) == A::No);
  // Ours past the region stays out, however near another V.
  CHECK(npcs::Unlisted(true, false, 60.01f, 2.0f, 0) == A::No);
  CHECK(npcs::Unlisted(false, true, 2.5f, -1.0f, 0) == A::Near);
  CHECK(npcs::Unlisted(false, true, 12.0f, -1.0f, 99) == A::Near);
  // Past 12 m, within the region: one of the first kUnlistedFar far ones
  // (the crowd body 15.9 m off, pair-device-distract 2026-12-21).
  CHECK(npcs::Unlisted(false, true, 12.01f, -1.0f, 0) == A::Far);
  CHECK(npcs::Unlisted(false, true, 15.9f, -1.0f, 7) == A::Far);
  CHECK(npcs::Unlisted(false, true, 15.9f, -1.0f, 8) == A::No);
  CHECK(npcs::Unlisted(false, true, 60.0f, -1.0f, 0) == A::Far);
  CHECK(npcs::Unlisted(false, true, 60.01f, -1.0f, 0) == A::No);
  // Near the partner's V, far from ours: the MaxTac trooper 4 m from the
  // partner, 31 m from the host's V (pair-arms, 2026-12-06): near, whatever
  // the far ones taken.
  CHECK(npcs::Unlisted(false, true, 31.0f, 4.0f, 99) == A::Near);
  CHECK(npcs::Unlisted(false, true, 31.0f, 12.0f, 99) == A::Near);
  CHECK(npcs::Unlisted(false, true, 31.0f, 12.01f, 0) == A::Far);
  CHECK(npcs::Unlisted(false, true, 70.0f, 61.0f, 0) == A::No);
  CHECK(npcs::Unlisted(false, true, 70.0f, 59.0f, 0) == A::Far);
  // Crowd as any other (two passers-by 18 m from the Vs, never listed on
  // either game, on their owner's screen only: pair-crowd-same 2026-12-23):
  // the rules above hold for it too.
  // Not a candidate (hidden, a proxy, a body, dead, no room), near either V.
  CHECK(npcs::Unlisted(false, false, 2.5f, -1.0f, 0) == A::No);
  CHECK(npcs::Unlisted(false, false, 31.0f, 4.0f, 0) == A::No);
}

TEST_CASE("npcs: a candidate is announced unless a cover, a buried vendor or its twin holds it") {
  // admit(unplaced, assume, covered, rides, engaged, buried, hides, twin, seen, placed)
  CHECK(npcs::AdmitNew(false, false, false, false, false, false, true, false, false, false) ==
        Admit::Announce);
  // Not known yet whether a cover is there: neither, this round.
  CHECK(npcs::AdmitNew(true, false, false, false, false, false, true, false, false, false) ==
        Admit::Wait);
  CHECK(npcs::AdmitNew(true, true, false, false, false, false, true, false, false, false) ==
        Admit::Announce);
  // Covered: a rider follows its vehicle; one doing nothing is held back; an
  // engaged one (a fight, hurt) is never held back.
  CHECK(npcs::AdmitNew(false, false, true, true, false, false, true, false, false, false) ==
        Admit::Rider);
  CHECK(npcs::AdmitNew(false, false, true, true, true, false, true, false, false, false) ==
        Admit::Rider);
  CHECK(npcs::AdmitNew(false, false, true, false, false, false, true, false, false, false) ==
        Admit::Hold);
  CHECK(npcs::AdmitNew(false, false, true, false, true, false, true, false, false, false) ==
        Admit::Announce);
  // A vendor the session says died; a placed NPC another game runs.
  CHECK(npcs::AdmitNew(false, false, false, false, false, true, true, true, false, false) ==
        Admit::HoldBuried);
  CHECK(npcs::AdmitNew(false, false, false, false, false, false, true, true, false, false) ==
        Admit::HoldTwin);
  // Inside another world nothing is a twin.
  CHECK(npcs::AdmitNew(false, false, false, false, false, false, false, true, false, false) ==
        Admit::Announce);
  // An engaged covered one still gives way to its twin.
  CHECK(npcs::AdmitNew(false, false, true, false, true, false, true, true, false, false) ==
        Admit::HoldTwin);
  // Covered and seen by our V: announced (a person one V sees exists for
  // both: held back, the trailer's woman walked up to the host's V on the
  // guest's screen only, 2026-12-23); a placed one still waits for its
  // twin, an engaged or riding one as before.
  CHECK(npcs::AdmitNew(false, false, true, false, false, false, true, false, true, false) ==
        Admit::Announce);
  CHECK(npcs::AdmitNew(false, false, true, false, false, false, true, false, true, true) ==
        Admit::Hold);
  CHECK(npcs::AdmitNew(false, false, true, false, false, false, true, true, true, false) ==
        Admit::HoldTwin);
  CHECK(npcs::AdmitNew(false, false, true, true, false, false, true, false, true, false) ==
        Admit::Rider);
  CHECK(npcs::AdmitNew(true, false, true, false, false, false, true, false, true, false) ==
        Admit::Wait);
  CHECK(npcs::AdmitNew(false, false, true, false, false, false, true, false, false, false) ==
        Admit::Hold);
}

TEST_CASE("npcs: one placed is held back when its stand-in is here, never before") {
  using npcs::Admit;
  using twins::Stands;
  const auto admit = [](Stands stands, bool covered, float alone) {
    return npcs::AdmitPlaced(stands, false, false, covered, false, false, false, false, alone);
  };
  CHECK(admit(Stands::Here, false, 0.f) == Admit::HoldTwin); // the host's too
  CHECK(admit(Stands::Beside, true, 0.f) == Admit::HoldTwin);
  // Its body on its way, or failed: ours stands there, not said as another.
  CHECK(admit(Stands::Coming, false, 9.f) == Admit::Wait);
  CHECK(admit(Stands::Coming, true, 9.f) == Admit::Wait);
  // Nobody: ours to share; under a cover after a moment for that game's own.
  CHECK(admit(Stands::No, false, 0.f) == Admit::Announce);
  CHECK(admit(Stands::No, true, 1.4f) == Admit::Wait);
  CHECK(admit(Stands::No, true, 1.5f) == Admit::Announce);
  // In a fight: said at once. A dead vendor's copy, a cover unknown, a ride
  // we hold back: as any other's.
  CHECK(npcs::AdmitPlaced(Stands::No, false, false, true, true, false, true, false, 0.f) ==
        Admit::Announce);
  CHECK(npcs::AdmitPlaced(Stands::No, false, false, false, false, false, false, true, 0.f) ==
        Admit::HoldBuried);
  CHECK(npcs::AdmitPlaced(Stands::Here, true, false, false, false, false, false, false, 0.f) ==
        Admit::Wait);
  CHECK(npcs::AdmitPlaced(Stands::No, false, false, true, false, true, false, false, 9.f) ==
        Admit::Rider);
  // That player's world has nobody there: ours goes; its body only on its
  // way: not.
  const auto there = [](Stands stands) {
    return npcs::AdmitPlaced(stands, false, false, true, true, false, false, false, 9.f);
  };
  CHECK(there(Stands::No) == Admit::Hold);
  CHECK(there(Stands::Coming) == Admit::Wait);
  CHECK(npcs::AdmitPlaced(Stands::No, false, false, true, true, false, false, false, 1.4f) ==
        Admit::Wait); // its people may still be coming
  CHECK(npcs::TheirWorld(true, true, false));
  CHECK(npcs::TheirWorld(true, false, true)); // the story's: wherever covered
  CHECK_FALSE(npcs::TheirWorld(true, false, false));
  CHECK_FALSE(npcs::TheirWorld(false, false, true));

  CHECK_FALSE(npcs::HoldsNow(0.9f, false, true)); // it has just streamed in
  CHECK(npcs::HoldsNow(1.f, false, false));       // out of sight
  CHECK(npcs::HoldsNow(1.f, true, true));         // into the one beside it
  CHECK_FALSE(npcs::HoldsNow(19.f, true, false));
  CHECK(npcs::HoldsNow(20.f, true, false));

  CHECK_FALSE(npcs::Released(Stands::Here, 9.f, false));
  CHECK_FALSE(npcs::Released(Stands::No, 0.9f, false));
  CHECK(npcs::Released(Stands::No, 1.f, false));
  CHECK(npcs::Released(Stands::Coming, 1.f, false));
  CHECK(npcs::Released(Stands::Coming, 1.f, true));
  CHECK_FALSE(npcs::Released(Stands::No, 9.f, true)); // nobody there by its world

  CHECK(npcs::TakeWaits(false, true, 0.f));
  CHECK_FALSE(npcs::TakeWaits(true, true, 0.f));
  CHECK_FALSE(npcs::TakeWaits(false, false, 0.f)); // nothing of it is coming
  CHECK_FALSE(npcs::TakeWaits(false, true, 1.5f));
}

TEST_CASE("npcs: one seated in a vehicle is shared together with it") {
  using npcs::Ride;
  // ride(mounted, shared, held, keep, known, waited)
  // On foot, or in a shared vehicle (its seat sent): as any other.
  CHECK(npcs::RideOf(false, false, false, false, false, 0.0f) == Ride::Free);
  CHECK(npcs::RideOf(true, true, false, false, true, 9.0f) == Ride::Free);
  CHECK(npcs::RideOf(true, true, true, false, false, 0.0f) == Ride::Free);
  // In a car we hold back (a guest's crowd car inside the host's region,
  // pair-crowd-crossings 2026-12-05: its driver shared, the car not, its
  // copy stood in the street): never shared, a shared one leaves at once,
  // whoever it is.
  CHECK(npcs::RideOf(true, false, true, false, false, 0.0f) == Ride::Rider);
  CHECK(npcs::RideOf(true, false, true, false, true, 0.0f) == Ride::Rider);
  CHECK(npcs::RideOf(true, false, true, true, true, 0.0f) == Ride::Rider);
  // In one not shared (yet): a new one waits for its vehicle; one shared
  // keeps its place kRideWait, then leaves.
  CHECK(npcs::RideOf(true, false, false, false, false, 9.0f) == Ride::Wait);
  CHECK(npcs::RideOf(true, false, false, false, true, 0.0f) == Ride::Wait);
  CHECK(npcs::RideOf(true, false, false, false, true, npcs::kRideWait - 0.1f) == Ride::Wait);
  CHECK(npcs::RideOf(true, false, false, false, true, npcs::kRideWait) == Ride::Withdraw);
  // A quest NPC, one in a fight, down, taken over: shared whatever it rides
  // (its copies stand: the workspot unread fallback).
  CHECK(npcs::RideOf(true, false, false, true, false, 0.0f) == Ride::Free);
  CHECK(npcs::RideOf(true, false, false, true, true, 9.0f) == Ride::Free);
}

TEST_CASE("npcs: one we run is seen whatever the room, shared while there is some") {
  CHECK(npcs::Listed(true, 0, false, false) == (npcs::kListedSeen | npcs::kListedShared));
  CHECK(npcs::Listed(true, 160, false, false) == npcs::kListedSeen);
  CHECK(npcs::Listed(false, 0, false, false) == 0);
  CHECK(npcs::Listed(true, 0, true, false) == 0);
  CHECK(npcs::Listed(true, 0, false, true) == 0);
}

TEST_CASE("npcs: one we run whose entity is another NPC now is gone, a candidate again") {
  // The same body: kept, wherever it walked in a round.
  CHECK_FALSE(npcs::Reborn(true, -1.0f, false));
  CHECK_FALSE(npcs::Reborn(true, 8.0f, false));
  CHECK_FALSE(npcs::Reborn(true, npcs::kRebornJump, false));
  // Its id on another record (pair-crowd-crossings: CreoleWoman, then
  // LowlifeMaleBig 510 m off), even one whose identity is fixed.
  CHECK(npcs::Reborn(false, -1.0f, false));
  CHECK(npcs::Reborn(false, 0.0f, true));
  // The same record far off in one round: another crowd body.
  CHECK(npcs::Reborn(true, 510.0f, false));
  // A placed, pinned or spawned one moved by the game (a quest's teleport)
  // stays itself.
  CHECK_FALSE(npcs::Reborn(true, 510.0f, true));
}

TEST_CASE("npcs: an owner shares no more than a receiver's puppet slots hold") {
  // Every other V's puppet and every proxy of one owner fit one game.
  static_assert(npcs::kOtherVs + 1 == static_cast<std::int32_t>(kMaxPlayers));
  static_assert(npcs::kMaxShared + npcs::kOtherVs == npcs::kPuppetSlots);
  static_assert(npcs::kMaxListed == static_cast<std::int32_t>(proto::kMaxNpcsShared));
  static_assert(npcs::kMaxShared <= npcs::kMaxListed);
}

TEST_CASE("npcs: the budget ranks by the nearest V, ours or another") {
  using K = npcs::ShareKind;
  using B = npcs::Budgeted;
  // A rider 70 m from our V and 10 m from the partner's goes before one
  // 40 m from ours and far from the partner (pair-partner-riders).
  const std::vector<float> ours{40.f, 70.f};
  const std::vector<K> kinds{K::Candidate, K::Candidate};
  const std::vector<float> partner{90.f, 10.f};
  CHECK(npcs::Shares(ours, kinds, 1, partner) == std::vector<B>{B::Waits, B::Admit});
  // Without another V (negative, or none given): our V's distance alone.
  CHECK(npcs::Shares(ours, kinds, 1, std::vector<float>{-1.f, -1.f}) ==
        std::vector<B>{B::Admit, B::Waits});
  CHECK(npcs::Shares(ours, kinds, 1) == std::vector<B>{B::Admit, B::Waits});
  // One we share near the partner stays against a candidate near us that
  // is not kStickMetres nearer.
  const std::vector<K> held{K::Shared, K::Candidate};
  CHECK(npcs::Shares(std::vector<float>{80.f, 15.f}, held, 1, std::vector<float>{20.f, 90.f}) ==
        std::vector<B>{B::Stays, B::Waits});
  // Fewer `others` than NPCs: the rest by our V's distance.
  CHECK(npcs::Shares(std::vector<float>{50.f, 30.f}, kinds, 1, std::vector<float>{5.f}) ==
        std::vector<B>{B::Admit, B::Waits});
}

TEST_CASE("npcs: the seat goes to the proxy whose vehicle is nearest our V") {
  CHECK(npcs::SeatsFirst(80.f, -1.f));
  CHECK(npcs::SeatsFirst(10.f, 80.f));
  CHECK_FALSE(npcs::SeatsFirst(80.f, 10.f));
  CHECK_FALSE(npcs::SeatsFirst(10.f, 10.f)); // a tie: the first asked
}

TEST_CASE("npcs: a seat is said again when its vehicle is shared under another id") {
  CHECK_FALSE(npcs::SeatSaidAgain(true, 7u, 7u));
  CHECK(npcs::SeatSaidAgain(false, 7u, 7u)); // another seat of the same car
  // The crowd gave the car's entity to another car, shared under a new id.
  CHECK(npcs::SeatSaidAgain(true, 7u, 9u));
  // Its vehicle not shared under any id here (a player's car): as sent.
  CHECK_FALSE(npcs::SeatSaidAgain(true, 7u, 0u));
  CHECK(npcs::SeatSaidAgain(false, 7u, 0u));
}

TEST_CASE("npcs: a round's kinds: a candidate, ours, ours kept whatever the budget") {
  using K = npcs::ShareKind;
  CHECK(npcs::KindOf(true, false, false, false) == K::Candidate);
  CHECK(npcs::KindOf(true, false, false, true) == K::Urgent);
  CHECK(npcs::KindOf(false, true, false, false) == K::Shared);
  CHECK(npcs::KindOf(false, true, false, true) == K::Kept);
  // Dead or knocked out: its proxy holds no slot.
  CHECK(npcs::KindOf(false, true, true, true) == K::Other);
  CHECK(npcs::KindOf(false, false, false, true) == K::Other);
}

TEST_CASE("npcs: over the budget the nearest are shared, the farthest wait or leave") {
  using K = npcs::ShareKind;
  using B = npcs::Budgeted;
  const auto shares = [](std::vector<float> d, std::vector<K> k, std::int32_t budget) {
    return npcs::Shares(d, k, budget);
  };
  // Room for all: nothing cut.
  CHECK(shares({50.f, 10.f, 90.f}, {K::Candidate, K::Shared, K::Candidate}, 3) ==
        std::vector<B>{B::Admit, B::Stays, B::Admit});
  // Two places: the farthest candidate waits.
  CHECK(shares({50.f, 10.f, 90.f}, {K::Candidate, K::Shared, K::Candidate}, 2) ==
        std::vector<B>{B::Admit, B::Stays, B::Waits});
  // One we share far off leaves for a candidate more than 10 m nearer...
  CHECK(shares({80.f, 30.f}, {K::Shared, K::Candidate}, 1) == std::vector<B>{B::Cut, B::Admit});
  // ...and stays for one a step nearer (no swap back and forth).
  CHECK(shares({80.f, 75.f}, {K::Shared, K::Candidate}, 1) == std::vector<B>{B::Stays, B::Waits});
  // The kept ones come first, even far, and even past the budget.
  CHECK(shares({95.f, 5.f, 30.f}, {K::Kept, K::Candidate, K::Shared}, 2) ==
        std::vector<B>{B::Stays, B::Admit, B::Cut});
  CHECK(shares({95.f, 96.f, 5.f}, {K::Kept, K::Kept, K::Shared}, 1) ==
        std::vector<B>{B::Stays, B::Stays, B::Cut});
  // A quest NPC or one in a fight comes in whatever the budget.
  CHECK(shares({90.f, 5.f}, {K::Urgent, K::Shared}, 1) == std::vector<B>{B::Admit, B::Cut});
  // Those not counted are never cut, and take no room.
  CHECK(shares({1.f, 2.f}, {K::Other, K::Candidate}, 1) == std::vector<B>{B::Stays, B::Admit});
  // The Kabuki market: 130 within the share, the 5 farthest wait.
  std::vector<float> d;
  std::vector<K> k;
  for (int i = 0; i < 130; ++i) {
    d.push_back(static_cast<float>(130 - i));
    k.push_back(i % 2 ? K::Shared : K::Candidate);
  }
  const auto out = npcs::Shares(d, k, npcs::kMaxShared);
  int waits = 0, cut = 0;
  for (const auto b : out) {
    waits += b == B::Waits ? 1 : 0;
    cut += b == B::Cut ? 1 : 0;
  }
  CHECK(waits == 5);
  CHECK(cut == 0);
  // The nearest (the last ones) all in.
  for (std::size_t i = 10; i < out.size(); ++i)
    CHECK((out[i] == B::Admit || out[i] == B::Stays));
}

TEST_CASE("npcs: no slot free: the farthest idle proxy gives its slot up, else the new one waits") {
  // idle(seated, kept by our controller, speed)
  CHECK(npcs::SlotIdle(false, false, 3.0f)); // a workspot places it
  CHECK(npcs::SlotIdle(false, true, 0.1f));  // standing
  CHECK_FALSE(npcs::SlotIdle(false, true, 1.2f));
  CHECK_FALSE(npcs::SlotIdle(true, false, 0.0f));
  // Who holds one: a ready proxy, alive and up.
  CHECK(npcs::HoldsSlot(true, false, false));
  CHECK_FALSE(npcs::HoldsSlot(false, false, false));
  CHECK_FALSE(npcs::HoldsSlot(true, true, false));
  CHECK_FALSE(npcs::HoldsSlot(true, false, true));
  // One waiting asks again a second on.
  CHECK(npcs::SlotDue(false, 10.0f, 10.0f));
  CHECK_FALSE(npcs::SlotDue(true, 10.0f, 10.5f));
  CHECK(npcs::SlotDue(true, 10.0f, 11.0f));
  CHECK(npcs::SlotDue(true, 10.0f, 2.0f)); // a new game's clock
  const std::vector<float> d{20.f, 80.f, 60.f, 90.f};
  // The farthest idle one (90 m is walking).
  CHECK(npcs::SlotFrom(d, {true, true, true, false}, 30.f) == 1);
  // Every idle one nearer than the new one: it waits.
  CHECK(npcs::SlotFrom(d, {true, true, true, false}, 85.f) == npcs::kSlotWait);
  // None idle: a true "no room".
  CHECK(npcs::SlotFrom(d, {false, false, false, false}, 5.f) == npcs::kSlotNone);
  CHECK(npcs::SlotFrom({}, {}, 5.f) == npcs::kSlotNone);
}

TEST_CASE(
    "npcs: what is said again: health by hundredths or its protection, poise by 0.05 or broken") {
  CHECK(npcs::HealthSay(0.5f, -1.0f, 0, 0));
  CHECK_FALSE(npcs::HealthSay(0.5f, 0.505f, 0, 0));
  CHECK(npcs::HealthSay(0.5f, 0.52f, 0, 0));
  CHECK(npcs::HealthSay(0.5f, 0.5f, 1, 0));
  CHECK(npcs::PoiseSay(0.5f, -1.0f));
  CHECK_FALSE(npcs::PoiseSay(0.5f, 0.53f));
  CHECK(npcs::PoiseSay(0.5f, 0.56f));
  // Broken: said even by a small step.
  CHECK(npcs::PoiseSay(0.0f, 0.02f));
  CHECK_FALSE(npcs::PoiseSay(0.0f, 0.0f));
  CHECK(npcs::WakeDue(10.0f, 11.5f));
  CHECK_FALSE(npcs::WakeDue(10.0f, 11.4f));
  CHECK_FALSE(npcs::WakeDue(0.0f, 100.0f));
}

TEST_CASE("npcs: the round over frames: 2.5 ms a frame, every NPC by 0.045 s") {
  CHECK(npcs::RoundTakes(0, 125, 0.0f, 0.0f));
  CHECK(npcs::RoundTakes(20, 125, 0.0f, 2400.0f));
  CHECK_FALSE(npcs::RoundTakes(20, 125, 0.0f, 2600.0f));
  // At 30 fps the second frame (0.033 s) owes 93 of 125 whatever it spent,
  // the third all: the next round begins on the fourth, at 0.1 s.
  CHECK(npcs::RoundTakes(92, 125, 0.0333f, 9000.0f));
  CHECK_FALSE(npcs::RoundTakes(93, 125, 0.0333f, 9000.0f));
  CHECK(npcs::RoundTakes(124, 125, 0.045f, 9000.0f));
  CHECK_FALSE(npcs::RoundTakes(125, 125, 0.5f, 0.0f));
  // At 20 fps and below, every NPC is due on the round's second frame.
  for (std::int32_t done = 0; done < 125; ++done)
    CHECK(npcs::RoundTakes(done, 125, 0.05f, 1e6f));
  // The general rule: held, only what the pace owes.
  CHECK_FALSE(npcs::PaceTakes(0, 10, 0.0f, 1.0f, 0.0f, 100.0f, true));
  CHECK(npcs::PaceTakes(0, 10, 0.5f, 1.0f, 0.0f, 100.0f, true));
  CHECK(npcs::PaceTakes(0, 10, 0.0f, 0.0f, 0.0f, 100.0f, true)); // no period: all due
}

TEST_CASE("npcs: the share's slower part in slices: a budget a frame, a whole pass in 0.25 s") {
  // Within the budget, ahead of the pace: one more; past the budget: none.
  CHECK(npcs::SliceTakes(0, 125, 0.0f, 0.0f, false));
  CHECK(npcs::SliceTakes(10, 125, 0.0f, 2400.0f, false));
  CHECK_FALSE(npcs::SliceTakes(10, 125, 0.0f, 2600.0f, false));
  // The round's own frame takes none while the pass keeps its pace.
  CHECK_FALSE(npcs::SliceTakes(10, 125, 0.0f, 0.0f, true));
  // Behind the pace (30 fps: 7 frames a pass), the budget stretches: at
  // 0.125 s, 63 of 125 are due whatever the frame took.
  CHECK(npcs::SliceTakes(62, 125, 0.125f, 9000.0f, true));
  CHECK_FALSE(npcs::SliceTakes(63, 125, 0.125f, 9000.0f, false));
  // Past the pass, everyone left is due; none left, none.
  CHECK(npcs::SliceTakes(124, 125, 0.4f, 9000.0f, true));
  CHECK_FALSE(npcs::SliceTakes(125, 125, 0.4f, 0.0f, false));
  CHECK_FALSE(npcs::SliceTakes(0, 0, 0.0f, 0.0f, false));
  // A frame with no clock (NaN) keeps to the pace alone.
  CHECK_FALSE(npcs::SliceTakes(0, 125, 0.0f, std::numeric_limits<float>::quiet_NaN(), false));
  // A new pass once the last is done and its 0.25 s over; none yet: at once.
  CHECK(npcs::SliceNewPass(125, 125, 0.25f));
  CHECK_FALSE(npcs::SliceNewPass(125, 125, 0.2f));
  CHECK_FALSE(npcs::SliceNewPass(100, 125, 0.4f));
  CHECK(npcs::SliceNewPass(0, 0, 0.0f));
  CHECK(npcs::SliceNewPass(10, 125, -3.0f));
  // Never waits: hit since its slice (a guest's, ours; in its slice's frame
  // too), detection changed, new while few new went first this round.
  CHECK(npcs::SliceUrgent(5.0f, 5.1f, 0.0f, false, 0));
  CHECK(npcs::SliceUrgent(5.0f, 0.0f, 5.1f, false, 0));
  CHECK(npcs::SliceUrgent(5.0f, 5.0f, 0.0f, false, 0));
  CHECK(npcs::SliceUrgent(5.0f, 0.0f, 0.0f, true, 0));
  CHECK_FALSE(npcs::SliceUrgent(5.0f, 4.9f, 4.9f, false, 0));
  CHECK(npcs::SliceUrgent(0.0f, 0.0f, 0.0f, false, 0));
  CHECK(npcs::SliceUrgent(0.0f, 0.0f, 0.0f, false, npcs::kSliceFreshPerRound - 1));
  // The thirteenth new one of a round (a partner joined: 125 new) waits.
  CHECK_FALSE(npcs::SliceUrgent(0.0f, 0.0f, 0.0f, false, npcs::kSliceFreshPerRound));
  // ... unless hit first.
  CHECK(npcs::SliceUrgent(0.0f, 3.0f, 0.0f, false, npcs::kSliceFreshPerRound));
}

TEST_CASE(
    "npcs: one not listed is kept while seen or pending, a corpse near stays, else it is gone") {
  CHECK(npcs::Kept(true, 0.0f, 5.0f));
  CHECK(npcs::Kept(false, 6.0f, 5.0f));
  CHECK_FALSE(npcs::Kept(false, 5.0f, 5.0f));
  CHECK(npcs::CorpseNear(true, 119.9f));
  CHECK_FALSE(npcs::CorpseNear(true, 120.0f));
  CHECK_FALSE(npcs::CorpseNear(false, 1.0f));
}

TEST_CASE("npcs: whose kill it is, our V's own last hit counting as a guest's") {
  // The game names our V: ours, unless a guest hit it after our V did.
  CHECK(npcs::KillerOf(1, true, 1, 0, 0.f, 2.f) == 1);
  CHECK(npcs::KillerOf(1, true, 1, 7, 1.f, 2.f) == 7);
  CHECK(npcs::KillerOf(1, true, 1, 7, 3.f, 2.f) == 1);
  CHECK(npcs::KillerOf(1, true, 1, 7, 1.f, -1.f) == 7);
  CHECK(npcs::KillerOf(1, true, 1, 7, npcs::kKillCredit, -1.f) == 1);
  // Another V's puppet named: that V.
  CHECK(npcs::KillerOf(7, false, 1, 0, 0.f, 0.5f) == 7);
  // None named (a car, a fall): the latest hit of the last 8 s. Our V's
  // shots from the car, then the ragdoll's death (pair-car-gunfight).
  CHECK(npcs::KillerOf(0, false, 1, 0, 0.f, 0.5f) == 1);
  CHECK(npcs::KillerOf(0, false, 1, 7, 0.2f, 0.5f) == 7);
  CHECK(npcs::KillerOf(0, false, 1, 7, 2.f, 0.5f) == 1);
  CHECK(npcs::KillerOf(0, false, 1, 7, 2.f, -1.f) == 7);
  CHECK(npcs::KillerOf(0, false, 1, 0, 0.f, npcs::kKillCredit) == 0);
  CHECK(npcs::KillerOf(0, false, 1, 7, 9.f, -1.f) == 0);
}

TEST_CASE("npcs: a hand-over out is refused for what must stay, and says whom it fights") {
  CHECK_FALSE(npcs::GiveRefused(false, false, false, false, false, false, false, false));
  for (int i = 0; i < 8; ++i) {
    bool f[8] = {};
    f[i] = true;
    CHECK(npcs::GiveRefused(f[0], f[1], f[2], f[3], f[4], f[5], f[6], f[7]));
  }
  CHECK(npcs::HandFlags(false, false) == 0);
  CHECK(npcs::HandFlags(true, false) == 1);
  CHECK(npcs::HandFlags(false, true) == 2);
  CHECK(npcs::HandFlags(true, true) == 3);
  // The new owner first, else the first it fights.
  CHECK(npcs::FightTarget({false, false, false}, 2) == 0);
  CHECK(npcs::FightTarget({true, false, true}, 2) == 1);
  CHECK(npcs::FightTarget({true, true, true}, 2) == 2);
  CHECK(npcs::FightTarget({true, false, true}, 3) == 3);
  CHECK(npcs::FightTarget({false, false, true}, 5) == 3);
  CHECK(npcs::HostileMask({}) == 0);
  CHECK(npcs::HostileMask({true, false, true}) == 5);
  CHECK(npcs::HostileMask(std::vector<bool>(8, true)) == 255);
  // Attitudes (npcs.md, "Attitudes"): two bits per V, 3 unknown.
  CHECK(npcs::AttitudeMask({}) == 0xFFFF);
  CHECK(npcs::AttitudeMask({1, 2}) == 0xFFF9);
  CHECK(npcs::AttitudeMask({0, -1, 2}) == 0xFFEC);
  CHECK(npcs::AttitudeMask(std::vector<std::int32_t>(8, 2)) == 0xAAAA);
  CHECK(npcs::AttitudeMask(std::vector<std::int32_t>(9, 0)) == 0); // eight at most
  CHECK(npcs::AttitudeMask({7, 1}) == 0xFFF7);                     // no such attitude: unknown
  CHECK(npcs::AttitudeOf(0xFFF9, 1) == 1);
  CHECK(npcs::AttitudeOf(0xFFF9, 2) == 2);
  CHECK(npcs::AttitudeOf(0xFFF9, 3) == -1);
  CHECK(npcs::AttitudeOf(0xFFF9, 0) == -1);
  CHECK(npcs::AttitudeOf(0xAAAA, 9) == -1);
  CHECK(npcs::AttitudeOf(-1, 1) == -1);
  CHECK(npcs::AttitudeOf(0, 8) == 0);
  // A proxy takes its owner's new word, once: our V (player 2) turned on.
  CHECK(npcs::MirrorAttitude(0xFFF9, -1, 2, 1) == 2);
  CHECK(npcs::MirrorAttitude(0xFFF9, 0xFFF5, 2, 1) == 2);
  // Already there, or the same word as applied (our game changed it since:
  // it stays), or no word on that V: left.
  CHECK(npcs::MirrorAttitude(0xFFF9, -1, 2, 2) == -1);
  CHECK(npcs::MirrorAttitude(0xFFF9, 0xFFF9, 2, 1) == -1);
  CHECK(npcs::MirrorAttitude(0xFFF9, -1, 3, 1) == -1);
  CHECK(npcs::MirrorAttitude(0xFFFF, 0xFFF9, 2, 2) == -1);
  // It calms down: back to neutral, even after our game made it hostile.
  CHECK(npcs::MirrorAttitude(0xFFF5, 0xFFF9, 2, 2) == 1);
  // Applied: the owner's word for the Vs there, the old one for the rest.
  CHECK(npcs::MirrorApplied(0xFFF9, -1, 0b11) == 0xFFF9);
  CHECK(npcs::MirrorApplied(0xFFF9, -1, 0b01) == 0xFFFD);
  CHECK(npcs::MirrorApplied(0xFFE9, 0xFFFD, 0b10) == 0xFFF9);
  CHECK(npcs::MirrorApplied(-1, 0xFFF9, 0b11) == 0xFFFF);
  // A puppet that came later: its owner's word is new to it.
  CHECK(npcs::MirrorAttitude(0xFFF9, npcs::MirrorApplied(0xFFF9, -1, 0b01), 2, 1) == 2);
  // Effects with time left, eight at most.
  CHECK(npcs::CarriesEffect(0.2f, 0));
  CHECK_FALSE(npcs::CarriesEffect(0.1f, 0));
  CHECK_FALSE(npcs::CarriesEffect(5.0f, 8));
  CHECK(npcs::CarriesEffect(5.0f, 7));
}

TEST_CASE("npcs: a story NPC is one a quest marked, of a quest affiliation or of spawn priority "
          "Quest") {
  // A ganger of the street: no mark, no affiliation, priority Regular.
  CHECK_FALSE(npcs::StoryNpc(false, -1, 2));
  CHECK_FALSE(npcs::StoryNpc(false, 0, 2));
  // The crowd, and a record that says nothing.
  CHECK_FALSE(npcs::StoryNpc(false, -1, 0));
  CHECK_FALSE(npcs::StoryNpc(false, -1, -1));
  // The enum's Count and Invalid are no affiliation, nor are the priority's.
  CHECK_FALSE(npcs::StoryNpc(false, 6, 2));
  CHECK_FALSE(npcs::StoryNpc(false, 7, 3));
  CHECK_FALSE(npcs::StoryNpc(false, 7, 4));
  // Jackie, Judy, Panam: priority Quest, no affiliation, unmarked.
  CHECK(npcs::StoryNpc(false, -1, 1));
  // El Padre: affiliation SideQuest; every affiliation, whatever the priority.
  for (std::int32_t affiliation = 1; affiliation <= 5; ++affiliation)
    CHECK(npcs::StoryNpc(false, affiliation, 2));
  // A quest's mark alone.
  CHECK(npcs::StoryNpc(true, -1, 2));
}

TEST_CASE(
    "npcs: a hand-over in: refused for a corpse or another world; a street rider keeps its seat") {
  CHECK_FALSE(npcs::AdoptRefused(false, false, false));
  CHECK(npcs::AdoptRefused(true, false, false));
  CHECK(npcs::AdoptRefused(false, true, false));
  CHECK(npcs::AdoptRefused(false, false, true));
  // Another game's crowd NPC, free: it joins our crowd; anything else stays.
  CHECK(npcs::JoinsCrowd(false, false, false, false, false));
  CHECK_FALSE(npcs::JoinsCrowd(true, false, false, false, false));
  CHECK_FALSE(npcs::JoinsCrowd(false, true, false, false, false));
  CHECK_FALSE(npcs::JoinsCrowd(false, false, true, false, false));
  CHECK_FALSE(npcs::JoinsCrowd(false, false, false, true, false));
  CHECK_FALSE(npcs::JoinsCrowd(false, false, false, false, true));
  CHECK(npcs::KeepsSeat(true, true, true));
  CHECK_FALSE(npcs::KeepsSeat(false, true, true));
  CHECK_FALSE(npcs::KeepsSeat(true, false, true)); // the giver's own vehicle
  CHECK_FALSE(npcs::KeepsSeat(true, true, false)); // a street car not ours
  CHECK(npcs::RestoreEffect(true, false));
  CHECK_FALSE(npcs::RestoreEffect(true, true));
  CHECK_FALSE(npcs::RestoreEffect(false, false)); // a mod's, our game lacks it
  // A burn's ticks are its putter's game's: from the giver's puppet they hurt
  // nothing here; a stun is ours to run.
  CHECK(npcs::RestoreFromWhom(true, true) == npcs::RestoreFrom::Giver);
  CHECK(npcs::RestoreFromWhom(true, false) == npcs::RestoreFrom::NotPut);
  CHECK(npcs::RestoreFromWhom(false, true) == npcs::RestoreFrom::Nobody);
  CHECK(npcs::RestoreFromWhom(false, false) == npcs::RestoreFrom::Nobody);
  CHECK(npcs::RestoreTime(true, 0.5f));
  CHECK_FALSE(npcs::RestoreTime(true, 0.0f));
  CHECK_FALSE(npcs::RestoreTime(false, 3.0f));
  CHECK(npcs::HostileTo(5, 1));
  CHECK_FALSE(npcs::HostileTo(5, 2));
  CHECK(npcs::HostileTo(5, 3));
  CHECK(npcs::HostileTo(128, 8));
  CHECK_FALSE(npcs::HostileTo(255, 0));
}

TEST_CASE(
    "npcs: another player's effect is dropped on the dead (not the Relic's), a marker, a mod's") {
  CHECK_FALSE(npcs::EffectDropped(false, false, false, true));
  CHECK(npcs::EffectDropped(true, false, false, true));
  CHECK_FALSE(npcs::EffectDropped(true, true, false, true));
  CHECK(npcs::EffectDropped(false, false, true, true));
  CHECK(npcs::EffectDropped(false, false, false, false));
  // A harmful effect is its player's hit for the kill; a covert quickhack's
  // mark or lure, or a buff, is none.
  CHECK(npcs::EffectIsHit(true, false));
  CHECK_FALSE(npcs::EffectIsHit(true, true));
  CHECK_FALSE(npcs::EffectIsHit(false, false));
  CHECK_FALSE(npcs::EffectIsHit(false, true));
  CHECK(npcs::EffectWaits(0.0f, 9.9f));
  CHECK_FALSE(npcs::EffectWaits(0.0f, 10.0f));
}

TEST_CASE("npcs: a spawn is shown unless its proxy exists, we run it, or it is beyond 250 m") {
  CHECK(npcs::SpawnFor(false, false, true, 10.0f) == Spawn::Show);
  CHECK(npcs::SpawnFor(true, true, true, 10.0f) == Spawn::Exists);
  CHECK(npcs::SpawnFor(false, true, true, 900.0f) == Spawn::Ours);
  CHECK(npcs::SpawnFor(false, false, true, 250.1f) == Spawn::Far);
  CHECK(npcs::SpawnFor(false, false, true, 250.0f) == Spawn::Show);
  // Our V not there: shown.
  CHECK(npcs::SpawnFor(false, false, false, 900.0f) == Spawn::Show);
  CHECK(npcs::OwnerOr(3, regions::MakeNpcId(2, 7)) == 3);
  CHECK(npcs::OwnerOr(0, regions::MakeNpcId(2, 7)) == 2);
  CHECK(npcs::OwnerOr(0, 5) == 1);
  CHECK(npcs::WatchTwin(true, 63));
  CHECK_FALSE(npcs::WatchTwin(true, 64));
  CHECK_FALSE(npcs::WatchTwin(false, 0));
  CHECK(npcs::TwinDue(1.0f, 1.31f));
  CHECK_FALSE(npcs::TwinDue(1.0f, 1.2f));
  CHECK(npcs::TwinCandidate(false, false, false));
  CHECK_FALSE(npcs::TwinCandidate(true, false, false));
  CHECK_FALSE(npcs::TwinCandidate(false, true, false));
  CHECK_FALSE(npcs::TwinCandidate(false, false, true));
  // Two of a group taken over are two people; a third stand-in for the two
  // is one of them again. None of ours here: nothing to count them by.
  CHECK_FALSE(npcs::OneTooMany(2, 2));
  CHECK(npcs::OneTooMany(3, 2));
  CHECK_FALSE(npcs::OneTooMany(1, 0));
  // Asked for once ours may go; ours goes once its body has loaded.
  CHECK(npcs::StandInWaits(0.f));
  CHECK(npcs::StandInWaits(0.9f));
  CHECK_FALSE(npcs::StandInWaits(1.f));
  CHECK_FALSE(npcs::StandInWaits(-1.f)); // none of ours there: at once
  CHECK_FALSE(npcs::StandInHere(-1.f));
  CHECK_FALSE(npcs::StandInHere(0.5f));
  CHECK(npcs::StandInHere(0.6f));
  // A side character in its dialogue, held back: lendable; crowd and a
  // stall's vendor are not.
  CHECK(npcs::Lendable(true, false, false));
  CHECK_FALSE(npcs::Lendable(false, false, false));
  CHECK_FALSE(npcs::Lendable(true, true, false));
  CHECK_FALSE(npcs::Lendable(true, false, true));
  // Lent to our V within 6 m while a scene holds it; given back beyond 10 m
  // or gone, never mid-conversation.
  CHECK(npcs::Lend(false, true, 5.f, false, false) == 1);
  CHECK(npcs::Lend(false, true, 5.f, true, false) == 1);
  CHECK(npcs::Lend(false, false, 5.f, false, false) == 0);
  CHECK(npcs::Lend(false, true, 7.f, false, false) == 0);
  CHECK(npcs::Lend(false, true, -1.f, false, false) == 0);
  CHECK(npcs::Lend(true, true, 8.f, false, false) == 0);
  CHECK(npcs::Lend(true, false, 8.f, false, false) == 0);
  CHECK(npcs::Lend(true, true, 11.f, false, false) == 2);
  CHECK(npcs::Lend(true, true, 11.f, true, false) == 0);
  CHECK(npcs::Lend(true, true, -1.f, true, false) == 2);
  // Its owner's V talks with it (we listen in): never lent, given back if
  // lent, but not from under our V's own talk with it.
  CHECK(npcs::Lend(false, true, 5.f, false, true) == 0);
  CHECK(npcs::Lend(true, true, 5.f, false, true) == 2);
  CHECK(npcs::Lend(true, true, 5.f, true, true) == 0);
  CHECK(npcs::Lend(true, true, -1.f, true, true) == 2);
  CHECK(npcs::ControllerDue(1.0f, 3.0f));
  CHECK_FALSE(npcs::ControllerDue(1.0f, 2.9f));
  CHECK_FALSE(npcs::ControllerDue(0.0f, 9.0f));
}

TEST_CASE("npcs: a body's outcome moves on as its owner says, never back, never twice") {
  using proto::kGoneAway, proto::kGoneDead, proto::kGoneDisposed, proto::kGoneKnockedOut;
  // Knocked out: it may die, be disposed of, or go.
  CHECK(npcs::BodyTakes(kGoneKnockedOut, kGoneDead));
  CHECK(npcs::BodyTakes(kGoneKnockedOut, kGoneDisposed));
  CHECK(npcs::BodyTakes(kGoneKnockedOut, kGoneAway));
  CHECK_FALSE(npcs::BodyTakes(kGoneKnockedOut, kGoneKnockedOut));
  // Dead: disposed of, or gone; never knocked out again, never dead twice.
  CHECK(npcs::BodyTakes(kGoneDead, kGoneDisposed));
  CHECK(npcs::BodyTakes(kGoneDead, kGoneAway));
  CHECK_FALSE(npcs::BodyTakes(kGoneDead, kGoneKnockedOut));
  CHECK_FALSE(npcs::BodyTakes(kGoneDead, kGoneDead));
}

TEST_CASE("npcs: a proxy shows its owner's outcome; one put down further here gets a new body") {
  using npcs::Outcome, npcs::Shown;
  CHECK(npcs::ShowOutcome(Outcome::Up, Outcome::Up) == Shown::Keep);
  CHECK(npcs::ShowOutcome(Outcome::Dead, Outcome::Dead) == Shown::Keep);
  CHECK(npcs::ShowOutcome(Outcome::Up, Outcome::Down) == Shown::Down);
  CHECK(npcs::ShowOutcome(Outcome::Up, Outcome::Dead) == Shown::Kill);
  CHECK(npcs::ShowOutcome(Outcome::Down, Outcome::Dead) == Shown::Kill);
  // A body dead here that its owner says lies knocked out, or stands; a
  // body down here that its owner says stands.
  CHECK(npcs::ShowOutcome(Outcome::Dead, Outcome::Down) == Shown::Rebody);
  CHECK(npcs::ShowOutcome(Outcome::Dead, Outcome::Up) == Shown::Rebody);
  CHECK(npcs::ShowOutcome(Outcome::Down, Outcome::Up) == Shown::Rebody);
  // Down here alone (dead, or down): a new body standing after kDownAlone,
  // not while a takedown of ours holds it.
  const float at = 10.0f, due = at + npcs::kDownAlone;
  CHECK(npcs::DownHere(true, false, false, false, 1, false, 0.0f, at).since == at);
  CHECK_FALSE(npcs::DownHere(true, false, false, false, 1, false, at, due - 0.1f).due);
  CHECK(npcs::DownHere(true, false, false, false, 2, false, at, due).due);
  CHECK(npcs::DownHere(true, false, false, false, 1, false, at, due).since == at);
  CHECK_FALSE(npcs::DownHere(true, false, false, false, 1, true, at, due + 20.0f).due);
  // Standing here again, or its owner's word is that it is down (dead,
  // knocked out, limp), or not ready: no watch.
  CHECK(npcs::DownHere(true, false, false, false, 0, false, at, due).since == 0.0f);
  CHECK_FALSE(npcs::DownHere(true, true, false, false, 2, false, at, due).due);
  CHECK_FALSE(npcs::DownHere(true, false, true, false, 1, false, at, due).due);
  CHECK_FALSE(npcs::DownHere(true, false, false, true, 1, false, at, due).due);
  CHECK_FALSE(npcs::DownHere(false, false, false, false, 2, false, at, due).due);
}

TEST_CASE("npcs: a proxy's seat waits for our V on foot, the guard, its body, one at a time") {
  CHECK(npcs::ReattachDue(1.0f, 1.0f));
  CHECK_FALSE(npcs::ReattachDue(1.0f, 0.9f));
  CHECK_FALSE(npcs::ReattachDue(0.0f, 5.0f));
  CHECK(npcs::SeatIdle(false, 0.0f, 5.0f));
  CHECK(npcs::SeatIdle(true, 6.0f, 5.0f));
  CHECK_FALSE(npcs::SeatIdle(true, 5.0f, 5.0f));
  CHECK(npcs::Riding(true, 0.0f, 5.0f));
  CHECK(npcs::Riding(false, 1.0f, 5.9f));
  CHECK_FALSE(npcs::Riding(false, 1.0f, 6.0f));
  CHECK_FALSE(npcs::Riding(false, 0.0f, 1.0f));
  CHECK(npcs::GuardDue(0.0f, 5.0f));
  CHECK_FALSE(npcs::GuardDue(1.0f, 5.9f));
  CHECK(npcs::GuardDue(10.0f, 5.0f)); // the clock went back
  CHECK(npcs::GuardOff("slide guard", false, 2, 2));
  CHECK(npcs::GuardOff("slide guard", false, 0, 2));
  CHECK_FALSE(npcs::GuardOff("slide guard", false, 3, 2));
  CHECK_FALSE(npcs::GuardOff("slide guard", true, 2, 2));
  CHECK_FALSE(npcs::GuardOff("proxy respawned", false, 2, 2));
  CHECK(npcs::SeatWaits(true, false, false, false, false));
  CHECK(npcs::SeatWaits(false, true, true, false, false));
  CHECK_FALSE(npcs::SeatWaits(false, true, false, false, false));
  CHECK(npcs::SeatWaits(false, false, false, true, true));
  CHECK_FALSE(npcs::SeatWaits(false, false, false, true, false));
  // Its seat followed from its body's coming, before our controller; never
  // dead, nor laid down before it is ready.
  CHECK(npcs::FollowsSeat(true, false, false, true));
  CHECK(npcs::FollowsSeat(true, false, true, true));
  CHECK(npcs::FollowsSeat(false, false, false, true));
  CHECK_FALSE(npcs::FollowsSeat(false, false, false, false));
  CHECK_FALSE(npcs::FollowsSeat(false, false, true, true));
  CHECK_FALSE(npcs::FollowsSeat(true, true, false, true));
  CHECK_FALSE(npcs::FollowsSeat(false, true, false, true));
  // kBodySettle from its body's coming: a body here 1 s sits at once, before
  // kRigLoad (2 s) puts our controller on.
  CHECK(npcs::kBodySettle < npcs::kRigLoad);
  CHECK(npcs::BodySettle(4.0f, 4.5f) == 4.75f);
  CHECK(npcs::BodySettle(4.0f, 5.0f) == -1.0f);
  // A fresh street car: half a second; the game-wide gate: its time.
  CHECK(npcs::SeatGate(true, 1.0f, 0.0f, 5.0f) == 5.5f);
  CHECK(npcs::SeatGate(false, 1.0f, 0.0f, 5.0f) == -1.0f);
  CHECK(npcs::SeatGate(true, 2.0f, 0.0f, 5.0f) == -1.0f);
  CHECK(npcs::SeatGate(false, 0.0f, 5.2f, 5.0f) == 5.2f);
  CHECK(npcs::SeatGate(false, 0.0f, 5.0f, 5.0f) == -1.0f);
  // A gate further ahead than one seat (a clock that went back) holds nothing.
  CHECK(npcs::SeatGate(false, 0.0f, 7.0f, 5.0f) == -1.0f);
}

TEST_CASE("npcs: the seats keep up with a street our V rides through") {
  // 188 riders in 134 s (two games through Watson by day, 2026-12-26), one
  // every 0.71 s, eight at once each 20 s: the last of them waits its turn no
  // longer than a car is empty anyway (kFreshCar).
  float gate = 0.f, worst = 0.f;
  for (int i = 0; i < 188; ++i) {
    const float ready = 10.f + 0.71f * static_cast<float>(i - i % 8);
    float now = std::max(ready, gate);
    CHECK(npcs::SeatGate(false, 0.f, gate, now) < 0.f);
    gate = now + npcs::kSeatEvery;
    worst = std::max(worst, now - ready);
  }
  CHECK(worst < npcs::kFreshCar);
}

TEST_CASE("npcs: a rider is drawn once its bones say that it sits") {
  using npcs::Draws;
  using npcs::Hips;
  // As measured in game, 2026-12-26.
  for (const float hips : {0.65f, 0.67f, 0.68f, 0.42f, 0.04f, 0.08f, 0.16f})
    CHECK(npcs::ReadHips(true, hips) == Hips::Sits);
  for (const float hips : {0.86f, 0.95f, 1.01f})
    CHECK(npcs::ReadHips(true, hips) == Hips::Upright);
  for (const float hips : {-0.94f, 3.9f, -16384.f})
    CHECK(npcs::ReadHips(true, hips) == Hips::Unread);
  CHECK(npcs::ReadHips(false, 0.67f) == Hips::Unread);
  CHECK(npcs::DrawsRider(Hips::Sits, true, false, 0.2f) == Draws::Wait);
  CHECK(npcs::DrawsRider(Hips::Sits, true, false, npcs::kSitSettle) == Draws::Draw);
  // Never first and hidden after; not read is not sitting.
  CHECK(npcs::DrawsRider(Hips::Upright, true, false, 0.3f) == Draws::Wait);
  CHECK(npcs::DrawsRider(Hips::Upright, true, false, npcs::kUprightWait) == Draws::Never);
  CHECK(npcs::DrawsRider(Hips::Unread, true, false, 1.f) == Draws::Wait);
  CHECK(npcs::DrawsRider(Hips::Unread, true, false, npcs::kUprightWait) == Draws::Never);
  CHECK(npcs::DrawsRider(Hips::Sits, true, false, 60.f) == Draws::Draw); // it sat after all
  // A bike's, a player's passenger, a quest's; one that fights or acts.
  CHECK(npcs::DrawsRider(Hips::Unread, false, false, npcs::kSitSettle) == Draws::Draw);
  CHECK(npcs::DrawsRider(Hips::Upright, true, true, npcs::kSitSettle) == Draws::Draw);
  CHECK(npcs::HidesRider(Hips::Upright, Hips::Upright, true, false));
  CHECK_FALSE(npcs::HidesRider(Hips::Sits, Hips::Upright, true, false));
  CHECK_FALSE(npcs::HidesRider(Hips::Upright, Hips::Unread, true, false));
  CHECK_FALSE(npcs::HidesRider(Hips::Upright, Hips::Upright, false, false));
  CHECK_FALSE(npcs::HidesRider(Hips::Upright, Hips::Upright, true, true));
}

TEST_CASE("npcs: the checks see the world streamed again after a gap, a rebuild, a jump, a skip") {
  CHECK_FALSE(npcs::Jumped(0.0f, 10.0f, true, false, 0.0f, 0.0f, 0.0f)); // the first check
  CHECK(npcs::Jumped(6.0f, 10.0f, false, false, 0.0f, 0.0f, 0.0f));
  CHECK_FALSE(npcs::Jumped(7.0f, 10.0f, false, false, 0.0f, 0.0f, 0.0f));
  CHECK(npcs::Jumped(9.0f, 10.0f, true, false, 0.0f, 0.0f, 0.0f));
  CHECK(npcs::Jumped(9.0f, 10.0f, false, true, 150.1f, 0.0f, 0.0f));
  CHECK_FALSE(npcs::Jumped(9.0f, 10.0f, false, true, 150.0f, 0.0f, 0.0f));
  CHECK_FALSE(npcs::Jumped(9.0f, 10.0f, false, false, 900.0f, 0.0f, 0.0f));
  CHECK(npcs::Jumped(9.0f, 10.0f, false, false, 0.0f, 100.0f, 701.0f));
  CHECK_FALSE(npcs::Jumped(9.0f, 10.0f, false, false, 0.0f, 100.0f, 700.0f));
  CHECK(npcs::Streamed(10.0f, 69.9f));
  CHECK_FALSE(npcs::Streamed(10.0f, 70.0f));
  CHECK_FALSE(npcs::Streamed(0.0f, 1.0f));
}

TEST_CASE("npcs: an orphan goes after 2 s, a lost body comes back after 3, a missing one after 2") {
  auto s = npcs::Orphan(false, false, false, 0.0f, 10.0f);
  CHECK(s.since == 10.0f);
  CHECK_FALSE(s.due);
  s = npcs::Orphan(false, false, false, 10.0f, 11.9f);
  CHECK_FALSE(s.due);
  s = npcs::Orphan(false, false, false, 10.0f, 12.0f);
  CHECK(s.due);
  CHECK(s.since == 10.0f);
  // Shared again, or a corpse, a body knocked out: the timer goes.
  CHECK(npcs::Orphan(false, false, true, 10.0f, 12.0f).since == 0.0f);
  CHECK_FALSE(npcs::Orphan(true, false, false, 10.0f, 12.0f).due);
  CHECK_FALSE(npcs::Orphan(false, true, false, 10.0f, 12.0f).due);

  s = npcs::BodyGone(true, 1.0f, false, 0.0f, 10.0f);
  CHECK(s.since == 10.0f);
  CHECK_FALSE(s.due);
  CHECK(npcs::BodyGone(true, 1.0f, false, 10.0f, 13.0f).due);
  CHECK_FALSE(npcs::BodyGone(true, 1.0f, false, 10.0f, 12.9f).due);
  CHECK(npcs::BodyGone(true, 1.0f, true, 10.0f, 13.0f).since == 0.0f);   // its body is here
  CHECK(npcs::BodyGone(true, 0.0f, false, 10.0f, 13.0f).since == 0.0f);  // never seen yet
  CHECK(npcs::BodyGone(false, 1.0f, false, 10.0f, 13.0f).since == 0.0f); // removed already
}

TEST_CASE("npcs: a shared NPC with no proxy waits while far, is a fallback only when lost near") {
  using npcs::Missing;
  // Its body just lost: at once, wherever it is.
  CHECK(npcs::MissingFor(true, false, true, 900.0f, 10.0f, 10.0f) == Missing::Spawn);
  // Near and missing: after kMissing, a fallback.
  CHECK(npcs::MissingFor(false, false, true, 100.0f, 10.0f, 12.0f) == Missing::Fallback);
  CHECK(npcs::MissingFor(false, false, true, 100.0f, 10.0f, 11.9f) == Missing::Wait);
  CHECK(npcs::MissingFor(false, false, false, -1.0f, 10.0f, 12.0f) ==
        Missing::Fallback); // no V yet
  // Beyond kSpawnRange (pair-car-hack: 253-257 m off): it waits, however long.
  CHECK(npcs::MissingFor(false, false, true, 256.5f, 10.0f, 60.0f) == Missing::Far);
  CHECK(npcs::MissingFor(false, false, true, 250.1f, -1.0f, 60.0f) == Missing::Far);
  // Within again after waiting far (or its spawn put off as Far): at once, no fallback.
  CHECK(npcs::MissingFor(false, false, true, 250.0f, -1.0f, 60.0f) == Missing::Spawn);
  CHECK(npcs::MissingFor(false, false, true, 10.0f, -1.0f, 0.5f) == Missing::Spawn);
  // Our world just rebuilt (or our V jumped): after kMissing, spawned, no
  // fallback; still waits first, and far ones still wait far.
  CHECK(npcs::MissingFor(false, true, true, 9.3f, 10.0f, 12.0f) == Missing::Spawn);
  CHECK(npcs::MissingFor(false, true, true, 9.3f, 10.0f, 11.9f) == Missing::Wait);
  CHECK(npcs::MissingFor(false, true, true, 256.5f, 10.0f, 60.0f) == Missing::Far);
}

TEST_CASE("npcs: a body of the game's own kept as a proxy becomes ours, out of sight") {
  CHECK(npcs::OwnBody(true, false, true, false));
  CHECK_FALSE(npcs::OwnBody(false, false, true, false)); // ours already
  CHECK_FALSE(npcs::OwnBody(true, true, true, false));   // a placed NPC keeps its own
  CHECK_FALSE(npcs::OwnBody(true, false, false, false)); // down, dead, seated, not ready
  CHECK_FALSE(npcs::OwnBody(true, false, true, true));   // in sight: not swapped there
}

TEST_CASE("npcs: a stray proxy is put back: far at once, near after 2 s, out of sight first") {
  CHECK(npcs::Movable(true, false, false, false, false));
  CHECK_FALSE(npcs::Movable(false, false, false, false, false));
  CHECK_FALSE(npcs::Movable(true, true, false, false, false));
  CHECK_FALSE(npcs::Movable(true, false, true, false, false));
  CHECK_FALSE(npcs::Movable(true, false, false, true, false));
  CHECK_FALSE(npcs::Movable(true, false, false, false, true));
  // Within 3 m, or within 20 m of an owner in a workspot: not a stray.
  CHECK(npcs::Stray(2.0f, false, false, 5.0f, 10.0f).since == 0.0f);
  CHECK(npcs::Stray(10.0f, true, false, 5.0f, 10.0f).since == 0.0f);
  // Within 20 m of a copy in a pair with our V (a boss's finisher): not a stray.
  CHECK(npcs::Stray(13.0f, false, true, 5.0f, 10.0f).since == 0.0f);
  CHECK(npcs::Stray(25.0f, false, true, 0.0f, 10.0f).due);
  // One that strays for nobody (no workspot, no pair) strays for no answer to
  // those two: the script asks them only of the others (CheckStray).
  for (const float off : {0.5f, 2.9f, 3.1f, 13.0f, 19.0f, 21.0f, 80.0f})
    for (const bool spot : {false, true})
      for (const bool pair : {false, true})
        if (npcs::Stray(off, false, false, 5.0f, 10.0f).since == 0.0f)
          CHECK(npcs::Stray(off, spot, pair, 5.0f, 10.0f).since == 0.0f);
  // Vanilla's pair test: both in a workspot, the copy synced.
  CHECK(npcs::PairedWithOurV(true, true, true));
  CHECK_FALSE(npcs::PairedWithOurV(false, true, true));
  CHECK_FALSE(npcs::PairedWithOurV(true, false, true));
  CHECK_FALSE(npcs::PairedWithOurV(true, true, false));
  // Over 20 m: due at once.
  auto s = npcs::Stray(25.0f, true, false, 0.0f, 10.0f);
  CHECK(s.since == 10.0f);
  CHECK(s.due);
  // Over 3 m: timed, due 2 s later.
  s = npcs::Stray(5.0f, false, false, 0.0f, 10.0f);
  CHECK(s.since == 10.0f);
  CHECK_FALSE(s.due);
  s = npcs::Stray(5.0f, false, false, 10.0f, 12.0f);
  CHECK(s.since == 10.0f);
  CHECK(s.due);
  // Put back out of sight; in sight, after 10 s (20 s when far).
  CHECK(npcs::PutBack(false, 5.0f, 10.0f, 12.0f));
  CHECK_FALSE(npcs::PutBack(true, 5.0f, 10.0f, 20.0f));
  CHECK(npcs::PutBack(true, 5.0f, 10.0f, 20.1f));
  CHECK_FALSE(npcs::PutBack(true, 25.0f, 10.0f, 30.0f));
  CHECK(npcs::PutBack(true, 25.0f, 10.0f, 30.1f));
}

TEST_CASE("npcs: a proxy the engine's idle controller has again gets ours back") {
  // The idle controller ran for it, ours to move, nothing else places it.
  CHECK(npcs::ControllerBack(true, true, false, false, 0.0f, 10.0f));
  // The idle controller did not run: ours (or a game's action) has it.
  CHECK_FALSE(npcs::ControllerBack(false, true, false, false, 0.0f, 10.0f));
  // Not ours to move (not ready, dead, down, seated), mounted, in a workspot.
  CHECK_FALSE(npcs::ControllerBack(true, false, false, false, 0.0f, 10.0f));
  CHECK_FALSE(npcs::ControllerBack(true, true, true, false, 0.0f, 10.0f));
  CHECK_FALSE(npcs::ControllerBack(true, true, false, true, 0.0f, 10.0f));
  // At most every half second; a clock that went back does not hold it.
  CHECK_FALSE(npcs::ControllerBack(true, true, false, false, 10.0f, 10.4f));
  CHECK(npcs::ControllerBack(true, true, false, false, 10.0f, 10.5f));
  CHECK(npcs::ControllerBack(true, true, false, false, 10.0f, 9.0f));
}

TEST_CASE("npcs: our controller keeps a standing proxy's body against its own behaviour") {
  CHECK(npcs::KeepsController(true, false, false));
  // Not ours to move (not ready, dead, down, seated), mounted, in a workspot:
  // what places it then may take the slot.
  CHECK_FALSE(npcs::KeepsController(false, false, false));
  CHECK_FALSE(npcs::KeepsController(true, true, false));
  CHECK_FALSE(npcs::KeepsController(true, false, true));
}

TEST_CASE("npcs: a proxy out of its seat for 1 s is seated again, 5 times in a row at most") {
  // In its seat, dead or knocked out: no timer.
  CHECK(npcs::SeatLost(true, true, 0, 10.0f, 12.0f).since == 0.0f);
  CHECK_FALSE(npcs::SeatLost(false, false, 0, 10.0f, 12.0f).due);
  // Out of it: from now, due 1 s on.
  auto s = npcs::SeatLost(true, false, 0, 0.0f, 10.0f);
  CHECK(s.since == 10.0f);
  CHECK_FALSE(s.due);
  CHECK_FALSE(npcs::SeatLost(true, false, 0, 10.0f, 10.9f).due);
  s = npcs::SeatLost(true, false, 4, 10.0f, 11.0f);
  CHECK(s.due);
  CHECK(s.since == 10.0f);
  // After five tries in a row it is left there.
  CHECK_FALSE(npcs::SeatLost(true, false, 5, 10.0f, 20.0f).due);
}

TEST_CASE("npcs: an owner's cut on a copy waits for its ragdoll") {
  // A ragdoll: cut now, alive or dead.
  CHECK(npcs::WoundDue(false, true, 0.0f));
  CHECK(npcs::WoundDue(true, true, 0.0f));
  // Alive: its death first, kWoundWaitsDeath at most.
  CHECK_FALSE(npcs::WoundDue(false, false, npcs::kWoundWaitsDeath - 0.01f));
  CHECK(npcs::WoundDue(false, false, npcs::kWoundWaitsDeath));
  // Dead or down: its ragdoll, kWoundWaitsRagdoll at most.
  CHECK_FALSE(npcs::WoundDue(true, false, npcs::kWoundWaitsDeath));
  CHECK_FALSE(npcs::WoundDue(true, false, npcs::kWoundWaitsRagdoll - 0.01f));
  CHECK(npcs::WoundDue(true, false, npcs::kWoundWaitsRagdoll));
  // A clock gone back.
  CHECK(npcs::WoundDue(true, false, -1.0f));
  // pair-arms 2026-12-21: 20 told, the copy's ragdoll 21 after its cut: cut
  // again, once.
  CHECK(npcs::RecutDue(20, 21, true, false));
  CHECK_FALSE(npcs::RecutDue(20, 21, true, true));
  CHECK_FALSE(npcs::RecutDue(20, 21, false, false));
  CHECK_FALSE(npcs::RecutDue(20, 20, true, false));
  CHECK_FALSE(npcs::RecutDue(22, 20, true, false));
  CHECK_FALSE(npcs::RecutDue(-1, 21, true, false));
  CHECK_FALSE(npcs::RecutDue(20, -1, true, false));
}

TEST_CASE("each NPC's turn comes once in its period, whoever comes and goes") {
  // 400 share rounds; NPCs arrive and leave on rounds of their own. One
  // present for a whole window of `period` rounds has exactly one turn in
  // it, wherever the window starts: the turn is the round's count, not its
  // time, so a round that comes late (a slow frame, 0.1 to 0.13 s at 30 fps)
  // moves everyone's turn with it and skips no one.
  std::uint32_t state = 12345;
  const auto next = [&state] {
    state = state * 1664525u + 1013904223u;
    return state >> 8;
  };
  struct Stay {
    std::uint32_t npc, from, until; // present on rounds [from, until)
  };
  std::vector<Stay> stays;
  for (std::uint32_t i = 0; i < 300; ++i) {
    const auto from = next() % 400, length = 1 + next() % 120;
    stays.push_back({16777216u + 1u + i, from, std::min<std::uint32_t>(400, from + length)});
  }
  for (const auto period : {npcs::kSampleRounds, npcs::kScaleRounds, npcs::kFullReadRounds}) {
    CAPTURE(period);
    for (const auto &stay : stays) {
      for (auto start = stay.from; start + period <= stay.until; ++start) {
        int turns = 0;
        for (auto round = start; round < start + period; ++round)
          turns += npcs::TurnDue(stay.npc, round, period) ? 1 : 0;
        REQUIRE(turns == 1);
      }
    }
  }
}

TEST_CASE("turns spread evenly: consecutive ids and ids of one stride do not bunch") {
  // The busiest round of a period against the mean. A turn of id % period
  // would put every multiple of 5 on one round of 5 (the spike back); a mix
  // of the id spreads any family of ids as random ones: within 4.5 standard
  // deviations of the mean (a stride of 18 into 18 rounds, 125 ids: 18
  // against 6.9), and for consecutive ids, multiples of 5 and random ones
  // (what NewNpcId's counters give) at most 1.5 times the mean, plus 3.
  const auto busiest = [](const std::vector<std::uint32_t> &ids, std::uint32_t period) {
    std::vector<int> load(period, 0);
    for (const auto id : ids)
      ++load[npcs::TurnPhase(id, period)];
    return *std::ranges::max_element(load);
  };
  std::uint32_t state = 777;
  const auto random = [&state] {
    state = state * 1664525u + 1013904223u;
    return state;
  };
  for (const std::uint32_t count : {16u, 40u, 125u, 250u}) {
    for (const std::uint32_t stride : {1u, 2u, 3u, 5u, 18u, 89u, 90u, 144u, 0u}) {
      std::vector<std::uint32_t> ids;
      for (std::uint32_t i = 1; i <= count; ++i)
        ids.push_back(stride == 0 ? random() : 16777216u + stride * i);
      for (const auto period : {npcs::kSampleRounds, npcs::kScaleRounds, npcs::kFullReadRounds}) {
        CAPTURE(count);
        CAPTURE(stride);
        CAPTURE(period);
        const double mean = static_cast<double>(count) / period;
        CHECK(busiest(ids, period) <= mean + 4.5 * std::sqrt(mean) + 3.0);
        if (stride == 1 || stride == 5 || stride == 0)
          CHECK(busiest(ids, period) <= 1.5 * mean + 3.0);
      }
    }
  }
  // The phase stays in its period.
  for (std::uint32_t id = 0; id < 1000; ++id)
    CHECK(npcs::TurnPhase(id, 7) < 7);
  CHECK(npcs::TurnPhase(42, 1) == 0);
  CHECK(npcs::TurnDue(42, 3, 1));
}

TEST_CASE("an event never waits for its NPC's turn: scaling and the animation sample") {
  constexpr std::uint32_t npc = 16777301;
  std::uint32_t turn = 0;
  while (!npcs::TurnDue(npc, turn, npcs::kScaleRounds))
    ++turn;
  const auto off = turn + 1; // a round that is not its scaling turn
  // Off: never.
  CHECK_FALSE(npcs::ScaleDue(false, npc, turn, 0.f, 9.f, 9.f, 1, 0, false));
  // Its turn (scaled at 10 s, hits before that, nothing new detected).
  CHECK(npcs::ScaleDue(true, npc, turn, 10.f, 4.f, 5.f, 1, 1, false));
  CHECK_FALSE(npcs::ScaleDue(true, npc, off, 10.f, 4.f, 5.f, 1, 1, false));
  CHECK_FALSE(npcs::ScaleDue(true, npc, off, 10.f, 0.f, 0.f, 0, 0, false));
  // Otherwise only an event: not scaled yet (new to us, a new body), ...
  CHECK(npcs::ScaleDue(true, npc, off, 0.f, 0.f, 0.f, 0, 0, false));
  // ... a V just detected or fought (a bit set where none was) ...
  CHECK(npcs::ScaleDue(true, npc, off, 10.f, 0.f, 0.f, 2, 0, false));
  CHECK_FALSE(npcs::ScaleDue(true, npc, off, 10.f, 0.f, 0.f, 2, 1, false)); // already engaged
  // ... or a hit since (a guest's, our V's; one at the moment it was scaled too).
  CHECK(npcs::ScaleDue(true, npc, off, 10.f, 10.5f, 0.f, 0, 0, false));
  CHECK(npcs::ScaleDue(true, npc, off, 10.f, 0.f, 10.5f, 0, 0, false));
  CHECK(npcs::ScaleDue(true, npc, off, 10.f, 10.f, 0.f, 0, 0, false));
  // The sample: the first and a settling one on any round; otherwise its
  // turn, and the full read once in kFullReadRounds rounds.
  int samples = 0, full = 0;
  for (std::uint32_t round = 0; round < 90; ++round) {
    CHECK(npcs::SampleDue(npc, round, true, false, false) == npcs::SampleKind::Sample);
    CHECK(npcs::SampleDue(npc, round, false, true, false) != npcs::SampleKind::None);
    const auto kind = npcs::SampleDue(npc, round, false, false, false);
    samples += kind == npcs::SampleKind::Sample ? 1 : 0;
    full += kind == npcs::SampleKind::Full ? 1 : 0;
    if (kind == npcs::SampleKind::Sample)
      CHECK(npcs::TurnDue(npc, round, npcs::kSampleRounds));
  }
  CHECK(full == 90 / static_cast<int>(npcs::kFullReadRounds));
  CHECK(samples + full >= 90 / static_cast<int>(npcs::kSampleRounds));
}

TEST_CASE("in the slices, each NPC's turn counts passes: sampled every pass, read whole every "
          "eighth, scaled every second") {
  constexpr std::uint32_t npc = 16777301;
  int samples = 0, full = 0, scaled = 0;
  for (std::uint32_t pass = 0; pass < 80; ++pass) {
    const auto kind = npcs::SampleDue(npc, pass, false, false, true);
    samples += kind == npcs::SampleKind::Sample ? 1 : 0;
    full += kind == npcs::SampleKind::Full ? 1 : 0;
    scaled += npcs::ScaleDue(true, npc, pass, 1.f, 0.f, 0.f, 0, 0, true) ? 1 : 0;
  }
  CHECK(samples + full == 80);
  CHECK(full == 80 / static_cast<int>(npcs::kFullReadPasses));
  CHECK(scaled == 80 / static_cast<int>(npcs::kScalePasses));
  // The first is never the full read; events as in the rounds.
  CHECK(npcs::SampleDue(npc, 0, true, false, true) == npcs::SampleKind::Sample);
  CHECK(npcs::ScaleDue(true, npc, 1, 0.f, 0.f, 0.f, 0, 0, true));
  CHECK_FALSE(npcs::ScaleDue(false, npc, 1, 0.f, 0.f, 0.f, 0, 0, true));
}

TEST_CASE("the round's lookup finds each key where a walk of the list would") {
  const std::vector<std::uint64_t> table{40, 7, 99, 7, 0, 123456789012345ull};
  const std::vector<std::uint64_t> keys{7, 99, 5, 0, 123456789012345ull, 40, 41, 7};
  const auto found = npcs::IndexIn(keys, table);
  // The first of equal entries, as a walk returns it; -1 for none.
  CHECK(found == std::vector<std::int32_t>{1, 2, -1, 4, 5, 0, -1, 1});
  CHECK(npcs::IndexIn({}, table).empty());
  CHECK(npcs::IndexIn(keys, {}) == std::vector<std::int32_t>(keys.size(), -1));
  // A crowd's worth against a walk.
  std::uint32_t state = 99;
  const auto random = [&state] {
    state = state * 1664525u + 1013904223u;
    return static_cast<std::uint64_t>(state % 300);
  };
  std::vector<std::uint64_t> big, asked;
  for (int i = 0; i < 125; ++i)
    big.push_back(random());
  for (int i = 0; i < 150; ++i)
    asked.push_back(random());
  const auto fast = npcs::IndexIn(asked, big);
  for (std::size_t i = 0; i < asked.size(); ++i) {
    const auto it = std::ranges::find(big, asked[i]);
    CHECK(fast[i] == (it == big.end() ? -1 : static_cast<std::int32_t>(it - big.begin())));
  }
}

TEST_CASE("a provoked gang turns on every V close to the fight, and on none far away") {
  using npcs::Anger;
  using npcs::AngerFor;
  // Neutral, provoked by a V that is here, its fight on: near it, or near
  // the V that did it.
  CHECK(AngerFor(false, true, true, 1, 10.f, 200.f) == Anger::DrawIn);
  CHECK(AngerFor(false, true, true, 1, 200.f, 10.f) == Anger::DrawIn);
  CHECK(AngerFor(false, true, true, 1, npcs::kAngerIn, -1.f) == Anger::DrawIn);
  // Far from both: never.
  CHECK(AngerFor(false, true, true, 1, 41.f, 41.f) == Anger::None);
  CHECK(AngerFor(false, true, true, 1, 2000.f, 2000.f) == Anger::None);
  CHECK(AngerFor(false, true, true, 1, -1.f, -1.f) == Anger::None);
  // Nobody provoked it, its fight is over, an ally, hostile already.
  CHECK(AngerFor(false, false, true, 1, 10.f, 10.f) == Anger::None);
  CHECK(AngerFor(false, true, false, 1, 10.f, 10.f) == Anger::None);
  CHECK(AngerFor(false, true, true, 0, 10.f, 10.f) == Anger::None);
  CHECK(AngerFor(false, true, true, 2, 10.f, 10.f) == Anger::None);
  // Drawn in: no flicker between the two reaches, though the V that did it
  // is gone; put back on when something calmed it alone.
  for (const float metres : {39.f, 41.f, 59.f})
    CHECK(AngerFor(true, false, true, 2, metres, -1.f) == Anger::None);
  CHECK(AngerFor(true, true, true, 1, 50.f, 50.f) == Anger::DrawIn);
  // Made a friend of that V meanwhile (a quest, a scene): left one.
  CHECK(AngerFor(true, true, true, 0, 10.f, 10.f) == Anger::LetGo);
  // Away from both, or the fight over: let go.
  CHECK(AngerFor(true, true, true, 2, 61.f, 61.f) == Anger::LetGo);
  CHECK(AngerFor(true, true, true, 2, 61.f, 30.f) == Anger::None);
  CHECK(AngerFor(true, true, false, 2, 5.f, 5.f) == Anger::LetGo);
  // Whoever is drawn in can be seen, and is not let go of while seen.
  CHECK(npcs::kAngerIn < 50.f);
  CHECK(npcs::kAngerOut > 50.f);
  CHECK(npcs::FightGoesOn(true, 0.f, 100.f));
  CHECK(npcs::FightGoesOn(false, 97.f, 100.f));
  CHECK_FALSE(npcs::FightGoesOn(false, 95.f, 100.f));
  CHECK_FALSE(npcs::FightGoesOn(false, 0.f, 3.f));
}

TEST_CASE("a gang's anger goes with an NPC handed over") {
  using npcs::AngerHanded;
  using npcs::Handed;
  // As its old owner said.
  CHECK(AngerHanded(true, true, true, false, false, 1) == Handed::Drawn);
  CHECK(AngerHanded(true, true, false, false, false, 1) == Handed::Deed);
  CHECK(AngerHanded(false, false, false, false, true, 1) == Handed::None);
  // Hostile by the hand-over itself, its old owner said it was not: nobody's
  // deed.
  CHECK(AngerHanded(true, false, false, false, false, 1) == Handed::Drawn);
  // Its old owner is gone, or had no body to read: nobody innocent is fought
  // for good; one whose deed this game saw is known.
  CHECK(AngerHanded(true, false, false, true, false, 1) == Handed::Drawn);
  CHECK(AngerHanded(true, false, false, true, true, 1) == Handed::Deed);
  // A gang that is V's enemy anyway: nobody's deed, never let go of.
  CHECK(AngerHanded(true, true, true, false, false, 2) == Handed::None);
  CHECK(AngerHanded(true, false, false, true, false, 2) == Handed::None);
}

TEST_CASE("a body to delete waits for its scene, hidden, and never stays") {
  using npcs::Removal;
  using npcs::RemovalStep;
  // Quiet: at once, whatever it waited.
  CHECK(RemovalStep(true, false, false, 0.f) == Removal::Delete);
  CHECK(RemovalStep(true, false, true, 9.f) == Removal::Delete);
  // Busy: a frame or two are not seen, longer it is hidden, once.
  CHECK(RemovalStep(false, true, false, 0.03f) == Removal::Wait);
  CHECK(RemovalStep(false, false, false, 0.3f) == Removal::Hide);
  CHECK(RemovalStep(false, false, true, 0.3f) == Removal::Wait);
  // Its scene detaching: nothing on it is touched; hidden later if it stays.
  CHECK(RemovalStep(false, true, false, 0.3f) == Removal::Wait);
  CHECK(RemovalStep(false, true, false, 1.9f) == Removal::Wait);
  CHECK(RemovalStep(false, false, false, 1.9f) == Removal::Hide);
  CHECK(RemovalStep(false, true, true, 0.3f) == Removal::Wait);
  // Not for ever: the scene detaching at that very moment holds it a little
  // longer, a request left pending on it does not.
  CHECK(RemovalStep(false, false, true, 1.9f) == Removal::Wait);
  CHECK(RemovalStep(false, false, true, 2.f) == Removal::Anyway);
  CHECK(RemovalStep(false, true, true, 2.1f) == Removal::Wait);
  CHECK(RemovalStep(false, true, true, 4.f) == Removal::Anyway);
}
