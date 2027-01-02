// What redscript can call: `TandemNative` static functions and the
// `TandemEvent` struct. Declared on the script side in scripts/tandem/Natives.reds:
// keep the two in sync. All of these run on the game thread, but HookRan,
// OnGameThread (threads.hpp) and LoadingSign, which any thread calls.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "addresses.hpp"
#include "clipboard.hpp"
#include "combat.hpp"
#include "degradations.hpp"
#include "engine/access.hpp"
#include "engine/animation.hpp"
#include "engine/armtint.hpp"
#include "engine/boundary.hpp"
#include "engine/guards.hpp"
#include "engine/hooks.hpp"
#include "engine/look.hpp"
#include "engine/lookkind.hpp"
#include "engine/ownlook.hpp"
#include "engine/partsguard.hpp"
#include "engine/physics.hpp"
#include "engine/pose.hpp"
#include "engine/posescan.hpp"
#include "engine/posestream.hpp"
#include "engine/radio_song.hpp"
#include "engine/rarity.hpp"
#include "engine/record_watch.hpp"
#include "engine/trace.hpp"
#include "engine/variants.hpp"
#include "engine/weather.hpp"
#include "file_work.hpp"
#include "log.hpp"
#include "mods.hpp"
#include "observer.hpp"
#include "perf.hpp"
#include "recording.hpp"
#include "runtime.hpp"
#include "shared_loot.hpp"
#include "story.hpp"
#include "threads.hpp"

#include "tandem/campaigns.hpp"
#include "tandem/devices.hpp"
#include "tandem/lipsync.hpp"
#include "tandem/mods.hpp"
#include "tandem/movement.hpp"
#include "tandem/names.hpp"
#include "tandem/puppet_rules.hpp"
#include "tandem/regions.hpp"
#include "tandem/session.hpp"
#include "tandem/weather.hpp"

#include <RedLib.hpp>

#include <windows.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <format>
#include <fstream>

namespace tandem::plugin {
namespace {
// A device as a script names it, checked: a placed entity, a known status,
// known state bits (anything else is a script bug, never sent).
std::optional<proto::DeviceState> DeviceOf(Red::EntityID entity, Red::CName cls,
                                           std::int32_t status, std::int32_t flags,
                                           std::int32_t value) {
  if (!entity.hash || !cls.hash || status < proto::kDeviceDisabled || status > proto::kDeviceOn ||
      flags < 0 || (flags & ~static_cast<std::int32_t>(proto::kDeviceStateBits)) != 0)
    return std::nullopt;
  return proto::DeviceState{.entity = entity.hash,
                            .cls = cls.hash,
                            .status = static_cast<std::int8_t>(status),
                            .flags = static_cast<std::uint16_t>(flags),
                            .value = value};
}

proto::Body BodyOf(std::int32_t body) {
  switch (body) {
  case 1:
    return proto::Body::Female;
  case 2:
    return proto::Body::Male;
  default:
    return proto::Body::Unknown;
  }
}

// A shape's regions and targets by name, for the log.
std::string ShapeText(const std::vector<proto::ShapePart> &shape) {
  std::string text;
  for (const auto &part : shape)
    text += std::format("{}{} {}", text.empty() ? "" : ", ", Red::CName(part.region).ToString(),
                        Red::CName(part.target).ToString());
  return text.empty() ? "the default" : text;
}

// When our V's player state machine last said a scene's animation plays on
// it (SceneAnimationSeen, from its ForceIdle state's checks, a job thread),
// steady clock milliseconds; 0: never.
std::atomic<std::int64_t> g_sceneAnimationSeenMs{0};

std::int64_t SteadyMs() {
  return std::chrono::duration_cast<std::chrono::milliseconds>(
             std::chrono::steady_clock::now().time_since_epoch())
      .count();
}
} // namespace

struct TandemEvent {
  std::int32_t kind{};
  std::uint32_t player{};
  Red::CString name;
  std::int32_t body{};
};

struct TandemShot {
  std::uint32_t player{};
  bool left{};
  std::int32_t effect{};
};

// What kind of thing a record we send is (proto::RecordHint): the game's
// own enum names (Mods.reds), so a game without the record shows a
// similar vanilla one (docs/architecture/mod-compat.md).
struct TandemRecordHint {
  Red::CName type;     // gamedataItemType, gamedataVehicleType, gamedataNPCType
  Red::CName tag;      // gamedataItemCategory; an NPC's gender
  std::int32_t size{}; // a vehicle's seats
};

namespace {
proto::RecordHint HintOf(const TandemRecordHint &hint) {
  return {.type = hint.type.hash,
          .tag = hint.tag.hash,
          .size = static_cast<std::uint8_t>(std::clamp(hint.size, 0, 255))};
}
} // namespace

// Plain fields only: Vector4 and Quaternion are 16-byte aligned, the script
// VM aligns struct locals to 8, and the zeroing movaps then faults (a crash
// that Proton's crash handler turns into a frozen game, 2026-11-18).
struct TandemNpcEvent {
  std::int32_t kind{}; // 1 spawn, 2 gone
  std::uint32_t npc{};
  Red::TweakDBID record;
  Red::CName appearance;
  float x{}, y{}, z{};
  float i{}, j{}, k{}, r{1.f}; // orientation quaternion
  std::int32_t reason{};
  std::uint32_t player{}; // 3 hit: who
  float amount{};         // 3 hit: damage; 4 health: fraction 0..1
  std::int32_t flags{};   // 3 hit: proto::kHit*; 2 gone: proto::kGone* flags
  float dx{}, dy{}, dz{}; // 3 hit: its direction (x, y, z: where it landed)
  // 5 effect: who put it, as a strike names its striker (flags: kStrikeBy*)
  std::uint32_t attacker{};
  std::uint64_t source{};
};
static_assert(alignof(TandemNpcEvent) <= 8, "the script VM aligns struct locals to 8");

// The co-op menu's view of the session (Runtime::SessionStatus).
struct TandemStatus {
  std::int32_t role{};  // the chosen session: 0 off, 1 host, 2 join
  std::int32_t state{}; // SessionStatus::State (0 off .. 5 failed)
  Red::CString address; // join: the host's address
  std::int32_t port{};
  std::uint32_t you{};
  std::uint32_t host{};
  std::int32_t players{};
  std::int32_t pingMs{}; // guest: to the host; -1 unknown
  Red::CString detail;   // why the last session ended, or failed
  bool fromMenu{};       // chosen in the co-op menu (else tandem.ini)
  Red::CString joinCode; // join: the code ("K7Q-2M9"), "" by address
  Red::CString hostId;   // join: a recent host's ID, joined by it; "" else
};

struct TandemPlayer {
  std::uint32_t id{};
  Red::CString name;
  std::int32_t pingMs{}; // our link to them; -1: unknown, or ourselves
  bool host{};
  bool you{};
};

// A host this game joined (recent.txt): by address, or by a join code.
struct TandemHost {
  Red::CString address; // "" for a join code
  std::int32_t port{};
  Red::CString name;
  Red::CString code;   // its last join code ("K7Q-2M9"), "" by address
  Red::CString key;    // what campaigns.txt knows it by (campaigns::HostOf...)
  Red::CString hostId; // its host ID on the relay, once it said it; "" else
};
// Guest: one of the host's NPCs hit our V (proto::PlayerHit). Plain fields,
// as above.
struct TandemPlayerHit {
  std::uint32_t npc{}; // the attacker as the host shares it (0: not shared)
  float physical{}, thermal{}, electric{}, chemical{};
  std::int32_t attackType{}; // gamedataAttackType
  std::int32_t flags{};      // proto::kHit*
  float pierce{};            // the attacker's armour penetration
  float x{}, y{}, z{};       // where it landed
  float dx{}, dy{}, dz{};    // its direction
  Red::TweakDBID attack;     // attack record
  Red::TweakDBID weapon;     // the NPC's weapon item record
};
static_assert(alignof(TandemPlayerHit) <= 8, "the script VM aligns struct locals to 8");
// Guest: one of the host's NPCs fires at our V (proto::NpcShotAt); our game
// fires it from the proxy. `boost` x `factor` for `boostSeconds`, then
// `factor`: the projectile's speed, so it catches up with the host's
// timeline (TimeBubbles::ShotCatchUp). Plain fields, as above.
struct TandemShotAt {
  std::uint32_t npc{};
  Red::TweakDBID attack; // 0: the weapon's own
  Red::TweakDBID weapon;
  float tbh{};
  std::int32_t trigger{}; // gamedataTriggerMode
  float factor{};
  float boost{};
  float boostSeconds{};
  std::int32_t flags{}; // proto::kShotAt*
};
static_assert(alignof(TandemShotAt) <= 8, "the script VM aligns struct locals to 8");
// Host: a guest's game says a shot it simulated hit its V (proto::ShotHit).
struct TandemShotHit {
  std::uint32_t player{};
  std::uint32_t npc{};
  float x{}, y{}, z{};    // where it landed
  float dx{}, dy{}, dz{}; // its direction
};
static_assert(alignof(TandemShotHit) <= 8, "the script VM aligns struct locals to 8");
// Host: a guest's V made a noise (proto::Noise), for our NPCs to hear.
struct TandemNoise {
  std::uint32_t player{};
  std::int32_t stim{}; // gamedataStimType
  float radius{};      // 0: the stimulus's own
  bool propagation{};
};
static_assert(alignof(TandemNoise) <= 8, "the script VM aligns struct locals to 8");
// Quickhacks (scripts/tandem/Hacks.reds); plain fields, as above.
struct TandemHackEvent {
  std::int32_t kind{}; // HackEvent::Kind
  std::uint32_t npc{};
  std::uint32_t player{};
  Red::TweakDBID action; // ObjectAction record; 3 status: the status effect record
  std::int32_t state{};  // 2: proto::HackStep; 3: applied; 5, 6: proto::CarHack
  std::int32_t flags{};  // 1: proto::kUpload*; 4: proto::kPlayerHack*; 6: 1 ours
  float seconds{};
};
static_assert(alignof(TandemHackEvent) <= 8, "the script VM aligns struct locals to 8");
// An NPC's new speed in the time bubbles (tandem/timebubble.hpp): its
// factor, 1 when it is out of every bubble.
struct TandemTimeChange {
  std::uint32_t npc{};
  float factor{};
};

// How the others' bubbles slow our game (sync::TimeBubbles::Slowing).
struct TandemSlowing {
  float world{1.f};
  float ourV{1.f};
  std::uint32_t by{};
};

Red::DynArray<std::uint32_t> Players(const std::vector<proto::PlayerId> &players) {
  Red::DynArray<std::uint32_t> out;
  for (const auto player : players)
    out.EmplaceBack(player);
  return out;
}

Red::DynArray<TandemTimeChange> ToScript(const std::vector<sync::TimeBubbles::Change> &changes) {
  Red::DynArray<TandemTimeChange> out;
  for (const auto &change : changes)
    out.EmplaceBack(TandemTimeChange{change.npc, change.factor});
  return out;
}
// Fast travel together (scripts/tandem/Travel.reds). Plain fields, as above.
struct TandemRegroup {
  std::int32_t kind{}; // 1 an offer to come to `player`, 2 their answer to our offer
  std::uint32_t player{};
  std::uint32_t offer{};
  std::int32_t reason{};  // proto::RegroupReason
  Red::TweakDBID point;   // the fast travel point `player` is at (invalid: none)
  std::uint64_t marker{}; // its marker node's hash (NodeRefOf; 0: none)
  float x{}, y{}, z{};    // where `player` stands
  float yaw{};            // radians, 0 = facing +Y
  Red::CString label;     // shown with the prompt; may be empty
  bool accepted{};        // 2: the answer
};
static_assert(alignof(TandemRegroup) <= 8, "the script VM aligns struct locals to 8");

// Grapples, takedowns, finishers and carried bodies (Takedowns.reds). Plain
// fields only, like TandemNpcEvent.
struct TandemNpcAction {
  std::int32_t kind{}; // 1 a guest's request (host), 2 the host's answer, 3 who holds, 4 cue
  std::uint32_t npc{};
  std::uint32_t player{}; // 1: who asks; 3: the holder (0: released); 4: us
  std::int32_t action{};  // 1, 2: proto::NpcActionKind; 3: proto::NpcHoldKind; 4: proto::NpcCueKind
  Red::CName name;
  Red::TweakDBID record; // the item, as a TweakDB id (finisher: weapon)
  Red::EntityID entity;  // the item, as an entity id (dispose: the container)
  float amount{};
  float dx{}, dy{}, dz{}; // throw: the impulse
  bool accepted{};        // 2
  std::int32_t reason{};  // 2: proto::kRefused*
};
static_assert(alignof(TandemNpcAction) <= 8, "the script VM aligns struct locals to 8");
// Loot (scripts/tandem/Loot.reds): one stack of a shared world item lying
// in the world (1), or who picked up a stack (2). Plain fields only, as above.
struct TandemLootEvent {
  // 1 a stack of a world item, 2 a stack taken, 3 an important item another
  // player got (id 0), 4 (guest) one on the host's corpse of NPC `id`
  std::int32_t kind{};
  std::uint32_t id{};
  std::uint32_t player{}; // 1: the dropper; 2: who has it (0: nobody, it was gone)
  std::uint32_t token{};  // 1: the dropper's own number for it
  std::int32_t stack{};
  std::int32_t stacks{}; // 1: how many stacks the item has
  Red::TweakDBID record;
  std::uint32_t seed{};
  std::int32_t quantity{}; // 1: 0 when already taken
  float x{}, y{}, z{};     // 1: where it lies
  Red::EntityID machine;   // 1: the vending machine that dropped it (none: a V's bag)
};
static_assert(alignof(TandemLootEvent) <= 8, "the script VM aligns struct locals to 8");
// Devices (scripts/tandem/Devices.reds): the session's word on a device, a
// guest's question or request about one, or the record being sent again.
// Plain fields only, as above.
struct TandemDeviceEvent {
  // 1 (guest) the host's word, 2 (host) a guest asks what it is, 3 (host) a
  // guest made it this, 4 (guest) the host sends its record again
  std::int32_t kind{};
  Red::EntityID entity;
  Red::CName cls;         // its persistent state's class
  std::int32_t status{};  // EDeviceStatus
  std::int32_t flags{};   // proto::kDevice* state bits
  std::int32_t value{};   // floor, station, security state (-1: none)
  std::uint32_t player{}; // 1: who changed it last (0: the world); 2, 3: who asks
  bool quiet{};           // 1: a record to set, not a change to play
};
static_assert(alignof(TandemDeviceEvent) <= 8, "the script VM aligns struct locals to 8");

// Breach Protocol (scripts/tandem/Breach.reds): another player's breach for
// our game to apply (kind 1), or the host's answer to ours (kind 2). Its
// daemons and traps: BreachPrograms / BreachTraps with its index. Plain
// fields only, as above.
struct TandemBreachEvent {
  std::int32_t kind{};
  std::int32_t index{};   // 1: into the last TakeBreachEvents' daemons
  std::uint32_t player{}; // 1: the breacher; 2: who breached it (granted: us)
  Red::EntityID entity;   // the access point (0: none)
  Red::CName cls;         // its persistent state's class
  std::uint32_t npc{};    // the NPC breached through the quickhack (0: none)
  std::int32_t flags{};   // proto::kBreach*
  std::int32_t verdict{}; // 2: proto::BreachVerdict (0 granted)
};
static_assert(alignof(TandemBreachEvent) <= 8, "the script VM aligns struct locals to 8");

// A won breach of ours the host has settled (devices::BreachHolds): paid,
// or refused and by whom.
struct TandemBreachDecision {
  std::int32_t hold{};
  bool paid{};
  std::uint32_t player{}; // refused: who breached it first (0: the host's world)
  bool answered{};        // false: nobody answered (the hold ran out, the session ended)
};
static_assert(alignof(TandemBreachDecision) <= 8, "the script VM aligns struct locals to 8");

// Down and out (scripts/tandem/Revive.reds): someone reviving our V.
struct TandemReviveEvent {
  std::uint32_t player{}; // the reviver
  std::int32_t step{};    // proto::ReviveStep: 0 start, 1 cancel, 2 done
};
static_assert(alignof(TandemReviveEvent) <= 8, "the script VM aligns struct locals to 8");

// A host NPC's animation state (proto::NpcAnim), for NpcAnims.reds.
struct TandemNpcAnim {
  std::uint32_t npc{};
  std::int32_t highLevel{}; // gamedataNPCHighLevelState
  std::int32_t upperBody{}; // gamedataNPCUpperBodyState
  std::int32_t stance{};    // gamedataNPCStanceState
  std::int32_t flags{};     // proto::kNpcAnim*
  Red::TweakDBID weapon;
  std::uint32_t target{}; // a player id, or 0x10000 + an NPC id (0: nobody)
  std::uint64_t workspot{};
  std::int32_t workspotEntry{};
  Red::CName workspotAnim;
  Red::CName aiEvent;   // a boss's last AI event to its components (bosses.md)
  std::int32_t aiSeq{}; // its count, 1 to 255 (0: none yet)
};
static_assert(alignof(TandemNpcAnim) <= 8, "the script VM aligns struct locals to 8");

// One shot of a host NPC (proto::NpcShot).
struct TandemNpcShot {
  std::uint32_t npc{};
  std::int32_t effect{}; // gamedataFxAction
  float x{}, y{}, z{};   // where it went (zero: unknown)
};

Red::Quaternion ToQuaternion(const proto::Quat &q) { return {q.i, q.j, q.k, q.r}; }
float YawOfQuaternion(const Red::Quaternion &q) { return sync::YawOf({q.i, q.j, q.k, q.r}); }

struct TandemNative : Red::IScriptable {
  // A session is chosen (tandem.ini's role, or the co-op menu's choice).
  static bool IsConfigured() { return Runtime::Get().ChosenRole() != Config::Role::Off; }

  static bool IsStarted() { return Runtime::Get().Started(); }

  // The local V is in a loaded game: start the chosen session (once).
  static void Start(std::int32_t body) { Runtime::Get().Start(BodyOf(body)); }

  static void Stop() { Runtime::Get().Stop(); }

  // ---- the co-op menu (scripts/tandem/Coop.reds) ----
  // Each picks the next session and stops a running one; TandemSystem starts
  // the new one when a game is loaded (at once in game, else at the load).

  // Host on this UDP port (0: tandem.ini's).
  static bool StartHost(std::int32_t port) {
    auto &runtime = Runtime::Get();
    const auto chosen =
        port > 0 && port < 65536 ? static_cast<std::uint16_t>(port) : runtime.config.port;
    runtime.Choose({.role = Config::Role::Host, .port = chosen, .fromMenu = true});
    return true;
  }

  // Join "address" or "address:port" (port 0: tandem.ini's). False: not an address.
  static bool Join(Red::CString address, std::int32_t port) {
    auto &runtime = Runtime::Get();
    const auto fallback =
        port > 0 && port < 65536 ? static_cast<std::uint16_t>(port) : runtime.config.port;
    const auto target = hosts::Parse(address.c_str(), fallback);
    if (!target) {
      log::Warn("co-op: \"{}\" is not an address to join", address.c_str());
      return false;
    }
    runtime.Choose({.role = Config::Role::Join,
                    .address = target->address,
                    .port = target->port,
                    .fromMenu = true});
    return true;
  }

  // "address" or "address:port" as the menu would join it (port 0: tandem.ini's);
  // an empty address: not one.
  static TandemHost ParseAddress(Red::CString text) {
    const auto target = hosts::Parse(text.c_str(), Runtime::Get().config.port);
    if (!target)
      return {};
    TandemHost host;
    host.address = Red::CString(target->address.c_str());
    host.port = target->port;
    host.key = Red::CString(campaigns::HostOfAddress(target->address, target->port).c_str());
    return host;
  }

  // Why ParseAddress refuses it: "" (it does not), "empty", "port", "name",
  // "ipv6" (hosts::Problem).
  static Red::CString AddressProblem(Red::CString text) {
    const auto checked = hosts::Check(text.c_str(), Runtime::Get().config.port);
    return Red::CString(std::string(hosts::ProblemWord(checked.problem)).c_str());
  }

  // No session (until the next choice, or tandem.ini's at the main menu).
  static void Leave() { Runtime::Get().Choose({.role = Config::Role::Off, .fromMenu = true}); }

  // The co-op menu's join (after Join / JoinByCode): our V goes beside the
  // host at the first welcome, without a prompt (Travel.reds); Arriving
  // reads it, TakeArrival takes it once (the welcome, game thread).
  static void ChooseArrival() { Runtime::Get().ChooseArrival(); }
  static bool Arriving() { return Runtime::Get().Arriving(); }
  static bool TakeArrival() { return Runtime::Get().TakeArrival(); }

  // A guest in the host's world whose line is lost, waiting for it in place:
  // seconds left (0: not waiting) and the host's name (session.md, "Coming
  // back by itself"). Game thread.
  static float WaitingLeft() {
    return Story::Get().HostWorldUsed() ? Runtime::Get().WaitingLeft() : 0.f;
  }
  static bool Waiting() { return WaitingLeft() > 0.f; }
  // ...with our V down or out: not for long (sessionrules::ComeBack::Lies).
  static void WaitingDown() { Runtime::Get().ComeBackLying(); }
  static Red::CString WaitingFor() { return Red::CString(Runtime::Get().WaitingFor().c_str()); }

  // tandem.ini's choice again (the main menu: a menu choice was for the game left).
  static void ResetChoice() {
    if (Runtime::Get().Choice().fromMenu)
      Runtime::Get().ResetChoice();
  }

  static TandemStatus SessionStatus() {
    auto &runtime = Runtime::Get();
    const auto choice = runtime.Choice();
    const auto status = runtime.Status();
    TandemStatus out;
    out.role = static_cast<std::int32_t>(choice.role);
    out.state = static_cast<std::int32_t>(status.state);
    out.address = Red::CString(choice.address.c_str());
    out.port = choice.port;
    out.you = status.you;
    out.host = status.host;
    out.players = static_cast<std::int32_t>(status.players.size());
    out.pingMs = -1;
    for (const auto &player : status.players)
      if (player.id == status.host && status.host != status.you)
        out.pingMs = player.pingMs;
    out.detail = Red::CString(status.detail.c_str());
    out.fromMenu = choice.fromMenu;
    out.joinCode =
        Red::CString(choice.joinCode.empty() ? "" : net::DisplayJoinCode(choice.joinCode).c_str());
    out.hostId = Red::CString(choice.hostId.c_str());
    return out;
  }

  static Red::DynArray<TandemPlayer> SessionPlayers() {
    const auto status = Runtime::Get().Status();
    Red::DynArray<TandemPlayer> out;
    for (const auto &player : status.players)
      out.EmplaceBack(TandemPlayer{player.id, Red::CString(player.name.c_str()), player.pingMs,
                                   player.id == status.host, player.id == status.you});
    return out;
  }

  static Red::DynArray<TandemHost> RecentHosts() {
    Red::DynArray<TandemHost> out;
    for (const auto &recent : Runtime::Get().RecentHosts()) {
      TandemHost host;
      host.name = Red::CString(recent.name.c_str());
      if (recent.code.empty()) {
        host.address = Red::CString(recent.target.address.c_str());
        host.port = recent.target.port;
      } else {
        host.code = Red::CString(net::DisplayJoinCode(recent.code).c_str());
      }
      host.hostId = Red::CString(recent.hostId.c_str());
      host.key = Red::CString(hosts::KeyOf(recent).c_str());
      out.EmplaceBack(host);
    }
    return out;
  }

  // What campaigns.txt knows the host of the menu's target by (a join code
  // as typed, or "address:port"): hosts::KeyOfTarget ("" none).
  static Red::CString HostKeyOf(Red::CString target) {
    return Red::CString(hosts::KeyOfTarget(Runtime::Get().RecentHosts(), target.c_str()).c_str());
  }

  // Where friends reach this game: its IPv4 addresses, the main one first.
  static Red::DynArray<Red::CString> LocalAddresses() {
    Red::DynArray<Red::CString> out;
    for (const auto &address : plugin::LocalAddresses())
      out.EmplaceBack(Red::CString(address.c_str()));
    return out;
  }

  static std::int32_t DefaultPort() { return Runtime::Get().config.port; }

  // ---- compatibility and bug reports (tandem/compat.hpp, report.hpp) ----
  // Why co-op is off (the game's version, a missing or old mod), one
  // sentence each; empty: it is not.
  static Red::DynArray<Red::CString> CompatProblems() {
    Red::DynArray<Red::CString> out;
    if (Runtime::Get().Blocked())
      for (const auto &problem : Runtime::Get().Problems())
        out.EmplaceBack(problem.c_str());
    return out;
  }

  // Phantom Liberty as the game's own menus know it (Coop.reds asks
  // inkISystemRequestsHandler): 1 enabled, 2 owned but not installed or
  // not enabled, 3 not owned. Without it co-op is off (CompatProblems).
  static void SetExpansion(std::int32_t state) {
    if (state >= 1 && state <= 3)
      Runtime::Get().SetExpansion(static_cast<compat::Expansion>(state));
  }

  // What differs between our game and the other players' (their tandem
  // build, its files, their other mods), this session or the last.
  static Red::DynArray<Red::CString> CompatWarnings() {
    Red::DynArray<Red::CString> out;
    for (const auto &line : Runtime::Get().Differences())
      out.EmplaceBack(line.c_str());
    return out;
  }

  // Writes the bug report zip; where it is (from the game's folder), or
  // "" when it could not be written (the log says why).
  static Red::CString WriteReport() {
    std::string error;
    return Red::CString(Runtime::Get().WriteReport(error).c_str());
  }

  // ---- the recorder (recording.hpp), whatever the role ----
  // tandem.ini's recorder (or the co-op menu's switch) is on. Co-op off (a
  // startup problem, no Phantom Liberty) keeps it off: tandem does nothing.
  static bool RecorderOn() {
    return !Runtime::Get().Blocked() && plugin::Recording::Get().Enabled();
  }
  // Recording now (on, a game loaded, no error).
  static bool Recording() { return plugin::Recording::Get().Active(); }
  static bool RecorderPose() { return Runtime::Get().config.recorderPose; }
  // The streams our senders run for it now with no session (record::kSolo*
  // bits; 0 in a session or when not recording). Any thread.
  static std::uint32_t RecorderStreams() { return plugin::Recording::Get().SoloStreams(); }
  // A game is loaded / its world is gone.
  static void RecorderStart(std::int32_t body) {
    if (!Runtime::Get().Blocked())
      plugin::Recording::Get().GameLoaded(BodyOf(body));
  }
  static void RecorderLeft() { plugin::Recording::Get().GameLeft(); }
  // Around the scripts' recording work of a frame (its cost, per segment).
  static void RecorderTick(bool begin) {
    if (begin)
      plugin::Recording::Get().TickBegin();
    else
      plugin::Recording::Get().TickEnd();
  }
  static void RecorderCut() { plugin::Recording::Get().Cut(); }
  static void RecorderSet(bool on) {
    if (!on || !Runtime::Get().Blocked())
      plugin::Recording::Get().SetEnabled(on);
  }

  // ---- the settings page (Coop.reds): tandem.ini's keys, saved there ----
  static Red::CString Setting(Red::CString key) {
    return Red::CString(Runtime::Get().SavedSetting(key.c_str()).c_str());
  }
  static bool SetSetting(Red::CString key, Red::CString value) {
    return Runtime::Get().ChangeSetting(key.c_str(), value.c_str());
  }
  // The co-op menu asks for a name once a game run while it is the default.
  static bool NameToAsk() { return Runtime::Get().NameToAsk(); }
  static void NameAsked(bool asked) { Runtime::Get().NameAsked(asked); }
  // Why a typed name would be refused ("": it would not).
  static Red::CString NameProblem(Red::CString typed) {
    return Red::CString(std::string(names::Problem(typed.c_str())).c_str());
  }
  static Red::CString RecorderStatus() {
    return Red::CString(plugin::Recording::Get().Status().c_str());
  }

  // ---- the observer (observer.hpp, docs/architecture/observer.md) ----
  // tandem.ini observer = on.
  static bool ObserverOn() { return Observer::On(); }
  // Game thread, once a second in a session: the district our V is in.
  static void ObserveDistrict(Red::CString name) { Observer::Get().District(name.c_str()); }
  // cmd observer [status] | observer capture [REASON] | observer summary:
  // the answer in the log.
  static void ObserverCommand(Red::CString text) {
    const std::string command = text.c_str();
    if (command.starts_with("observer capture")) {
      auto reason = command.substr(std::string_view("observer capture").size());
      if (!reason.empty() && reason.front() == ' ')
        reason.erase(0, 1);
      Observer::Get().Capture(reason);
      log::Always("observer: capture asked for{}", Observer::On() ? "" : " (observer off)");
    } else if (command == "observer summary") {
      Observer::Get().SummaryNow("asked for");
    }
    log::Always("{}", Observer::Get().Status());
  }

  static void SendLocalState(Red::Vector4 position, Red::Quaternion orientation,
                             Red::Vector4 velocity, std::int32_t locomotion, std::int32_t flags) {
    proto::PlayerState state;
    state.position = {position.X, position.Y, position.Z};
    state.orientation = {orientation.i, orientation.j, orientation.k, orientation.r};
    state.velocity = {velocity.X, velocity.Y, velocity.Z};
    state.stance = static_cast<std::uint8_t>(locomotion);
    state.flags = static_cast<std::uint16_t>(flags);
    Runtime::Get().SubmitLocal(state);
  }

  static Red::DynArray<TandemEvent> TakeEvents() {
    Runtime::Get().NoteGameFrame();
    Observer::Get().Frame();
    Red::DynArray<TandemEvent> out;
    for (auto &event : Runtime::Get().TakeEvents())
      out.EmplaceBack(TandemEvent{static_cast<std::int32_t>(event.kind), event.player,
                                  Red::CString(event.name.c_str()),
                                  static_cast<std::int32_t>(event.body)});
    return out;
  }

  static void RegisterPuppet(std::uint32_t player, Red::EntityID id) {
    Runtime::Get().RegisterPuppet(player, id.hash);
    // A new body: no look of an earlier entity of that id is its own.
    engine::ForgetLook(id.hash);
    engine::ForgetOwnLook(id.hash);
    if (player >= kNpcPuppetBase)
      log::Debug("puppet for player {} is entity {:x}", player, id.hash);
    else
      log::Info("puppet for player {} is entity {:x}", player, id.hash);
  }

  // An NPC proxy's hold (a seat, a bench) goes with it: its id may be a
  // real NPC of ours next (a hand-over), or never used again.
  static void UnregisterPuppet(std::uint32_t player) {
    Runtime::Get().UnregisterPuppet(player);
    if (player >= kNpcPuppetBase)
      Runtime::Get().HoldPuppet(player, false);
  }

  // Puppet slots free now (Npcs.reds SlotFor: a proxy's body without one
  // waits, or takes an idle proxy's).
  static std::int32_t PuppetRoom() { return Runtime::Get().PuppetRoom(); }

  // The engine offered this puppet a movement controller since the last ask.
  static bool WantsController(std::uint32_t player) {
    return Runtime::Get().TakeControllerRequest(player);
  }

  static bool AttachController(std::uint32_t player, Red::Handle<Red::ent::Entity> entity) {
    return engine::AttachController(player, entity);
  }

  // Whose movement controller is on this body: 0 none, 1 ours, 2 + the type of
  // the game's (engine/hooks.hpp).
  static std::int32_t BodyDriver(Red::Handle<Red::ent::Entity> entity) {
    return engine::BodyDriver(entity);
  }

  // The controller asked for this puppet's body to be teleported to where
  // the player is drawn (it could not take it there): once per request.
  static bool TakeSnap(std::uint32_t player) { return Runtime::Get().TakeSnap(player); }

  // How the remote player moves as of the drawn moment (tandem/movement.hpp
  // Placement: 0 ground, 1 air, 2 climb, 3 ladder, 4 swim, 5 platform, 6 down).
  static std::int32_t RemotePlacement(std::uint32_t player) {
    return static_cast<std::int32_t>(movement::PlacementOf(Runtime::Get().ViewOf(player).flags));
  }

  // Our V's player state machine says a scene's animation plays on it
  // (StateGameScriptInterface.IsSceneAnimationActive, Movement.reds): only
  // stores the time, so a job thread may call it.
  static void SceneAnimationSeen() { g_sceneAnimationSeenMs.store(SteadyMs()); }

  // A scene's animation plays on our V: said within the last 0.3 s (the
  // state machine asks every frame while V is held by it; any way out of
  // that state, a forced one too, stops the saying).
  static bool SceneAnimation() {
    const auto seen = g_sceneAnimationSeenMs.load();
    return seen != 0 && SteadyMs() - seen < 300;
  }

  // That player's puppet plays the engine's entry or exit of a seat
  // (Seats.reds): its pose stream off meanwhile.
  static void SeatMoving(std::uint32_t player, bool moving) {
    Runtime::Get().SeatMoving(player, moving);
  }
  // Host clock of the newest pose heard of that player (0: none).
  static std::uint64_t RemotePoseUs(std::uint32_t player) {
    return Runtime::Get().NewestPoseUs(player);
  }

  // Where a remote player is drawn now (spawn position, debug).
  static Red::Vector4 RemotePosition(std::uint32_t player) {
    const auto view = Runtime::Get().ViewOf(player);
    return {view.position.x, view.position.y, view.position.z, view.valid ? 1.f : 0.f};
  }

  static float RemoteYaw(std::uint32_t player) { return Runtime::Get().ViewOf(player).yaw; }
  // How fast it is drawn moving over the ground (m/s, smoothed).
  static float RemoteSpeed(std::uint32_t player) { return Runtime::Get().ViewOf(player).speed; }

  // The remote player's gamePSMLocomotionStates value, as of the drawn moment.
  static std::int32_t RemoteStance(std::uint32_t player) {
    return Runtime::Get().ViewOf(player).stance;
  }

  static Red::CString PuppetRecord(std::int32_t body) {
    const auto &config = Runtime::Get().config;
    return Red::CString(BodyOf(body) == proto::Body::Male ? config.puppetMale.c_str()
                                                          : config.puppetFemale.c_str());
  }

  static bool IsProbe() { return Runtime::Get().config.probe; }

  // Locomotion clip lengths of an entity's rig, for the probe: -1 = no clip.
  static Red::CString ClipLengths(Red::Handle<Red::ent::Entity> entity) {
    if (!entity)
      return "no entity";
    engine::AnimationDriver driver;
    driver.Attach(entity.GetPtr());
    std::string out;
    for (const char *clip : {"walk_0", "jog_0", "sprint_0"})
      out += std::format("{} {:.2f} ", clip, driver.ClipLength(clip));
    driver.Detach();
    return Red::CString(out.c_str());
  }

  // Dress a puppet in a customization state's look (V's templates have no
  // meshes of their own). Answers the number of appearance keys (0: it wears
  // a look already, this one or another: a body is on), -1 = failed.
  static std::int32_t ApplyLook(Red::Handle<Red::ent::Entity> entity,
                                Red::Handle<Red::game::ui::ICharacterCustomizationState> state,
                                bool male) {
    return WornOr(engine::ApplyLook(entity, state, male));
  }
  // A stand-in is asked for a body: one that wears a look has one.
  static std::int32_t WornOr(std::int32_t keys) {
    return keys == puppets::kLookWearsAnother ? 0 : keys;
  }

  // Engine access (engine/access.hpp): whether one feature is on in this
  // game (false too before the first frame's check), the features that are
  // off ("" when none), and the startup line, for `cmd engine`.
  static bool EngineOn(Red::CString feature) { return engine::FeatureIsOn(feature.c_str()); }
  static Red::CString EngineOff() { return Red::CString(engine::FeaturesOff().c_str()); }
  static Red::CString EngineReport() { return Red::CString(engine::AccessSummary().c_str()); }

  // A command for the running game (tools/game.sh cmd): the first line of
  // tandem.cmd, which is then removed. Empty when there is none. Taken from
  // the file thread's queue (file_work.hpp): no file work here, on the game
  // thread (a stat every frame before, in every game).
  static Red::CString TakeCommand() {
    const auto line = filework::TakeCommand();
    if (line.empty())
      return {};
    // (The test pilot's heartbeat comes every second: not logged.)
    if (line != "pilot beat")
      log::Info("command: {}", line);
    // Golden traces (engine/boundary.hpp): the plugin's own, never the
    // scripts' (the trace is of what they do).
    if (line == "golden cut" || line == "golden status") {
      log::Info("{}", line == "golden cut" ? engine::CutBoundary()
                                           : "golden: " + engine::BoundaryStatus());
      return {};
    }
    return Red::CString(line.c_str());
  }

  // A puppet built from V's template takes items as first-person ones (no
  // visible garment) unless its PuppetPS says third person: the byte NCO
  // found at +0x72, set before anything is equipped. Checked against the
  // runtime class first (type and size measured on 2.5).
  static bool MarkThirdPerson(Red::Handle<Red::ent::Entity> entity) {
    // gameObject.persistentState by its RTTI offset, gamePuppetPS by name:
    // no hand offsets but the one byte.
    static auto *objectClass = Red::GetClass("gameObject");
    static auto *stateClass = Red::GetClass("gamePuppetPS");
    static const auto *stateProperty =
        objectClass ? objectClass->GetProperty("persistentState") : nullptr;
    // (The byte's place is checked at the first frame: engine/access.cpp.)
    if (!engine::FeatureIsOn(engine::feature::kThirdPerson))
      return false;
    if (!entity || !stateProperty || !stateClass || !entity->GetType()->IsA(objectClass))
      return false;
    const auto &state = *reinterpret_cast<const Red::Handle<Red::ISerializable> *>(
        reinterpret_cast<const std::uint8_t *>(entity.GetPtr()) + stateProperty->valueOffset);
    if (!state || !state->GetType()->IsA(stateClass) || stateClass->GetSize() != 0x78) {
      log::Warn("third person: not a PuppetPS of the measured layout, not marked");
      return false;
    }
    auto &mark = reinterpret_cast<std::uint8_t *>(state.GetPtr())[0x72];
    const auto before = mark;
    mark = 1;
    // The byte is the game's own `GamePuppetPS.GetTpp()` (its native reads
    // +0x72 on 2.50, 0x142A1BBAC, and on 2.51, 0x141B94E10): asked once, the
    // first time, that the game reads it as third person, or the byte is
    // put back and the feature turned off.
    static bool s_proved = false;
    if (!s_proved) {
      bool tpp = false;
      if (!Red::CallVirtual(static_cast<Red::IScriptable *>(state.GetPtr()), "GetTpp", tpp) ||
          !tpp) {
        mark = before;
        engine::FeatureOff(engine::feature::kThirdPerson,
                           "gamePuppetPS.GetTpp does not read the byte at +0x72");
        return false;
      }
      s_proved = true;
      log::Info("third person: GetTpp reads the mark at +0x72");
    }
    return true;
  }

  // A proxy's body given its owner's NPC's rarity (engine/rarity.hpp;
  // gamedataNPCRarity, 9 none): -1 not done (debug line), 0 it had
  // it, 1 set, 2 set and that rarity's modifiers put on it. Game thread.
  static std::int32_t SetNpcRarity(Red::Handle<Red::ent::Entity> entity, std::int32_t rarity) {
    std::string why;
    const auto done = engine::SetRarity(entity.GetPtr(), rarity, why);
    if (done < 0 && engine::FeatureIsOn(engine::feature::kNpcRarity))
      log::Debug("npc rarity: {} not given: {}", rarity, why);
    return done;
  }

  static bool IsMirror() { return Runtime::Get().config.mirror; }
  static void MirrorPlayerTo(Red::Handle<Red::ent::Entity> entity) {
    engine::MirrorPlayerTo(entity);
  }
  static void ClearMirrors() { engine::ClearMirrors(); }

  // (probe, docs/research/pose-streaming.md step 1) the unmapped memory of
  // an entity's root animated component, to find its pose buffers: every
  // 8-byte slot of 0x130..0x2B0 that holds a readable pointer, with the first
  // floats it points at.
  static void PoseProbe(Red::Handle<Red::ent::Entity> entity) {
    static auto *animatedClass = Red::GetClass("entAnimatedComponent");
    if (!entity)
      return;
    for (const auto &component : entity->components) {
      if (!component || !component->GetType()->IsA(animatedClass) ||
          component->name != Red::CName("root"))
        continue;
      const auto *base = reinterpret_cast<const std::uint8_t *>(component.GetPtr());
      log::Info("pose probe: entity {:x} root component {} ({})", entity->entityID.hash,
                static_cast<const void *>(base), component->GetType()->GetName().ToString());
      for (std::size_t offset = 0x130; offset < 0x2B0; offset += 8) {
        const auto value = *reinterpret_cast<const std::uintptr_t *>(base + offset);
        MEMORY_BASIC_INFORMATION info{};
        const bool pointer =
            value > 0x10000 && value < 0x00007FFFFFFFFFFF && (value & 7) == 0 &&
            VirtualQuery(reinterpret_cast<const void *>(value), &info, sizeof(info)) != 0 &&
            info.State == MEM_COMMIT &&
            (info.Protect & (PAGE_READONLY | PAGE_READWRITE | PAGE_EXECUTE_READ)) != 0 &&
            (info.Protect & PAGE_GUARD) == 0;
        if (!pointer) {
          if (value != 0)
            log::Info("pose probe: +0x{:03X} = {:#x}", offset, value);
          continue;
        }
        const auto *target = reinterpret_cast<const float *>(value);
        const auto *words = reinterpret_cast<const std::uintptr_t *>(value);
        log::Info("pose probe: +0x{:03X} -> {:#x}: floats {:.3f} {:.3f} {:.3f} {:.3f} {:.3f} "
                  "{:.3f} {:.3f} {:.3f}, words {:#x} {:#x} {:#x}",
                  offset, value, target[0], target[1], target[2], target[3], target[4], target[5],
                  target[6], target[7], words[0], words[1], words[2]);
      }
      return;
    }
    log::Info("pose probe: entity {:x} has no root animated component", entity->entityID.hash);
  }

  static void PoseMark(Red::Handle<Red::ent::Entity> entity, bool diff) {
    engine::PoseMark(entity, diff);
  }
  static void PoseBones(Red::Handle<Red::ent::Entity> entity) { engine::PoseBones(entity); }
  static void PoseTree(Red::Handle<Red::ent::Entity> entity) { engine::PoseTree(entity); }
  static void PoseScan(Red::Handle<Red::ent::Entity> entity) { engine::PoseScan(entity); }

  // The pose hook (engine/pose.cpp): install, measure, and the copy experiment.
  static bool PoseHook() { return engine::InstallPoseHook(); }
  static void PoseWatch(Red::Handle<Red::ent::Entity> entity, Red::CString label,
                        std::int32_t depth) {
    engine::PoseWatch(entity, label.c_str(), depth);
  }
  static void PoseCopy(Red::Handle<Red::ent::Entity> source, Red::Handle<Red::ent::Entity> target) {
    engine::PoseCopy(source, target);
  }
  static void PoseReport() { engine::PoseReport(); }

  // Body pose streaming (engine/posestream.cpp): the local V to read, the
  // puppet that draws a player. Cheap; scripts call them twice a second.
  static void PoseSource(Red::Handle<Red::ent::Entity> entity) { engine::SetPoseSource(entity); }
  static void PoseBind(std::uint32_t player, Red::Handle<Red::ent::Entity> entity) {
    engine::BindPosePuppet(player, entity);
  }
  // (test) Our own pose drawn on this player's puppet, with no network; 0: off.
  static void PoseLoop(std::uint32_t player) {
    Runtime::Get().SetPoseLoopback(player);
    log::Info("pose stream: loopback {}", player ? std::format("to player {}", player) : "off");
  }
  static void PoseStreamReport() { engine::PoseStreamReport(); }
  static void LookVariantsReport() { engine::LookVariantsReport(); }
  static void PoseSeatedHips(std::int32_t mode) { engine::PoseSeatedHips(mode); }
  static bool PoseBlades(std::uint32_t player, Red::Handle<Red::ent::Entity> entity) {
    return engine::HoldBladesOut(player, entity);
  }
  static bool PoseSleeves(std::uint32_t player, Red::Handle<Red::ent::Entity> entity,
                          Red::Handle<Red::ent::Entity> body, bool male) {
    return engine::SlimForearms(player, entity, body, male);
  }
  static void PoseLauncher(bool drawn) { engine::PoseLauncher(drawn); }
  // Our V on a holocall, every frame of it (pose::HoldsCall): whether it goes
  // out in the call's pose. `movement`: TandemMovement.Flags.
  static bool PoseCall(bool call, std::int32_t movement, float speed, bool hands, bool combat,
                       bool mounted, std::int32_t tier, bool up, bool was) {
    const bool free = pose::HoldsCall({.call = call,
                                       .movement = static_cast<std::uint16_t>(movement),
                                       .speed = speed,
                                       .hands = hands,
                                       .combat = combat,
                                       .mounted = mounted,
                                       .tier = tier,
                                       .up = up,
                                       .was = was});
    static pose::CallTurn turn; // (the script tick's alone)
    const std::chrono::duration<double> now = std::chrono::steady_clock::now().time_since_epoch();
    const bool holds = turn.Next(was, free, now.count());
    engine::PoseCall(holds);
    return holds;
  }
  static void VehicleSmoothing(bool on) { Runtime::Get().SetVehicleSmoothing(on); }

  // Our V's look (customization keys + the clothes shown, its voice tone),
  // sent when it changes; `arms` the arms group of the arm cyberware worn
  // (puppets::ArmsGroup). Answers the number of look keys (0: the state was
  // not usable).
  static std::int32_t
  SubmitAppearance(Red::Handle<Red::game::ui::ICharacterCustomizationState> state, bool male,
                   bool voiceMale, Red::CString arms, Red::CString element,
                   std::int32_t firstColour, std::int32_t secondColour,
                   Red::DynArray<Red::TweakDBID> items, Red::DynArray<TandemRecordHint> hints) {
    proto::Appearance appearance;
    appearance.body = male ? proto::Body::Male : proto::Body::Female;
    appearance.voice = voiceMale ? proto::Body::Male : proto::Body::Female;
    appearance.look = engine::CollectLook(state, male, arms.c_str());
    appearance.shape = engine::CollectShape(state, male, arms.c_str());
    for (std::uint32_t i = 0; i < items.size(); ++i)
      if (appearance.items.size() < proto::kMaxAppearanceItems) {
        appearance.items.push_back(items[i].value);
        if (i < hints.size())
          appearance.hints.push_back(HintOf(hints[i]));
      }
    if (appearance.look.size() > proto::kMaxAppearanceKeys)
      appearance.look.resize(proto::kMaxAppearanceKeys);
    const auto drawn = puppets::DrawnArmsOf(arms.c_str());
    appearance.drawnArms = static_cast<std::uint8_t>(drawn);
    appearance.drawn = engine::CollectDrawn(
        state, male,
        {std::string(puppets::DrawnGroup(drawn)), puppets::ElementGroup(drawn, element.c_str())});
    if (drawn != puppets::DrawnArms::None)
      appearance.armColours = puppets::ArmColoursOf(firstColour, secondColour);
    // Our own look's pieces are on our disk: the check of a partner's.
    ModRecords::Get().CheckDepot(appearance.look);
    const auto keys = static_cast<std::int32_t>(appearance.look.size());
    log::Info("look: our shape: {}", ShapeText(appearance.shape));
    Runtime::Get().SubmitLocalAppearance(std::move(appearance));
    return keys;
  }

  // How many looks arrived for this player so far (0: none): a change means
  // the puppet should be dressed again.
  static std::int32_t RemoteAppearanceChanges(std::uint32_t player) {
    std::uint32_t changes = 0;
    Runtime::Get().RemoteAppearance(player, changes);
    return static_cast<std::int32_t>(changes);
  }

  // The clothes the player shows (TweakDB ids), to wear as preview items:
  // a piece our game lacks as the plain one of its slot, or left off.
  static Red::DynArray<Red::TweakDBID> RemoteItems(std::uint32_t player) {
    Red::DynArray<Red::TweakDBID> out;
    std::uint32_t changes = 0;
    if (const auto appearance = Runtime::Get().RemoteAppearance(player, changes))
      for (std::size_t i = 0; i < appearance->items.size(); ++i)
        if (const auto item = ModRecords::Get().Resolve(
                mods::Kind::Clothing, appearance->items[i],
                i < appearance->hints.size() ? appearance->hints[i] : proto::RecordHint{}, player))
          out.EmplaceBack(Red::TweakDBID(item));
    return out;
  }

  // The player's face and body on their puppet (skipped when unchanged): a
  // piece our game lacks (a modded hair, skin) is left off, the rest is theirs.
  // -2 (puppets::kLookWearsAnother): the puppet wears another look (theirs
  // before a mirror or a ripperdoc, a stand-in's) and the engine would add
  // this one to it: nothing scheduled, its body is to be built again.
  // -3 (puppets::kLookLoading): its pieces still load: asked again next tick.
  // -4 (puppets::kLookArmsOut): its arms alone are others, and a drawn arm is
  // on them: that one is put away (DrawArms), then asked again.
  static std::int32_t ApplyRemoteLook(Red::Handle<Red::ent::Entity> entity, std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto appearance = Runtime::Get().RemoteAppearance(player, changes);
    if (!appearance || appearance->look.empty())
      return -1;
    std::vector<proto::AppearanceKey> keys;
    // (Her feet apart: WearFeet.)
    for (const auto &key : puppets::SplitFeet(appearance->look, true).look)
      if (ModRecords::Get().Resolve(mods::Kind::LookPiece, key.resource, {}, player))
        keys.push_back(key);
    if (keys.empty())
      return -1;
    const auto scheduled = engine::ScheduleLook(entity, keys);
    // One that is no appearance: told as a mod's piece we lack is (once for
    // this player, with how many).
    for (const auto &key : keys)
      if (engine::LeftOff(key.resource))
        ModRecords::Get().Note(mods::Kind::LookPiece, key.resource, 0, player);
    return scheduled;
  }

  // Whether this body took nothing of our V's look as it started, its drawn
  // arms neither (engine/ownlook.hpp).
  static bool HasOwnLook(Red::Handle<Red::ent::Entity> entity) {
    return entity && engine::HasOwnLook(entity->entityID.hash);
  }

  // (tests) engine/partsguard.hpp: a body's parts that hang from no other.
  static std::int32_t LooseParts(Red::Handle<Red::ent::Entity> entity) {
    return engine::LooseParts(entity.GetPtr());
  }
  static void TestPartsStretch(std::int32_t most) { engine::TestStretch(most); }
  static Red::CString LoosePartNames(Red::Handle<Red::ent::Entity> entity) {
    return Red::CString(engine::LoosePartNames(entity.GetPtr()).c_str());
  }

  // The arm cyberware drawn in this puppet's hand (`arms`:
  // puppets::DrawnArms, 0 none), put on its body in its player's own skin and
  // style: the keys put on, 0 nothing to change, -1 none for this look or
  // failed, -2 (engine::kPartsBusy) ask again.
  static std::int32_t DrawArms(Red::Handle<Red::ent::Entity> entity, std::uint32_t player,
                               std::int32_t arms, bool male) {
    std::vector<proto::AppearanceKey> keys;
    if (arms != 0) {
      std::uint32_t changes = 0;
      const auto appearance = Runtime::Get().RemoteAppearance(player, changes);
      if (appearance)
        keys = puppets::DrawnArmsToWear(
            *appearance, male, static_cast<puppets::DrawnArms>(arms),
            [player](std::uint64_t resource) {
              return ModRecords::Get().Resolve(mods::Kind::LookPiece, resource, {}, player) != 0;
            });
      if (keys.empty())
        return -1;
    }
    return engine::ScheduleParts(entity, engine::Parts::Arms, keys);
  }

  // A woman's feet on her puppet, raised in a shoe or flat (`shod`), never
  // both: the keys put on, 0 nothing to change (a man's), -1 failed, -2 ask
  // again.
  static std::int32_t WearFeet(Red::Handle<Red::ent::Entity> entity, std::uint32_t player,
                               bool shod) {
    std::uint32_t changes = 0;
    const auto appearance = Runtime::Get().RemoteAppearance(player, changes);
    if (!appearance)
      return 0;
    return engine::ScheduleParts(entity, engine::Parts::Feet,
                                 puppets::SplitFeet(appearance->look, shod).feet);
  }

  // Whose colours the scene's styled arms are in (puppets::SceneArmColours):
  // 0 as they are, 1 a partner's to put on (ArmColour), 2 our own V's again.
  // Game thread (TandemArmColours alone).
  static std::int32_t ArmColoursStep(bool ours, bool gameSet, Red::DynArray<std::uint32_t> there) {
    std::vector<puppets::SceneArmColours::Partner> partners;
    for (const auto player : there) {
      std::uint32_t changes = 0;
      const auto appearance = Runtime::Get().RemoteAppearance(player, changes);
      partners.push_back({player, appearance ? appearance->armColours : 0});
    }
    // Each partner's plates in their own: the scene's pair is our own V's then.
    std::vector<std::uint64_t> worn;
    for (const auto &partner : partners)
      if (partner.colours != 0)
        worn.push_back(partner.colours);
    engine::KeepArmTints(worn);
    if (engine::ArmTintOn())
      partners.clear();
    return static_cast<std::int32_t>(s_armColours.Next(ours, gameSet, partners));
  }
  static std::int32_t ArmColour(bool second) {
    return static_cast<std::int32_t>((s_armColours.On() >> (second ? 0 : 24)) & 0xFFFFFF);
  }
  static std::uint32_t ArmColoursWhose() { return s_armColours.Whose(); }
  // engine/armtint.hpp: in this player's own colours; the look to change to,
  // None: nothing to change.
  static Red::CName ArmTint(Red::Handle<Red::ent::IComponent> component, std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto appearance = Runtime::Get().RemoteAppearance(player, changes);
    return engine::ArmTint(component.GetPtr(), appearance ? appearance->armColours : 0);
  }
  // (tests) A partner's plates left as they are, as if the tint were off.
  static void TestArmTint(bool on) { engine::TestArmTint(on); }
  inline static puppets::SceneArmColours s_armColours;

  // What this puppet's morph target manager is still to be asked for its
  // player's shape (engine::TakeShapeSteps): a region then its target, each
  // in turn; a target of None: back to the default. `chestCovered`: a garment
  // over its chest (puppets::ShownShape).
  static Red::DynArray<Red::CName> TakeShape(Red::Handle<Red::ent::Entity> entity,
                                             std::uint32_t player, bool chestCovered) {
    Red::DynArray<Red::CName> out;
    std::uint32_t changes = 0;
    const auto appearance = Runtime::Get().RemoteAppearance(player, changes);
    if (!entity || !appearance)
      return out;
    for (const auto &step : engine::TakeShapeSteps(
             entity->entityID.hash, puppets::ShownShape(appearance->shape, chestCovered))) {
      out.EmplaceBack(Red::CName(step.region));
      out.EmplaceBack(Red::CName(step.target));
    }
    return out;
  }

  // How many body keys the player's latest look has (0: none, or no look).
  static std::int32_t RemoteLookKeys(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto appearance = Runtime::Get().RemoteAppearance(player, changes);
    return appearance ? static_cast<std::int32_t>(appearance->look.size()) : 0;
  }
  // The voice a player's V speaks with (1 female, 2 male, 0 not known):
  // its look's voice tone, else its look's body, else `body`, its body in
  // the session (lipsync::SpeakingVoice).
  static std::int32_t RemoteVoice(std::uint32_t player, std::int32_t body) {
    std::uint32_t changes = 0;
    const auto appearance = Runtime::Get().RemoteAppearance(player, changes);
    return lipsync::SpeakingVoice(appearance ? static_cast<std::int32_t>(appearance->voice) : 0,
                                  appearance ? static_cast<std::int32_t>(appearance->body) : 0,
                                  body);
  }

  // A stand-in for a puppet whose own look is missing or failed (body: 1
  // female, 2 male): the last real look of that body this game has seen.
  // Answers the keys scheduled (0: already worn), -1 when there is none.
  static std::int32_t ApplyStandInLook(Red::Handle<Red::ent::Entity> entity, std::int32_t body) {
    const auto keys = Runtime::Get().StandInLook(BodyOf(body));
    if (keys.empty())
      return -1;
    return WornOr(engine::ScheduleLook(entity, keys));
  }

  // What our V holds, when it changes (0 / empty id: nothing).
  static void SendHeld(Red::TweakDBID right, Red::TweakDBID left, TandemRecordHint rightHint,
                       TandemRecordHint leftHint) {
    Runtime::Get().SubmitLocalHeld({.right = right.value,
                                    .left = left.value,
                                    .rightHint = HintOf(rightHint),
                                    .leftHint = HintOf(leftHint)});
  }

  // One shot of our V's weapon: the effect (gamedataFxAction) it played.
  static void SendShot(bool left, std::int32_t effect) {
    Runtime::Get().SubmitLocalShot({.hand = left ? proto::Hand::Left : proto::Hand::Right,
                                    .effect = static_cast<std::uint8_t>(effect)});
  }

  static std::int32_t RemoteHeldChanges(std::uint32_t player) {
    std::uint32_t changes = 0;
    Runtime::Get().RemoteHeld(player, changes);
    return static_cast<std::int32_t>(changes);
  }

  static Red::TweakDBID RemoteHeld(std::uint32_t player, bool left) {
    std::uint32_t changes = 0;
    const auto held = Runtime::Get().RemoteHeld(player, changes);
    if (!held)
      return {};
    // A weapon our game lacks: a vanilla one of its type.
    return Red::TweakDBID(
        ModRecords::Get().Resolve(mods::Kind::Weapon, left ? held->left : held->right,
                                  left ? held->leftHint : held->rightHint, player));
  }

  static Red::DynArray<TandemShot> TakeShots() {
    Red::DynArray<TandemShot> out;
    for (const auto &shot : Runtime::Get().TakeRemoteShots())
      out.EmplaceBack(TandemShot{shot.player, shot.hand == proto::Hand::Left, shot.effect});
    return out;
  }

  // Where our V sits: the vehicle's record (none: on foot), the seat, and
  // whose car (0: our own, or a world car).
  static void SendSeat(Red::TweakDBID vehicle, Red::CName seat, std::uint32_t owner,
                       TandemRecordHint hint) {
    Runtime::Get().SubmitLocalSeat(
        {.vehicle = vehicle.value, .seat = seat.hash, .owner = owner, .hint = HintOf(hint)});
  }

  // The car our V drives, 30 times a second while driving.
  static void SendVehicle(Red::Vector4 position, Red::Quaternion orientation,
                          Red::Vector4 velocity) {
    Runtime::Get().SubmitLocalVehicle(
        {.position = {position.X, position.Y, position.Z},
         .orientation = {orientation.i, orientation.j, orientation.k, orientation.r},
         .velocity = {velocity.X, velocity.Y, velocity.Z}});
  }

  // Our summoned car (Summons.reds, proto::OwnCar; docs/architecture/garage.md
  // 1a), to everyone when it changes: its record (none: no car out), flags
  // 1 while it drives on its own (our VehicleState stream is it then),
  // where it stands or starts. What the wire would refuse is not said.
  static void SendOwnCar(Red::TweakDBID vehicle, std::int32_t flags, Red::Vector4 position,
                         Red::Quaternion orientation, TandemRecordHint hint) {
    proto::OwnCar car{};
    if (vehicle.value != 0)
      car = {.vehicle = vehicle.value,
             .flags = static_cast<std::uint8_t>(flags & 0xFF),
             .position = {position.X, position.Y, position.Z},
             .orientation = {orientation.i, orientation.j, orientation.k, orientation.r},
             .hint = HintOf(hint)};
    if (flags >= 0 && flags <= proto::kOwnCarFlags && proto::Fits(car))
      Combat::Get().Send(car);
    else
      log::Info("summons: our car not said (flags {}): not what the session knows", flags);
  }

  // A partner's summoned car as the session last said it: how many times
  // it changed here (0: never said), its record (a vanilla one of its type
  // and size when our game lacks it; none: no car out), its flags, where it
  // stands (W 0: no car out).
  static std::int32_t RemoteOwnCarChanges(std::uint32_t player) {
    return static_cast<std::int32_t>(Combat::Get().OwnCarOf(player).changes);
  }

  static Red::TweakDBID RemoteOwnCarVehicle(std::uint32_t player) {
    const auto car = Combat::Get().OwnCarOf(player).car;
    return car.vehicle ? Red::TweakDBID(ModRecords::Get().Resolve(mods::Kind::Vehicle, car.vehicle,
                                                                  car.hint, player))
                       : Red::TweakDBID();
  }

  static std::int32_t RemoteOwnCarFlags(std::uint32_t player) {
    return Combat::Get().OwnCarOf(player).car.flags;
  }

  static Red::Vector4 RemoteOwnCarPosition(std::uint32_t player) {
    const auto car = Combat::Get().OwnCarOf(player).car;
    return {car.position.x, car.position.y, car.position.z, car.vehicle ? 1.f : 0.f};
  }

  static Red::Quaternion RemoteOwnCarOrientation(std::uint32_t player) {
    const auto q = Combat::Get().OwnCarOf(player).car.orientation;
    return {q.i, q.j, q.k, q.r};
  }

  static std::int32_t RemoteSeatChanges(std::uint32_t player) {
    std::uint32_t changes = 0;
    Runtime::Get().RemoteSeat(player, changes);
    return static_cast<std::int32_t>(changes);
  }

  static Red::TweakDBID RemoteSeatVehicle(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto seat = Runtime::Get().RemoteSeat(player, changes);
    // A vehicle our game lacks: a vanilla one of its type and size.
    return seat ? Red::TweakDBID(ModRecords::Get().Resolve(mods::Kind::Vehicle, seat->vehicle,
                                                           seat->hint, player))
                : Red::TweakDBID();
  }

  static Red::CName RemoteSeatSlot(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto seat = Runtime::Get().RemoteSeat(player, changes);
    return seat ? Red::CName(seat->seat) : Red::CName();
  }

  static std::uint32_t RemoteSeatOwner(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto seat = Runtime::Get().RemoteSeat(player, changes);
    return seat ? seat->owner : 0;
  }

  // Where to put the player's car now; W = 0 when there is none.
  static Red::Vector4 RemoteVehiclePosition(std::uint32_t player) {
    const auto view = Runtime::Get().VehicleOf(player);
    return {view.position.x, view.position.y, view.position.z, view.valid ? 1.f : 0.f};
  }

  static Red::Quaternion RemoteVehicleOrientation(std::uint32_t player) {
    const auto q = Runtime::Get().VehicleOf(player).orientation;
    return {q.i, q.j, q.k, q.r};
  }

  // How fast its driver's world ran at the moment drawn (moves::MoveSeconds);
  // 0 when not known.
  static float RemoteVehicleWorldRate(std::uint32_t player) {
    return Runtime::Get().VehicleOf(player).worldRate;
  }

  // The speed its newest state says (its car's, not the copy's: a copy may
  // stand or wait while its car rolls); -1 when there is none.
  static float RemoteVehicleSpeed(std::uint32_t player) {
    const auto said = Runtime::Get().SaidVehicleVelocity(player);
    return said ? std::sqrt(said->x * said->x + said->y * said->y + said->z * said->z) : -1.f;
  }

  // Our V's ride (scripts/tandem/Transit.reds): proto::TransitKind (0 none,
  // 1 metro, 2 ride, 3 scene), proto::kTransit* flags, the metro's station
  // and next station (ENcartStations), the vehicle, the seat.
  static void SendTransit(std::int32_t kind, std::int32_t flags, std::int32_t at, std::int32_t next,
                          Red::EntityID vehicle, Red::CName seat, std::uint32_t carrier) {
    if (kind < 0 || kind > static_cast<std::int32_t>(proto::TransitKind::Along))
      return;
    Runtime::Get().SubmitLocalTransit({.kind = static_cast<proto::TransitKind>(kind),
                                       .flags = static_cast<std::uint8_t>(flags),
                                       .at = static_cast<std::uint8_t>(std::clamp(at, 0, 255)),
                                       .next = static_cast<std::uint8_t>(std::clamp(next, 0, 255)),
                                       .vehicle = vehicle.hash,
                                       .seat = seat.hash,
                                       .carrier = carrier});
  }

  // A remote player's ride: how many arrived (0: none), and the latest.
  static std::int32_t RemoteTransitChanges(std::uint32_t player) {
    std::uint32_t changes = 0;
    Runtime::Get().RemoteTransit(player, changes);
    return static_cast<std::int32_t>(changes);
  }
  static std::int32_t RemoteTransitKind(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto ride = Runtime::Get().RemoteTransit(player, changes);
    return ride ? static_cast<std::int32_t>(ride->kind) : 0;
  }
  static std::int32_t RemoteTransitFlags(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto ride = Runtime::Get().RemoteTransit(player, changes);
    return ride ? ride->flags : 0;
  }
  static std::int32_t RemoteTransitAt(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto ride = Runtime::Get().RemoteTransit(player, changes);
    return ride ? ride->at : 0;
  }
  static std::int32_t RemoteTransitNext(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto ride = Runtime::Get().RemoteTransit(player, changes);
    return ride ? ride->next : 0;
  }
  // The entity the rider rides, as named in its world (the same in ours if
  // it is a placed or quest entity streamed here too: check what it is).
  static Red::EntityID RemoteTransitVehicle(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto ride = Runtime::Get().RemoteTransit(player, changes);
    return Red::EntityID(ride ? ride->vehicle : 0);
  }
  // Along: whose vehicle carries the player (0: none).
  static std::uint32_t RemoteTransitCarrier(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto ride = Runtime::Get().RemoteTransit(player, changes);
    return ride ? ride->carrier : 0;
  }
  static Red::CName RemoteTransitSeat(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto ride = Runtime::Get().RemoteTransit(player, changes);
    return ride ? Red::CName(ride->seat) : Red::CName();
  }

  // Host: our NPC `npc` sits in `owner`'s vehicle in `seat` (owner 0: out).
  static void SendNpcSeat(std::uint32_t npc, std::uint32_t owner, Red::CName seat) {
    Runtime::Get().SubmitNpcSeat({.npc = npc, .owner = owner, .seat = owner ? seat.hash : 0});
  }

  // The radio of the car our V drives (scripts/tandem/Radio.reds): on, the
  // station (ERadioStationList index, -1 none), the song; `trackStarted` when
  // the song just changed on the same station (its start is now); `songMs`
  // its point read from the sound engine (RadioSongMs), -1 unknown.
  static void SendVehicleRadio(bool on, std::int32_t station, Red::CName track, bool trackStarted,
                               std::int32_t songMs) {
    Runtime::Get().SubmitLocalRadio({.on = on,
                                     .station = static_cast<std::int8_t>(on ? station : -1),
                                     .track = on ? track.hash : 0},
                                    trackStarted, songMs);
  }
  // The point, in ms, of the song the car's radio plays (engine/radio_song.cpp);
  // -1: off, nothing playing, or not readable.
  static std::int32_t RadioSongMs(Red::Handle<Red::ent::Entity> car) {
    return engine::RadioSongMs(car.instance);
  }
  // Why the point of the car's song is read or not, in words (a log's).
  static Red::CString RadioSongWhy(Red::Handle<Red::ent::Entity> car) {
    return Red::CString(engine::RadioSongWhy(car.instance).c_str());
  }
  // The car's song moved to `ms` from its start; false when it cannot be.
  static bool SeekRadioSong(Red::Handle<Red::ent::Entity> car, std::int32_t ms) {
    return engine::SeekRadioSong(car.instance, ms);
  }
  // Whether the radio's songs are read here (until then a key names none).
  static bool RadioSongsKnown() { return engine::RadioSongsKnown(); }
  // The song a driver's track names here: its event, the name a station is
  // asked for (the track sent is the song's key: radio::SongForKey); none
  // when no song, or more than one, has that key.
  static Red::CName RadioSongEvent(Red::CName track) {
    const auto song = engine::RadioSongForKey(track.hash);
    return song.named == radio::Named::Song ? Red::CName(song.event) : Red::CName();
  }
  // That song's event name, or why there is none, for a log.
  static Red::CString RadioSongName(Red::CName track) {
    return Red::CString(engine::RadioSongName(track.hash).c_str());
  }

  // The radio of the car a remote player drives: how many arrived (0: none).
  static std::int32_t RemoteRadioChanges(std::uint32_t player) {
    std::uint32_t changes = 0;
    Runtime::Get().RemoteRadio(player, changes);
    return static_cast<std::int32_t>(changes);
  }
  static bool RemoteRadioOn(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto radio = Runtime::Get().RemoteRadio(player, changes);
    return radio && radio->on;
  }
  static std::int32_t RemoteRadioStation(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto radio = Runtime::Get().RemoteRadio(player, changes);
    return radio ? radio->station : -1;
  }
  static Red::CName RemoteRadioTrack(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto radio = Runtime::Get().RemoteRadio(player, changes);
    return radio ? Red::CName(radio->track) : Red::CName();
  }
  // Seconds since the driver's song began (host clock); -1: unknown.
  static float RemoteRadioTrackAge(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto radio = Runtime::Get().RemoteRadio(player, changes);
    const auto now = Runtime::Get().HostNowUs();
    if (!radio || radio->trackStartUs == 0 || radio->trackStartUs > now)
      return -1.f;
    return static_cast<float>(static_cast<double>(now - radio->trackStartUs) / 1e6);
  }

  static bool IsHost() { return Runtime::Get().ChosenRole() == Config::Role::Host; }

  // Host: the world as our game has it (sent when it changes, and every few
  // seconds by the script). `weatherSystem`: the game's weather script
  // interface, whose rain wetness is read here (none when the feature is
  // off: engine/weather.hpp).
  static void SendWorld(std::int32_t gameTimeSeconds, Red::CName weather, bool paused,
                        Red::Handle<Red::IScriptable> weatherSystem) {
    proto::World world{
        .gameTimeSeconds = gameTimeSeconds, .weather = weather.hash, .timePaused = paused};
    float moisture = proto::kNoWetness, puddles = proto::kNoWetness;
    if (engine::ReadRainWetness(weatherSystem.GetPtr(), moisture, puddles) &&
        proto::WetnessFits(moisture) && proto::WetnessFits(puddles)) {
      world.rainMoisture = moisture;
      world.rainPuddles = puddles;
    }
    // The sky as it stands, its change's length and how far it is (none when
    // the feature "weather change" is off: the state's name alone).
    if (weather::Sky sky; engine::ReadSky(weatherSystem.GetPtr(), sky)) {
      sky = weather::Said(sky);
      world.weather = sky.to;
      world.weatherFrom = sky.from;
      world.weatherBlend = sky.blend;
      world.weatherProgress = sky.progress;
    }
    Runtime::Get().SubmitWorld(world);
  }

  // Guest: our rain's wetness set to the host's where it is off by more
  // than weather::kWetnessSlack (core's SetsWetness). -1: nothing to do
  // (no word from the host with a wetness, or ours unreadable), 0: ours
  // was close enough, 1: set.
  static std::int32_t FollowRainWetness(Red::Handle<Red::IScriptable> weatherSystem) {
    std::uint32_t changes = 0;
    const auto world = Runtime::Get().HostWorld(changes);
    float moisture = -1.f, puddles = -1.f;
    if (!world || !engine::ReadRainWetness(weatherSystem.GetPtr(), moisture, puddles))
      return -1;
    const bool setMoisture = weather::SetsWetness(moisture, world->rainMoisture);
    const bool setPuddles = weather::SetsWetness(puddles, world->rainPuddles);
    if (!setMoisture && !setPuddles)
      return world->rainMoisture == proto::kNoWetness ? -1 : 0;
    if (!engine::SetRainWetness(weatherSystem.GetPtr(), setMoisture ? world->rainMoisture : -1.f,
                                setPuddles ? world->rainPuddles : -1.f))
      return -1;
    log::Debug("world: rain wetness to the host's (moisture {:.2f} -> {:.2f}, puddles {:.2f} -> "
               "{:.2f})",
               moisture, world->rainMoisture, puddles, world->rainPuddles);
    return 1;
  }

  // Guest: the host's world; changes counts the updates (0: none yet).
  static std::int32_t HostWorldChanges() {
    std::uint32_t changes = 0;
    Runtime::Get().HostWorld(changes);
    return static_cast<std::int32_t>(changes);
  }
  static std::int32_t HostGameTime() {
    std::uint32_t changes = 0;
    const auto world = Runtime::Get().HostWorld(changes);
    return world ? world->gameTimeSeconds : -1;
  }
  static Red::CName HostWeather() {
    std::uint32_t changes = 0;
    const auto world = Runtime::Get().HostWorld(changes);
    return world ? Red::CName(world->weather) : Red::CName();
  }
  // What a guest does about its sky (core's weather::FollowHost): 0 wait, 1
  // lay the host's, 2 the same, another mod having changed ours. `same`: ours
  // goes to the host's state, by its name (read here when we can).
  static std::int32_t FollowHostWeather(Red::Handle<Red::IScriptable> weatherSystem, bool same,
                                        bool fresh, bool first, bool hostChanged, float sinceSet) {
    std::uint32_t changes = 0;
    const auto world = Runtime::Get().HostWorld(changes);
    if (!world || world->weather == 0)
      return 0;
    weather::Seen seen{.first = first,
                       .hostChanged = hostChanged,
                       .same = same,
                       .fresh = fresh,
                       .hosts = world->weatherProgress,
                       .sinceSet = sinceSet};
    if (weather::Sky ours; engine::ReadSky(weatherSystem.GetPtr(), ours)) {
      seen.same = ours.to == world->weather;
      seen.ours = ours.progress;
    }
    return static_cast<std::int32_t>(weather::FollowHost(seen));
  }
  // The host's sky put here as it stands (engine::LaySky). False: not ours
  // to put (the feature is off, or our game has not that state).
  static bool LayHostWeather(Red::Handle<Red::IScriptable> weatherSystem) {
    std::uint32_t changes = 0;
    const auto world = Runtime::Get().HostWorld(changes);
    weather::Sky ours;
    if (!world || !engine::ReadSky(weatherSystem.GetPtr(), ours))
      return false;
    if (!engine::LaySky(weatherSystem.GetPtr(), {.to = world->weather,
                                                 .from = world->weatherFrom,
                                                 .blend = world->weatherBlend,
                                                 .progress = world->weatherProgress}))
      return false;
    const auto name = [](std::uint64_t hash) {
      const auto *text = Red::CName(hash).ToString();
      return std::string(text ? text : "?");
    };
    log::Info("world: the host's sky laid: {} {:.0f} % there{} (ours was {} {:.0f} % there)",
              name(world->weather), world->weatherProgress * 100.f,
              world->weatherFrom ? std::format(", from {} over {:.0f} s", name(world->weatherFrom),
                                               world->weatherBlend)
                                 : "",
              name(ours.to), ours.progress * 100.f);
    return true;
  }

  // (test) Our sky as the engine has it: "TO PERCENT FROM SECONDS" (none:
  // not readable).
  static Red::CString SkySays(Red::Handle<Red::IScriptable> weatherSystem) {
    weather::Sky sky;
    if (!engine::ReadSky(weatherSystem.GetPtr(), sky))
      return "none";
    const auto name = [](std::uint64_t hash) {
      const auto *text = Red::CName(hash).ToString();
      return std::string(hash && text ? text : "none");
    };
    return std::format("{} {:.0f} {} {:.0f}", name(sky.to), sky.progress * 100.f, name(sky.from),
                       sky.blend)
        .c_str();
  }

  // The pause menu pauses everyone: ours opened (true) or closed.
  static void SendPaused(bool paused) { Runtime::Get().SubmitLocalPaused(paused); }
  // The other players in their pause menu, and how many times that changed
  // (0: never).
  static Red::DynArray<std::uint32_t> PausedPlayers() {
    std::uint32_t changes = 0;
    Red::DynArray<std::uint32_t> out;
    for (const auto player : Runtime::Get().RemotePaused(changes))
      out.EmplaceBack(player);
    return out;
  }
  // The other players whose connection gives no sign (Endpoint::SilentPlayers).
  static Red::DynArray<std::uint32_t> SilentPlayers() {
    Red::DynArray<std::uint32_t> out;
    for (const auto player : Runtime::Get().RemoteSilent())
      out.EmplaceBack(player);
    return out;
  }
  static std::int32_t PausedChanges() {
    std::uint32_t changes = 0;
    Runtime::Get().RemotePaused(changes);
    return static_cast<std::int32_t>(changes);
  }
  // While the world is paused: the physics system's fullest buffered-command
  // queue, in entries (engine/physics.hpp; -1: the watch is off).
  static std::int32_t PhysicsBacklog() { return engine::PhysicsBacklog(); }
  static std::int32_t PhysicsBacklogLimit() { return engine::kPhysicsQueueCapacity; }
  // A player's name in the session (empty: unknown).
  static Red::CString PlayerName(std::uint32_t player) {
    return Red::CString(Runtime::Get().PlayerName(player).c_str());
  }

  // Time abilities (scripts/tandem/Time.reds): ours, when they change
  // (proto::kTime* bits; scale: the world speed they ask for, 1: none).
  // Said again every 2 s while one is on: each a sign of life of its own.
  static void SendTimeEffect(std::int32_t abilities, float scale) {
    static std::uint8_t beat = 0; // game thread
    Runtime::Get().SubmitLocalTime(
        {.abilities = static_cast<std::uint8_t>(abilities), .scale = scale, .beat = ++beat});
  }
  // The other players' active ones, and how many times they changed (0: never).
  static std::int32_t TimeChanges() {
    std::uint32_t changes = 0;
    Runtime::Get().RemoteTimes(changes);
    return static_cast<std::int32_t>(changes);
  }
  static Red::DynArray<std::uint32_t> TimePlayers() {
    std::uint32_t changes = 0;
    Red::DynArray<std::uint32_t> out;
    for (const auto &[player, effect] : Runtime::Get().RemoteTimes(changes))
      out.EmplaceBack(player);
    return out;
  }
  static std::int32_t TimeAbilities(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto times = Runtime::Get().RemoteTimes(changes);
    const auto it = times.find(player);
    return it == times.end() ? 0 : it->second.abilities;
  }
  static float TimeScale(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto times = Runtime::Get().RemoteTimes(changes);
    const auto it = times.find(player);
    return it == times.end() ? 1.f : it->second.scale;
  }
  // The time bubbles: the Vs with a bubble ability on (player, world speed,
  // where), every NPC there is (host: the ones it shares; guest: its
  // proxies). Answers the NPCs whose speed changed.
  static Red::DynArray<TandemTimeChange>
  UpdateTimeBubbles(Red::DynArray<std::uint32_t> owners, Red::DynArray<float> scales,
                    Red::DynArray<Red::Vector4> ownerPositions, Red::DynArray<std::uint32_t> npcs,
                    Red::DynArray<Red::Vector4> npcPositions) {
    std::vector<sync::TimeBubbles::Owner> who;
    for (std::uint32_t i = 0; i < owners.Size() && i < scales.Size() && i < ownerPositions.Size();
         ++i)
      who.push_back({.player = owners[i],
                     .scale = scales[i],
                     .position = {ownerPositions[i].X, ownerPositions[i].Y, ownerPositions[i].Z}});
    std::vector<sync::TimeBubbles::Npc> what;
    for (std::uint32_t i = 0; i < npcs.Size() && i < npcPositions.Size(); ++i)
      what.push_back({npcs[i], {npcPositions[i].X, npcPositions[i].Y, npcPositions[i].Z}});
    return ToScript(Runtime::Get().Bubbles().Update(who, what));
  }
  // Every bubble ends (the session is over): the NPCs to give back.
  static Red::DynArray<TandemTimeChange> ClearTimeBubbles() {
    Runtime::Get().Watch().Clear();
    return ToScript(Runtime::Get().Bubbles().Clear());
  }
  static float TimeFactorOf(std::uint32_t npc) { return Runtime::Get().Bubbles().FactorOf(npc); }
  // The players of `owners` (a bubble ability on) whose bubble still holds
  // (sync::BubbleWatch: their game heard within a second); `step`: real
  // seconds since the last ask, `away`: that V dead, downed or elsewhere.
  static Red::DynArray<std::uint32_t> TimeLive(float step, Red::DynArray<std::uint32_t> owners,
                                               Red::DynArray<bool> away) {
    auto &runtime = Runtime::Get();
    std::uint32_t changes = 0;
    const auto times = runtime.RemoteTimes(changes);
    std::vector<sync::BubbleWatch::Heard> heard;
    for (std::uint32_t i = 0; i < owners.Size() && i < away.Size(); ++i) {
      const auto it = times.find(owners[i]);
      heard.push_back({owners[i], runtime.NewestStateUs(owners[i]), away[i],
                       it == times.end() ? std::uint8_t{0} : it->second.beat});
    }
    return Players(runtime.Watch().Live(step, heard));
  }
  // Those given up since the last call: nothing heard of their V, or no sign
  // of life of their slow motion (its end never said).
  static Red::DynArray<std::uint32_t> TimeGoneQuiet() {
    return Players(Runtime::Get().Watch().TakeQuiet());
  }
  static Red::DynArray<std::uint32_t> TimeUnsaid() {
    return Players(Runtime::Get().Watch().TakeUnsaid());
  }
  // How the others' bubbles slow us (sync::TimeBubbles::SlowFor): our own
  // ability's world speed (1: none), where we are, the Vs with a bubble
  // (`abilities`: proto::kTime* bits).
  static TandemSlowing TimeSlowing(std::uint32_t player, float own, Red::Vector4 position,
                                   Red::DynArray<std::uint32_t> owners,
                                   Red::DynArray<std::int32_t> abilities,
                                   Red::DynArray<float> scales,
                                   Red::DynArray<Red::Vector4> ownerPositions, bool inside,
                                   bool mounted, bool apart, bool worldKept) {
    std::vector<sync::TimeBubbles::Owner> who;
    for (std::uint32_t i = 0; i < owners.Size() && i < abilities.Size() && i < scales.Size() &&
                              i < ownerPositions.Size();
         ++i)
      who.push_back({.player = owners[i],
                     .scale = scales[i],
                     .position = {ownerPositions[i].X, ownerPositions[i].Y, ownerPositions[i].Z},
                     .scan = (abilities[i] & proto::kTimeBubbleAbilities) == proto::kTimeScanning});
    const auto slowing =
        sync::TimeBubbles::SlowFor({.player = player,
                                    .own = own,
                                    .position = {position.X, position.Y, position.Z},
                                    .inside = inside,
                                    .mounted = mounted,
                                    .apart = apart,
                                    .worldKept = worldKept},
                                   who);
    return {.world = slowing.world, .ourV = slowing.self, .by = slowing.by};
  }
  // The world speed a V's abilities ask for as a bubble (1: none): ours
  // as our `own`, and the others' (the scanner counts, tandem/timebubble.hpp).
  static float TimeBubbleScale(std::int32_t abilities, float scale) {
    return sync::TimeBubbles::BubbleScale(static_cast<std::uint8_t>(abilities), scale);
  }
  static float TimeUnexplainedSlow(float global, float explained, bool isLocal) {
    return sync::TimeBubbles::UnexplainedSlow(global, explained, isLocal);
  }
  static float TimeCoveredSlow(float unexplained, float shared) {
    return sync::TimeBubbles::CoveredSlow(unexplained, shared);
  }
  static std::int32_t TimeBubbleMembers(std::uint32_t player) {
    return static_cast<std::int32_t>(Runtime::Get().Bubbles().MembersOf(player));
  }
  // tandem.ini time_host = full (the default): the host keeps its own slow
  // motion whole; bubble: its world is put back to normal speed.
  static bool IsTimeHostFull() { return Runtime::Get().config.timeHostFull; }
  // Invites through tandem-relay (docs/architecture/coop-menu.md, "Invites"): the
  // host's join code to show ("K7Q-2M9"; "" until the relay gave one, or
  // with no relay), what the relay link is doing ("" no relay,
  // "connecting", "ready", else the problem, in words), and joining the
  // session a typed code names (false: not a code, or no relay set).
  static Red::CString RelayCode() { return Red::CString(Runtime::Get().RelayCode().c_str()); }

  // The clipboard, for join codes alone (clipboard.hpp): ours put there; one
  // a friend sent when it holds that and nothing else ("" otherwise: nothing
  // of it is kept, told or logged). Read only while the Join list is open.
  // CopyCode asks for it, CodeCopied reads back: 1 it is there, 0 it could
  // not be put there, -1 not known yet (the plugin's own thread).
  static void CopyCode(Red::CString code) {
    if (const auto shown = net::CopiedJoinCode(code.c_str()); !shown.empty())
      clipboard::Copy(shown);
  }
  static std::int32_t CodeCopied() { return clipboard::Copied(); }
  static Red::CString CopiedCode() { return Red::CString(clipboard::JoinCode().c_str()); }

  static Red::CString RelayStatus() { return Red::CString(Runtime::Get().RelayStatus().c_str()); }

  // The relay link's details (Runtime::SetRelayDetails), and the "new code"
  // action: a kept code's next salt is saved here (tandem.ini's code_salt),
  // the net thread asks the relay.
  static bool RelayCodeKept() { return Runtime::Get().RelayDetails().kept; }

  static bool RelayNewCode() {
    auto &runtime = Runtime::Get();
    if (runtime.ChosenRole() != Config::Role::Host || runtime.RelayCode().empty())
      return false;
    if (KeepsCode(runtime.config))
      runtime.ChangeSetting("code_salt", std::to_string(runtime.config.codeSalt + 1));
    ++runtime.newCodeRequests;
    log::Info("relay: a new join code asked for");
    return true;
  }

  static Red::CString RelayCheck() {
    return Red::CString(Runtime::Get().RelayDetails().check.c_str());
  }

  static std::int32_t RelayDirect() { return Runtime::Get().RelayDetails().direct; }

  // Gameplay recording (tandem/play.hpp, tools/game.sh cmd record start
  // NAME): our V's play, written by the net thread next to the DLL as
  // recordings/NAME.tplay. False: no session, or not a file name.
  static bool RecordStart(Red::CString name) {
    const std::string text = name.c_str();
    const bool valid = !text.empty() && text.size() <= 64 && std::ranges::all_of(text, [](char c) {
      return std::isalnum(static_cast<unsigned char>(c)) || c == '-' || c == '_' || c == '.';
    }) && text.front() != '.';
    if (!valid) {
      log::Warn("recording: '{}' is not a name (letters, digits, - _ .)", text);
      return false;
    }
    if (!Runtime::Get().Started()) {
      log::Warn("recording: no session (tandem.ini role = host records alone)");
      return false;
    }
    Runtime::Get().RequestRecording(text);
    return true;
  }

  static void RecordStop() { Runtime::Get().RequestRecording(""); }

  // A join code asked of the relay before anything loads for it (on a
  // thread of the plugin's); CodeState reads it back: 0 no session has it, 1
  // one does, 2 no answer, -1 not answered yet.
  static void CheckCode(Red::CString code) { Runtime::Get().CheckCode(code.c_str()); }
  static std::int32_t CodeState(Red::CString code) {
    return Runtime::Get().CodeStateOf(code.c_str());
  }
  static bool JoinByCode(Red::CString code) { return Runtime::Get().JoinByCode(code.c_str()); }
  // Join a recent host by its ID (TandemHost.hostId) through tandem.ini's
  // relay, with no code (false: no relay, or not an ID). As JoinByCode.
  static bool JoinByHost(Red::CString id) { return Runtime::Get().JoinByHostId(id.c_str()); }
  // The Join list asks the relay about its recent hosts' IDs (on a thread
  // of the plugin's: never the game thread's wait); HostPresenceOf reads
  // each back: 0 offline, 1 online but not open to a join by its ID (invite
  // only, or full), 2 joinable, -1 not known (yet, or no relay).
  static void QueryPresence() {
    std::vector<net::HostId> ids;
    std::vector<std::pair<std::string, std::uint16_t>> addresses;
    for (const auto &recent : Runtime::Get().RecentHosts()) {
      if (const auto id = net::ParseHostId(recent.hostId))
        ids.push_back(*id);
      else if (recent.code.empty() && !recent.target.address.empty())
        addresses.emplace_back(recent.target.address, recent.target.port);
    }
    Runtime::Get().QueryPresence(std::move(ids), std::move(addresses));
  }
  // A recent host joined by address and with no ID, probed as the Join list
  // opened (QueryPresence): 1 it answers, 0 it does not, -1 not known yet.
  static std::int32_t AddressReachable(Red::CString address, std::int32_t port) {
    return Runtime::Get().ReachableOf(address.c_str(), static_cast<std::uint16_t>(port));
  }
  // Probe an address now (typed in the main menu): AddressReachable reads
  // it back, -1 until it answered or timed out (1.5 s).
  static void ProbeAddress(Red::CString address, std::int32_t port) {
    Runtime::Get().ProbeAddress(address.c_str(), static_cast<std::uint16_t>(port));
  }
  static std::int32_t HostPresenceOf(Red::CString id) {
    const auto parsed = net::ParseHostId(id.c_str());
    if (!parsed)
      return -1;
    const auto state = Runtime::Get().PresenceOf(*parsed);
    return state == net::HostPresence::Unknown ? -1 : static_cast<std::int32_t>(state);
  }
  // The text is a join code (6 characters of base32, a dash optional).
  static bool IsJoinCode(Red::CString text) {
    return net::NormalizeJoinCode(text.c_str()).has_value();
  }

  // Host: its NPCs.
  static void SendNpcSpawn(std::uint32_t npc, Red::TweakDBID record, Red::CName appearance,
                           Red::Vector4 position, Red::Quaternion orientation,
                           TandemRecordHint hint, Red::EntityID entity) {
    Runtime::Get().SubmitNpcSpawn({.npc = npc,
                                   .record = record.value,
                                   .appearance = appearance.hash,
                                   .position = {position.X, position.Y, position.Z},
                                   .yaw = YawOfQuaternion(orientation),
                                   .hint = HintOf(hint),
                                   .variant = engine::VariantOf(entity.hash)});
  }
  // A copy just asked for under this id: built in the variant of its look its
  // owner draws it in (engine/variants.hpp; 0: as the engine likes).
  static void WantVariant(Red::EntityID entity, std::uint64_t variant) {
    engine::WantVariant(entity.hash, variant);
  }
  static std::uint64_t LookVariant(Red::EntityID entity) { return engine::VariantOf(entity.hash); }
  static proto::NpcStates NpcStatesOf(const Red::DynArray<std::uint32_t> &npcs,
                                      const Red::DynArray<Red::Vector4> &positions,
                                      const Red::DynArray<Red::Quaternion> &orientations,
                                      const Red::DynArray<std::int32_t> &detected) {
    proto::NpcStates states;
    for (std::uint32_t i = 0; i < npcs.Size() && i < positions.Size() && i < orientations.Size() &&
                              i < detected.Size() && states.npcs.size() < proto::kMaxNpcsShared;
         ++i)
      states.npcs.push_back({.npc = npcs[i],
                             .position = {positions[i].X, positions[i].Y, positions[i].Z},
                             .yaw = YawOfQuaternion(orientations[i]),
                             .detected = static_cast<std::uint8_t>(detected[i])});
    return states;
  }
  // Every NPC we share, ten times a second.
  static void SendNpcStates(Red::DynArray<std::uint32_t> npcs,
                            Red::DynArray<Red::Vector4> positions,
                            Red::DynArray<Red::Quaternion> orientations,
                            Red::DynArray<std::int32_t> detected) {
    Runtime::Get().SubmitNpcStates(NpcStatesOf(npcs, positions, orientations, detected));
  }
  // Those near a V, between (Npcs.reds Near: netcode.md, NPC motion).
  static void SendNearNpcStates(Red::DynArray<std::uint32_t> npcs,
                                Red::DynArray<Red::Vector4> positions,
                                Red::DynArray<Red::Quaternion> orientations,
                                Red::DynArray<std::int32_t> detected) {
    if (npcs.Size() > 0)
      Runtime::Get().SubmitNpcStates(NpcStatesOf(npcs, positions, orientations, detected), true);
  }

  // Host: an NPC's health (fraction 0..1) or its protection
  // (proto::kNpcProtected) changed.
  static void SendNpcHealth(std::uint32_t npc, float health, std::int32_t flags) {
    Runtime::Get().SubmitNpcHealth(
        {.npc = npc,
         .health = health,
         .flags = static_cast<std::uint8_t>(flags & proto::kNpcHealthFlags)});
  }
  // Guest: we hit the host's NPC (its proxy) for `damage` health points.
  static void SendNpcHit(std::uint32_t npc, float damage, std::int32_t flags, Red::Vector4 position,
                         Red::Vector4 direction) {
    Runtime::Get().SubmitNpcHit({.npc = npc,
                                 .damage = damage,
                                 .flags = static_cast<std::uint8_t>(flags),
                                 .position = {position.X, position.Y, position.Z},
                                 .direction = {direction.X, direction.Y, direction.Z}});
  }
  // Status effects our hit put on another game's NPC (its proxy): our V's
  // (by 0), or another striker's (kStrikeBy* bits, attacker, source).
  static void SendNpcEffect(std::uint32_t npc, Red::DynArray<Red::TweakDBID> effects,
                            std::int32_t by, std::uint32_t attacker, std::uint64_t source) {
    proto::NpcEffect message{.npc = npc,
                             .by = static_cast<std::uint16_t>(by & proto::kStrikeBy),
                             .attacker = attacker,
                             .source = source};
    for (std::uint32_t i = 0; i < effects.Size() && i < proto::kMaxNpcEffects; ++i)
      message.effects.push_back(effects[i].value);
    if (!message.effects.empty())
      Runtime::Get().SubmitNpcEffect(message);
  }
  // Host: our NPC `npc` (0: not shared) hit `player`'s puppet. The damage
  // is the attacker's side only; that player's game applies the target's.
  static void SendPlayerHit(std::uint32_t player, std::uint32_t npc, float physical, float thermal,
                            float electric, float chemical, std::int32_t attackType,
                            std::int32_t flags, float pierce, Red::Vector4 position,
                            Red::Vector4 direction, Red::TweakDBID attack, Red::TweakDBID weapon) {
    Runtime::Get().SubmitPlayerHit({.player = player,
                                    .npc = npc,
                                    .physical = physical,
                                    .thermal = thermal,
                                    .electric = electric,
                                    .chemical = chemical,
                                    .attackType = static_cast<std::uint8_t>(attackType),
                                    .flags = static_cast<std::uint8_t>(flags),
                                    .pierce = pierce,
                                    .position = {position.X, position.Y, position.Z},
                                    .direction = {direction.X, direction.Y, direction.Z},
                                    .attack = attack.value,
                                    .weapon = weapon.value});
  }
  // Guest: the host's NPCs' hits on our V since the last call.
  static Red::DynArray<TandemPlayerHit> TakePlayerHits() {
    Red::DynArray<TandemPlayerHit> out;
    for (const auto &hit : Runtime::Get().TakePlayerHits())
      out.EmplaceBack(TandemPlayerHit{hit.npc, hit.physical, hit.thermal, hit.electric,
                                      hit.chemical, hit.attackType, hit.flags, hit.pierce,
                                      hit.position.x, hit.position.y, hit.position.z,
                                      hit.direction.x, hit.direction.y, hit.direction.z,
                                      Red::TweakDBID(hit.attack), Red::TweakDBID(hit.weapon)});
    return out;
  }
  // Host: our NPC `npc` fires at `player`'s V. That player's game fires it
  // from its proxy and decides the hit (proto::NpcShotAt).
  static void SendShotAt(std::uint32_t player, std::uint32_t npc, Red::TweakDBID attack,
                         Red::TweakDBID weapon, float tbh, std::int32_t trigger, float factor,
                         std::int32_t flags) {
    Runtime::Get().SubmitShotAt({.player = player,
                                 .npc = npc,
                                 .timeUs = Runtime::Get().StampUs(),
                                 .attack = attack.value,
                                 .weapon = weapon.value,
                                 .tbh = tbh,
                                 .trigger = static_cast<std::uint8_t>(trigger),
                                 .factor = factor,
                                 .flags = static_cast<std::uint8_t>(flags & proto::kShotAtFlags)});
  }
  // Guest: the host's NPCs' shots at our V since the last call.
  static Red::DynArray<TandemShotAt> TakeShotsAt() {
    Red::DynArray<TandemShotAt> out;
    const auto now = Runtime::Get().HostNowUs();
    for (const auto &shot : Runtime::Get().TakeShotsAt()) {
      const auto catchUp = sync::TimeBubbles::ShotCatchUp(shot.timeUs, now);
      out.EmplaceBack(TandemShotAt{shot.npc, Red::TweakDBID(shot.attack),
                                   Red::TweakDBID(shot.weapon), shot.tbh, shot.trigger, shot.factor,
                                   catchUp.boost, catchUp.seconds, shot.flags});
    }
    return out;
  }
  // Guest: a shot our game simulated (from a proxy) hit our V.
  static void SendShotHit(std::uint32_t npc, Red::Vector4 position, Red::Vector4 direction) {
    Runtime::Get().SubmitShotHit({.npc = npc,
                                  .position = {position.X, position.Y, position.Z},
                                  .direction = {direction.X, direction.Y, direction.Z}});
  }
  // Host: the guests' reports of shots that hit their V since the last call.
  static Red::DynArray<TandemShotHit> TakeShotHits() {
    Red::DynArray<TandemShotHit> out;
    for (const auto &hit : Runtime::Get().TakeShotHits())
      out.EmplaceBack(TandemShotHit{hit.player, hit.npc, hit.position.x, hit.position.y,
                                    hit.position.z, hit.direction.x, hit.direction.y,
                                    hit.direction.z});
    return out;
  }
  // Guest: which players the host's NPC has detected (bit player - 1).
  static std::int32_t NpcDetected(std::uint32_t npc) { return Runtime::Get().NpcDetected(npc); }
  // Guest: how many of the host's NPCs have detected our V (0: none, or the
  // host's states stopped coming).
  static std::int32_t NpcsDetectingUs() { return Runtime::Get().NpcsDetectingUs(); }
  // The V whose count of who hunts it a death leaves alone from now on
  // (engine::KeepHunterCount; none: the engine's own way): whether it is kept.
  static bool KeepHunterCount(Red::EntityID v) { return engine::KeepHunterCount(v.hash); }
  // Guest: how far the host's NPC is in noticing our V, 0..1.
  static float NpcAwareness(std::uint32_t npc) { return Runtime::Get().NpcAwarenessOfUs(npc); }
  // Host: how far each of its NPCs is in noticing each guest (levels 0..1).
  static void SendNpcAwareness(Red::DynArray<std::uint32_t> npcs,
                               Red::DynArray<std::uint32_t> players, Red::DynArray<float> levels) {
    proto::NpcAwareness awareness;
    for (std::uint32_t i = 0; i < npcs.Size() && i < players.Size() && i < levels.Size() &&
                              awareness.entries.size() < proto::kMaxNpcAwareness;
         ++i) {
      const auto level = std::clamp(levels[i], 0.f, 1.f);
      awareness.entries.push_back({.npc = npcs[i],
                                   .player = players[i],
                                   .level = static_cast<std::uint8_t>(std::lround(level * 255.f))});
    }
    Runtime::Get().SubmitNpcAwareness(std::move(awareness));
  }

  // How hard our V is to see (proto::kStealth* flags, its Visibility stat,
  // the camo status effect on it), when it changes.
  static void SendStealth(std::int32_t flags, float visibility, Red::TweakDBID camo) {
    Runtime::Get().SubmitLocalStealth(
        {.flags = static_cast<std::uint8_t>(flags), .visibility = visibility, .camo = camo.value});
  }
  static std::int32_t RemoteStealthChanges(std::uint32_t player) {
    std::uint32_t changes = 0;
    Runtime::Get().RemoteStealth(player, changes);
    return static_cast<std::int32_t>(changes);
  }
  static std::int32_t RemoteStealthFlags(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto stealth = Runtime::Get().RemoteStealth(player, changes);
    return stealth ? stealth->flags : 0;
  }
  static float RemoteStealthVisibility(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto stealth = Runtime::Get().RemoteStealth(player, changes);
    return stealth ? stealth->visibility : 1.f;
  }
  static Red::TweakDBID RemoteStealthCamo(std::uint32_t player) {
    std::uint32_t changes = 0;
    const auto stealth = Runtime::Get().RemoteStealth(player, changes);
    return stealth ? Red::TweakDBID(stealth->camo) : Red::TweakDBID();
  }

  // Guest: a stimulus our V gave out, for the host's NPCs.
  static void SendNoise(std::int32_t stim, float radius, bool propagation) {
    Runtime::Get().SubmitLocalNoise(
        {.stim = static_cast<std::uint8_t>(stim), .radius = radius, .propagation = propagation});
  }
  // Host: the guests' noises since the last call.
  static Red::DynArray<TandemNoise> TakeNoises() {
    Red::DynArray<TandemNoise> out;
    for (const auto &noise : Runtime::Get().TakeRemoteNoises())
      out.EmplaceBack(TandemNoise{noise.player, noise.stim, noise.radius, noise.propagation});
    return out;
  }

  // flags: proto::kGone* (a death's kGoneNoPool).
  static void SendNpcGone(std::uint32_t npc, std::int32_t reason, std::uint32_t killer,
                          std::int32_t flags) {
    Runtime::Get().SubmitNpcGone({.npc = npc,
                                  .reason = static_cast<std::uint8_t>(reason),
                                  .killer = killer,
                                  .flags = static_cast<std::uint8_t>(flags)});
  }

  // Guest: the host's NPCs to spawn or remove.
  static Red::DynArray<TandemNpcEvent> TakeNpcEvents() {
    Red::DynArray<TandemNpcEvent> out;
    for (const auto &event : Runtime::Get().TakeNpcEvents()) {
      const auto &s = event.spawn;
      const auto turn = sync::FromYaw(s.yaw);
      // A character or a status effect our game lacks: a vanilla NPC of its
      // type in its usual look, or no effect.
      const bool spawn = event.kind == NpcEvent::Kind::Spawn;
      const auto record =
          spawn ? ModRecords::Get().Resolve(mods::Kind::Npc, s.record, s.hint,
                                            regions::Announcer(s.npc))
          : event.kind == NpcEvent::Kind::Effect
              ? ModRecords::Get().Resolve(mods::Kind::Effect, s.record, {}, event.player)
              : s.record;
      const auto appearance = spawn && record != s.record ? 0 : s.appearance;
      out.EmplaceBack(TandemNpcEvent{static_cast<std::int32_t>(event.kind),
                                     s.npc,
                                     Red::TweakDBID(record),
                                     Red::CName(appearance),
                                     s.position.x,
                                     s.position.y,
                                     s.position.z,
                                     turn.i,
                                     turn.j,
                                     turn.k,
                                     turn.r,
                                     event.reason,
                                     event.player,
                                     event.amount,
                                     event.flags,
                                     event.direction.x,
                                     event.direction.y,
                                     event.direction.z,
                                     event.attacker,
                                     !spawn               ? event.source
                                     : record == s.record ? s.variant
                                                          : 0});
    }
    return out;
  }

  // Quickhacks. Guest: we started uploading `action` on the host's NPC.
  static void SendNpcHack(std::uint32_t npc, Red::TweakDBID action, float seconds,
                          std::int32_t flags) {
    Runtime::Get().SubmitHack(proto::NpcHack{
        .npc = npc,
        .action = action.value,
        .uploadMs = static_cast<std::uint32_t>(std::clamp(seconds, 0.f, 600.f) * 1000.f),
        .flags = static_cast<std::uint8_t>(flags)});
  }
  // Host: an upload on one of our NPCs started (0), was done (1) or failed (2).
  static void SendNpcHackState(std::uint32_t npc, std::uint32_t player, Red::TweakDBID action,
                               std::int32_t step, float seconds) {
    if (step < 0 || step > static_cast<std::int32_t>(proto::HackStep::Failed))
      return;
    Runtime::Get().SubmitHack(proto::NpcHackState{
        .npc = npc,
        .player = player,
        .action = action.value,
        .step = static_cast<proto::HackStep>(step),
        .uploadMs = static_cast<std::uint32_t>(std::clamp(seconds, 0.f, 600.f) * 1000.f)});
  }
  // Host: a quickhack effect came onto (applied) or left one of our NPCs.
  static void SendNpcStatus(std::uint32_t npc, std::uint32_t player, Red::TweakDBID effect,
                            bool applied) {
    Runtime::Get().SubmitHack(
        proto::NpcStatus{.npc = npc, .player = player, .effect = effect.value, .applied = applied});
  }
  // Host: our NPC netrunner `npc` hacks player `player`'s V.
  static void SendPlayerHack(std::uint32_t player, std::uint32_t npc, Red::TweakDBID action,
                             std::int32_t flags) {
    Runtime::Get().SubmitHack(proto::PlayerHack{.player = player,
                                                .npc = npc,
                                                .action = action.value,
                                                .flags = static_cast<std::uint8_t>(flags)});
  }
  // We hacked the car player `driver` drives (proto::CarHack).
  static void SendVehicleHack(std::uint32_t driver, std::int32_t hack, float seconds) {
    if (hack < 0 || hack > static_cast<std::int32_t>(proto::CarHack::Accelerate))
      return;
    Runtime::Get().SubmitHack(proto::VehicleHack{
        .driver = driver, .hack = static_cast<proto::CarHack>(hack), .seconds = seconds});
  }
  // We hacked shared vehicle `id` (a TrafficId: TandemTraffic.IdOfBody),
  // proto::CarHack.
  static void SendTrafficHack(std::uint32_t id, std::int32_t hack, float seconds) {
    if (hack < 0 || hack > static_cast<std::int32_t>(proto::CarHack::Accelerate))
      return;
    Runtime::Get().SubmitHack(proto::TrafficHack{
        .id = id, .hack = static_cast<proto::CarHack>(hack), .seconds = seconds});
  }
  static Red::DynArray<TandemHackEvent> TakeHackEvents() {
    Red::DynArray<TandemHackEvent> out;
    for (const auto &event : Runtime::Get().TakeHackEvents())
      out.EmplaceBack(TandemHackEvent{static_cast<std::int32_t>(event.kind), event.npc,
                                      event.player, Red::TweakDBID(event.action), event.state,
                                      event.flags, event.seconds});
    return out;
  }
  // Grapples, takedowns, finishers, carried bodies (Takedowns.reds).
  // Guest: our V acts on the host's NPC; `record` or else `entity` is the item.
  static void SendNpcAction(std::uint32_t npc, std::int32_t kind, Red::CName name,
                            Red::TweakDBID record, Red::EntityID entity, float amount,
                            Red::Vector4 direction) {
    Runtime::Get().SubmitNpcAction({.npc = npc,
                                    .kind = static_cast<proto::NpcActionKind>(kind),
                                    .name = name.hash,
                                    .item = record.value ? record.value : entity.hash,
                                    .amount = amount,
                                    .direction = {direction.X, direction.Y, direction.Z}});
  }
  // Host: the answer to a guest's request, to that guest only.
  static void SendNpcActionReply(std::uint32_t player, std::uint32_t npc, std::int32_t kind,
                                 bool accepted, std::int32_t reason) {
    Runtime::Get().SubmitNpcActionReply(player, {.npc = npc,
                                                 .kind = static_cast<proto::NpcActionKind>(kind),
                                                 .accepted = accepted,
                                                 .reason = static_cast<std::uint8_t>(reason)});
  }
  // Host: who holds an NPC now (player 0: released).
  static void SendNpcHold(std::uint32_t npc, std::uint32_t player, std::int32_t how,
                          Red::CName name) {
    Runtime::Get().SubmitNpcHold({.npc = npc,
                                  .player = player,
                                  .how = static_cast<proto::NpcHoldKind>(how),
                                  .name = name.hash});
  }
  // Host: an NPC's reaction for one player's game.
  static void SendNpcCue(std::uint32_t npc, std::uint32_t player, std::int32_t cue) {
    Runtime::Get().SubmitNpcCue(
        {.npc = npc, .player = player, .cue = static_cast<proto::NpcCueKind>(cue)});
  }
  static Red::DynArray<TandemNpcAction> TakeNpcActions() {
    Red::DynArray<TandemNpcAction> out;
    for (const auto &e : Runtime::Get().TakeActionEvents()) {
      TandemNpcAction action{.kind = static_cast<std::int32_t>(e.kind),
                             .npc = e.npc,
                             .player = e.player,
                             .action = e.action,
                             .name = Red::CName(e.name),
                             .record = Red::TweakDBID(e.item),
                             .amount = e.amount,
                             .dx = e.direction.x,
                             .dy = e.direction.y,
                             .dz = e.direction.z,
                             .accepted = e.accepted,
                             .reason = e.reason};
      action.entity.hash = e.item;
      out.EmplaceBack(action);
    }
    return out;
  }
  // The controller leaves this puppet (player or NpcPuppetId) where it is.
  static void HoldPuppet(std::uint32_t player, bool hold) {
    Runtime::Get().HoldPuppet(player, hold);
  }
  // Our controller keeps this puppet's body (an NPC proxy's,
  // npcs::KeepsController; a remote V's, puppets::KeepsBody) against the
  // game's own controllers (the AttachController hook).
  static void KeepPuppetController(std::uint32_t player, bool keep) {
    Runtime::Get().KeepPuppetController(player, keep);
  }
  // Loot: the token of our next drop (SendWorldItem), new for this game
  // run. A script's own count began again with each world: after a load
  // inside the session a bag of the world before, shown at the trip home's
  // verdict, took the place of a new drop of ours under the same token
  // (pass 5, 2026-12-15).
  static std::uint32_t NextDropToken() {
    static std::atomic<std::uint32_t> s_token{0};
    return ++s_token;
  }
  // Loot: our V dropped a bag of stacks from its inventory, or a vending
  // machine (`machine`, none for a bag) dropped what our V bought (a shared
  // world item: the host numbers it, `token` is ours), or picked up a stack
  // of one (a claim: the first one to reach the host keeps it).
  static void SendWorldItem(std::uint32_t token, Red::Vector4 position,
                            Red::DynArray<Red::TweakDBID> records,
                            Red::DynArray<std::uint32_t> seeds,
                            Red::DynArray<std::int32_t> quantities, Red::EntityID machine) {
    proto::WorldItem item{
        .token = token, .position = {position.X, position.Y, position.Z}, .machine = machine.hash};
    for (std::uint32_t i = 0; i < records.Size() && i < seeds.Size() && i < quantities.Size() &&
                              item.stacks.size() < proto::kMaxWorldItemStacks;
         ++i)
      if (quantities[i] > 0)
        item.stacks.push_back({.record = records[i].value,
                               .seed = seeds[i],
                               .quantity = static_cast<std::uint32_t>(quantities[i])});
    if (!item.stacks.empty())
      Runtime::Get().SubmitLoot(std::move(item));
  }
  static void TakeWorldItem(std::uint32_t id, std::int32_t stack) {
    if (stack >= 0 && stack < static_cast<std::int32_t>(proto::kMaxWorldItemStacks))
      Runtime::Get().SubmitLoot(proto::WorldItemTaken{id, static_cast<std::uint8_t>(stack)});
  }
  // World items appearing (one event per stack) and stacks taken.
  static Red::DynArray<TandemLootEvent> TakeLootEvents() {
    Red::DynArray<TandemLootEvent> out;
    for (const auto &message : Runtime::Get().TakeLoot()) {
      if (const auto *item = std::get_if<proto::WorldItem>(&message)) {
        for (std::size_t i = 0; i < item->stacks.size(); ++i) {
          const auto &stack = item->stacks[i];
          out.EmplaceBack(TandemLootEvent{
              .kind = 1,
              .id = item->id,
              .player = item->dropper,
              .token = item->token,
              .stack = static_cast<std::int32_t>(i),
              .stacks = static_cast<std::int32_t>(item->stacks.size()),
              // An item our game lacks cannot lie here: none (Loot.reds
              // leaves that stack to the others, the dropper included).
              .record = Red::TweakDBID(
                  ModRecords::Get().Resolve(mods::Kind::Item, stack.record, {}, item->dropper)),
              .seed = stack.seed,
              .quantity = static_cast<std::int32_t>(stack.quantity),
              .x = item->position.x,
              .y = item->position.y,
              .z = item->position.z,
              .machine = Red::EntityID(item->machine),
          });
        }
      } else if (const auto *shared = std::get_if<proto::SharedItem>(&message)) {
        out.EmplaceBack(TandemLootEvent{
            .kind = shared->kind == proto::kSharedOnCorpse ? 4 : 3,
            .id = shared->npc,
            .player = shared->player,
            .record = Red::TweakDBID(ModRecords::Get().Resolve(
                mods::Kind::Item, shared->item.record, {}, shared->player)),
            .seed = shared->item.seed,
            .quantity = static_cast<std::int32_t>(shared->item.quantity),
        });
      } else if (const auto *taken = std::get_if<proto::WorldItemTaken>(&message)) {
        out.EmplaceBack(TandemLootEvent{
            .kind = 2, .id = taken->id, .player = taken->taker, .stack = taken->stack});
      } else {
        HearSharedLoot(message);
      }
    }
    return out;
  }
  // Devices: what one of ours is now (host: the session's record follows
  // it; `by`: the player whose request made it so, 0: our world), what our V
  // made one (guest: a request to the host), or one that came into our
  // world (guest: the host says what it is when it differs).
  // An entity's id as the logs and tandem-peer write it (hex).
  static Red::CString EntityHex(Red::EntityID entity) {
    return Red::CString(std::format("{:x}", entity.hash).c_str());
  }
  static void ReportDevice(Red::EntityID entity, Red::CName cls, std::int32_t status,
                           std::int32_t flags, std::int32_t value, std::uint32_t by) {
    if (auto state = DeviceOf(entity, cls, status, flags, value)) {
      state->by = by;
      Runtime::Get().SubmitDevice(*state);
    }
  }
  static void UseDevice(Red::EntityID entity, Red::CName cls, std::int32_t status,
                        std::int32_t flags, std::int32_t value) {
    if (const auto state = DeviceOf(entity, cls, status, flags, value))
      Runtime::Get().SubmitDevice(proto::DeviceUse{.entity = state->entity,
                                                   .cls = state->cls,
                                                   .status = state->status,
                                                   .flags = state->flags,
                                                   .value = state->value});
  }
  static void AskDevice(Red::EntityID entity, Red::CName cls, std::int32_t status,
                        std::int32_t flags, std::int32_t value) {
    if (auto state = DeviceOf(entity, cls, status, flags, value)) {
      state->how = proto::kDeviceAsk;
      Runtime::Get().SubmitDevice(*state);
    }
  }
  // Breach Protocol: our V's breach, as the game's minigame blackboard has
  // it (npc: the NPC breached through the quickhack, 0: a network; player:
  // host only, another player whose NPC breach our game resolved to its
  // network, 0: ours).
  static void SendBreach(Red::EntityID entity, Red::CName cls, std::uint32_t npc,
                         Red::DynArray<Red::TweakDBID> programs,
                         Red::DynArray<Red::TweakDBID> traps, std::int32_t flags,
                         std::uint32_t player) {
    proto::Breach breach{
        .player = player,
        .entity = entity.hash,
        .cls = cls.hash,
        .npc = npc,
        .flags = static_cast<std::uint8_t>(flags & (proto::kBreachRemote | proto::kBreachFailed))};
    if (breach.entity != 0 && breach.cls == 0)
      return;
    for (std::uint32_t i = 0; i < programs.Size() && i < proto::kMaxBreachPrograms; ++i)
      breach.programs.push_back(programs[i].value);
    for (std::uint32_t i = 0; i < traps.Size() && i < proto::kMaxBreachPrograms; ++i)
      breach.traps.push_back(traps[i].value);
    if (breach.entity != 0 || breach.npc != 0)
      Runtime::Get().SubmitBreach(std::move(breach));
  }
  // Our won breaches waiting for the host's grant, and those it settled
  // (the game thread only).
  static devices::BreachHolds &BreachHolds() {
    static devices::BreachHolds holds;
    return holds;
  }
  static std::vector<devices::BreachHolds::Decision> &BreachDecided() {
    static std::vector<devices::BreachHolds::Decision> decided;
    return decided;
  }
  // Our breach `hold` (one per minigame won) waits for the host's word on
  // this network, or this NPC.
  static void HoldBreach(std::int32_t hold, Red::EntityID entity, Red::CName cls,
                         std::uint32_t npc) {
    BreachHolds().Hold(static_cast<std::uint32_t>(hold), {{entity.hash, cls.hash}, npc},
                       net::NowUs());
  }
  // The holds settled since the last call: by the host's answers
  // (TakeBreachEvents), by its silence, or (inSession false) by the
  // session's end.
  static Red::DynArray<TandemBreachDecision> TakeBreachDecisions(bool inSession) {
    auto &decided = BreachDecided();
    for (const auto &late : inSession ? BreachHolds().Expire(net::NowUs()) : BreachHolds().End())
      decided.push_back(late);
    Red::DynArray<TandemBreachDecision> out;
    for (const auto &decision : decided)
      out.EmplaceBack(TandemBreachDecision{.hold = static_cast<std::int32_t>(decision.hold),
                                           .paid = decision.paid,
                                           .player = decision.by,
                                           .answered = decision.answered});
    decided.clear();
    return out;
  }
  // The daemons of the last TakeBreachEvents, by index.
  static std::vector<proto::Breach> &TakenBreaches() {
    static std::vector<proto::Breach> taken; // the game thread only
    return taken;
  }
  static Red::DynArray<TandemBreachEvent> TakeBreachEvents() {
    Red::DynArray<TandemBreachEvent> out;
    auto &taken = TakenBreaches();
    taken.clear();
    for (auto &message : Runtime::Get().TakeBreaches()) {
      if (auto *breach = std::get_if<proto::Breach>(&message)) {
        out.EmplaceBack(TandemBreachEvent{.kind = 1,
                                          .index = static_cast<std::int32_t>(taken.size()),
                                          .player = breach->player,
                                          .entity = Red::EntityID(breach->entity),
                                          .cls = Red::CName(breach->cls),
                                          .npc = breach->npc,
                                          .flags = breach->flags});
        taken.push_back(std::move(*breach));
      } else if (const auto *result = std::get_if<proto::BreachResult>(&message)) {
        if (const auto decision = BreachHolds().Answer(*result))
          BreachDecided().push_back(*decision);
        out.EmplaceBack(TandemBreachEvent{.kind = 2,
                                          .index = -1,
                                          .player = result->by,
                                          .entity = Red::EntityID(result->entity),
                                          .cls = Red::CName(result->cls),
                                          .npc = result->npc,
                                          .verdict = static_cast<std::int32_t>(result->verdict)});
      }
    }
    return out;
  }
  static Red::DynArray<Red::TweakDBID> Ids(const std::vector<std::uint64_t> &ids) {
    Red::DynArray<Red::TweakDBID> out;
    for (const auto id : ids)
      out.EmplaceBack(Red::TweakDBID(id));
    return out;
  }
  static Red::DynArray<Red::TweakDBID> BreachPrograms(std::int32_t index) {
    const auto &taken = TakenBreaches();
    if (index < 0 || static_cast<std::size_t>(index) >= taken.size())
      return {};
    return Ids(taken[index].programs);
  }
  static Red::DynArray<Red::TweakDBID> BreachTraps(std::int32_t index) {
    const auto &taken = TakenBreaches();
    if (index < 0 || static_cast<std::size_t>(index) >= taken.size())
      return {};
    return Ids(taken[index].traps);
  }
  static Red::DynArray<TandemDeviceEvent> TakeDeviceEvents() {
    Red::DynArray<TandemDeviceEvent> out;
    for (const auto &message : Runtime::Get().TakeDevices()) {
      if (const auto *state = std::get_if<proto::DeviceState>(&message)) {
        out.EmplaceBack(TandemDeviceEvent{
            .kind = state->how == proto::kDeviceAsk ? 2 : 1,
            .entity = Red::EntityID(state->entity),
            .cls = Red::CName(state->cls),
            .status = state->status,
            .flags = state->flags,
            .value = state->value,
            .player = state->by,
            .quiet = state->how == proto::kDeviceQuiet,
        });
      } else if (const auto *use = std::get_if<proto::DeviceUse>(&message)) {
        out.EmplaceBack(TandemDeviceEvent{
            .kind = 3,
            .entity = Red::EntityID(use->entity),
            .cls = Red::CName(use->cls),
            .status = use->status,
            .flags = use->flags,
            .value = use->value,
            .player = use->player,
        });
      } else if (std::holds_alternative<proto::DeviceSet>(message)) {
        out.EmplaceBack(TandemDeviceEvent{.kind = 4});
      }
    }
    return out;
  }
  // A quest or important item our V got (kind 0), or (host) one on our NPC
  // `npc`'s corpse (kind 1): every other player gets it.
  static void SendSharedItem(std::int32_t kind, std::uint32_t npc, Red::TweakDBID record,
                             std::uint32_t seed, std::int32_t quantity) {
    if (kind != proto::kSharedLooted && kind != proto::kSharedOnCorpse)
      return;
    Runtime::Get().SubmitLoot(
        proto::SharedItem{.kind = static_cast<std::uint8_t>(kind),
                          .npc = npc,
                          .item = {.record = record.value,
                                   .seed = seed,
                                   .quantity = static_cast<std::uint32_t>(std::max(quantity, 1))}});
  }
  // Our player id in the session (0: not in one).
  static std::uint32_t You() { return Runtime::Get().You(); }

  // Down and out (Revive.reds). Our V's life (proto::Life: 0 up, 1 down,
  // 2 out) and proto::kVitals* flags, when they change.
  static void SendVitals(std::int32_t life, std::int32_t flags) {
    if (life < 0 || life > static_cast<std::int32_t>(proto::Life::Out))
      return;
    Runtime::Get().SubmitLocalVitals(
        {.life = static_cast<proto::Life>(life), .flags = static_cast<std::uint8_t>(flags)});
  }
  // The other players in the session (whatever their life), and how many
  // times that or their lives changed (0: never).
  static Red::DynArray<std::uint32_t> OtherPlayers() {
    std::uint32_t changes = 0;
    Red::DynArray<std::uint32_t> out;
    for (const auto &vitals : Runtime::Get().OthersLives(changes))
      out.EmplaceBack(vitals.player);
    return out;
  }
  static std::int32_t LivesChanges() {
    std::uint32_t changes = 0;
    Runtime::Get().OthersLives(changes);
    return static_cast<std::int32_t>(changes);
  }
  // Another player's life (0 up, also when unknown) and its flags.
  static std::int32_t RemoteLife(std::uint32_t player) {
    std::uint32_t changes = 0;
    for (const auto &vitals : Runtime::Get().OthersLives(changes))
      if (vitals.player == player)
        return static_cast<std::int32_t>(vitals.life);
    return 0;
  }
  static std::int32_t RemoteVitalsFlags(std::uint32_t player) {
    std::uint32_t changes = 0;
    for (const auto &vitals : Runtime::Get().OthersLives(changes))
      if (vitals.player == player)
        return vitals.flags;
    return 0;
  }
  // We revive `target`'s downed V: 0 start, 1 cancel, 2 done.
  static void SendRevive(std::uint32_t target, std::int32_t step) {
    if (step < 0 || step > static_cast<std::int32_t>(proto::ReviveStep::Done))
      return;
    Runtime::Get().SubmitRevive({.target = target, .step = static_cast<proto::ReviveStep>(step)});
  }
  // Revives of our V since the last call.
  static Red::DynArray<TandemReviveEvent> TakeRevives() {
    Red::DynArray<TandemReviveEvent> out;
    for (const auto &revive : Runtime::Get().TakeRevives())
      out.EmplaceBack(TandemReviveEvent{revive.player, static_cast<std::int32_t>(revive.step)});
    return out;
  }
  // How many times a session was lost (no V up) since the game started.
  static std::int32_t SessionLosses() {
    return static_cast<std::int32_t>(Runtime::Get().SessionLosses());
  }
  // Host: an NPC's animation state changed (NpcAnims.reds samples them).
  static void SendNpcAnim(std::uint32_t npc, std::int32_t highLevel, std::int32_t upperBody,
                          std::int32_t stance, std::int32_t flags, Red::TweakDBID weapon,
                          std::uint32_t target, std::uint64_t workspot, std::int32_t workspotEntry,
                          Red::CName workspotAnim, Red::CName aiEvent, std::int32_t aiSeq) {
    Runtime::Get().SubmitNpcAnim({.npc = npc,
                                  .highLevel = static_cast<std::uint8_t>(highLevel),
                                  .upperBody = static_cast<std::uint8_t>(upperBody),
                                  .stance = static_cast<std::uint8_t>(stance),
                                  .flags = static_cast<std::uint8_t>(flags),
                                  .weapon = weapon.value,
                                  .target = target,
                                  .workspot = workspot,
                                  .workspotEntry = static_cast<std::uint32_t>(workspotEntry),
                                  .workspotAnim = workspotAnim.hash,
                                  .aiEvent = aiEvent.hash,
                                  .aiSeq = static_cast<std::uint8_t>(aiSeq)});
  }
  // Host: one of its NPCs fired (or reloaded).
  static void SendNpcShot(std::uint32_t npc, std::int32_t effect, Red::Vector4 target) {
    Runtime::Get().SubmitNpcShot({.npc = npc,
                                  .effect = static_cast<std::uint8_t>(effect),
                                  .target = {target.X, target.Y, target.Z}});
  }
  // Guest: the host's NPCs' animation states and shots since the last ask.
  static Red::DynArray<TandemNpcAnim> TakeNpcAnims() {
    Red::DynArray<TandemNpcAnim> out;
    for (const auto &a : Runtime::Get().TakeNpcAnims())
      out.EmplaceBack(TandemNpcAnim{
          a.npc, a.highLevel, a.upperBody, a.stance, a.flags, Red::TweakDBID(a.weapon), a.target,
          a.workspot, static_cast<std::int32_t>(a.workspotEntry), Red::CName(a.workspotAnim),
          Red::CName(a.aiEvent), static_cast<std::int32_t>(a.aiSeq)});
    return out;
  }
  static Red::DynArray<TandemNpcShot> TakeNpcShots() {
    Red::DynArray<TandemNpcShot> out;
    for (const auto &shot : Runtime::Get().TakeNpcShots())
      out.EmplaceBack(
          TandemNpcShot{shot.npc, shot.effect, shot.target.x, shot.target.y, shot.target.z});
    return out;
  }
  // Writes a resource path (a depot path hash, the same in every copy of the
  // game) into an async resource reference property, found by its RTTI name
  // and type: redscript cannot make a ResourceAsyncRef from a hash.
  static bool SetResourcePath(Red::Handle<Red::IScriptable> object, Red::CName property,
                              std::uint64_t path) {
    if (!object)
      return false;
    const auto *field = object->GetType()->GetProperty(property);
    if (!field || !field->type ||
        field->type->GetType() != Red::rtti::ERTTIType::ResourceAsyncReference) {
      log::Warn("resource path: {} has no async resource property {}",
                object->GetType()->GetName().ToString(), property.ToString());
      return false;
    }
    auto *reference = reinterpret_cast<Red::ResourceAsyncReference<> *>(
        reinterpret_cast<std::uint8_t *>(object.GetPtr()) + field->valueOffset);
    reference->path = Red::ResourcePath(path);
    return true;
  }

  // The puppet id the controller and tracks know an NPC proxy by.
  static std::uint32_t NpcPuppetId(std::uint32_t npc) { return kNpcPuppetBase + npc; }

  // Fast travel together: offer `to` (0: everyone) to come to us, where we
  // stand (and at which fast travel point, if any). Answers our offer's id.
  static std::uint32_t SendRegroup(std::uint32_t to, std::int32_t reason, Red::TweakDBID point,
                                   Red::NodeRef marker, Red::Vector4 position,
                                   Red::Quaternion orientation, Red::CString label) {
    return Runtime::Get().SubmitRegroup(
        {.to = to,
         .reason = static_cast<proto::RegroupReason>(std::clamp(reason, 0, 3)),
         .point = point.value,
         .marker = marker.hash,
         .position = {position.X, position.Y, position.Z},
         .yaw = YawOfQuaternion(orientation),
         .label = label.c_str()});
  }
  // Host: our V taken far with no travel of ours (travel::TakenFar): kept,
  // and offered to the others as our loading screen shows. TakenFarStands:
  // it has stood a second there, offer it now? (false: it was, and there it
  // is). TakenFarClear: explained after all.
  static void TakenFar(Red::Vector4 position, Red::Quaternion orientation) {
    Runtime::Get().TakenFar({{position.X, position.Y, position.Z}, YawOfQuaternion(orientation)});
  }
  static bool TakenFarStands(Red::Vector4 position) {
    return Runtime::Get().TakenFarStands({position.X, position.Y, position.Z});
  }
  static void TakenFarClear() { Runtime::Get().TakenFarClear(); }
  // A guest: the host was taken: along with it (travel::GoesAlong)? 0
  // offered as any, 1 at once, 2 once its loading screen is over, 3 a gate
  // between: offered.
  static std::int32_t GoesAlong(bool taken, bool grouped, float beside, bool gateBetween,
                                bool gateMayLie, bool hostLoads, bool locked) {
    return static_cast<std::int32_t>(travel::GoesAlong({.taken = taken,
                                                        .grouped = grouped,
                                                        .beside = beside,
                                                        .gateBetween = gateBetween,
                                                        .gateMayLie = gateMayLie,
                                                        .hostLoads = hostLoads,
                                                        .locked = locked}));
  }
  // A join our player chooses (travel::HowToJoin): 0 beside them, 1 they
  // fight, 2 hunted, 3 again too soon, 4 to a point near them, 5 on foot.
  static std::int32_t HowToJoin(bool fights, bool hunted, bool guarded, bool lockedIn, float since,
                                float pointToThem, float usToThem) {
    return static_cast<std::int32_t>(travel::HowToJoin({.fights = fights,
                                                        .hunted = hunted,
                                                        .guarded = guarded,
                                                        .lockedIn = lockedIn,
                                                        .since = since,
                                                        .pointToThem = pointToThem,
                                                        .usToThem = usToThem}));
  }
  static std::int32_t JoinAgainIn(float since) { return travel::JoinAgainIn(since); }
  // Our answer to player `to`'s offer (offer 0: we come on our own).
  static void SendRegroupAnswer(std::uint32_t to, std::uint32_t offer, bool accepted) {
    Runtime::Get().SubmitRegroupAnswer({.to = to, .offer = offer, .accepted = accepted});
  }
  // The others' offers and answers since the last call.
  static Red::DynArray<TandemRegroup> TakeRegroups() {
    Red::DynArray<TandemRegroup> out;
    for (const auto &event : Runtime::Get().TakeRegroupEvents()) {
      TandemRegroup item;
      item.kind = static_cast<std::int32_t>(event.kind);
      if (event.kind == RegroupEvent::Kind::Offer) {
        const auto &o = event.offer;
        item.player = o.from;
        item.offer = o.offer;
        item.reason = static_cast<std::int32_t>(o.reason);
        item.point = Red::TweakDBID(o.point);
        item.marker = o.marker;
        item.x = o.position.x;
        item.y = o.position.y;
        item.z = o.position.z;
        item.yaw = o.yaw;
        item.label = Red::CString(o.label.c_str());
      } else {
        item.player = event.answer.from;
        item.offer = event.answer.offer;
        item.accepted = event.answer.accepted;
      }
      out.EmplaceBack(std::move(item));
    }
    return out;
  }
  // A node reference as the number that names it in every game, and back.
  static std::uint64_t NodeRefHash(Red::NodeRef node) { return node.hash; }
  static Red::NodeRef NodeRefOf(std::uint64_t hash) { return Red::NodeRef(hash); }

  static void Log(Red::CString text) {
    const std::string_view line(text.c_str());
    log::InfoOf(KindOfText(line), line, "[script] {}", line);
  }
  // A detail for `log = debug` only (log.hpp): per hit, shot, proxy.
  static void LogDebug(Red::CString text) { log::Debug("[script] {}", text.c_str()); }

  // ---- the thread probe (threads.hpp; docs/architecture/testing.md) ----
  // TandemSystem.OnTick begins and ends (its thread: the game thread). Its
  // beginning stamps the watchdog's frame too (Runtime::NoteGameFrame), in
  // a session or not: solo, nothing else does, and the stall watch after a
  // session (stall.cpp) read a stale stamp as a game silent ever since.
  // Two of them in one engine frame, frame after frame: a second chain of
  // the tick (observer::TickTwice), said once and registered (`tick twice`):
  // everything the tick does then runs twice, every scenario fails on it.
  static void ScriptTickBegin() {
    Runtime::Get().NoteGameFrame();
    threads::TickBegin();
    static observer::TickWatch watch;
    if (observer::TickTwice(watch, Runtime::Get().EngineFrame())) {
      log::Warn("tick: our script tick ran twice in one engine frame, {} frames in a row: a "
                "second chain of it",
                observer::kTwiceFrames);
      Degradations::Get().Fallback(
          "tick twice", "our script tick ran twice in one engine frame (a second chain)");
    }
  }
  static void ScriptTickEnd() { threads::TickEnd(); }
  // Any thread: are we on the game thread (the last script tick's)?
  static bool OnGameThread() { return threads::OnGameThread(); }
  // Any thread, first in a hook that tools/scripts-threads.known lists:
  // counted (beside the tick, inside it, between ticks), and logged the first
  // time it runs beside the tick.
  static void HookRan(Red::CName name) {
    threads::HookRan(name.hash, [](std::uint64_t hash) { return Red::CName(hash).ToString(); });
  }
  // tools/game.sh cmd threads, and a session's end: the hooks seen so far.
  static void ThreadsReport() { threads::Report(); }
  // (test) The game thread: one more record for the record watch (a test
  // game's counts of TweakDB records, engine/record_watch.hpp). 1 added, 0
  // watched already, -1 the list full.
  static std::int32_t WatchRecord(Red::TweakDBID record) {
    return engine::WatchRecord(record.value);
  }
  // Any thread: the game's loading screen shows (Loading.reds): the
  // watchdog and the observer take it as a pause (Runtime::NoteLoadingSign,
  // an atomic store).
  static void LoadingSign() { Runtime::Get().NoteLoadingSign(); }
  // The game thread: our time skip is applied (Activities.reds MoveClock):
  // the watchdog and the observer take the engine's frames that stop
  // behind its world's rebuild as held (Runtime::NoteSkipSign).
  static void SkipSign() { Runtime::Get().NoteSkipSign(); }

  // ---- frame cost and fairness (docs/architecture/netcode.md) ----
  // The script tick's section `section` begins (perf.hpp kTickSections; 0:
  // the tick begins, -1: it ends).
  static void PerfMark(std::int32_t section) { Perf::Get().Mark(section); }
  // Microseconds since this tick began (0: none running): a frame's budget.
  static float PerfTickUs() { return Perf::Get().TickUs(); }
  // A count for this tick (perf.hpp TickNote), named on a slow tick's line.
  static void PerfNote(std::int32_t note, std::int32_t value) {
    if (note >= 0)
      Perf::Get().Note(static_cast<TickNote>(note), value);
  }
  // tools/game.sh cmd perf: the frame cost, queues and traffic now.
  static void PerfReport() { Runtime::Get().RequestPerfReport(); }
  // Host: is guest `player`'s V within `limit` metres of our NPC `npc`, as
  // that guest saw them when it asked (tandem/lagcomp.hpp)? `puppetAt` and
  // `npcAt` are where they are here now.
  static bool InReach(std::uint32_t player, std::uint32_t npc, Red::Vector4 puppetAt,
                      Red::Vector4 npcAt, float limit) {
    const auto reach = Runtime::Get().ReachOf(player, npc, {puppetAt.X, puppetAt.Y, puppetAt.Z},
                                              {npcAt.X, npcAt.Y, npcAt.Z}, limit);
    log::Debug(
        "reach: player {} to npc {}: {:.2f} m now, {:.2f} m as it saw them, limit {:.1f}: {}",
        player, npc, reach.now, reach.seen, limit, reach.ok ? "in reach" : "too far");
    return reach.ok;
  }

  RTTI_IMPL_TYPEINFO(TandemNative);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemEvent, "TandemEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(name);
  RTTI_PROPERTY(body);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemNpcEvent, "TandemNpcEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(appearance);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(i);
  RTTI_PROPERTY(j);
  RTTI_PROPERTY(k);
  RTTI_PROPERTY(r);
  RTTI_PROPERTY(reason);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(amount);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(dx);
  RTTI_PROPERTY(dy);
  RTTI_PROPERTY(dz);
  RTTI_PROPERTY(attacker);
  RTTI_PROPERTY(source);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemNpcAnim, "TandemNpcAnim", {
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(highLevel);
  RTTI_PROPERTY(upperBody);
  RTTI_PROPERTY(stance);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(weapon);
  RTTI_PROPERTY(target);
  RTTI_PROPERTY(workspot);
  RTTI_PROPERTY(workspotEntry);
  RTTI_PROPERTY(workspotAnim);
  RTTI_PROPERTY(aiEvent);
  RTTI_PROPERTY(aiSeq);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemNpcShot, "TandemNpcShot", {
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(effect);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemHackEvent, "TandemHackEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(action);
  RTTI_PROPERTY(state);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(seconds);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemShotAt, "TandemShotAt", {
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(attack);
  RTTI_PROPERTY(weapon);
  RTTI_PROPERTY(tbh);
  RTTI_PROPERTY(trigger);
  RTTI_PROPERTY(factor);
  RTTI_PROPERTY(boost);
  RTTI_PROPERTY(boostSeconds);
  RTTI_PROPERTY(flags);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemShotHit, "TandemShotHit", {
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(dx);
  RTTI_PROPERTY(dy);
  RTTI_PROPERTY(dz);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemPlayerHit, "TandemPlayerHit", {
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(physical);
  RTTI_PROPERTY(thermal);
  RTTI_PROPERTY(electric);
  RTTI_PROPERTY(chemical);
  RTTI_PROPERTY(attackType);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(pierce);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(dx);
  RTTI_PROPERTY(dy);
  RTTI_PROPERTY(dz);
  RTTI_PROPERTY(attack);
  RTTI_PROPERTY(weapon);
});
RTTI_DEFINE_CLASS(tandem::plugin::TandemNoise, "TandemNoise", {
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(stim);
  RTTI_PROPERTY(radius);
  RTTI_PROPERTY(propagation);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemNpcAction, "TandemNpcAction", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(action);
  RTTI_PROPERTY(name);
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(amount);
  RTTI_PROPERTY(dx);
  RTTI_PROPERTY(dy);
  RTTI_PROPERTY(dz);
  RTTI_PROPERTY(accepted);
  RTTI_PROPERTY(reason);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemRegroup, "TandemRegroup", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(offer);
  RTTI_PROPERTY(reason);
  RTTI_PROPERTY(point);
  RTTI_PROPERTY(marker);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(yaw);
  RTTI_PROPERTY(label);
  RTTI_PROPERTY(accepted);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemLootEvent, "TandemLootEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(id);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(token);
  RTTI_PROPERTY(stack);
  RTTI_PROPERTY(stacks);
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(seed);
  RTTI_PROPERTY(quantity);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(machine);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemDeviceEvent, "TandemDeviceEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(cls);
  RTTI_PROPERTY(status);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(value);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(quiet);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemBreachEvent, "TandemBreachEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(index);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(cls);
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(verdict);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemBreachDecision, "TandemBreachDecision", {
  RTTI_PROPERTY(hold);
  RTTI_PROPERTY(paid);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(answered);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemReviveEvent, "TandemReviveEvent", {
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(step);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemShot, "TandemShot", {
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(left);
  RTTI_PROPERTY(effect);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemRecordHint, "TandemRecordHint", {
  RTTI_PROPERTY(type);
  RTTI_PROPERTY(tag);
  RTTI_PROPERTY(size);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemStatus, "TandemStatus", {
  RTTI_PROPERTY(role);
  RTTI_PROPERTY(state);
  RTTI_PROPERTY(address);
  RTTI_PROPERTY(port);
  RTTI_PROPERTY(you);
  RTTI_PROPERTY(host);
  RTTI_PROPERTY(players);
  RTTI_PROPERTY(pingMs);
  RTTI_PROPERTY(detail);
  RTTI_PROPERTY(fromMenu);
  RTTI_PROPERTY(joinCode);
  RTTI_PROPERTY(hostId);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemPlayer, "TandemPlayer", {
  RTTI_PROPERTY(id);
  RTTI_PROPERTY(name);
  RTTI_PROPERTY(pingMs);
  RTTI_PROPERTY(host);
  RTTI_PROPERTY(you);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemHost, "TandemHost", {
  RTTI_PROPERTY(address);
  RTTI_PROPERTY(port);
  RTTI_PROPERTY(name);
  RTTI_PROPERTY(code);
  RTTI_PROPERTY(key);
  RTTI_PROPERTY(hostId);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemTimeChange, "TandemTimeChange", {
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(factor);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemSlowing, "TandemSlowing", {
  RTTI_PROPERTY(world);
  RTTI_PROPERTY(ourV);
  RTTI_PROPERTY(by);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemNative, "TandemNative", {
  RTTI_METHOD(IsConfigured);
  RTTI_METHOD(IsStarted);
  RTTI_METHOD(Start);
  RTTI_METHOD(Stop);
  RTTI_METHOD(StartHost);
  RTTI_METHOD(Join);
  RTTI_METHOD(ParseAddress);
  RTTI_METHOD(AddressProblem);
  RTTI_METHOD(Leave);
  RTTI_METHOD(ChooseArrival);
  RTTI_METHOD(Arriving);
  RTTI_METHOD(TakeArrival);
  RTTI_METHOD(ResetChoice);
  RTTI_METHOD(WaitingLeft);
  RTTI_METHOD(Waiting);
  RTTI_METHOD(WaitingDown);
  RTTI_METHOD(WaitingFor);
  RTTI_METHOD(SessionStatus);
  RTTI_METHOD(SessionPlayers);
  RTTI_METHOD(RecentHosts);
  RTTI_METHOD(HostKeyOf);
  RTTI_METHOD(LocalAddresses);
  RTTI_METHOD(DefaultPort);
  RTTI_METHOD(CompatProblems);
  RTTI_METHOD(SetExpansion);
  RTTI_METHOD(CompatWarnings);
  RTTI_METHOD(WriteReport);
  RTTI_METHOD(RecorderOn);
  RTTI_METHOD(Recording);
  RTTI_METHOD(RecorderPose);
  RTTI_METHOD(RecorderStreams);
  RTTI_METHOD(RecorderStart);
  RTTI_METHOD(RecorderLeft);
  RTTI_METHOD(RecorderTick);
  RTTI_METHOD(RecorderCut);
  RTTI_METHOD(RecorderSet);
  RTTI_METHOD(Setting);
  RTTI_METHOD(SetSetting);
  RTTI_METHOD(NameToAsk);
  RTTI_METHOD(NameAsked);
  RTTI_METHOD(NameProblem);
  RTTI_METHOD(RecorderStatus);
  RTTI_METHOD(ObserverOn);
  RTTI_METHOD(ObserveDistrict);
  RTTI_METHOD(ObserverCommand);
  RTTI_METHOD(SendLocalState);
  RTTI_METHOD(TakeEvents);
  RTTI_METHOD(RegisterPuppet);
  RTTI_METHOD(UnregisterPuppet);
  RTTI_METHOD(PuppetRoom);
  RTTI_METHOD(WantsController);
  RTTI_METHOD(AttachController);
  RTTI_METHOD(BodyDriver);
  RTTI_METHOD(RemotePosition);
  RTTI_METHOD(RemoteYaw);
  RTTI_METHOD(RemoteSpeed);
  RTTI_METHOD(RemoteStance);
  RTTI_METHOD(TakeSnap);
  RTTI_METHOD(RemotePlacement);
  RTTI_METHOD(SceneAnimationSeen);
  RTTI_METHOD(SceneAnimation);
  RTTI_METHOD(SeatMoving);
  RTTI_METHOD(RemotePoseUs);
  RTTI_METHOD(PuppetRecord);
  RTTI_METHOD(IsProbe);
  RTTI_METHOD(ClipLengths);
  RTTI_METHOD(ApplyLook);
  RTTI_METHOD(TakeCommand);
  RTTI_METHOD(EngineOn);
  RTTI_METHOD(EngineOff);
  RTTI_METHOD(EngineReport);
  RTTI_METHOD(MarkThirdPerson);
  RTTI_METHOD(SetNpcRarity);
  RTTI_METHOD(IsMirror);
  RTTI_METHOD(MirrorPlayerTo);
  RTTI_METHOD(ClearMirrors);
  RTTI_METHOD(PoseProbe);
  RTTI_METHOD(PoseScan);
  RTTI_METHOD(PoseTree);
  RTTI_METHOD(PoseBones);
  RTTI_METHOD(PoseMark);
  RTTI_METHOD(PoseHook);
  RTTI_METHOD(PoseWatch);
  RTTI_METHOD(PoseCopy);
  RTTI_METHOD(PoseReport);
  RTTI_METHOD(SendNpcSpawn);
  RTTI_METHOD(WantVariant);
  RTTI_METHOD(LookVariant);
  RTTI_METHOD(SendNpcStates);
  RTTI_METHOD(SendNearNpcStates);
  RTTI_METHOD(SendNpcGone);
  RTTI_METHOD(SendNpcHealth);
  RTTI_METHOD(SendNpcHit);
  RTTI_METHOD(SendNpcEffect);
  RTTI_METHOD(SendPlayerHit);
  RTTI_METHOD(TakePlayerHits);
  RTTI_METHOD(SendShotAt);
  RTTI_METHOD(TakeShotsAt);
  RTTI_METHOD(SendShotHit);
  RTTI_METHOD(TakeShotHits);
  RTTI_METHOD(NpcDetected);
  RTTI_METHOD(NpcsDetectingUs);
  RTTI_METHOD(KeepHunterCount);
  RTTI_METHOD(NpcAwareness);
  RTTI_METHOD(SendNpcAwareness);
  RTTI_METHOD(SendStealth);
  RTTI_METHOD(RemoteStealthChanges);
  RTTI_METHOD(RemoteStealthFlags);
  RTTI_METHOD(RemoteStealthVisibility);
  RTTI_METHOD(RemoteStealthCamo);
  RTTI_METHOD(SendNoise);
  RTTI_METHOD(TakeNoises);
  RTTI_METHOD(TakeNpcEvents);
  RTTI_METHOD(SendNpcHack);
  RTTI_METHOD(SendNpcHackState);
  RTTI_METHOD(SendNpcStatus);
  RTTI_METHOD(SendPlayerHack);
  RTTI_METHOD(SendVehicleHack);
  RTTI_METHOD(SendTrafficHack);
  RTTI_METHOD(TakeHackEvents);
  RTTI_METHOD(NpcPuppetId);
  RTTI_METHOD(SendNpcAction);
  RTTI_METHOD(SendNpcActionReply);
  RTTI_METHOD(SendNpcHold);
  RTTI_METHOD(SendNpcCue);
  RTTI_METHOD(TakeNpcActions);
  RTTI_METHOD(NextDropToken);
  RTTI_METHOD(SendWorldItem);
  RTTI_METHOD(TakeWorldItem);
  RTTI_METHOD(TakeLootEvents);
  RTTI_METHOD(SendSharedItem);
  RTTI_METHOD(EntityHex);
  RTTI_METHOD(ReportDevice);
  RTTI_METHOD(UseDevice);
  RTTI_METHOD(AskDevice);
  RTTI_METHOD(TakeDeviceEvents);
  RTTI_METHOD(SendBreach);
  RTTI_METHOD(TakeBreachEvents);
  RTTI_METHOD(BreachPrograms);
  RTTI_METHOD(BreachTraps);
  RTTI_METHOD(HoldBreach);
  RTTI_METHOD(TakeBreachDecisions);
  RTTI_METHOD(You);
  RTTI_METHOD(SendVitals);
  RTTI_METHOD(OtherPlayers);
  RTTI_METHOD(LivesChanges);
  RTTI_METHOD(RemoteLife);
  RTTI_METHOD(RemoteVitalsFlags);
  RTTI_METHOD(SendRevive);
  RTTI_METHOD(TakeRevives);
  RTTI_METHOD(SessionLosses);
  RTTI_METHOD(SendNpcAnim);
  RTTI_METHOD(SendNpcShot);
  RTTI_METHOD(TakeNpcAnims);
  RTTI_METHOD(TakeNpcShots);
  RTTI_METHOD(HoldPuppet);
  RTTI_METHOD(KeepPuppetController);
  RTTI_METHOD(SetResourcePath);
  RTTI_METHOD(SendVehicleRadio);
  RTTI_METHOD(RemoteRadioChanges);
  RTTI_METHOD(RemoteRadioOn);
  RTTI_METHOD(RemoteRadioStation);
  RTTI_METHOD(RemoteRadioTrack);
  RTTI_METHOD(RemoteRadioTrackAge);
  RTTI_METHOD(RadioSongMs);
  RTTI_METHOD(RadioSongWhy);
  RTTI_METHOD(SeekRadioSong);
  RTTI_METHOD(RadioSongsKnown);
  RTTI_METHOD(RadioSongEvent);
  RTTI_METHOD(RadioSongName);
  RTTI_METHOD(IsHost);
  RTTI_METHOD(SendWorld);
  RTTI_METHOD(FollowRainWetness);
  RTTI_METHOD(HostWorldChanges);
  RTTI_METHOD(HostGameTime);
  RTTI_METHOD(HostWeather);
  RTTI_METHOD(FollowHostWeather);
  RTTI_METHOD(LayHostWeather);
  RTTI_METHOD(SkySays);
  RTTI_METHOD(SendPaused);
  RTTI_METHOD(PausedPlayers);
  RTTI_METHOD(SilentPlayers);
  RTTI_METHOD(PausedChanges);
  RTTI_METHOD(PhysicsBacklog);
  RTTI_METHOD(PhysicsBacklogLimit);
  RTTI_METHOD(PlayerName);
  RTTI_METHOD(SendTimeEffect);
  RTTI_METHOD(TimeChanges);
  RTTI_METHOD(TimePlayers);
  RTTI_METHOD(TimeAbilities);
  RTTI_METHOD(TimeScale);
  RTTI_METHOD(UpdateTimeBubbles);
  RTTI_METHOD(ClearTimeBubbles);
  RTTI_METHOD(TimeFactorOf);
  RTTI_METHOD(TimeBubbleMembers);
  RTTI_METHOD(TimeBubbleScale);
  RTTI_METHOD(TimeUnexplainedSlow);
  RTTI_METHOD(TimeCoveredSlow);
  RTTI_METHOD(TimeLive);
  RTTI_METHOD(TimeGoneQuiet);
  RTTI_METHOD(TimeUnsaid);
  RTTI_METHOD(TimeSlowing);
  RTTI_METHOD(IsTimeHostFull);
  RTTI_METHOD(RelayCode);
  RTTI_METHOD(RelayStatus);
  RTTI_METHOD(RelayCodeKept);
  RTTI_METHOD(RelayNewCode);
  RTTI_METHOD(CopyCode);
  RTTI_METHOD(CodeCopied);
  RTTI_METHOD(CopiedCode);
  RTTI_METHOD(RelayCheck);
  RTTI_METHOD(RelayDirect);
  RTTI_METHOD(CheckCode);
  RTTI_METHOD(CodeState);
  RTTI_METHOD(JoinByCode);
  RTTI_METHOD(JoinByHost);
  RTTI_METHOD(QueryPresence);
  RTTI_METHOD(HostPresenceOf);
  RTTI_METHOD(AddressReachable);
  RTTI_METHOD(ProbeAddress);
  RTTI_METHOD(RecordStart);
  RTTI_METHOD(RecordStop);
  RTTI_METHOD(IsJoinCode);
  RTTI_METHOD(SendSeat);
  RTTI_METHOD(SendVehicle);
  RTTI_METHOD(SendOwnCar);
  RTTI_METHOD(RemoteOwnCarChanges);
  RTTI_METHOD(RemoteOwnCarVehicle);
  RTTI_METHOD(RemoteOwnCarFlags);
  RTTI_METHOD(RemoteOwnCarPosition);
  RTTI_METHOD(RemoteOwnCarOrientation);
  RTTI_METHOD(RemoteSeatChanges);
  RTTI_METHOD(RemoteSeatVehicle);
  RTTI_METHOD(RemoteSeatSlot);
  RTTI_METHOD(RemoteSeatOwner);
  RTTI_METHOD(RemoteVehiclePosition);
  RTTI_METHOD(RemoteVehicleOrientation);
  RTTI_METHOD(RemoteVehicleWorldRate);
  RTTI_METHOD(RemoteVehicleSpeed);
  RTTI_METHOD(SendTransit);
  RTTI_METHOD(RemoteTransitChanges);
  RTTI_METHOD(RemoteTransitKind);
  RTTI_METHOD(RemoteTransitFlags);
  RTTI_METHOD(RemoteTransitAt);
  RTTI_METHOD(RemoteTransitNext);
  RTTI_METHOD(RemoteTransitVehicle);
  RTTI_METHOD(RemoteTransitSeat);
  RTTI_METHOD(RemoteTransitCarrier);
  RTTI_METHOD(SendNpcSeat);
  RTTI_METHOD(SendHeld);
  RTTI_METHOD(SendShot);
  RTTI_METHOD(RemoteHeldChanges);
  RTTI_METHOD(RemoteHeld);
  RTTI_METHOD(TakeShots);
  RTTI_METHOD(SubmitAppearance);
  RTTI_METHOD(RemoteAppearanceChanges);
  RTTI_METHOD(RemoteItems);
  RTTI_METHOD(ApplyRemoteLook);
  RTTI_METHOD(DrawArms);
  RTTI_METHOD(ArmColoursStep);
  RTTI_METHOD(ArmColour);
  RTTI_METHOD(ArmColoursWhose);
  RTTI_METHOD(ArmTint);
  RTTI_METHOD(TestArmTint);
  RTTI_METHOD(TakeShape);
  RTTI_METHOD(HasOwnLook);
  RTTI_METHOD(LooseParts);
  RTTI_METHOD(LoosePartNames);
  RTTI_METHOD(TestPartsStretch);
  RTTI_METHOD(WearFeet);
  RTTI_METHOD(ApplyStandInLook);
  RTTI_METHOD(RemoteLookKeys);
  RTTI_METHOD(RemoteVoice);
  RTTI_METHOD(PoseSource);
  RTTI_METHOD(PoseBind);
  RTTI_METHOD(PoseLoop);
  RTTI_METHOD(PoseStreamReport);
  RTTI_METHOD(LookVariantsReport);
  RTTI_METHOD(PoseSeatedHips);
  RTTI_METHOD(PoseBlades);
  RTTI_METHOD(PoseSleeves);
  RTTI_METHOD(PoseLauncher);
  RTTI_METHOD(PoseCall);
  RTTI_METHOD(VehicleSmoothing);
  RTTI_METHOD(SendRegroup);
  RTTI_METHOD(TakenFar);
  RTTI_METHOD(TakenFarStands);
  RTTI_METHOD(TakenFarClear);
  RTTI_METHOD(GoesAlong);
  RTTI_METHOD(HowToJoin);
  RTTI_METHOD(JoinAgainIn);
  RTTI_METHOD(SendRegroupAnswer);
  RTTI_METHOD(TakeRegroups);
  RTTI_METHOD(NodeRefHash);
  RTTI_METHOD(NodeRefOf);
  RTTI_METHOD(Log);
  RTTI_METHOD(LogDebug);
  RTTI_METHOD(ScriptTickBegin);
  RTTI_METHOD(ScriptTickEnd);
  RTTI_METHOD(OnGameThread);
  RTTI_METHOD(HookRan);
  RTTI_METHOD(ThreadsReport);
  RTTI_METHOD(WatchRecord);
  RTTI_METHOD(LoadingSign);
  RTTI_METHOD(SkipSign);
  RTTI_METHOD(PerfMark);
  RTTI_METHOD(PerfTickUs);
  RTTI_METHOD(PerfNote);
  RTTI_METHOD(PerfReport);
  RTTI_METHOD(InReach);
});
