// The RED4ext entry points.

#include "campaign.hpp"
#include "comms.hpp"
#include "config.hpp"
#include "degradations.hpp"
#include "engine/access.hpp"
#include "engine/boundary.hpp"
#include "engine/crowd.hpp"
#include "engine/forceguard.hpp"
#include "engine/guards.hpp"
#include "engine/hooks.hpp"
#include "engine/lipsync.hpp"
#include "engine/nodeprops.hpp"
#include "engine/ownlook.hpp"
#include "engine/partsguard.hpp"
#include "engine/pose.hpp"
#include "engine/posestream.hpp"
#include "engine/quests.hpp"
#include "engine/radio_song.hpp"
#include "engine/record_watch.hpp"
#include "engine/riders.hpp"
#include "engine/scenes.hpp"
#include "engine/scenetest.hpp"
#include "engine/slots.hpp"
#include "engine/storychoices.hpp"
#include "engine/trace.hpp"
#include "engine/turret.hpp"
#include "engine/variants.hpp"
#include "engine/vehiclemove.hpp"
#include "exceptions.hpp"
#include "file_work.hpp"
#include "installed.hpp"
#include "log.hpp"
#include "mods.hpp"
#include "observer.hpp"
#include "recording.hpp"
#include "runtime.hpp"
#include "scripts_check.hpp"
#include "stall.hpp"
#include "story.hpp"
#include "threads.hpp"

#include "tandem/compat.hpp"
#include "tandem/instance.hpp"
#include "tandem/lookup.hpp"
#include "tandem/mods.hpp"
#include "tandem/protocol.hpp"
#include "tandem/recorder.hpp"

#include <RED4ext/RED4ext.hpp>
#include <RedLib.hpp>

#include <windows.h>

#include <array>
#include <chrono>
#include <cstring>
#include <filesystem>
#include <format>
#include <string>

namespace tandem::plugin {
// hostworld_natives.cpp: the V record's last write made before the unload.
void StopVRecordWriter();
} // namespace tandem::plugin

namespace {
const RED4ext::v1::Sdk *g_sdk{};

std::filesystem::path PluginDirectory(RED4ext::v1::PluginHandle handle) {
  wchar_t path[MAX_PATH]{};
  GetModuleFileNameW(reinterpret_cast<HMODULE>(handle), path, MAX_PATH);
  return std::filesystem::path(path).parent_path();
}

// An environment variable of the game's process ("" when not set). Under
// Wine the Unix environment the game was launched with is the process's.
std::wstring Environment(const char *name) {
  const std::wstring wide(name, name + std::strlen(name)); // our names are ASCII
  std::wstring value(32767, L'\0');
  value.resize(GetEnvironmentVariableW(wide.c_str(), value.data(), 32767));
  return value;
}

// Every frame of the running game, on the game thread, also while the world
// is paused (scripts' delayed callbacks then stand still): the pause script
// follows the other players' pause menus (scripts/tandem/Pause.reds), and
// can let go of a pause from there. Only that: this runs outside the script
// tick, also behind the loading screen (slowed time runs from
// TandemSystem.Tick instead, scripts/tandem/Time.reds).
// A script class's static function, found once: a script class's static
// functions are neither in its member nor its static list, they are
// registered as global functions under a qualified name
// (docs/research/engine-knowledge.md §13.13).
struct ScriptFrame {
  const char *script;
  const char *what; // the log's word for it
  RED4ext::CBaseFunction *function{};
  bool searched{};
  std::uint32_t failures{};

  void Call(Red::ScriptGameInstance &game) {
    if (!function && !searched && Red::GetClass(script)) {
      searched = true;
      RED4ext::DynArray<RED4ext::CBaseFunction *> globals;
      RED4ext::CRTTISystem::Get()->GetGlobalFunctions(globals);
      std::string seen;
      for (auto *f : globals) {
        const std::string_view full = f->fullName.ToString();
        if (full.find(script) != std::string_view::npos) {
          seen += std::format(" {}", full);
          if (full.find("Frame") != std::string_view::npos)
            function = f;
        }
      }
      tandem::plugin::log::Info("{}: {} globals:{}; frame {}", what, script, seen,
                                function != nullptr);
    }
    // Reported on the first failure and every 1000 after: the scripts may
    // not be there in the first frames.
    if ((!function || !Red::CallFunction(function, game)) && failures++ % 1000 == 0)
      tandem::plugin::log::Warn("{}: {}.Frame could not be called ({} times)", what, script,
                                failures);
  }
};

bool OnRunningUpdate(RED4ext::CGameApplication *) {
  tandem::plugin::threads::NoteFrame();
  // The watchdog's sign of life through pauses and loading screens.
  tandem::plugin::Runtime::Get().NoteEngineFrame();
  // What the crash guards skipped on job threads (engine/guards.cpp).
  tandem::plugin::engine::ReportCrashGuards();
  tandem::plugin::engine::ReportForceGuard();
  // The disposals the scripts asked for (Traffic.reds Remove), here.
  tandem::plugin::engine::RunDisposals();
  // Our crowd's spawners, off where another game runs the street.
  tandem::plugin::engine::RunCrowdSpawners();
  // The riders of our crowd cars near another V (Traffic.reds Riders).
  tandem::plugin::engine::RunRiderSpawns();
  // A V's line on its puppet's face: each line's lipsync clip, at its time.
  tandem::plugin::engine::RunLipsync();
  // The radio's songs, once the audio metadata names them: their posts ask
  // the sound engine for their point (engine/radio_song.cpp).
  tandem::plugin::engine::RunRadioSong();
  // A test game: a few TweakDB records' reference counts, once a second, a
  // session started or not (engine/record_watch.hpp).
  tandem::plugin::engine::WatchRecordCounts(tandem::plugin::Runtime::Get().config.test);
  // Once, at the first frame: what of the engine this game lets us use
  // (engine/access.hpp). A blocked plugin touches nothing and checks nothing.
  if (!tandem::plugin::engine::AccessChecked() && !tandem::plugin::Runtime::Get().Blocked()) {
    tandem::plugin::engine::CheckAccess();
    // And, once checked, what of the exception file this game's data lacks.
    if (tandem::plugin::engine::AccessChecked())
      tandem::plugin::ResolveExceptions();
  }
  // Once, at the first frame: the installed scripts' natives against ours
  // (stale scripts beside a new DLL: scripts_check.hpp).
  static bool s_nativesChecked = false;
  if (!s_nativesChecked) {
    s_nativesChecked = true;
    tandem::plugin::CheckInstalledNatives(tandem::plugin::Runtime::Get().installation.game);
  }
  // Golden traces (tandem.ini golden = on): the engine boundary's layout
  // check once our scripts are registered, then it records.
  static bool s_boundaryArmed = false;
  if (!s_boundaryArmed && tandem::plugin::Runtime::Get().config.golden) {
    s_boundaryArmed = true;
    tandem::plugin::engine::ArmBoundary();
  }
  // A core feature went off (the check above, or a first use later): a
  // session chosen and not started is dropped, the menu says why.
  static std::uint64_t s_degradedSeen = 0;
  if (const auto changes = tandem::plugin::Degradations::Get().Local().Changes();
      changes != s_degradedSeen) {
    s_degradedSeen = changes;
    tandem::plugin::Runtime::Get().RecheckChoice();
  }
  if (!tandem::plugin::Runtime::Get().Started())
    return false;
  Red::ScriptGameInstance game;
  static ScriptFrame pause{"TandemPause", "pause"};
  pause.Call(game);
  return false; // ignored for the running state
}

// An older release's scripts, away from ours (compat::SetOldScriptsAside).
bool OldScriptsStuck(const std::filesystem::path &folder) {
  using namespace tandem::plugin;
  using tandem::compat::OldScripts;
  const auto old = tandem::compat::SetOldScriptsAside(GameDirectoryOf(folder));
  if (old == OldScripts::SetAside)
    log::Info("scripts: an older release's, in r6/scripts/tandem, moved to {}",
              log::Shown(folder / "old-scripts"));
  return old == OldScripts::Stuck;
}

// Our scripts, told to RED4ext by us and by nobody else: with no DLL (an
// antivirus took it, RED4ext is off) redscript never sees them, and the game
// starts without tandem instead of ending on natives nobody registered
// (tandem/compat.hpp, ScriptsFolder). Compiled later in the game's start.
// Without the mods they are written on they stay out, and every other mod's
// scripts run; no menu of ours is there to say it, so a window does.
void AddScripts(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle,
                const tandem::plugin::Runtime::Installation &found, bool oldStuck) {
  using namespace tandem::plugin;
  const auto scripts = tandem::compat::ScriptsFolder(found.game);
  if (oldStuck) {
    log::Error("scripts: an older release's in r6/scripts/tandem could not be moved away: ours are "
               "not added, delete that folder");
    return;
  }
  if (scripts.parent_path() == found.game / "r6" / "scripts")
    return; // redscript finds them there by itself
  if (!tandem::compat::ScriptsCanCompile(found.facts)) {
    log::Error("scripts: not added, a mod they need is missing or too old: the game runs without "
               "tandem");
    std::string text;
    for (const auto &problem : found.startup.problems)
      text += problem + "\n\n";
    text += "The game starts without co-op. Extract the whole tandem zip into the game's folder "
            "again.\n\nLe jeu d\u00e9marre sans la coop. Extrayez de nouveau tout le zip de tandem "
            "dans le dossier du jeu.";
    std::wstring wide(text.size(), L'\0');
    wide.resize(static_cast<std::size_t>(
        MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), wide.data(),
                            static_cast<int>(wide.size()))));
    MessageBoxW(nullptr, wide.c_str(), L"tandem", MB_OK | MB_ICONWARNING | MB_SETFOREGROUND);
    return;
  }
  if (!sdk->scripts->Add(handle, scripts.c_str()))
    log::Error("scripts: RED4ext did not take {}", log::Shown(scripts));
}

// What is installed around us, judged and logged once (tandem/compat.hpp):
// the game's version, the mods tandem needs, tandem's own files, and what the
// other players will be told. A problem keeps co-op off; the co-op menu
// says why.
void CheckInstallation(tandem::plugin::Runtime &runtime, const std::filesystem::path &plugin) {
  using namespace tandem;
  using namespace tandem::plugin;
  auto &found = runtime.installation;
  found.game = GameDirectoryOf(plugin);
  found.facts = GatherFacts(found.game, ModulePath(nullptr));
  found.startup = compat::Check(found.facts);
  found.install = compat::LocalInstall(found.game, found.facts.game);
  log::Info("game {} (built for patch {}, {})",
            found.facts.game ? compat::Format(*found.facts.game) : "version not read",
            compat::kGamePatch, compat::Format(compat::kGame));
  for (const auto &mod : found.facts.mods)
    log::Info("{}: {}", mod.name,
              !mod.present  ? "not installed"
              : mod.version ? compat::Format(*mod.version)
                            : "installed, version not read");
  log::Info("tandem scripts {:016x}, tweaks {:016x}; {} other mod(s), list {:016x}",
            found.install.scripts, found.install.tweaks, found.install.modCount,
            found.install.mods);
  // What the other mods add (docs/architecture/mod-compat.md): compared with
  // the other players' at a join.
  auto ours = mods::Scan(found.game);
  std::array<std::size_t, mods::kCategoryOrder.size()> by{};
  for (const auto &mod : ours)
    for (std::size_t i = 0; i < by.size(); ++i)
      by[i] += mods::Primary(mod.categories) == mods::kCategoryOrder[i];
  std::string sorted;
  for (std::size_t i = 0; i < by.size(); ++i)
    if (by[i])
      sorted += std::format("{}{} {}", sorted.empty() ? "" : ", ", by[i],
                            mods::CategoryName(mods::kCategoryOrder[i]));
  log::Info("other mods by what they add: {} ({})", ours.size(), sorted.empty() ? "none" : sorted);
  ModRecords::Get().SetOurs(std::move(ours));
  for (const auto &warning : found.startup.warnings)
    log::Warn("startup check: {}", warning);
  for (const auto &problem : found.startup.problems)
    log::Error("startup check: {}", problem);
  // A newer game than kGame: not refused, said (milestone 12). The engine's
  // startup checks (CheckAccess) decide what of it runs.
  if (!found.startup.unverified.empty())
    Degradations::Get().Start("game version", found.startup.unverified);
  if (found.startup.Blocked() && !runtime.config.compat)
    log::Warn("startup check: ignored (compat = off in tandem.ini)");
}

bool OnRunningEdge(RED4ext::CGameApplication *) { return true; }
RED4ext::v1::GameState g_running{&OnRunningEdge, &OnRunningUpdate, &OnRunningEdge};
} // namespace

RED4EXT_C_EXPORT bool RED4EXT_CALL Main(RED4ext::v1::PluginHandle handle,
                                        RED4ext::v1::EMainReason reason,
                                        const RED4ext::v1::Sdk *sdk) {
  using namespace tandem::plugin;

  switch (reason) {
  case RED4ext::v1::EMainReason::Load: {
    g_sdk = sdk;
    log::g_handle = handle;
    log::g_logger = sdk->logger;
    // One game among several on a machine keeps its files apart and takes
    // its own port (tandem/instance.hpp, docs/architecture/two-instances.md).
    const auto files = tandem::instance::Resolve(
        PluginDirectory(handle), {.config = Environment(tandem::instance::kConfigVariable),
                                  .command = Environment(tandem::instance::kCommandVariable),
                                  .log = Environment(tandem::instance::kLogVariable)});
    const bool ownLog = files.log.empty() || log::OpenFile(files.log);
    log::Info("tandem {} loaded (protocol {})", tandem::compat::Build(),
              tandem::proto::kProtocolVersion);
    if (!ownLog)
      log::Warn("{}: cannot write {}", tandem::instance::kLogVariable, log::Shown(files.log));
    if (files != tandem::instance::Resolve(PluginDirectory(handle), {}))
      log::Info("instance files: settings {}, commands {}, log {}", log::Shown(files.config),
                log::Shown(files.command), files.log.empty() ? "RED4ext's" : log::Shown(files.log));

    auto &runtime = Runtime::Get();
    // A release ships its defaults as tandem.default.ini and never the
    // player's own tandem.ini: the first start makes it, an update keeps it.
    {
      const auto defaults = PluginDirectory(handle) / "tandem.default.ini";
      std::error_code ec;
      if (!std::filesystem::exists(files.config, ec) && std::filesystem::exists(defaults, ec) &&
          std::filesystem::copy_file(defaults, files.config, ec))
        log::Info("{} created from tandem.default.ini", log::Shown(files.config.filename()));
    }
    runtime.config = LoadConfig(files.config);
    runtime.directOn = runtime.config.direct;
    runtime.lobbyPublic = runtime.config.lobbyPublic;
    runtime.codeSalt = runtime.config.codeSalt;
    runtime.config.commandFile = files.command;
    runtime.config.recentFile = files.recent;
    runtime.config.campaignsFile = files.campaigns;
    runtime.config.hostKeyFile = files.config.parent_path() / "host.key";
    runtime.config.vrecordDir = files.config.parent_path();
    tandem::plugin::campaign::SetFile(files.campaigns);
    tandem::plugin::ConfigureComms(runtime.config);
    log::SetLevel(static_cast<log::Level>(runtime.config.logLevel));
    log::SetCodesWhole(runtime.config.test);
    // A test game logs each slow tick on its own line (perf.hpp).
    tandem::plugin::Perf::Get().SetSlowTicks(runtime.config.test);
    if (const auto text = Environment(tandem::instance::kPortVariable); !text.empty()) {
      // Digits are ASCII; anything else is refused by ParsePort.
      std::string narrow;
      for (const wchar_t c : text)
        narrow.push_back(c < 128 ? static_cast<char>(c) : '?');
      if (const auto port = tandem::instance::ParsePort(narrow)) {
        runtime.config.port = *port;
        log::Info("port {} ({})", *port, tandem::instance::kPortVariable);
      } else {
        log::Warn("{}: bad port {}", tandem::instance::kPortVariable, narrow);
      }
    }
    const bool oldStuck = OldScriptsStuck(PluginDirectory(handle));
    CheckInstallation(runtime, PluginDirectory(handle));
    AddScripts(sdk, handle, runtime.installation, oldStuck);
    runtime.ResetChoice();
    // A command left from an earlier run is not for this one.
    std::error_code ignored;
    std::filesystem::remove(runtime.config.commandFile, ignored);
    // Nor is a pilot state: the test pilot (tools/pilot) must not read an old
    // one. Next to the command file, so each instance (TANDEM_CMD) has its own.
    runtime.config.pilotStateFile = files.command.parent_path() / "pilot.state";
    std::filesystem::remove(runtime.config.pilotStateFile, ignored);
    // Both read and written off the game thread from here on (file_work.hpp).
    filework::Start(runtime.config.commandFile, runtime.config.pilotStateFile);
    // The stall report (stall.hpp): beside the command file, each instance its own.
    stall::Start(files.command.parent_path() / "stall.log");
    // The observer (observer.hpp): its own key, whatever the role; beside the
    // command file too, each instance its own.
    Observer::Get().Configure({.enabled = runtime.config.observer,
                               .dir = files.command.parent_path() / "observer",
                               .driftMetres = runtime.config.observerDriftM,
                               .frameMs = runtime.config.observerFrameMs,
                               .maxCaptures = runtime.config.observerCaptures,
                               .maxBytes = std::uint64_t{runtime.config.observerMaxMb} << 20});
    log::Info("role: {} (tandem.ini; the co-op menu can pick another)",
              NameOf(runtime.config.role));

    Red::TypeInfoRegistrar::RegisterDiscovered();
    // A startup problem: the natives stay (the scripts call them, the menu
    // says what is wrong) and nothing else touches the game.
    if (runtime.Blocked()) {
      log::Error("co-op is off: no hook installed, the game runs as without tandem");
      break;
    }
    // Installed later, from the game thread (TandemNative.PoseHook).
    engine::SetPoseHookContext(sdk, handle);
    // Whatever the role: the co-op menu can start a session at any time, and
    // hooking a running game races its other threads. Without a session the
    // hooks only pass through (no puppet registered, no pose source).
    engine::InstallHooks(sdk, handle);
    // Proton only: an engine crash of its own, made likelier by our proxies'
    // deletions (engine/guards.cpp). Whatever the role: solo plays too.
    const auto guard = engine::InstallCrashGuards(sdk, handle);
    // Every platform: an NPC detached in the middle of an action (re.md
    // §13.142), which our proxies' deletions make likelier too.
    const auto dismemberment = engine::InstallDismembermentGuard(sdk, handle);
    // Every platform: a slide handed an entity that is not a puppet (an NPC
    // proxy mounted in a vehicle copy, engine/npcs.md §13.154).
    const auto slide = engine::InstallSlideGuard(sdk, handle);
    // Every platform: a vehicle teleported while its physics object lacks
    // the part the engine reads (a copy just spawned, a body being detached:
    // engine/puppets.md §13.198).
    const auto vehicleTeleport = engine::InstallVehicleTeleportGuard(sdk, handle);
    // Every platform: a force on a kinematic PhysX body, which the game's
    // release PhysX takes and its solver then faults on (engine/vehicles.md
    // §13.237): our held cars and props are kinematic for long.
    const auto forceGuard = engine::InstallForceGuard(sdk, handle);
    // Every platform: V's spawn telling the targeting system it took control
    // before that system's world attach (an engine race at a load: re.md
    // §13.244). Whatever the role: solo loads too.
    const auto targeting = engine::InstallTargetingGuard(sdk, handle);
    // Every platform: V's count of who hunts it, which the engine drops at a
    // death and a V revived in a session needs (engine/stealth.md §13.527).
    // A pass-through without a session.
    const auto hunterCount = engine::InstallHunterCount(sdk, handle);
    // Every platform: V's own shots and blows find another V's body while
    // friendly fire is on (engine/combat.md §13.562). A pass-through without one.
    const auto partnerHits = engine::InstallPartnerHits(sdk, handle);
    // Every platform: V's vehicle camera placed for a vehicle that is gone
    // (engine/vehicles.md §13.474). Whatever the role: solo too.
    const auto vehicleCamera = engine::InstallVehicleCameraGuard(sdk, handle);
    // Every platform: an attached entity whose root has no owner, its
    // transform marked (engine/vehicles.md §13.651). Whatever the role: solo too.
    const auto rootOwner = engine::InstallRootOwnerGuard(sdk, handle);
    // Every platform: a body with more parts than the engine has room for
    // (engine/appearance.md §13.533). Whatever the role: solo too.
    const auto partsGuard = engine::InstallPartsGuard(sdk, handle);
    // Every platform: the crowd managers' spawn, held while another game
    // runs our street (engine/vehicles.md §13.192). A pass-through until then.
    const auto crowdSpawn = engine::InstallCrowdSpawnHook(sdk, handle);
    // Every platform: a vehicle seat's data asked for by name, answered for
    // the seat behind a bike's rider (engine/slots.cpp, vehicles.md
    // §13.469). A pass-through until a session gives a bike that seat.
    const auto bikeSeat = engine::InstallBikeSeat(sdk, handle);
    // Every platform: what the game's customization controllers start by: a
    // partner's body takes nothing of our V's look (engine/ownlook.hpp).
    const auto ownLook = engine::InstallOwnLook(sdk, handle);
    // Every platform: what builds a body's appearance: which variant of its look
    // the engine rolled, and a copy's told (engine/variants.hpp). It only reads
    // until a copy is asked in one.
    const auto lookVariants = engine::InstallLookVariants(sdk, handle);
    // Every platform: every world node's attach and detach, which note the
    // instanced destructible ones (the street's physics props: props.md,
    // "World nodes"). A pass-through for any other node.
    const auto nodeProps = engine::InstallNodePropHooks(sdk, handle);
    // Every platform: the population system's reference update, whose
    // forced places get the other Vs' (engine/riders.cpp, traffic-police.md
    // §13.221). A pass-through until the first frame's check, and with no
    // other V.
    const auto partnerRiders = engine::InstallPartnerRiders(sdk, handle);
    // Every platform: every vehicle weapon's turn toward its vehicle's aim
    // point, before which a remote gunner's point is written
    // (engine/turret.cpp, vehicles.md §13.407). A pass-through until a
    // gunner aims.
    const auto turretAim = engine::InstallTurretAim(sdk, handle);
    // Every platform: the sound engine's PostEvent, to read and set the
    // point of a car radio's song (engine/radio_song.cpp, vehicles.md
    // §13.409). A pass-through that keeps the readable sounds' ids.
    const auto radioSong = engine::InstallRadioSong(sdk, handle);
    // alone: nothing: what OnRunningUpdate does to the world waits for a
    // session's word (no disposal, no rider, no lipsync asked for).
    sdk->gameStates->Add(handle, RED4ext::EGameStateType::Running, &g_running);
    engine::AskVehicleMove(runtime.config.vehicleMove);
    if (runtime.config.pose)
      engine::InstallPoseStream(sdk, handle);
    else
      engine::FeatureSwitchedOff(engine::feature::kPoseStream, "tandem.ini pose = off");
    // What of the story is told by name (docs/architecture/story-coop.md,
    // "The exception rule"): exceptions.txt beside the DLL, plus tandem.ini's
    // lines; the phase classes, scene privacy and the moment list take theirs.
    LoadExceptions(PluginDirectory(handle) / "exceptions.txt", runtime.config);
    // The quest node hook (engine/quests.cpp): the guest's quest freeze, only
    // when asked for, and which scene each game plays (scene privacy).
    // Whatever the role (a session may be chosen in the co-op menu): it
    // passes through until a session turns it on.
    if (runtime.config.questFreeze || runtime.config.scenePrivacy || runtime.config.sceneReplay) {
      engine::InstallQuestFreeze(sdk, handle, runtime.config.questFreeze);
      // A scene's own checkpoint (Phantom Liberty's point of no return),
      // which that hook never sees.
      engine::InstallSceneNoReturn(sdk, handle);
      // The talk choices a frozen guest's V is not offered (engine/storychoices.cpp).
      if (runtime.config.questFreeze)
        engine::InstallStoryChoices(sdk, handle);
    } else {
      const char *why = "tandem.ini quest_freeze, scene_privacy and scene_replay off";
      engine::FeatureNotAsked(engine::feature::kQuestNodes, why);
      engine::FeatureSwitchedOff(engine::feature::kQuestFreeze, why);
      // Its checkpoint is seen by those hooks alone: a host's point of no
      // return told only by the rewards prompt after an ending.
      engine::FeatureSwitchedOff(engine::feature::kStoryNoReturn, why);
    }
    // (test) Scenes started outside their quest (engine/scenetest.cpp).
    engine::InstallSceneTest(sdk, handle, runtime.config.sceneTest);
    // Golden traces (tandem.ini golden = on, docs/architecture/recordings.md):
    // the script VM's calls, hooked passive, armed at the first frame.
    if (runtime.config.golden)
      engine::InstallBoundary(
          sdk, handle,
          PluginDirectory(handle) / "recordings" / "golden" /
              std::format("{}-boundary.tbound",
                          tandem::record::SegmentName(
                              std::chrono::duration_cast<std::chrono::seconds>(
                                  std::chrono::system_clock::now().time_since_epoch())
                                  .count())));
    if (runtime.config.trace || runtime.config.mirror)
      engine::InstallTrace(sdk, handle, runtime.config.trace);
    else
      engine::FeatureNotAsked(engine::feature::kTrace, "tandem.ini trace and mirror off");
    // The recorder (recording.hpp): its own key, whatever the role.
    Recording::Get().Configure(runtime.config.recorder, runtime.config.recorderFull,
                               PluginDirectory(handle) / "recordings" / "auto",
                               runtime.config.recorderMaxMb << 20,
                               std::uint64_t{runtime.config.recorderSegmentMinutes} * 60'000'000);
    // What is installed, and that none of it acts without a session
    // (docs/architecture/session.md, "Solo is vanilla").
    {
      // (Each hook's own word: `// alone:` above it, tools/check-hooks-alone.py.)
      std::string hooks = "idle-controller pass-through";
      if (runtime.config.pose)
        hooks += ", pose stream (reads only with a source)";
      if (runtime.config.questFreeze || runtime.config.scenePrivacy)
        hooks += ", quest node observer (freeze off)";
      if (runtime.config.trace || runtime.config.mirror)
        hooks += ", anim trace";
      log::Info(
          "tandem: {} (hooks idle: {}; script wraps gated on a session); recorder {}; "
          "transform guard {}; dismemberment guard {}; slide guard {}; vehicle teleport "
          "guard {}; kinematic force guard {}; targeting guard {}; crowd spawn {}; node props {}; "
          "partner riders {}; turret aim {}; radio song {}; vehicle camera guard {}; root owner "
          "guard {}; parts guard {}; "
          "hunter count {}; partner hits {}; "
          "bike seat {}; own look {}; look variants {}",
          runtime.config.role == Config::Role::Off
              ? std::string("solo, passive")
              : std::format("co-op at load as {}", NameOf(runtime.config.role)),
          hooks,
          runtime.config.recorder ? (runtime.config.recorderFull ? "on (full)" : "on") : "off",
          guard, dismemberment, slide, vehicleTeleport, forceGuard, targeting, crowdSpawn,
          nodeProps, partnerRiders, turretAim, radioSong, vehicleCamera, rootOwner, partsGuard,
          hunterCount, partnerHits, bikeSeat ? "on" : "off", ownLook, lookVariants);
    }
    // The session starts when scripts report a loaded game (TandemNative.Start).
    break;
  }
  case RED4ext::v1::EMainReason::Unload:
    Observer::Get().Shutdown();
    filework::Stop();
    StopVRecordWriter();
    stall::Stop();
    Runtime::Get().Stop();
    // A name still being looked up runs in this DLL (tandem/lookup.hpp):
    // a moment for it to come back before the code goes.
    if (!tandem::net::WaitForLookups(std::chrono::seconds{2}))
      log::Warn("unload: {} name lookup(s) still out", tandem::net::LookupsRunning());
    Recording::Get().Shutdown();
    engine::RemoveHooks(g_sdk, handle);
    engine::RemoveCrashGuards(g_sdk, handle);
    engine::RemovePartsGuard(g_sdk, handle);
    engine::RemoveForceGuard(g_sdk, handle);
    engine::RemoveCrowdSpawnHook(g_sdk, handle);
    engine::RemoveBikeSeat(g_sdk, handle);
    engine::RemoveOwnLook(g_sdk, handle);
    engine::RemoveLookVariants(g_sdk, handle);
    engine::RemovePartnerRiders(g_sdk, handle);
    engine::RemoveTurretAim(g_sdk, handle);
    engine::RemoveRadioSong(g_sdk, handle);
    engine::RemoveNodePropHooks(g_sdk, handle);
    engine::RemovePoseStream(g_sdk, handle);
    engine::RemoveTrace(g_sdk, handle);
    engine::RemoveBoundary(g_sdk, handle);
    engine::RemoveQuestFreeze(g_sdk, handle);
    engine::RemoveSceneNoReturn(g_sdk, handle);
    engine::RemoveStoryChoices(g_sdk, handle);
    engine::RemoveSceneTest(g_sdk, handle);
    engine::RemovePoseHook();
    log::Info("tandem unloaded");
    log::g_logger = nullptr;
    log::CloseFile();
    break;
  }
  return true;
}

RED4EXT_C_EXPORT void RED4EXT_CALL Query(RED4ext::v1::PluginInfo *info) {
  info->name = L"tandem";
  info->author = L"tandem";
  info->version =
      RED4EXT_V1_SEMVER(TANDEM_VERSION_MAJOR, TANDEM_VERSION_MINOR, TANDEM_VERSION_PATCH);
  // Any game version: RED4ext would leave a plugin made for another patch
  // out without a word in game, and our scripts would then call natives
  // that are not there. We load, check the version ourselves
  // (CheckInstallation, against the same file version RED4ext compares):
  // inert with a message in the co-op menu on an older game, behind the
  // engine's startup checks on a newer one (the `game version` state).
  info->runtime = RED4EXT_V1_RUNTIME_VERSION_INDEPENDENT;
  info->sdk = RED4EXT_V1_SDK_VERSION_CURRENT;
}

RED4EXT_C_EXPORT std::uint32_t RED4EXT_CALL Supports() { return RED4EXT_API_VERSION_1; }
