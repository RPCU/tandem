#pragma once

#include "tandem/protocol.hpp"

#include <cstddef>
#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <utility>
#include <vector>

// One loot for every player (docs/architecture/loot.md, "Shared loot"): what
// a container, a body or a thing lying in the world holds is one list, kept
// by the host's endpoint (Book); every game makes its own copy hold that list
// and says what its V takes (Shelf). Plain values: no clock, no engine, no
// lock (tests/loot_test.cpp plays whole sessions of them).
namespace tandem::loot {
using Stacks = std::vector<proto::LootStack>;

// A stack is known by its record and seed (0: a plain stack).
std::uint32_t Count(const Stacks &stacks, std::uint64_t record, std::uint32_t seed);
void Add(Stacks &into, const proto::LootStack &stack);
// Up to `quantity` of it out of `from`; how many there were.
std::uint32_t Remove(Stacks &from, std::uint64_t record, std::uint32_t seed,
                     std::uint32_t quantity);
// What `of` has beyond `than`.
Stacks Beyond(const Stacks &of, const Stacks &than);

// The host's record: what is left in each thing, who took what.
class Book {
public:
  // A list of a night of play; past it the oldest nobody took from goes
  // first (its copies still hold it), then the oldest.
  static constexpr std::size_t kMaxListed = 8192;
  static constexpr std::size_t kMaxAsked = 1024;
  enum class Heard : std::uint8_t {
    Ignored,
    Waits,      // no list yet: its owner's word is on its way
    AskOurGame, // no list yet: does our own world have it (Endpoint: LootAsked)?
    Listed,     // the list, to those who asked (TakeAskers)
    Changed,    // the list is another one now: to everyone
  };
  // `from` says what its copy holds (LootList); `ours`: our own game does.
  Heard Offer(const proto::LootList &list, proto::PlayerId from, bool ours);
  // Our world has no such thing: the first asker's list it is. True: listed.
  bool Absent(const proto::LootKey &what);
  std::set<proto::PlayerId> TakeAskers(const proto::LootKey &what);
  const Stacks *Find(const proto::LootKey &what) const;
  // A claim (taken.taker: whose; kNoPlayer: gone from our own world). The
  // answer, as LootTaken says it: for everyone unless its quantity is 0.
  proto::LootTaken Claim(const proto::LootTaken &claim, bool ours);
  // Our own save loaded: our new world's containers are the truth again,
  // less what the guests took; the bodies our old world had are gone.
  void OurWorldAnew(proto::PlayerId us);
  std::size_t Size() const { return m_lists.size(); }
  void Clear();

private:
  struct List {
    Stacks stacks;
    proto::PlayerId by{};
    std::uint64_t order{};
    bool body{}, touched{}, anew{};
    Stacks guests; // what guests took of it
    std::map<std::pair<std::uint64_t, std::uint32_t>, proto::PlayerId> last;
  };
  struct Asked {
    proto::LootList offer;
    proto::PlayerId by{};
    std::set<proto::PlayerId> askers;
  };
  std::map<proto::LootKey, List> m_lists;
  std::map<proto::LootKey, Asked> m_asked;
  std::uint64_t m_next{};
  void Adopt(const proto::LootList &list, proto::PlayerId by);
};

// How a game looks at what is around its V.
enum class LookNow : std::uint8_t { No, Yes, Near };
inline constexpr float kAskRange = 30.f;  // asked about before V can reach it
inline constexpr float kLookRange = 12.f; // looked at, once its copy holds the list
inline constexpr float kReach = 6.f;      // what leaves it now, our V took
// `settled`: our copy holds the list as we last heard it.
LookNow LookAt(float metres, bool settled);
// Whose a thing lying on the ground is: how well it fits an NPC that fell
// `metres` from it, `sinceFall` seconds ago (lower is better; below 0: not
// its own). `held`: that NPC held this very item; `ammo`: it is ammunition.
float FellFrom(bool held, bool ammo, float metres, float sinceFall);

// Our game's side: each thing near our V, as its copy here holds it. Game
// thread.
class Shelf {
public:
  static constexpr std::size_t kMaxPlaces = 4096;
  static constexpr std::uint64_t kAgainUs = 5'000'000;  // asked again after
  static constexpr std::uint64_t kHiddenUs = 3'000'000; // not shown until then
  static constexpr std::uint64_t kFreshUs = 1'200'000;  // looked at anew after
  static constexpr std::uint64_t kOwedUs = 180'000'000; // claims said again after a cut
  static constexpr std::uint32_t kGivenUp = 3;          // asks with no answer

  struct Want {
    enum class How : std::uint8_t {
      Give,  // into our copy
      Take,  // out of our copy
      Stamp, // on our copy's item: the list's stats
    } how{};
    proto::LootStack stack;
    std::uint32_t ourSeed{}; // Take, Stamp: our copy's item's own seed
  };
  // Our V lost a race for it: out of its pack again.
  struct Back {
    proto::LootKey what;
    proto::ItemStack item; // its seed as our V holds it
    proto::PlayerId winner{};
  };
  struct Held {
    proto::LootStack stack;
    bool everyones{}; // an iconic: every player gets one, no loser
  };
  struct Look {
    proto::LootKey what;
    bool own{};   // ours to say: our NPC's loot, or (Placed, no body) we host
    bool body{};  // a body's, or what fell from one
    bool loose{}; // lies in the world as itself: its item is not swapped for
                  // the list's one of the same record, it takes its stats
    bool inReach{};
    std::uint64_t nowUs{};
  };
  enum class State : std::uint8_t { Unknown, Asked, Listed, Alone };

  void Begin(std::uint64_t nowUs, bool host);
  void End(std::uint64_t nowUs);
  // Our game loaded a save: new copies of everything, asked about again.
  void NewWorld();
  // What our copy holds now; what to do to it.
  std::vector<Want> See(const Look &look, const std::vector<Held> &held);
  // ...and what it holds once that is done.
  void Settled(const proto::LootKey &what, const std::vector<Held> &held);
  void Hear(const proto::LootList &list);
  void Hear(const proto::LootTaken &taken, proto::PlayerId you);

  // Host: what guests took from while our own world's copy was out of it
  // (streamed out, or never near our V), as it is now: our save keeps these
  // lists, so what a guest emptied is empty when our V comes there, in a
  // later session too. Flat: a thing's id, its number of stacks, then each
  // stack's record and its seed and quantity.
  static constexpr std::size_t kMaxFar = 512;
  std::vector<std::uint64_t> Far() const;
  void SetFar(const std::vector<std::uint64_t> &far);
  bool TakeFarChanged() { return std::exchange(m_farChanged, false); }
  // A guest asks about one of them, not in our world now: that list. False:
  // it is none of them.
  bool OfferFar(const proto::LootKey &what);

  std::vector<proto::Message> TakeWords() { return std::exchange(m_words, {}); }
  std::vector<Back> TakeBacks() { return std::exchange(m_backs, {}); }

  State StateOf(const proto::LootKey &what) const;
  // Our copy holds the list as we last heard it.
  bool SettledAt(const proto::LootKey &what) const;
  // Asked just now: what our copy holds is not shown yet.
  bool Hides(const proto::LootKey &what, std::uint64_t nowUs) const;
  const Stacks *Known(const proto::LootKey &what) const;
  // Its stats are still to be said (a unique item no list has).
  bool NeedsStats(const proto::LootKey &what, std::uint64_t record, std::uint32_t seed) const;

private:
  struct Claimed {
    proto::ItemStack item; // as the list names it
    std::uint32_t ourSeed{};
    bool everyones{};
  };
  struct Alias {
    std::uint64_t record{};
    std::uint32_t ours{}, lists{};
  };
  struct Place {
    bool listed{}, mirrored{}, applied{}, loose{}, body{};
    Stacks known;               // the list
    Stacks mirror;              // what our copy held at the last look, under the list's seeds
    Stacks lack;                // what our copy would not take
    std::vector<Claimed> early; // taken before the list came
    std::vector<Claimed> claims;
    std::vector<Alias> aliases;
    std::vector<Alias> stamps;
    std::set<std::uint64_t> everyones;
    std::uint64_t firstAskedUs{}, askedUs{}, seenUs{};
    std::uint32_t asks{};
  };
  std::map<proto::LootKey, Place> m_places;
  std::vector<proto::Message> m_words;
  std::vector<Back> m_backs;
  std::vector<std::pair<proto::LootKey, Claimed>> m_owed;
  std::uint64_t m_endedUs{};
  struct FarList {
    Stacks stacks;
    bool taken{}; // a guest took from it: our save keeps it
  };
  bool m_host{}, m_farChanged{};
  std::map<proto::LootKey, FarList> m_far;
  void KeepFar(const proto::LootKey &what, Stacks stacks, bool taken);

  Place &At(const proto::LootKey &what);
  static Stacks Mirror(Place &place, const std::vector<Held> &held);
  static std::uint32_t OurSeed(const Place &place, std::uint64_t record, std::uint32_t seed);
  void Claim(const proto::LootKey &what, Place &place, const proto::ItemStack &item,
             std::uint32_t ourSeed, bool everyones);
};
} // namespace tandem::loot
