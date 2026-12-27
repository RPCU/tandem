#pragma once

// Progression in co-op (docs/architecture/progression.md): the rules that
// are plain arithmetic or a state machine, kept here so the plugin and the
// mock player apply them the same way and they are tested on Linux.
//
//   levels  the session's level (the mean of its players' levels, capped
//           at level_gap above the lowest) and the
//           power level modifier a host NPC and its proxies carry for it;
//   saves   what a guest's game does about saving when it leaves a session.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <span>
#include <string>
#include <string_view>

namespace tandem::progress {
// ---- levels ----

// The session's level: the mean of its players' character levels, rounded
// to the nearest (a half goes up). 0 with no player.
std::uint8_t MeanLevel(std::span<const std::uint8_t> levels);

// tandem.ini `level_gap` (the host's): enemies are scaled to the mean, but
// never more than this many levels above the session's lowest player, so a
// new V beside a veteran is not one shot by its NPCs (0: the plain mean).
// The host's rules carry it to every game (proto::Rules::levelGap).
inline constexpr std::uint8_t kDefaultLevelGap = 8;
inline constexpr std::uint8_t kMaxLevelGap = proto::kMaxLevelGap;
static_assert(proto::Rules{}.levelGap == kDefaultLevelGap);
// The session's level: MeanLevel, capped at `gap` above the lowest level
// (gap 0: no cap). 0 with no player.
std::uint8_t SessionLevelOf(std::span<const std::uint8_t> levels, std::uint8_t gap);

// The highest power level an NPC is moved to (BaseStats.PowerLevel's Max is
// read in game; this is the fallback).
inline constexpr float kMaxNpcLevel = 60.f;

// One host NPC, as its game sees it now.
struct NpcScale {
  float level{};        // its power level now, our modifier included
  float applied{};      // our modifier on it now (0: none)
  float hostLevel{};    // the host V's level
  float sessionLevel{}; // the session's level (0: the host plays alone)
  // The NPC's content assignment: the level its curve gives a player of the
  // host's level and one of the session's (both < 0: no curve was read),
  // or a constant (fixed: the game does not scale it to the player).
  float curveAtHost{-1.f}, curveAtSession{-1.f};
  bool fixed{};
  float maxLevel{kMaxNpcLevel};
};
// The additive PowerLevel modifier that NPC should carry so that it is
// scaled to the session's level instead of the host's (0: none). By the
// game's own curve when the NPC has one, else by the difference of the two
// levels; an NPC of a constant level keeps it; the result stays within
// 1..maxLevel.
float NpcShift(const NpcScale &npc);

// Owner: whether an NPC's level is said (NpcLevel): its body's power level
// within 1..proto::kMaxLevel. A body whose stats are gone (despawning, its
// stats object released) reads level 0 and health 0: nothing to say, and a
// 0 would read as "not told" on its proxies (ProxyShift), dropping the level
// they carry.
bool SaysNpcLevel(float level);

// Guest: the modifier a proxy should carry so that its power level is the
// host's NPC's (`hostNpcLevel`), given its level now and our modifier on it.
float ProxyShift(float level, float applied, float hostNpcLevel);

// Guest: the Health multiplier a proxy should carry so that its maximum
// health is its owner's NPC's (`ownerHealth`, before enemy scaling: 0 not
// said). `health`: the proxy's Health now, every multiplier of ours in it:
// enemy scaling's (`scaled`, 1 none) and this one (`fit`, 1 none). Each game
// gives each body its own rarity, whose modifiers scale health (Trash
// x0.615, Rare x1.5, Boss x9.5: research engine/combat.md §13.223), so a
// proxy's own maximum can be another than its owner's at the same level.
// 1: none (not said, nothing to read, within 0.5 %); kept within 1/16..16.
float ProxyHealthFit(float ownerHealth, float health, float scaled, float fit);

// Guest: the amount a proxy's own modifier should add to one of its
// defences so that it is its owner's NPC's (`owner`), given the value it
// has now (`total`, our modifier's `applied` in it): its HitShapeArmor over
// its Armor, or its DamageReductionExplosion. Each body's own rarity scales
// them (HitShapeArmor x1.0 Trash, x1.1 Normal, x1.25 Boss; 0.35 of a blast
// off an Elite: research engine/combat.md §13.223). `applied` kept when
// within 0.005 of what is wanted; 0 when that is within 0.005 of none; a
// value not finite: `applied`.
float ProxyStatFit(float owner, float total, float applied);

// ---- saves ----

// tandem.ini `leave`: what a guest's game does once it is out of a session
// and its own world is back.
//   Stay    go on in place (saving unlocks);
//   Save    the same, then one save of the game's own (a quick save);
//   Reload  the same, then load that save: the world is rebuilt from it.
//           Only when the player chose to leave; a lost host is a Save.
//   Home    the host's world (host_world = on, progression.md "The trip
//           home"): our world was the host's, never to be saved: no save
//           at all, our own save loaded at once (or, before an exit, none:
//           the V's record is applied at the next load). Saving stays
//           locked until a world is loaded (Reset).
enum class LeaveMode : std::uint8_t { Stay, Save, Reload, Home };

// Co-op state still in a guest's game after a session (bits). While any is
// set no save is made: a save must never hold co-op state.
inline constexpr std::uint32_t kLeftStory = 1;      // the host's journal, or our story on hold
inline constexpr std::uint32_t kLeftDifficulty = 2; // the host's difficulty
inline constexpr std::uint32_t kLeftBodies = 4;     // puppets, proxies or car copies
inline constexpr std::uint32_t kLeftLevels = 8;     // level modifiers on NPCs
inline constexpr std::uint32_t kLeftHolds = 16;     // restrictions, god mode, effects on our V
inline constexpr std::uint32_t kLeftWorld = 32;     // the host's clock, weather, crowd setting
inline constexpr std::uint32_t kLeftDown = 64;      // our V is down, out or dying
inline constexpr std::uint32_t kLeftSession =
    128; // a ride, a pause or a time bubble of the session
// "story, bodies": for the log and the notice.
std::string LeftNames(std::uint32_t left);

enum class LeaveStep : std::uint8_t {
  Solo,     // not in a session, nothing owed
  Session,  // a guest in a session: no save
  Cleaning, // out of it: waiting for our own world to be back
  Waiting,  // clean; waiting for the game to allow a save (combat, a scene)
  Saving,   // a save was asked for
  Loading,  // the load of that save was asked for
  Dirty,    // our world did not come back: no save until a load
};
enum class LeaveAction : std::uint8_t {
  None,
  Clean,      // our world is back: saving unlocks
  Save,       // ask the game for the save now
  Saved,      // it was written (and there is no load to do)
  Load,       // it was written: load it
  SaveFailed, // not written, or no word of it: nothing is loaded
  GaveUp,     // the game never allowed a save: the player saves by hand
  Dirty,      // co-op state stayed: saving stays locked
};

struct LeaveInput {
  double now{};   // seconds on any steady clock
  bool session{}; // we are a guest in a session now
  bool chosen{};  // the session ended by our choice (the co-op menu's Leave)
  // A save is wanted whatever the mode, and no load: the pause menu's Exit
  // (the game quits after it) or a checkpoint (we join again after it). Out
  // of a session, it asks for the save the last one still owes (Owed).
  bool save{};
  std::uint32_t left{}; // kLeft*
  bool blocked{};       // the game's own save locks are on
  std::int8_t saved{};  // since Save: 0 no word yet, 1 written, -1 failed
  bool settling{};      // our V's pack changed a moment ago (kPackSettle)
  // Another session is being joined and has not let us in yet: what it holds
  // meanwhile (our quests, from the start) is not the last one's. No verdict
  // that co-op state stayed before it is in, or given up.
  bool joining{};
  bool hosting{}; // we host a session of our own now: no load under it
};

// What the game uses as it comes into the pack, or as the player uses it,
// leaves the pack some frames before its effect is on our V (a carry shard, a
// capacity or skill shard, a permanent food, a money shard, junk a perk takes
// apart): read in between, our V has neither. So its record is not read for
// this long after the pack last changed: at the way home, waited for
// kLeavePackBy at most; the 5 s write, put off kPackWriteBy at most.
inline constexpr double kPackSettle = 0.5;
inline constexpr double kLeavePackBy = 1.5;
inline constexpr double kPackWriteBy = 2.0;
// Something our V gained (an item, eddies, a level) is not in the last write:
// written as soon as the pack rests, writes this far apart at least. A crash
// then loses half a second of gains, two in a stream of them, not 5 to 7.
inline constexpr double kGainWriteEvery = 2.0;
// Whether the record is written now: `since` the last write, `sinceMoved` the
// pack's last change, `sinceGain` the last gain.
bool WritesNow(double since, double sinceMoved, double sinceGain);
inline constexpr double kLeaveSettle = 2.0;   // out of a session this long before a verdict
inline constexpr double kLeaveCleanBy = 20.0; // still not clean then: Dirty
inline constexpr double kLeaveSaveBy = 120.0; // the game still locked then: GaveUp
inline constexpr double kLeaveSavedBy = 30.0; // no word of the save then: SaveFailed
// With `save` (the player waits for it): the game still locked then: GaveUp.
inline constexpr double kLeaveSaveSoonBy = 15.0;

// A guest's way out of a session, one step per call. It never asks for a
// load without word that the save was written, and never for a save while
// anything of the session is left.
class Leave {
public:
  explicit Leave(LeaveMode mode = LeaveMode::Stay) : m_mode(mode) {}
  void SetMode(LeaveMode mode) { m_mode = mode; }
  LeaveMode Mode() const { return m_mode; }
  LeaveAction Tick(const LeaveInput &input);
  // Our save lock: on in a session and until our world is back.
  bool Locked() const;
  LeaveStep Step() const { return m_step; }
  // A session ended in this world and no save of ours was written since:
  // what our V earned there is only in the running game.
  bool Owed() const { return m_owed; }
  // A world was loaded: whatever was left went with the old one.
  void Reset() {
    m_step = LeaveStep::Solo;
    m_owed = false;
  }

private:
  LeaveMode m_mode;
  LeaveStep m_step{LeaveStep::Solo};
  double m_since{};
  double m_packSince{-1.0}; // Home: waiting for the pack since then
  bool m_chosen{};
  bool m_save{};
  bool m_owed{};
};

const char *NameOf(LeaveMode mode);
const char *NameOf(LeaveStep step);
const char *NameOf(LeaveAction action);

// ---- The trip home's two ends (progression.md, "The trip home") ----
// The join's save before the host's world applies, and the V's record given
// back once our own save has loaded. The leave itself is Leave's Home mode.
enum class HomeStep : std::uint8_t {
  Idle,       // no session, no record waiting
  JoinSaving, // the join's save of our own world was asked for
  Session,    // in the host's world (Overlay() says whether it applies)
  Settling,   // a world was loaded: waiting for it to play
  Giving,     // the record's gains are being given
  Saving,     // given: the save was asked for
  Held,       // the loaded V is not the record's: it waits
};
enum class HomeAction : std::uint8_t {
  None,
  JoinSave,  // save our own world now (the game's quick save)
  Overlay,   // the host's world may apply (the join's save is on disk)
  NoOverlay, // the join's save failed: our own world for this session
  Give,      // give the record's gains now (Given() when done)
  Save,      // they are given: save now
  Applied,   // saved: the record is done (mark it applied)
  Held,      // the loaded V is not the record's (said once a load)
  SaveFailed // given, not saved: the player is told to save
};
struct HomeInput {
  double now{};
  bool session{};       // a guest in a session now
  bool loadedForJoin{}; // this world was loaded for the join (HoldEarly)
  bool pending{};       // a record not applied is on disk
  bool matches{};       // the loaded V (read again each second) is that record's baseline
  bool playing{};       // the world plays (no loading screen, a V)
  bool blocked{};       // the game's own save locks are on
  std::int8_t saved{};  // since a save was asked (JoinSaving: the join's, else the home
                        // save): 0 no word, 1 written, -1 failed
  bool given{};         // the gains are given (and read back)
};
inline constexpr double kHomeSettle = 2.0; // a load plays this long before the record
// A loaded V still unlike the record's after this long of play: held. The
// scripts read it again each second until then (a V read on the load's
// first frames held the record in 1 of 5 runs of hostworld-crash-facts,
// 2026-11-30).
inline constexpr double kHomeHeldAfter = 10.0;
inline constexpr double kHomeSavedBy = 30.0; // no word of a save then: failed
inline constexpr double kHomeSaveBy = 120.0; // the game's locks still on then: failed

// A session that begins while a load settles with a record waiting for the
// loaded V (a join of the co-op menu after a crash in a session) gives it
// first, then begins: the V plays the session with what it earned, and the
// session's record goes on with the one given (vrecord::Begin). The gains
// are marked applied by the script at a save's word, never before
// (Applied; a save not written: SaveFailed, the record still waiting).
class Home {
public:
  HomeAction Tick(const HomeInput &input);
  HomeStep Step() const { return m_step; }
  // The host's world applies now.
  bool Overlay() const { return m_step == HomeStep::Session && m_overlay; }
  // No storage of our world (the stash, a car's trunk) moves items to or
  // from our V: the V's record is in force (from the join's save, whose V
  // is the record's start, through the host's world, to its gains given
  // round by round at home) and the storage is never in it, our save's as
  // loaded (progression.md, "Not carried"). Moved, an item put in is gone
  // at home, one taken out there twice. A trade's table is no storage (its
  // object a puppet: the script's own test).
  bool StorageLocked() const {
    return m_step == HomeStep::JoinSaving || Overlay() || m_step == HomeStep::Giving;
  }
  // A world was loaded (ours, from the trip home or the menu).
  void Loaded(double now);

private:
  HomeStep m_step{HomeStep::Idle};
  double m_since{};
  bool m_overlay{};
  bool m_asked{}; // the save of Saving was asked for
};
const char *NameOf(HomeStep step);

// ---- Our saves now (System.reds IsSavingLocked, LeftOver, SaveBlocker;
// asked through TandemSaveRules, progress_natives.cpp) ----

// No save: the test pilot played here, our V down or out (or it left the
// session down), a guest in a session, our own world not back yet
// (`cleaning`), the host's difficulty still on.
bool SavingLocked(bool pilot, bool leftDown, bool down, bool inGame, std::uint32_t you, bool host,
                  bool cleaning, bool followsHost);
// What a session left in our game (kLeft*, added to the story's own bits):
// the host's difficulty, bodies (puppets, puppets leaving, shared NPCs),
// level and scaling modifiers on NPCs, the host's world or our crowd off, our
// V down. Hosting a session of our own already (`hosting`): only what the one
// before left. Its puppets, shared NPCs, borrowed world and V down went or
// were given back as it ended, those there now are the new session's; of the
// puppets leaving, the ones that began before it (`leavingBefore`).
std::uint32_t LeftOver(std::uint32_t story, bool followsHost, std::int32_t puppets,
                       std::int32_t leaving, std::int32_t npcs, std::int32_t levels,
                       std::int32_t scaling, bool borrowed, bool quiet, bool leftDown, bool down,
                       bool hosting = false, std::int32_t leavingBefore = 0);
// Why our V cannot be saved once out of the session (Text.reds'
// "Exit-Why-*"; None: it can). Our world did not come back (`dirty`), our V
// down, the pilot; then the game's save locks by their gameSaveLockReason's
// names: Combat first, a scene's (Scene, Quest, Tier), any other but ours
// (Script, Nothing).
enum class Blocker : std::uint8_t {
  None = 0,
  Dirty = 1,
  Down = 2,
  Other = 3,
  Combat = 4,
  Scene = 5
};
Blocker SaveBlocker(bool dirty, bool leftDown, bool down, bool pilot,
                    std::span<const std::string_view> locks);

// ---- the join's save, and what it waits for (HostWorld.reds TandemJoinSave) ----
// A join from in game saves our own world first; without that save the host's
// world cannot apply for the whole session. So the join waits, a bounded time:
// first for the gains of the last session on their way home (given, then
// saved: a join before that gave them inside the new session, in no save),
// then for the game's save locks, unless they are of a kind that lasts.
enum class JoinHold : std::uint8_t {
  Wait = 0,
  Save = 1,    // the save can be asked now
  Without = 2, // the join goes on with no save of our own world
};
struct JoinHoldInput {
  float waited{};    // s since the join was asked
  float sinceLoad{}; // s of the world's time since our V came into it
  HomeStep home{};
  bool pending{}; // a record waits for a V on disk
  bool blocked{}; // the game's save locks are on
  bool lasting{}; // one of them lasts (LockLasts)
  bool session{}; // we are a guest: that session's own lock, on until it ends
};
// By its gameSaveLockReason's name: a moment's (a loading screen, V's own state
// machine, a lift, a lock of ours or of a mod), or one that may last (combat, a
// scene, no room for a save…).
bool LockLasts(std::string_view reason);
JoinHold JoinHoldOf(const JoinHoldInput &input);
// 2 s of settling, 10 s at most until the loaded V is told another's, 7 rounds
// of a second, the save: 24 s at most when nothing holds that save.
inline constexpr float kJoinHomeBy = 30.f;
inline constexpr float kJoinLockBy = 10.f;
// What the game locks as a world has just loaded passes, whatever it is (a
// save was taken 7 s after a load, instance c 2026-12-27; refused at 0.9 s).
inline constexpr float kJustLoaded = 15.f;

// ---- A guest's saves, tick by tick (Saves.reds asks them through
// TandemSaveRules) ----

// The pause menu's Exit saves our V first: a guest in a session, the leave
// steps under way (Cleaning, Waiting, Saving, Dirty) or a session's save
// still owed (Leave::Owed).
bool ExitOwes(bool guest, LeaveStep step, bool owed);
// The offer to save now (leave = stay) is over: we are a guest again, or
// it lapsed.
bool OfferEnds(bool offering, bool guest, float now, float until);
// A guest whose step is not Session yet: a session (again) whose end is
// not chosen, its first checkpoint a period away, an exit or a checkpoint
// under way dropped.
bool SessionAgain(bool guest, LeaveStep step);
// Nothing to do this tick: not a guest, no step under way (Solo, Loading,
// Dirty) and no exit waiting (`exit`: 0 none, 1 the main menu, 2 the
// desktop).
bool SavesIdle(bool guest, LeaveStep step, std::int32_t exit);
// What the session left is said: once per way out, then on each change.
bool SayLeft(std::uint32_t left, std::uint32_t before, bool said);
// The game's own save locks are read once our world is clean (Waiting).
bool AsksGameLocks(bool guest, LeaveStep step);
// After Clean: the offer to save now, with leave = stay and no save wanted.
bool OffersSave(bool wanted, LeaveMode mode);
// A save of our own world is on disk for the trip home to load
// (HomeInput::loadedForJoin): a test game never saves (its disk is its
// world); the join's save was written (`joinSaved` > 0); or this world was
// loaded for the join and the game has a checkpoint of its playthrough,
// what `LoadLastCheckpoint(true)` loads (the death menu's own test,
// `HasLastCheckpoint`). A new V made for the join has none: with the host's
// world on, its leave loaded nothing, the V and what it earned gone with
// the game (2026-12-13, read offline): it keeps its own world instead. A
// world loaded inside the session (`loadedInSession`: the pause menu's
// load, a guest's session going on) is a save on disk the same way: its
// record, if it is not given that of the session, begins from the V as it
// loaded (VRecord.reds), the host's world going on.
bool OwnSaveOnDisk(bool savesOn, std::int32_t joinSaved, bool heldEarly, bool loadedInSession,
                   bool checkpoint);
// A guest that loaded a save inside the session: whose copy of the items in
// the bags its V dropped there before the load is real (progression.md,
// "Own bags after a load"). The bags' only when the loaded V was given
// (`given`: the record in hand is given at this load) the very record that
// was in force when they were dropped (`inForce`: the session's record file
// as the load began, "" when the host's world did not apply), whose V never
// had them back; else the pack's (another save, its record held; an earlier
// session's record; host_world off or no record: a save from before the
// drops), and the bags go to nobody (Endpoint::OurBagsAnew).
bool OwnBagsReal(bool given, std::string_view givenFile, std::string_view inForce);
// The notice an action says (Text.reds): a save the player did not wait
// for failed or never came, or co-op state stayed (the story says its own,
// kLeftStory alone).
enum class LeaveNotice : std::uint8_t { None = 0, Failed = 1, WhenYouCan = 2, NotRestored = 3 };
LeaveNotice NoticeOf(LeaveAction action, bool wanted, std::uint32_t left);
// tandem.ini `checkpoint` (minutes, 0 off): a guest in a session, nothing
// under way (an exit or a checkpoint), the period since `at` over. The
// game's own blockers are asked after (TandemSystem.CheckpointBlocker).
bool CheckpointDue(std::int32_t minutes, bool underway, LeaveStep step, bool guest, float now,
                   float at);

// ---- A guest's own save in a session (progression.md, "A guest's save in a
// session"): the quick save key, the pause menu's Save and Quick save ----

// The wraps of those keys (any thread) take the save for our tick when it
// is ours: a guest in a session (`you` its player id, 0 none). Anyone else
// saves the game's own way, under the game's own locks.
bool SaveIsOurs(std::uint32_t you, bool host);

// What a save the player asked for in a session does (Saves.reds, on the
// tick). It never writes the host's world into the guest's save.
enum class GuestSave : std::uint8_t {
  Game = 0,       // no longer a guest in a session: nothing of ours
  Character = 1,  // the host's world: our V's record written whole now, the world never
  Checkpoint = 2, // our own world (host_world off, or no join's save): leave, save, join again
  JoinSaving = 3, // the join's save of our own world is on its way (or a waiting record is
                  // being given before the host's world): said, nothing done
  Underway = 4,   // an exit or a checkpoint is under way: it saves already
  NoRejoin = 5,   // our own world, a session we cannot join again by itself: said
  Blocked = 6,    // our own world, no leave now (a car, combat, a scene): said why
};
// guest: in a session, not its host; overlay: the host's world applies
// (Home::Overlay); home: the trip home's step; underway: an exit or a
// checkpoint; rejoinable: the session was joined by a choice we can make
// again; blocked: a checkpoint cannot begin now (TandemSystem.CheckpointBlocker).
GuestSave GuestSaveOf(bool guest, bool overlay, HomeStep home, bool underway, bool rejoinable,
                      bool blocked);
const char *NameOf(GuestSave save);
} // namespace tandem::progress
