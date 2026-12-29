// What scripts/tandem/Levels.reds, Scaling.reds, Saves.reds and Vendors.reds
// call: `TandemProgress` static functions (docs/architecture/progression.md,
// and npcs.md for enemy scaling). Declared on the
// script side in scripts/tandem/ProgressNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). All of these run on the game
// thread; the level messages only queue (the hit outcomes' queue).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "combat.hpp"
#include "log.hpp"
#include "runtime.hpp"
#include "story.hpp"

#include "tandem/progress.hpp"
#include "tandem/scaling.hpp"
#include "tandem/vehicle.hpp"
#include "tandem/vendors.hpp"

#include <RED4ext/Scripting/Natives/Generated/ent/EntityID.hpp>
#include <RedLib.hpp>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <mutex>
#include <optional>
#include <string_view>
#include <vector>

namespace tandem::plugin {
bool WriteVRecordFileNow(std::chrono::milliseconds limit); // hostworld_natives.cpp

namespace {
// A guest's way out of a session (tandem/progress.hpp). One per process:
// the script that drives it lives and dies with each loaded world and
// resets it when one loads.
progress::Leave &TheLeave() {
  static progress::Leave leave;
  return leave;
}

// The pause menu's Exit, held (Coop.reds): its wrap is a UI callback that
// may run beside the script tick, so it only stores the action here and
// Saves.reds takes it on the tick. 0: none, 1 to the main menu, 2 to the
// desktop.
std::atomic<std::int32_t> g_exit{0};

// A save the player asked for as a guest in a session (the quick save key,
// the pause menu's Save or Quick save: Coop.reds), held the same way for
// Saves.reds' tick (progression.md, "A guest's save in a session").
std::atomic<bool> g_save{false};

// The session a checkpoint left, to join again after its save (game thread
// only: Saves.reds on the tick).
std::optional<SessionChoice> &TheRejoin() {
  static std::optional<SessionChoice> rejoin;
  return rejoin;
}

// Enemy scaling: who counts for each NPC our game runs (tandem/scaling.hpp).
struct Counting {
  std::mutex lock;
  scaling::Counter counter;
};
Counting &TheCounting() {
  static Counting counting;
  return counting;
}

std::uint8_t ClampedCount(std::int32_t players) {
  return static_cast<std::uint8_t>(std::clamp<std::int32_t>(players, 1, proto::kMaxPlayerId));
}

scaling::Multipliers MultipliersFor(std::int32_t players) {
  return scaling::For(ClampedCount(players), scaling::RuleOf(Combat::Get().Rules()));
}
} // namespace

// The custom paint of a player's car (proto::CarPaint), as the session last
// said it. Plain fields only (the script VM aligns struct locals to 8).
struct TandemCarPaint {
  // How many times that player's paint changed here (0: never said).
  std::int32_t changes{};
  // The car's record, as its owner's seat names it (none: no car).
  Red::TweakDBID vehicle;
  // proto::kPaint*: 1 primary, 2 secondary, 4 lights, 8 unique; 0: stock.
  std::int32_t flags{};
  // 0xRRGGBB
  std::int32_t primary{};
  std::int32_t secondary{};
  float lightsHue{};
  // A unique template: its VehicleColorTemplate record, the model it fits.
  Red::TweakDBID unique;
  Red::CName model;
};
static_assert(alignof(TandemCarPaint) <= 8, "the script VM aligns struct locals to 8");

// One check of our V's visible object (scaling::OurSeen).
struct TandemOurSeen {
  // Queue this multiplier (< 0: nothing).
  float send{-1.f};
  // Ours is on it after this check.
  bool scaled{};
  // It cannot carry ours (no visible object).
  bool miss{};
};
static_assert(alignof(TandemOurSeen) <= 8, "the script VM aligns struct locals to 8");

struct TandemProgress : Red::IScriptable {
  // ---- levels ----

  // Our V's level (its PowerLevel, rounded), when it changes: to the host.
  static void SendOwnLevel(std::int32_t level) {
    if (level >= 1 && level <= proto::kMaxLevel)
      Combat::Get().Send(proto::PlayerLevel{.level = static_cast<std::uint8_t>(level)});
  }
  // Owner: one of our NPCs' power level, scaling included, and its maximum
  // health before enemy scaling (0: none read); not a body without stats.
  static void SendNpcLevel(std::uint32_t npc, float level, float health) {
    if (progress::SaysNpcLevel(level))
      Combat::Get().Send(proto::NpcLevel{
          .npc = npc,
          .level = level,
          .health = std::isfinite(health) ? std::clamp(health, 0.f, proto::kMaxNpcHealth) : 0.f});
  }
  // Owner: one of our NPCs' rarity (gamedataNPCRarity, 9 none), its
  // HitShapeArmor over its Armor and its DamageReductionExplosion.
  static void SendNpcRarity(std::uint32_t npc, std::int32_t rarity, float hitShapeArmor,
                            float blastReduction) {
    const auto clean = [](float v) {
      return std::isfinite(v) ? std::clamp(v, -proto::kMaxRarityStat, proto::kMaxRarityStat) : 0.f;
    };
    if (rarity < 0 || rarity > proto::kRarityNone || rarity == 8)
      return;
    Combat::Get().Send(proto::NpcRarity{.npc = npc,
                                        .rarity = static_cast<std::uint8_t>(rarity),
                                        .hitShapeArmor = clean(hitShapeArmor),
                                        .blastReduction = clean(blastReduction)});
  }
  // Host: the PowerLevel modifier one of our NPCs should carry (0: none).
  // curveAtHost, curveAtSession: its content assignment's curve at the two
  // levels (< 0: none read); fixed: a constant content assignment.
  static float NpcLevelShift(float level, float applied, float hostLevel, float sessionLevel,
                             float curveAtHost, float curveAtSession, bool fixed, float maxLevel) {
    return progress::NpcShift({.level = level,
                               .applied = applied,
                               .hostLevel = hostLevel,
                               .sessionLevel = sessionLevel,
                               .curveAtHost = curveAtHost,
                               .curveAtSession = curveAtSession,
                               .fixed = fixed,
                               .maxLevel = maxLevel > 0.f ? maxLevel : progress::kMaxNpcLevel});
  }
  // Guest: the modifier a proxy should carry to be at the host's NPC's level.
  static float ProxyLevelShift(float level, float applied, float hostNpcLevel) {
    return progress::ProxyShift(level, applied, hostNpcLevel);
  }
  // Guest: the Health multiplier a proxy should carry to have its owner's
  // NPC's maximum health (1: none).
  static float ProxyHealthFit(float ownerHealth, float health, float scaled, float fit) {
    return progress::ProxyHealthFit(ownerHealth, health, scaled, fit);
  }
  // Guest: what a proxy's own modifier should add to one of its defences to
  // make it its owner's NPC's (progress::ProxyStatFit).
  static float ProxyStatFit(float owner, float total, float applied) {
    return progress::ProxyStatFit(owner, total, applied);
  }

  // ---- enemy scaling (docs/architecture/npcs.md, "Enemy scaling") ----

  // The session's rule as this game knows it (the host's Rules): on, and
  // the health added per extra player.
  static bool EnemyScaling() { return scaling::RuleOf(Combat::Get().Rules()).on; }
  static float EnemyScalingHealth() { return scaling::RuleOf(Combat::Get().Rules()).health; }
  // How many players count for one of the NPCs our game runs this round
  // (1..4). distances: player p's distance to it at p - 1 (< 0: not placed
  // here); engaged: bit p - 1, that player fights it (in combat with it, its
  // target, or hit it a moment ago). Only players of the session count, our
  // V always. Alone, or out of a session: 1.
  static std::int32_t ScaleCount(std::uint32_t npc, Red::DynArray<float> distances,
                                 std::int32_t engaged, float now) {
    auto &runtime = Runtime::Get();
    const auto you = runtime.You();
    if (you == proto::kNoPlayer)
      return 1;
    std::vector<scaling::Seen> seen;
    for (std::uint32_t i = 0; i < distances.Size() && i < proto::kMaxPlayerId; ++i) {
      const auto player = static_cast<proto::PlayerId>(i + 1);
      if (player != you && !runtime.InRoster(player))
        continue; // gone, or never there: it stops counting at once
      const float distance = std::isfinite(distances[i]) ? distances[i] : -1.f;
      seen.push_back(
          {.player = player, .distance = distance, .engaged = (engaged & (1 << i)) != 0});
    }
    auto &counting = TheCounting();
    std::scoped_lock hold(counting.lock);
    return counting.counter.Count(npc, seen, now);
  }
  // One of ours died, went or was handed over: nothing of its count is kept.
  static void ForgetScale(std::uint32_t npc) {
    auto &counting = TheCounting();
    std::scoped_lock hold(counting.lock);
    counting.counter.Forget(npc);
  }
  // The session is over.
  static void ClearScales() {
    auto &counting = TheCounting();
    std::scoped_lock hold(counting.lock);
    counting.counter.Clear();
  }
  // The multipliers an NPC scaled for `players` carries, by the session's
  // rule (1: none).
  static float ScaleHealth(std::int32_t players) { return MultipliersFor(players).health; }
  static float ScalePoise(std::int32_t players) { return MultipliersFor(players).poise; }
  static float ScaleArmor(std::int32_t players) { return MultipliersFor(players).armor; }
  // The multiplier of its hit reaction thresholds (tandem/scaling.hpp
  // ThresholdFactor): its health without our modifier, and the total health
  // its HitReactionComponent read.
  static float ScaleThreshold(std::int32_t players, float baseHealth, float componentHealth) {
    return scaling::ThresholdFactor(MultipliersFor(players).poise, baseHealth, componentHealth);
  }
  // Our word on one of our NPCs: how many players it is scaled for.
  static void SendNpcScale(std::uint32_t npc, std::int32_t players) {
    Combat::Get().Send(proto::NpcScale{.npc = npc, .players = ClampedCount(players)});
  }

  // ---- stealth scaling (docs/architecture/stealth.md, "Stealth scaling") ----

  // The session's rule as this game knows it (the host's Rules).
  static bool StealthScaling() { return scaling::StealthOn(Combat::Get().Rules()); }
  // The detection multiplier for a session of `players`, by that rule.
  static float DetectionScale(std::int32_t players) {
    const auto rules = Combat::Get().Rules();
    return scaling::DetectionFor(players, scaling::StealthOn(rules), scaling::DetectionOf(rules));
  }
  // The session's detection per extra player, and what its enemies' hits on a
  // V are multiplied by (Rules.enemyDamage; with `players`, 1 alone).
  static float StealthScalingDetection() { return scaling::DetectionOf(Combat::Get().Rules()); }
  static float EnemyDamage(std::int32_t players) {
    return scaling::EnemyDamageFor(Combat::Get().Rules(), players);
  }
  // What a V's visible object should carry (-1: none), whether it does, and
  // whether our V's missed it long enough to say so (scaling.hpp).
  static float SeenMultiplier(float visibility, float detection) {
    return scaling::SeenMultiplier(visibility, detection);
  }
  static bool SeenTaken(float current, float wanted) { return scaling::SeenTaken(current, wanted); }
  static bool SeenStuck(std::int32_t misses) { return misses >= scaling::kDetectionMisses; }
  // One check of our V's visible object: the game's Visibility as the base.
  static TandemOurSeen CheckOurSeen(float visibility, float detection, bool scaled,
                                    bool hasObject) {
    const auto seen = scaling::CheckOurSeen(visibility, detection, scaled, hasObject);
    return {.send = seen.send, .scaled = seen.scaled, .miss = seen.miss};
  }

  // ---- cars (docs/architecture/garage.md) ----

  // tandem.ini `lend`: 0 crew, 1 only with us aboard, 2 never (proto::Lend).
  static std::int32_t OwnLend() { return static_cast<std::int32_t>(Runtime::Get().config.lend); }
  // Our word on our cars, to everyone (the endpoint keeps it).
  static void SendCarLend(std::int32_t lend) {
    if (lend >= 0 && lend <= static_cast<std::int32_t>(proto::Lend::Never))
      Combat::Get().Send(proto::CarLend{.lend = static_cast<proto::Lend>(lend)});
  }
  // A partner's word on its cars (0 crew when it said none).
  static std::int32_t CarLendOf(std::uint32_t player) {
    return static_cast<std::int32_t>(Combat::Get().LendOf(player));
  }
  // May a partner take the wheel of a car under that word (tandem/vehicle.hpp)?
  static bool MayDrive(std::int32_t lend, bool ownerAboard, bool ownerInSession) {
    const auto word = lend >= 0 && lend <= static_cast<std::int32_t>(proto::Lend::Never)
                          ? static_cast<proto::Lend>(lend)
                          : proto::Lend::Never;
    return sync::MayDrive(
        {.lend = word, .ownerAboard = ownerAboard, .ownerInSession = ownerInSession});
  }
  // Our car's custom paint, to everyone (the endpoint keeps it; flags 0:
  // stock paint). Colours are 0xRRGGBB. What the wire would refuse is not
  // said.
  static void SendCarPaint(Red::TweakDBID vehicle, std::int32_t flags, std::int32_t primary,
                           std::int32_t secondary, float lightsHue, Red::TweakDBID unique,
                           Red::CName model) {
    const auto byte = [](std::int32_t colour, int shift) {
      return static_cast<std::uint8_t>((colour >> shift) & 0xFF);
    };
    const proto::CarPaint paint{.vehicle = vehicle.value,
                                .flags = static_cast<std::uint8_t>(flags & 0xFF),
                                .primaryR = byte(primary, 16),
                                .primaryG = byte(primary, 8),
                                .primaryB = byte(primary, 0),
                                .secondaryR = byte(secondary, 16),
                                .secondaryG = byte(secondary, 8),
                                .secondaryB = byte(secondary, 0),
                                .lightsHue = lightsHue,
                                .unique = unique.value,
                                .model = model.hash};
    if (flags >= 0 && flags <= proto::kPaintFlags && proto::Fits(paint))
      Combat::Get().Send(paint);
    else
      log::Info("paint: our car's paint not said (flags {}): not a paint the session knows", flags);
  }
  // A partner's car's paint (stock when it said none).
  static TandemCarPaint CarPaintOf(std::uint32_t player) {
    const auto kept = Combat::Get().PaintOf(player);
    const auto &paint = kept.paint;
    return {.changes = static_cast<std::int32_t>(kept.changes),
            .vehicle = Red::TweakDBID(paint.vehicle),
            .flags = paint.flags,
            .primary = paint.primaryR << 16 | paint.primaryG << 8 | paint.primaryB,
            .secondary = paint.secondaryR << 16 | paint.secondaryG << 8 | paint.secondaryB,
            .lightsHue = paint.lightsHue,
            .unique = Red::TweakDBID(paint.unique),
            .model = Red::CName(paint.model)};
  }

  // ---- vendors (docs/architecture/progression.md, "Vendors") ----

  // Owner: one of our NPCs is a vendor placed in the world (its entity's
  // static id), for the players whose games show it as a proxy.
  static void SendVendor(std::uint32_t npc, Red::EntityID entity) {
    if (npc != 0 && entity.hash != 0)
      Combat::Get().Send(proto::NpcVendor{.npc = npc, .entity = entity.hash});
  }
  // The placed entity of a shared NPC its owner named a vendor (0: none).
  static Red::EntityID VendorOf(std::uint32_t npc) {
    return Red::EntityID(Combat::Get().VendorOf(npc));
  }
  // The session says that entity's vendor died (since the host's last save
  // load inside the session: proto::WorldRewound).
  static bool VendorDead(Red::EntityID entity) { return Combat::Get().VendorDead(entity.hash); }
  // The vendors (entity hashes) the session said died since the last call.
  static Red::DynArray<std::uint64_t> TakeDeadVendors() {
    Red::DynArray<std::uint64_t> out;
    for (const auto entity : Combat::Get().TakeDeadVendors())
      out.EmplaceBack(entity);
    return out;
  }
  // Our scripts begin anew (a session, or a save loaded inside one): the
  // dead vendors held are told again, the news its new world buries them
  // by (a guest's endpoint passes each once: its resync tells none again;
  // a host's load forgot its own before, WorldRewound). Who is a vendor
  // stays: a host's load hears no partner's NpcVendor again. A session's
  // end clears both (Combat::EndSession).
  static void VendorsReset() { Combat::Get().RetellDeadVendors(); }
  // May our V trade with that vendor now (vendors::Shop: 0 open, 1 not a
  // vendor, 2 no placed vendor, 3 out of reach, 4 dead, 5 not now, 6 not in
  // our world, 7 locked for us)?
  static std::int32_t VendorShop(bool vendorRecord, Red::EntityID entity, float distance,
                                 bool proxyDead, bool sessionDead, bool free, bool ownFound,
                                 bool ownVendor, bool ownAlive, bool accessible) {
    return static_cast<std::int32_t>(vendors::Decide({.vendorRecord = vendorRecord,
                                                      .entity = entity.hash,
                                                      .distance = distance,
                                                      .proxyDead = proxyDead,
                                                      .sessionDead = sessionDead,
                                                      .free = free,
                                                      .ownFound = ownFound,
                                                      .ownVendor = ownVendor,
                                                      .ownAlive = ownAlive,
                                                      .accessible = accessible}));
  }
  static bool VendorPrompts(std::int32_t shop, bool talking) {
    return shop >= 0 && shop <= static_cast<std::int32_t>(vendors::Shop::Locked) &&
           vendors::Prompts(static_cast<vendors::Shop>(shop), talking);
  }
  static bool VendorTalks(bool hub, std::int32_t tier, bool hadHub, bool withheld, float quiet) {
    return vendors::Talks(hub, tier, hadHub, withheld, quiet);
  }
  static Red::CString VendorShopName(std::int32_t shop) {
    if (shop < 0 || shop > static_cast<std::int32_t>(vendors::Shop::Locked))
      return Red::CString("?");
    return Red::CString(vendors::NameOf(static_cast<vendors::Shop>(shop)));
  }
  static float VendorReach() { return vendors::kReach; }

  // ---- saves ----

  // tandem.ini `leave`: 0 stay, 1 save, 2 reload.
  static std::int32_t LeaveMode() { return static_cast<std::int32_t>(Runtime::Get().config.leave); }
  // One step of our way out of a session. Returns a progress::LeaveAction:
  // 0 none, 1 clean (saving unlocks), 2 save now, 3 saved, 4 load now,
  // 5 the save failed, 6 gave up (the game never allowed one), 7 dirty.
  // save: a save is wanted whatever `leave` says, and no load (the pause
  // menu's Exit, a checkpoint).
  static std::int32_t LeaveTick(float now, bool session, bool chosen, std::int32_t left,
                                bool blocked, std::int32_t saved, bool save, bool settling,
                                bool joining, bool hosting) {
    auto &leave = TheLeave();
    // The host's world applied this session: home by our own save, never a
    // save of this world (progression.md, "The trip home").
    const bool home = Story::Get().HostWorldUsed();
    leave.SetMode(home ? progress::LeaveMode::Home : Runtime::Get().config.leave);
    const auto before = leave.Step();
    const auto action = leave.Tick({.now = now,
                                    .session = session,
                                    .chosen = chosen,
                                    .save = save,
                                    .left = static_cast<std::uint32_t>(left),
                                    .blocked = blocked,
                                    .saved = static_cast<std::int8_t>(std::clamp(saved, -1, 1)),
                                    .settling = settling,
                                    .joining = joining,
                                    .hosting = hosting});
    // Home: the V's record on disk before our save loads or the game exits.
    if (home && (action == progress::LeaveAction::Load || action == progress::LeaveAction::Saved)) {
      if (WriteVRecordFileNow(std::chrono::milliseconds{3000}))
        log::Info("home: our V's record written; {}", action == progress::LeaveAction::Load
                                                          ? "loading our own save"
                                                          : "given at the next load of this V");
      else
        log::Warn("home: our V's record could not be written beside tandem.ini");
    }
    // Home: the host's world is gone, and so is the join. A guest whose
    // join tried again every 5 s held its own story at each failed try and
    // its save behind it; at home it plays solo until a session is chosen
    // again (the co-op menu; a tandem.ini join at the next start).
    if (home && action == progress::LeaveAction::Load) {
      auto &runtime = Runtime::Get();
      if (runtime.Choice().role == Config::Role::Join) {
        runtime.Choose({.role = Config::Role::Off, .fromMenu = true});
        log::Info("home: the join is over with the host's world: solo until a session is chosen");
      }
    }
    if (leave.Step() != before)
      log::Info("save: leave {} -> {} ({}{}{})", progress::NameOf(before),
                progress::NameOf(leave.Step()), progress::NameOf(leave.Mode()),
                left != 0 ? ", left: " : "", progress::LeftNames(static_cast<std::uint32_t>(left)));
    return static_cast<std::int32_t>(action);
  }
  // The V's record: whether it is written now, and whether the pack
  // changed too lately to be read (progress::kPackSettle).
  static bool RecordWritesNow(float since, float sinceMoved, float sinceGain) {
    return progress::WritesNow(since, sinceMoved, sinceGain);
  }
  static bool PackSettling(float sinceMoved) {
    return static_cast<double>(sinceMoved) < progress::kPackSettle;
  }
  // Our save lock, and the step (progress::LeaveStep: 0 solo, 1 session,
  // 2 cleaning, 3 waiting, 4 saving, 5 loading, 6 dirty).
  static bool LeaveLocked() { return TheLeave().Locked(); }
  static std::int32_t LeaveStep() { return static_cast<std::int32_t>(TheLeave().Step()); }
  // A world loaded: what the old one left is gone with it.
  static void LeaveReset() {
    TheLeave().Reset();
    Story::Get().HostWorldUsed() = false;
    TheRejoin().reset();
    g_exit.store(0);
    g_save.store(false);
  }
  // A session ended in this world and no save of ours was written since.
  static bool LeaveOwed() { return TheLeave().Owed(); }
  // From any thread: hold the pause menu's Exit (1 to the main menu, 2 to
  // the desktop) for the tick.
  static void AskExit(std::int32_t action) { g_exit.store(std::clamp(action, 0, 2)); }
  // Game thread: the held Exit, once (0: none).
  static std::int32_t TakeExit() { return g_exit.exchange(0); }
  // From any thread: a save the player asked for (the game's save keys'
  // wraps). True: ours (a guest in a session), held for the tick; false:
  // the game's own save, under its own locks.
  static bool AskSave() {
    auto &runtime = Runtime::Get();
    if (!runtime.WaitingForHost() &&
        !progress::SaveIsOurs(runtime.You(), runtime.ChosenRole() == Config::Role::Host))
      return false;
    g_save.store(true);
    return true;
  }
  // Game thread: the held save, once.
  static bool TakeSave() { return g_save.exchange(false); }
  // The session was joined by a choice we can make again (what KeepRejoin
  // would keep). Reads only.
  static bool CanRejoin() { return Runtime::Get().ChosenRole() == Config::Role::Join; }
  // tandem.ini `checkpoint`: minutes between a guest's checkpoints (0: off).
  static std::int32_t CheckpointMinutes() {
    return static_cast<std::int32_t>(Runtime::Get().config.checkpointMinutes);
  }
  // Game thread, before a checkpoint leaves: keep the session's choice to
  // join it again. False: we did not join one (a host, solo).
  static bool KeepRejoin() {
    auto choice = Runtime::Get().Choice();
    if (choice.role != Config::Role::Join) {
      TheRejoin().reset();
      return false;
    }
    TheRejoin() = std::move(choice);
    return true;
  }
  // Game thread: choose the kept session again (TandemSystem.BeginSession
  // starts it). False: none kept.
  static bool Rejoin() {
    auto &kept = TheRejoin();
    if (!kept)
      return false;
    auto choice = std::move(*kept);
    kept.reset();
    Runtime::Get().Choose(std::move(choice));
    return true;
  }
  // "story, bodies": what a `left` mask names.
  static Red::CString LeftNames(std::int32_t left) {
    return Red::CString(progress::LeftNames(static_cast<std::uint32_t>(left)).c_str());
  }

  RTTI_IMPL_TYPEINFO(TandemProgress);
  RTTI_IMPL_ALLOCATOR();
};
// Our saves now (tandem/progress.hpp, tests/saving_test.cpp; System.reds):
// `TandemSaveRules`. Pure: they only convert and call core, any thread may
// call them (the game's save locks ask IsSavingLocked).
struct TandemSaveRules : Red::IScriptable {
  static bool SavingLocked(bool pilot, bool leftDown, bool down, bool inGame, std::uint32_t you,
                           bool host, bool cleaning, bool followsHost) {
    return progress::SavingLocked(pilot, leftDown, down, inGame, you, host, cleaning, followsHost);
  }
  // What a session left in our game (kLeft*).
  static std::int32_t LeftOverBits(std::int32_t story, bool followsHost, std::int32_t puppets,
                                   std::int32_t leaving, std::int32_t npcs, std::int32_t levels,
                                   std::int32_t scaling, bool borrowed, bool quiet, bool leftDown,
                                   bool down, bool hosting, std::int32_t leavingBefore) {
    return static_cast<std::int32_t>(progress::LeftOver(
        static_cast<std::uint32_t>(story), followsHost, puppets, leaving, npcs, levels, scaling,
        borrowed, quiet, leftDown, down, hosting, leavingBefore));
  }
  // Why our V cannot be saved (progress::Blocker: 0 it can, 1 dirty, 2
  // down, 3 other, 4 combat, 5 a scene); `locks`: the game's save locks'
  // gameSaveLockReason names.
  static std::int32_t SaveBlockerOf(bool dirty, bool leftDown, bool down, bool pilot,
                                    Red::DynArray<Red::CString> locks) {
    std::vector<std::string_view> names;
    names.reserve(locks.size());
    for (const auto &lock : locks)
      names.emplace_back(lock.c_str());
    return static_cast<std::int32_t>(progress::SaveBlocker(dirty, leftDown, down, pilot, names));
  }

  // A join waiting for the save of our own world (progress::JoinHoldOf: 0
  // wait, 1 save now, 2 without it); `home` a progress::HomeStep, `locks` the
  // game's save locks' names, `session` a session's own lock is on.
  static std::int32_t JoinHoldOf(float waited, float sinceLoad, std::int32_t home, bool pending,
                                 bool session, Red::DynArray<Red::CString> locks) {
    return static_cast<std::int32_t>(progress::JoinHoldOf(
        {.waited = waited,
         .sinceLoad = sinceLoad,
         .home = static_cast<progress::HomeStep>(home),
         .pending = pending,
         .blocked = locks.size() > 0,
         .lasting = std::ranges::any_of(
             locks, [](const auto &lock) { return progress::LockLasts(lock.c_str()); }),
         .session = session}));
  }

  // A guest's saves, tick by tick (Saves.reds): `step` progress::LeaveStep,
  // `mode` LeaveMode, `action` LeaveAction as TandemProgress answers them.
  static bool ExitOwes(bool guest, std::int32_t step, bool owed) {
    return progress::ExitOwes(guest, static_cast<progress::LeaveStep>(step), owed);
  }
  static bool OfferEnds(bool offering, bool guest, float now, float until) {
    return progress::OfferEnds(offering, guest, now, until);
  }
  static bool SessionAgain(bool guest, std::int32_t step) {
    return progress::SessionAgain(guest, static_cast<progress::LeaveStep>(step));
  }
  static bool SavesIdle(bool guest, std::int32_t step, std::int32_t exit) {
    return progress::SavesIdle(guest, static_cast<progress::LeaveStep>(step), exit);
  }
  static bool SayLeft(std::int32_t left, std::int32_t before, bool said) {
    return progress::SayLeft(static_cast<std::uint32_t>(left), static_cast<std::uint32_t>(before),
                             said);
  }
  static bool AsksGameLocks(bool guest, std::int32_t step) {
    return progress::AsksGameLocks(guest, static_cast<progress::LeaveStep>(step));
  }
  static bool OffersSave(bool wanted, std::int32_t mode) {
    return progress::OffersSave(wanted, static_cast<progress::LeaveMode>(mode));
  }
  static bool OwnSaveOnDisk(bool savesOn, std::int32_t joinSaved, bool heldEarly,
                            bool loadedInSession, bool checkpoint) {
    return progress::OwnSaveOnDisk(savesOn, joinSaved, heldEarly, loadedInSession, checkpoint);
  }
  // 0 none, 1 Saves-Failed, 2 Saves-WhenYouCan, 3 Saves-NotRestored.
  static std::int32_t NoticeOf(std::int32_t action, bool wanted, std::int32_t left) {
    return static_cast<std::int32_t>(progress::NoticeOf(static_cast<progress::LeaveAction>(action),
                                                        wanted, static_cast<std::uint32_t>(left)));
  }
  static bool CheckpointDue(std::int32_t minutes, bool underway, std::int32_t step, bool guest,
                            float now, float at) {
    return progress::CheckpointDue(minutes, underway, static_cast<progress::LeaveStep>(step), guest,
                                   now, at);
  }
  // A guest's save in a session (progress::GuestSave: 0 the game's, 1 our
  // V's record, 2 a checkpoint, 3 the join's save on its way, 4 an exit or a
  // checkpoint under way, 5 no rejoin, 6 blocked); `home` progress::HomeStep.
  static std::int32_t GuestSaveOf(bool guest, bool overlay, std::int32_t home, bool underway,
                                  bool rejoinable, bool blocked) {
    const auto step = home >= 0 && home <= static_cast<std::int32_t>(progress::HomeStep::Held)
                          ? static_cast<progress::HomeStep>(home)
                          : progress::HomeStep::Idle;
    return static_cast<std::int32_t>(
        progress::GuestSaveOf(guest, overlay, step, underway, rejoinable, blocked));
  }
  static Red::CString GuestSaveName(std::int32_t save) {
    if (save < 0 || save > static_cast<std::int32_t>(progress::GuestSave::Blocked))
      return Red::CString("?");
    return Red::CString(progress::NameOf(static_cast<progress::GuestSave>(save)));
  }

  RTTI_IMPL_TYPEINFO(TandemSaveRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemCarPaint, "TandemCarPaint", {
  RTTI_PROPERTY(changes);
  RTTI_PROPERTY(vehicle);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(primary);
  RTTI_PROPERTY(secondary);
  RTTI_PROPERTY(lightsHue);
  RTTI_PROPERTY(unique);
  RTTI_PROPERTY(model);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemOurSeen, "TandemOurSeen", {
  RTTI_PROPERTY(send);
  RTTI_PROPERTY(scaled);
  RTTI_PROPERTY(miss);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemProgress, "TandemProgress", {
  RTTI_METHOD(SendOwnLevel);
  RTTI_METHOD(SendNpcLevel);
  RTTI_METHOD(SendNpcRarity);
  RTTI_METHOD(NpcLevelShift);
  RTTI_METHOD(ProxyLevelShift);
  RTTI_METHOD(ProxyHealthFit);
  RTTI_METHOD(ProxyStatFit);
  RTTI_METHOD(EnemyScaling);
  RTTI_METHOD(EnemyScalingHealth);
  RTTI_METHOD(ScaleCount);
  RTTI_METHOD(ForgetScale);
  RTTI_METHOD(ClearScales);
  RTTI_METHOD(ScaleHealth);
  RTTI_METHOD(ScalePoise);
  RTTI_METHOD(ScaleArmor);
  RTTI_METHOD(ScaleThreshold);
  RTTI_METHOD(SendNpcScale);
  RTTI_METHOD(StealthScaling);
  RTTI_METHOD(DetectionScale);
  RTTI_METHOD(StealthScalingDetection);
  RTTI_METHOD(EnemyDamage);
  RTTI_METHOD(SeenMultiplier);
  RTTI_METHOD(SeenTaken);
  RTTI_METHOD(SeenStuck);
  RTTI_METHOD(CheckOurSeen);
  RTTI_METHOD(OwnLend);
  RTTI_METHOD(SendCarLend);
  RTTI_METHOD(CarLendOf);
  RTTI_METHOD(MayDrive);
  RTTI_METHOD(SendCarPaint);
  RTTI_METHOD(CarPaintOf);
  RTTI_METHOD(SendVendor);
  RTTI_METHOD(VendorOf);
  RTTI_METHOD(VendorDead);
  RTTI_METHOD(TakeDeadVendors);
  RTTI_METHOD(VendorsReset);
  RTTI_METHOD(VendorShop);
  RTTI_METHOD(VendorPrompts);
  RTTI_METHOD(VendorTalks);
  RTTI_METHOD(VendorShopName);
  RTTI_METHOD(VendorReach);
  RTTI_METHOD(LeaveMode);
  RTTI_METHOD(LeaveTick);
  RTTI_METHOD(RecordWritesNow);
  RTTI_METHOD(PackSettling);
  RTTI_METHOD(LeaveLocked);
  RTTI_METHOD(LeaveStep);
  RTTI_METHOD(LeaveReset);
  RTTI_METHOD(LeaveOwed);
  RTTI_METHOD(AskExit);
  RTTI_METHOD(TakeExit);
  RTTI_METHOD(AskSave);
  RTTI_METHOD(TakeSave);
  RTTI_METHOD(CanRejoin);
  RTTI_METHOD(CheckpointMinutes);
  RTTI_METHOD(KeepRejoin);
  RTTI_METHOD(Rejoin);
  RTTI_METHOD(LeftNames);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemSaveRules, "TandemSaveRules", {
  RTTI_METHOD(SavingLocked);
  RTTI_METHOD(LeftOverBits);
  RTTI_METHOD(SaveBlockerOf);
  RTTI_METHOD(JoinHoldOf);
  RTTI_METHOD(ExitOwes);
  RTTI_METHOD(OfferEnds);
  RTTI_METHOD(SessionAgain);
  RTTI_METHOD(SavesIdle);
  RTTI_METHOD(SayLeft);
  RTTI_METHOD(AsksGameLocks);
  RTTI_METHOD(OffersSave);
  RTTI_METHOD(OwnSaveOnDisk);
  RTTI_METHOD(NoticeOf);
  RTTI_METHOD(CheckpointDue);
  RTTI_METHOD(GuestSaveOf);
  RTTI_METHOD(GuestSaveName);
});
