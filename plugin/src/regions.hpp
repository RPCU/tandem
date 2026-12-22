#pragma once

// Per-player regions between the two threads (docs/architecture/regions.md):
// the net thread hands the game thread who is linked with us, who owns each
// NPC and the hand-overs to act on; the game thread hands back its answers.
// The rules are in core/ (tandem/regions.hpp, Endpoint); the game's side is
// scripts/tandem/Regions.reds through region_natives.cpp.

#include "runtime.hpp"

#include "tandem/elsewhere.hpp"
#include "tandem/ledger.hpp"
#include "tandem/protocol.hpp"

#include <map>
#include <mutex>
#include <set>

#include <variant>
#include <vector>

namespace tandem::plugin {
struct RegionEvent {
  enum class Kind : std::int32_t {
    Give = 1,   // hand `npc` over to `player`: answer Give or Refuse
    Take = 2,   // `npc` is ours to run from now (state): answer Adopt
    Owner = 3,  // `npc` is `player`'s now (0: it left the session); `was`: before
    Linked = 4, // the players linked with us changed
  };
  Kind kind{};
  proto::NpcId npc{};
  proto::PlayerId player{};
  proto::PlayerId was{};
  proto::NpcHandoverState state; // Take
};

// What the game answers (game thread -> net thread).
struct RegionRefuse {
  proto::NpcId npc{};
};
struct RegionAdopt {
  proto::NpcId npc{};
  bool accepted{};
};
struct RegionPin {
  proto::NpcId npc{};
};
// A quest of our own world runs where our V stands: we keep our region.
struct RegionHeld {
  bool held{};
};
using RegionAnswer =
    std::variant<proto::NpcHandoverState, RegionRefuse, RegionAdopt, RegionPin, RegionHeld>;

// The plugin's counters of our NPCs' and vehicles' ids (TandemRegions
// .NewNpcId, TandemStreet.NewId), at our welcome as a guest: past every id
// the session's record held under our player id (Welcome's floors,
// regions::SeedCounter).
void SeedNpcIds(std::uint32_t floor);
void SeedTrafficIds(std::uint32_t floor);

class Regions {
public:
  static Regions &Get();

  // Net thread.
  void Push(RegionEvent event);
  void SetOwners(std::map<proto::NpcId, proto::PlayerId> owners);
  void SetLinked(std::vector<proto::PlayerId> linked);
  // Our group's leader (0: no session) and the players that hold their region.
  void SetGroup(proto::PlayerId leader, std::set<proto::PlayerId> holders);
  // Who runs the world around each player (Endpoint::AreaOwner).
  void SetAreas(std::map<proto::PlayerId, proto::PlayerId> areas);
  // Every pass: who we are and how far our V stands from the host's (below
  // 0: not known), as the endpoint last heard them.
  void SetHostApart(proto::PlayerId you, float metres);
  // Game thread, each sample of our V and as a move of ours begins
  // (elsewhere_natives.cpp, sync_natives.cpp WorldRebuilt): our V on its way
  // (elsewhere::Tracker::OnItsWay), the distance above read from where it
  // was, not where it lands.
  void SetHeld(bool held);
  // Any thread: as SetHeld last said.
  bool Held();
  // Any thread: whether a side character's gate woken now waits
  // (elsewhere::Gates: our V on its way or just landed, or `scriptLeads`,
  // the script's word on whose world leads, not yet OwnLeadsNow's; `woken`,
  // the gate already waiting).
  bool GateWaits(bool woken, bool scriptLeads);
  // Any thread: as SetHostApart last said.
  float HostApart();
  std::vector<RegionAnswer> TakeAnswers();
  // A session starts or ends: nothing of the last one is for the next.
  void Reset();

  // Game thread.
  std::vector<RegionEvent> Take();
  void Answer(RegionAnswer answer);
  // Who runs an NPC, as the session's record has it (0: not in it).
  proto::PlayerId OwnerOf(proto::NpcId npc);
  bool IsLinked(proto::PlayerId player);
  std::vector<proto::PlayerId> Linked();
  // Grouped or apart, for quests: any thread. Apart: in a session, linked
  // with nobody. The leader is the player whose world's quests are played
  // where we are (us when apart, or when we hold our region).
  bool IsApart();
  proto::PlayerId Leader();
  bool Holds(proto::PlayerId player);
  std::set<proto::PlayerId> Holders();
  // Any thread: whether our own world leads where our V stands now
  // (openworld::OwnLeadsNow: the leader, our hold and the host's V as the
  // net thread last heard them, not the script's lead of the last 3 s).
  bool OwnLeadsNow();
  // Any thread: the game that runs the world around `player` (its new NPCs,
  // crowd, traffic, police): its own unless deep in a higher-ranked linked
  // player's region (0: no session, or nothing heard of it yet).
  proto::PlayerId AreaOwner(proto::PlayerId player);

  // Placed NPCs and the death ledger (regions.md §14), as the session said
  // them: noted on the game thread from the combat inbox, read by scripts.
  void NotePlaced(const proto::NpcPlaced &placed);
  // The static entity an NPC's owner named for it (0: none).
  std::uint64_t PlacedOf(proto::NpcId npc);
  // Another NPC still shared carries `entity`, run or announced by our game
  // (regions::PlacedHolder): `npc` is not named under it.
  bool PlacedTaken(proto::NpcId npc, std::uint64_t entity);
  void NoteDeath(const proto::NpcDeath &death);
  // Whose game ran the placed NPC of that entity when it died (0: it lives).
  proto::PlayerId DiedBy(std::uint64_t entity);
  // The host's save load inside the session (proto::WorldRewound): the
  // deaths up to order `through` are forgotten (ledger::Deaths::Forget),
  // their news too.
  void Rewind(std::uint32_t through);
  std::vector<proto::NpcDeath> Deaths();
  // The deaths heard since the last call, once each.
  // Net thread: what the queues dropped since the last call, named.
  Runtime::Overflows TakeOverflows();
  std::vector<proto::NpcDeath> TakeDeaths();

private:
  std::mutex m_lock;
  std::vector<RegionEvent> m_events;
  std::vector<RegionAnswer> m_answers;
  // Events dropped past consistency::Admit (our game not taking them) and
  // answers past their cap; the net thread registers them (`events
  // dropped`, TakeOverflows).
  std::uint32_t m_eventsDropped{}, m_answersDropped{};
  std::map<proto::NpcId, proto::PlayerId> m_owners;
  std::vector<proto::PlayerId> m_linked;
  proto::PlayerId m_leader{};
  std::set<proto::PlayerId> m_holders;
  std::map<proto::PlayerId, proto::PlayerId> m_areas;
  proto::PlayerId m_you{};
  float m_hostApart = -1.f;
  bool m_held{};
  elsewhere::Gates m_gates;
  std::map<proto::NpcId, std::uint64_t> m_placed;
  ledger::Deaths m_deaths;
  std::vector<proto::NpcDeath> m_deathNews;
};
} // namespace tandem::plugin
