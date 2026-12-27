#pragma once

// A guest's V's record: what it earned in the host's world (tier 1,
// docs/architecture/quest-carryover.md), carried over the load of its own
// save on the trip home (docs/architecture/progression.md, "The trip
// home"). Rules only: the scripts read the V and give it its gains the
// game's own way; this keeps the record, its file and what to give.

#include "tandem/trade_line.hpp"

#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace tandem::vrecord {
// An item by its own id: its record (TweakDBID, 64 bits) and seed.
using ItemKey = std::pair<std::uint64_t, std::uint32_t>;

// A unique item's own state (a weapon, a garment, a cyberware): the stats
// the game keeps on it as saved modifiers (gamedataStatType numbers: its
// loot rolls, tier, upgrades, level), in the order they are set back
// (inputs before what is derived from them), and its parts (mods, scopes,
// shards) by attachment slot (TweakDBID) → the part's own key.
struct ItemData {
  std::vector<std::pair<std::int32_t, float>> stats;
  std::map<std::uint64_t, ItemKey> parts;
  friend bool operator==(const ItemData &, const ItemData &) = default;
};

// What raises V for good with no trace that can be read back: a carry
// capacity shard (+2, a saved modifier of the game's); the black market's
// foods, each step the save's own counter's (health, stamina, memory).
enum class Used : std::int32_t { CarryShard = 0, HealthFood = 1, StaminaFood = 2, MemoryFood = 3 };
inline constexpr std::int32_t kUsedKinds = 4;
// A permanent food's step as the game takes it (ConsumeAction
// .ProcessPermanentFood, final-2.51.reds 95353): the value of its list the
// save's own counter names, the counter moved on but never past the last
// (the fifth food and any after it each give the last value again, the
// counter at 4: it cannot say how many were eaten).
struct FoodStep {
  std::int32_t index{}; // of the list
  std::int32_t counter{};
  friend bool operator==(const FoodStep &, const FoodStep &) = default;
};
FoodStep EatFood(std::int32_t counter, std::int32_t steps);
// More of one kind in a session than any V can find: a damaged file's.
inline constexpr std::int32_t kUsedMost = 1000;

// The V's tier 1 at one moment.
struct Snapshot {
  std::map<std::string, std::int32_t> xp;         // proficiency → total XP
  std::int64_t money{};                           // eurodollars (Items.money)
  std::map<ItemKey, std::int32_t> items;          // the backpack (money aside) → quantity
  std::map<ItemKey, ItemData> data;               // the unique items' own state
  std::map<std::string, std::int32_t> perks;      // perk → level bought
  std::map<std::string, std::int32_t> attributes; // attribute → points
  std::map<std::string, std::int32_t> points;     // development point type → unspent
  std::set<std::uint64_t> recipes;                // crafting specs known (TweakDBID)
  std::map<std::string, ItemKey> loadout;         // equipment slot ("AREA INDEX") → item
  std::set<std::uint64_t> vehicles;               // the garage's unlocked vehicles (TweakDBID)
  // The V's own stats the game raises for good by a saved modifier (a
  // gamedataStatType number → what it reads: cyberware capacity, which its
  // shards add to).
  std::map<std::int32_t, float> boosts;
  // What V used for good, by kind (Used), how many since its record began
  // or its save loaded, whichever is later: no stat tells it (a booster
  // raises carry capacity as a shard does), so it is counted where the game
  // adds it. Read of the V as it stands, how many it was given at home. Both
  // counts live as long as the V in memory, as what they count does until a
  // save holds it. No kind at 0.
  std::map<std::int32_t, std::int32_t> used;
  friend bool operator==(const Snapshot &, const Snapshot &) = default;
};

// A V of the game: one always holds something (its fists are an item). A read
// with nothing in it is no V's (its inventory gone with its world): written
// as the V now, home would take every item it owns.
inline bool ReadsAsV(const Snapshot &read) { return !read.items.empty(); }

// What is left to make the V as it stands (`actual`, read on the trip home)
// the record's V (`target`, its V at the end of the session): its XP,
// money, perks, attributes and unspent points, its items' quantities and
// own state, the loadout and the crafting specs, each the game's own way
// (the development system's requests, the transaction system, the item
// modification system, the stats system's saved modifiers, the equipment
// and crafting systems), its garage's vehicles and its own boosted stats.
// Asked again each round until empty: a step made this round (XP given, an
// item given, a part installed) is read back on the next, and what depends
// on it comes then, in stages: **XP first** (while any is missing, no
// points, perks or attributes: the level-ups' points are read back before
// what they pay for is counted), a new item's own state and its slot once
// it is held, and **the boosts last** (only when nothing else is left: a
// stat reads the same only on the same level, perks and gear). Never taken
// back: XP, perks, attributes, points (the game's own respec, at home),
// vehicles, boosts.
struct Fix {
  std::map<std::string, std::int32_t> xp;         // proficiency → XP to add
  std::int64_t money{};                           // + given, - taken
  std::map<std::string, std::int32_t> perks;      // perk → the level to reach
  std::map<std::string, std::int32_t> attributes; // attribute → the points to reach
  std::map<std::string, std::int32_t> points;     // point type → unspent to add
  // Given (+) or taken (-), so that each quantity is the target's once the
  // installs below have taken their parts from the backpack.
  std::map<ItemKey, std::int32_t> items;
  struct Part {
    ItemKey item;
    std::uint64_t slot{};
    ItemKey part; // {0, 0}: the slot emptied
    friend bool operator==(const Part &, const Part &) = default;
  };
  std::vector<Part> parts; // on items the V holds now
  struct Stat {
    ItemKey item;
    std::int32_t stat{};
    float value{}; // what it must read
    friend bool operator==(const Stat &, const Stat &) = default;
  };
  std::vector<Stat> stats;            // on items the V holds now, in the target's order
  std::vector<std::uint64_t> recipes; // to learn
  struct Slot {
    std::string slot;
    ItemKey item; // {0, 0}: emptied
    friend bool operator==(const Slot &, const Slot &) = default;
  };
  std::vector<Slot> loadout;           // the slots emptied first, then those given an item
  std::vector<std::uint64_t> vehicles; // to unlock in the garage
  // stat → what to add (a saved modifier), > 0 only.
  std::vector<std::pair<std::int32_t, float>> boosts;
  std::map<std::int32_t, std::int32_t> used; // kind (Used) → how many to use for V, > 0 only
  // Copies asked for that this giving gave already (GiveOnce), not a step.
  std::int32_t again{};
  bool Empty() const;
  std::size_t Size() const;
};
Fix Restore(const Snapshot &target, const Snapshot &actual);

// A giving's own count of the item copies it may still give: what the V of
// its first round lacked, in the backpack and as parts, less what each round
// gave, plus what one took (a scope of ours taken out of the pack before the
// new gun it is for is held, then given for it). The pack alone cannot say it: the game uses some
// items the moment they come (a skill or capacity shard, a permanent food, PlayerPuppet
// .OnItemAddedToInventory), the pack lacks them again on the next round, and
// each copy given anew was one more bonus for good, up to seven times.
struct Giving {
  bool begun{};
  std::map<ItemKey, std::int32_t> left;
  std::set<ItemKey> held; // the items the V had as it began
};
// The one slot whose item has a share in a boosted stat (VRecord.reds
// OwnStats: Humanity, the cyberware capacity): gamedataEquipmentArea's
// SystemReplacementCW, the capacity boosters'. In 2.51's TweakDB no other item,
// mod or garment has a modifier of the Humanity stat. A patch may move the
// number: held to the game's own by tests/scripts/VRecord.reds.
constexpr std::int32_t kBoosterArea = 37;
// `fix` (Restore of these two) held to that: a copy given once is never
// given again, whatever the pack says (`Fix::again` counts them): one the
// game used as it came is used that once.
void GiveOnce(Giving &giving, Fix &fix, const Snapshot &target, const Snapshot &actual);

// The loaded V is the record's baseline: the same XP, money, perks,
// attributes and items. A V that differs is another save, or the same one
// played on: the record waits (`v record held`).
bool Matches(const Snapshot &loaded, const Snapshot &baseline);

// What keeps the loaded V from the record's baseline, for the log of a
// held record: up to four of its differences, each "xp Level 1234 (the
// record's 1200)", "money …", "item RECORD:SEED …", "perk …", "attribute
// …", then how many more; empty when they match.
std::string Mismatch(const Snapshot &loaded, const Snapshot &baseline);

// The game patch this build's records are numbered for (compat::kGamePatch;
// tests/vrecord_test.cpp holds them equal).
inline constexpr std::string_view kGame = "2.51";

// An item our V took back in the session from a security locker filled
// before it, and no longer has (sold, dropped, traded): the locker of our
// own save still holds it, so the trip home takes it out of that locker
// once it is in our world (VRecord.reds; progression.md, "Not carried").
struct LockerKept {
  std::uint64_t locker{}; // the locker's entity id (a placed device: the same in every load)
  std::uint64_t record{};
  std::uint32_t seed{};
  std::int32_t count{};
  friend bool operator==(const LockerKept &, const LockerKept &) = default;
};

// The save a world was loaded from, as the game tells it at the load: the
// playthrough's time in it (seconds; 0: not known) and the playthrough's id
// ("": not known).
struct SaveSeen {
  double seconds{};
  std::string playthrough;
  friend bool operator==(const SaveSeen &, const SaveSeen &) = default;
};
// The same save: known, the same time (its V had no time to play between
// two saves this near), and no two playthroughs.
inline constexpr double kSameSaveWithin = 0.5;
bool SameSave(const SaveSeen &a, const SaveSeen &b);

// The record as written beside tandem.ini: the session it came from, its
// baseline, the V now, the ledger's lines noted in the session (the
// story system's own text, given back as they were), and whether it was
// applied (given, and in a save of the game) already.
struct Record {
  // Its session's stamp (version 4: the wall-clock number its file is named
  // by, the one the join's save carries, `Stamps::owed`; before: a number
  // of the host clock, never a save's).
  std::uint64_t session{};
  Snapshot baseline, now;
  std::vector<std::string> ledger;
  std::vector<LockerKept> lockers;
  // The trades it agreed to in the session, the newest (trade::Keeper).
  trade::Lines trades;
  bool applied{};
  // `session` is a stamp a save may carry (version 4 on).
  bool stamped{true};
  // The game patch its numbers are (stats, perks, proficiencies are the
  // game's enum numbers): this build's, as written or once read (a record
  // of 2.50 is moved to 2.51's numbers by Read); any other is not ours to
  // give (Judge: held).
  std::string game{kGame};
  // The save its V was loaded from for the join (the co-op menu's): on disk
  // already, it carries no stamp of the session. Not known when the join's
  // own save does.
  SaveSeen save;
  friend bool operator==(const Record &, const Record &) = default;
};

// A line-based text, one value a line ("xp Level 1234"), a version first
// (version 4; 1 to 3 are read too: 1 before the items' own state, 1 and 2
// written for patch 2.50, their stat numbers moved by StatFrom250, 3 for
// 2.51 before the save stamps, the vehicles and the boosts).
//
// What came after version 4 stands after its `end`, where an older build
// stops reading: `more`, a line each (`KEY VALUES`; a key not known here is
// skipped, so another line needs no version), `more-end`. Written only when
// there is something to put in it, and announced before `end` by the line
// `ledger more` (no ledger word: every build passes over it), so that a file
// cut between the two is no record, as one cut anywhere else.
//   used K N   what V used for good in the session (Snapshot::used)
//   trade held|applied ID MINE THEIRS   a trade agreed to (Record::trades)
//   save SECONDS PLAYTHROUGH   the save it was loaded from (Record::save; an
//              id not known: nothing after the seconds)
std::string Write(const Record &record);
std::optional<Record> Read(std::string_view text);
// What stands before a file's `end`, as an older build reads it: a file cut
// short, or damaged, in the block after it.
std::optional<Record> ReadMain(std::string_view text);
// The record of a file and its last-good copy (the write before: kept
// beside it): the file's when it reads, else the copy's (a write cut short
// by a power loss leaves the copy whole), else what stands before the
// file's `end`, then the copy's: all but what the block after it said.
std::optional<Record> ReadBest(std::string_view text, std::string_view copy);
// ---- The file's write and its read at a load (progression.md, "The design") ----
// A write's steps, in the order WriteVRecordFile makes them: the file as it
// stands copied to its last-good copy (".bak"), the new text written beside
// it (".new"), then renamed over the file. Killed at any moment, the disk
// holds a record whole, the old or the new: the file, or its copy when the
// file is torn (LoadFile); a rename is whole or not made. Only a session's
// first write killed before its rename leaves no file: nothing earned yet
// (the record begins with the session, rewritten 5 s later).
enum class WriteStep : std::uint8_t { KeepLastGood, WriteAside, PutInPlace };
inline constexpr WriteStep kWriteSteps[] = {WriteStep::KeepLastGood, WriteStep::WriteAside,
                                            WriteStep::PutInPlace};
std::string_view NameOf(WriteStep step);

// What a load makes of one record file found beside tandem.ini.
enum class Found : std::uint8_t {
  Waits,    // read whole: it waits for its V
  LastGood, // the file torn or unreadable: its last-good copy waits instead
  NotOurs,  // neither reads: left as it is
  Applied,  // given and in a save already: its file is removed
};
struct Loaded {
  Found found{};
  std::optional<Record> record; // Waits, LastGood
  std::string why;              // what the load's log says of it (every case: none is silent)
};
// `text`: the file's whole (none: it could not be read); `copy`: its
// last-good copy's ("": none).
Loaded LoadFile(std::optional<std::string_view> text, std::string_view copy);

// A gamedataStatType number of patch 2.50 as patch 2.51 numbers it.
std::int32_t StatFrom250(std::int32_t stat);

// ---- The records on disk (progression.md, "The records waiting") ----
// Each session's record is a file of its own beside tandem.ini,
// "vrecord-<stamp>.txt" (the stamp: the session's start, wall-clock
// milliseconds; an older build's "vrecord.txt" reads as stamp 0). A record
// not applied waits for its V: a new session's record never takes its file,
// and each loaded V takes only the record taken from it.
struct Shelved {
  std::string file; // its name beside tandem.ini
  Record record;
  friend bool operator==(const Shelved &, const Shelved &) = default;
};

// A record's file name: its stamp; any other name is not a record's.
std::optional<std::uint64_t> StampOf(std::string_view file);

// The file of a new session's record begun at `stamp`: "vrecord-<stamp>.txt",
// the stamp moved on past every name in `taken` (the files there now).
std::string FileFor(std::uint64_t stamp, const std::vector<std::string> &taken);

// ---- Whose record (progression.md, "Save progression") ----
// What the loaded save says of the records (two numbers saved with it,
// TandemStorySystem's persistent fields): `owed`, the session it was saved
// for at a join (the join's save: that session's record is this V's), and
// `took`, the last session whose record its V holds already (the save
// written once the gains were given). 0: none.
struct Stamps {
  std::uint64_t owed{};
  std::uint64_t took{};
  friend bool operator==(const Stamps &, const Stamps &) = default;
};

enum class Verdict : std::uint8_t {
  Give, // this V's, not yet in its save: give it
  Done, // this save holds it already: the record is done with
  Held, // another V's (another save, or this one played on), or another game patch's: it waits
};
// One record against the loaded V and its save's stamps: Done when the
// save took it; Held when its numbers are another game patch's; Give when
// the save is owed it, the save is the one it began on (`now`, SameSave: a
// join of the co-op menu, whose save has no stamp), or the loaded V is its
// baseline (Matches: a record of an older build); else Held. The baseline
// alone held it for good when the V read otherwise at its load: read a
// moment after it for the session, a mod's item given at each load. Exactly once: a save says
// `took` in the same file as the gains.
Verdict Judge(const Record &record, const Snapshot &loaded, const Stamps &stamps,
              const SaveSeen &now = {});

// The record the loaded V takes: of those waiting (not applied) judged
// Give, the one the save is owed, else the newest by its file's stamp;
// none: no record is this V's (each waits on).
std::optional<std::size_t> Pick(const std::vector<Shelved> &shelf, const Snapshot &loaded,
                                const Stamps &stamps = {}, const SaveSeen &now = {});

// The record in hand: a session's (written every 5 s), or one given at
// home whose gains no save holds yet (`owing`: marked applied at the next
// save's word; a session begun before that goes on with it).
struct Hand {
  Record record;
  std::string file; // "": none
  bool owing{};
};
// The files of the records this save holds already (Done): applied, to be
// removed (the game ended between the save and the record's mark). `stamps`: the
// loaded save's own, read at its load, never the running game's since. Not `hand`'s
// while it is owing: those stamps are the running game's, no save has them yet,
// and its file is the only copy of the gains.
std::vector<std::string> Taken(const std::vector<Shelved> &shelf, const Stamps &stamps,
                               const Hand &hand = {});

// A save of the game was written with the gains of the record in hand (`owing`):
// it is applied, and what that save says (`running`, the game's stamps then) is
// as good as a loaded save's word for the records' files (`saved`, Taken): a
// file whose mark could not be written goes at the next read all the same,
// where a later record's stamp would have hidden this one's for good.
// False: nothing was owing.
bool Applied(Hand &hand, Stamps &saved, const Stamps &running);
// A record in hand goes on into the next session: one owing (given at this
// load, in no save yet), or the last session's when nothing was loaded
// since (a checkpoint's leave and join again: a load empties the hand). The
// V in memory holds its gains, the save on disk does not: one record
// carries both sessions home.
bool Continues(const Hand &hand);
// A read of the records on disk (a load, a session begun in a loaded game,
// a test's reset) lets go of the record in hand, unless its gains are on
// their way into the V in memory: being given round by round (`giving`), or
// given and in no save yet (`owing`). Let go mid-giving, the next round
// took the empty record for the V's target: every eddie, item and slot
// taken (hostworld-save, 2026-12-20).
bool KeepsHand(const Hand &hand, bool giving);
// The story side begins in a world: just `loaded` (its V is a save's: no record
// in hand, no join's save under way), or a session begun again in the world it
// is in (the join's save just written keeps its stamp for the session's record,
// and the gains given with no save since stay in hand).
void Begins(Hand &hand, std::uint64_t &joinStamp, bool loaded);
// A round's steps: the record in hand's V against `actual`; none without
// a record in hand (never an empty record's V for a target).
Fix RestoreFor(const Hand &hand, const Snapshot &actual);
// The same as one round of a giving (GiveOnce).
Fix RestoreRound(const Hand &hand, const Snapshot &actual, Giving &giving);
// A session's record begins, its file named by `stamp` (the join's save's
// when one was written, else the wall clock now) moved past the names in
// `taken`. One that Continues goes on instead, its baseline, session and
// file kept; true then, and `baseline` is not taken. Else the hand is a new
// record from `baseline`.
bool Begin(Hand &hand, std::uint64_t stamp, const Snapshot &baseline,
           const std::vector<std::string> &taken);

// The held notice, once a game run for each newest record held (`said`:
// the file last said, kept by the caller): true when it is to be said now.
bool HeldNews(std::string &said, const std::vector<Shelved> &shelf);

// How many records wait (not applied), the one in `except` aside (the
// session's own, being written).
std::size_t Waiting(const std::vector<Shelved> &shelf, std::string_view except = {});

// The co-op menu's "set aside" (progression.md, "The records waiting"):
// the files of every record waiting but `except` (the one in hand), each
// renamed AsideName, never deleted: no V takes it any more, and the player
// may put one back by its name. A record whose save is gone waits no more.
std::vector<std::string> ToSetAside(const std::vector<Shelved> &shelf,
                                    std::string_view except = {});
// "aside-vrecord-<stamp>.txt": not a record's name (StampOf), so never read.
std::string AsideName(std::string_view file);

// Why the loaded V takes none of the records waiting, for the log of a held
// record: the newest's Mismatch, after their count when there are several
// ("2 records wait; the newest: xp Level …"); empty when none waits.
std::string Held(const std::vector<Shelved> &shelf, const Snapshot &loaded);

// The shelf once `record` is written to `file`: a record waiting there is
// replaced, an applied one leaves the shelf (given: its file is done with).
void Put(std::vector<Shelved> &shelf, std::string_view file, const Record &record);
} // namespace tandem::vrecord
