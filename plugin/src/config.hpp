#pragma once

// tandem.ini, next to tandem.dll (or where TANDEM_CONFIG says; TANDEM_PORT
// overrides its port: tandem/instance.hpp, for several games on a machine):
//
//   role = join          ; off (solo, the default) | host | join; the co-op menu
//                        ; can pick another. Solo: tandem does nothing to the game.
//   recorder = off       ; on: record what this game plays, solo or in a session
//                        ; (tandem/recorder.hpp), in recordings/auto/
//   recorder_max_mb = 2048        ; the oldest segments go beyond this
//   recorder_segment_minutes = 10
//   recorder_pose = on   ; off: no body poses in the recordings
//   recorder_full = off  ; on: solo, the story, time effects, travel, loot
//                        ; and devices too (record::SoloStreams)
//   address = 127.0.0.1  ; join: the host's address
//   port = 27450
//   name = V             ; the name the others see: 1 to 16 characters, no ; or #
//                        ; (tandem/names.hpp); the co-op menu asks for one while
//                        ; it is V
//   relay = relay.example.org:27460  ; tandem-relay: NAT fallback, join codes
//   relay_token = <64 hex>           ; host: one of the relay's host tokens
//   join = K7Q-2M9       ; join: the host's join code (through the relay;
//                        ; `address`, when written, is tried first)
//   puppet_female = Character.TandemPuppetWa
//   puppet_male = Character.TandemPuppetMa
//   probe = off          ; on: spawn test bodies and log their animation setup
//   trace = off          ; on: log every distinct anim feature the engine applies
//   golden = off         ; on: golden traces (docs/architecture/recordings.md):
//                        ; each session's wire (recordings/golden/*.ttrace) and
//                        ; what the engine answered our scripts (*.tbound)
//   run_record = on      ; each session's wire and frames (recordings/runs/,
//                        ; run_record.hpp); as `test` when not written
//   mirror = off         ; on (experiment): puppets get the local V's anim features
//   pose = on            ; off: no body pose streaming (the hooks stay out)
//   story = on           ; off: no story sync (journal, calls, lines, hubs, rewards)
//   quest_freeze = on    ; a guest's own story phases wait while it is in a
//                        ; session (engine/quests.cpp); off: the hook stays out
//   scene_privacy = on   ; off: every scene is watched (no private scenes)
//   scene_replay = on    ; on: a host's story scenes play for its guests (their
//                        ; cast, voices and, with pose = on, the actors' bodies:
//                        ; docs/architecture/scene-replay.md); poses: only the
//                        ; actors' bodies are left out
//   scene_camera = on    ; with scene_replay: off: a guest keeps its own eyes in
//                        ; the host's cutscenes (no watch camera)
//   scene_rigs = on      ; with scene_replay = on: on: a speaking actor's face and
//                        ; the bodies of drones and robots are streamed too
//   host_world = on      ; guest: on: the host's world on yours while joined
//                        ; (its gates, areas, story people); every way out loads
//                        ; your own save, your V keeping what it earned
//   host_entries = on    ; guest, with host_world: off: the host's facts alone,
//                        ; its story's people left as your own story has them
//   quest_prefabs = on   ; guest: off: the host's quest interiors (prefabs its
//                        ; quests loaded) are not loaded in your world
//   spectate = on        ; guest: off: in the host's scripted moments (scenes,
//                        ; quest rides, set pieces) you keep playing your own V
//                        ; instead of watching through the host's camera
//   scene_kbps = 80      ; with scene_replay, host: what a scene's streams (bodies,
//                        ; the camera) may take on a guest's link, 8 to 2000
//   scene_voice_gender = on ; with scene_replay, guest: a V's line plays the
//                        ; recording of that V's voice tone (on: the line's gender
//                        ; field as locVoiceTagGender, male 1, female 2;
//                        ; swapped: female 1, male 2; off: the game picks)
//   exception = KIND KEY VERDICT  ; one more line of exceptions.txt (shipped
//                        ; beside tandem.dll: what of the story is told by
//                        ; name, docs/architecture/story-coop.md, "The
//                        ; exception rule"); may repeat. The older list keys
//                        ; (quest_freeze_allow, quest_freeze_gigs,
//                        ; private_actors, private_scenes, public_scenes,
//                        ; quest_interact_hostonly, quest_interact_allow,
//                        ; moment_watch, moment_play) still read, each item
//                        ; as such a line; private_actors replaces the
//                        ; shipped actors
//   quest_interact = on  ; off: a guest's use of the host's objects stays in its
//                        ; own world (docs/architecture/story.md, "Quest
//                        ; interactions")
//   log = info           ; warn | info | debug (log.hpp): info is quiet (the
//                        ; session's life, a minute's traffic and frame cost);
//                        ; debug adds every puppet, proxy, hit and shot
//   observer = off       ; on: each play session leaves a story trail, automatic
//                        ; captures of the last 30 s of the detailed log and a
//                        ; summary in observer/ (docs/architecture/observer.md)
//   observer_drift_m = 5 ; a remote V's puppet this far from where its owner
//                        ; says, for a second, is captured (1 to 1000)
//   observer_frame_ms = 50  ; a frame longer than this is captured (10 to 2000)
//   observer_captures = 30  ; captures a game run at most (1 to 1000)
//   observer_max_mb = 1024  ; observer/ is kept under this (its oldest files go)
//   time_host = full     ; host's Sandevistan (scripts/tandem/Time.reds): full keeps
//                        ; the single-player slow motion whole on its own game (the
//                        ; NPCs it shares follow the bubbles' rules); bubble puts its
//                        ; world back to normal speed and slows only the NPCs
//   compat = on          ; off (developers): start sessions whatever the startup
//                        ; check found (tandem/compat.hpp)
//   friendly_fire = on   ; host: the Vs' hits (shots, blades, explosions) hurt each
//                        ; other (proto::Rules, every game follows the host's)
//   enemy_scaling = on   ; host: hostile NPCs are tougher for each extra player near
//                        ; them (health, poise, armour; tandem/scaling.hpp, Rules)
//   enemy_scaling_health = 0.6 ; host (the menu's Enemy health): the health added per
//                        ; extra player, 0..2.5 (0.6: x1.6 for two, x2.2 for three)
//   stealth_scaling = on ; host: the NPCs notice the Vs 20 % faster for each extra
//                        ; player in the session (tandem/scaling.hpp, Rules)
//   stealth_scaling_detection = 0.2 ; host: how much faster per extra player,
//                        ; 0..1 (0.2: x1.2 for two, x1.4 for three)
//   enemy_damage = 1.0   ; host: with two players or more, enemies' hits on
//                        ; every V are multiplied by it, 0.5..3 (1.0: as solo)
//   level_gap = 8        ; host: enemies follow the players' mean level, but never
//                        ; more than this many levels above the lowest (off: the
//                        ; mean; tandem/progress.hpp SessionLevelOf)
//   notices = all        ; important: no news (rides, calls, pauses...); minimal: only
//                        ; what asks for an answer or went wrong
//   markers = on         ; off: no marker for the other players (HUD, minimap, map)
//   nameplates = near    ; the name over the other players: near (to 12 m, gone at
//                        ; 20 m), always (any distance in view, smaller and fainter
//                        ; far away), off (on: near)
//   party_hud = on       ; off: no party list (linked partners' health) on the HUD
//   race_car = own       ; a partner's street race: own, your garage's active car
//                        ; on the grid; copy, a copy of the starter's (also when
//                        ; you have no car)
//   overlap = density    ; our own crowd and traffic where a higher-ranked linked
//                        ; player's region covers ours: density (thinned by how much
//                        ; is covered), area (a crowd null area over that region:
//                        ; untested), off (only off deep inside it) (ini only)
//   own_crowd = suppress ; our own crowd where another game runs the street:
//                        ; suppress (off, held back and taken out), keep (as the
//                        ; engine runs it, said as `own crowd kept`: some seen
//                        ; twice) (ini only)
//   overlap_despawn = remove ; our own vehicles where another game runs the street
//                        ; (inside a higher-ranked player's region, or riding in
//                        ; its area): remove (gone from our world), ask (the
//                        ; game's despawn, once nobody looks), off (ini only)
//   saves = on           ; off: this game never saves (a test game: locked from
//                        ; its first tick until it ends) (ini only)
//   test = off           ; on: a test game (only the test roles of tools/game.sh
//                        ; and tools/instance.sh write it): its test-only code
//                        ; runs, the New Game pages driving themselves
//                        ; (NewGameTest.reds) (ini only)
//   vehicle_move = kinematic ; how the vehicles other games run (their cars,
//                        ; their traffic) are moved here: kinematic (a kinematic
//                        ; body the engine puts where its owner says), teleport
//                        ; (every frame), velocity (the engine's move on a
//                        ; simulated body); vehicles.md "How a copy is moved"
//                        ; (ini only).
//                        ; kinematic_ride = on, its older form: velocity
//   death_ledger = on    ; off: placed NPCs another player killed in the session
//                        ; stay alive in our game (ini only)
//   death_bodies = on    ; off: no body where a placed NPC another player
//                        ; killed in the last ten minutes fell (ini only)
//   native_prompts = on  ; off: the prompts on another player and on a partner's
//                        ; vendor are drawn by us, none is the game's own
//                        ; interaction (scripts/tandem/Prompts.reds) (ini only)
//   pillion = on         ; off: no bike gets a seat behind its rider, bikes are
//                        ; the game's own (vehicles.md, "On the back of a
//                        ; bike"; read as each bike is built) (ini only)
//   owner_grab = on      ; off: a boss's grab of another player is handed to
//                        ; their game at once, our boss does not hold their
//                        ; body (bosses.md, "A boss's grab") (ini only)
// The settings page (scripts/tandem/Coop.reds) changes some of them while the
// game runs and saves them here (TandemNative.SetSetting, tandem/settings.hpp).
//   leave = stay         ; a guest out of a session, once its own world is back
//                        ; (docs/architecture/progression.md): stay goes on in
//                        ; place; save also makes one quick save; reload then
//                        ; loads that save (only when you chose to leave)
//   checkpoint = 0       ; a guest in a session: every N minutes, at a safe
//                        ; moment, leave, save and join again (0: off; ini only)
//   trade = on           ; on: trade items and eddies with the player beside you
//                        ; (docs/architecture/trade.md); off: requests are refused
//   link = auto          ; who sees your scanner tags and Ping reveals
//                        ; (docs/architecture/comms.md): auto, every partner
//                        ; (until you break it); ask, the partners you link with
//                        ; (a request they accept); off, nobody
//   pings = on           ; off: you neither send nor see pings
//   ping_tip = on        ; the ping key's hint, shown once: tandem saves off
//   last_address =       ; the co-op menu's Join by address: the last one joined
//                        ; ("host:port", an empty answer joins it again)
//   campaign = open      ; a co-op campaign of yours as it loads: open (hosted,
//                        ; friends drop in; with relay_token the same join
//                        ; code every session), invite (hosted, a new code each
//                        ; session), closed (alone until Host this game)
//   lobby = private      ; public: a session you host on a relay is listed in
//                        ; the co-op menu's Public sessions (anyone may join
//                        ; it by its code); private: only those you give the
//                        ; code to (the co-op menu's Public session switch)
//   relay = a, b, c      ; several relays: a host registers on the nearest (its
//                        ; probes' round trip), a guest asks each for the code
//   code = new           ; keep: the host's join code is the relay's kept one for
//                        ; its token, the same every session (code_salt picks
//                        ; which; the co-op menu's New code moves it on)
//   direct = auto        ; through a relay: try a direct path to the other side
//                        ; (hole punching, docs/architecture/relay.md), the relay
//                        ; kept as the fallback; off: always through the relay

#include "tandem/presence.hpp"
#include "tandem/progress.hpp"
#include "tandem/relay.hpp"
#include "tandem/run_frames.hpp"
#include "tandem/scaling.hpp"

#include <cstdint>
#include <filesystem>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::plugin {
struct Config {
  enum class Role { Off, Host, Join };

  Role role{Role::Off};
  std::string address{"127.0.0.1"};
  // `address` was in tandem.ini: a guest with a join code tries it first.
  bool addressSet{false};
  std::uint16_t port{27450};
  // tandem-relay ("" none), a host token for it, and (join) the host's code.
  std::string relay;
  std::uint16_t relayPort{net::kDefaultRelayPort};
  net::RelayToken relayToken{};
  std::string joinCode;
  // More relays (`relay = a, b, c`): "name[:port]" each, after the first.
  std::vector<std::string> relayMore;
  // Through the relay: a direct path set up by its introductions (`direct`).
  bool direct{true};
  // Host: the relay's kept code for our token (`code = keep`), and its salt
  // (the "new code" action moves it on and saves it).
  bool keepCode{false};
  std::uint32_t codeSalt{0};
  std::string name{"V"};
  std::string puppetFemale{"Character.TandemPuppetWa"};
  std::string puppetMale{"Character.TandemPuppetMa"};
  bool probe{false};
  // (test) The scene system's own entry, called by `story scene play …`
  // (engine/scenetest.cpp): its hooks go in only when this is on.
  bool sceneTest{false};
  bool trace{false};
  // (test) A reference released once too often, named (engine/handle_watch.hpp).
  bool handleWatch{false};
  // Golden traces (tandem/trace.hpp; engine/boundary.hpp): off by default.
  bool golden{false};
  // The run record (run_record.hpp): as `test` unless written.
  std::optional<bool> runRecord;
  bool RunRecord() const { return tandem::runs::Records(test, runRecord); }
  bool mirror{false};
  bool pose{true};
  bool story{true};
  // The recorder (docs/ARCHITECTURE.md, "Recorder"): independent of the role.
  bool recorder{false};
  std::uint64_t recorderMaxMb{2048};
  std::uint32_t recorderSegmentMinutes{10};
  bool recorderPose{true};
  // Solo, the story, time effects, fast travels, loot and devices are
  // recorded too (their senders run as a host's: recordings.md).
  bool recorderFull{false};
  // The observer (observer.hpp, docs/architecture/observer.md).
  bool observer{false};
  float observerDriftM{5.f};
  std::uint32_t observerFrameMs{50};
  std::uint32_t observerCaptures{30};
  std::uint32_t observerMaxMb{1024};
  bool questFreeze{true};
  // Lines added to the exception file's (exceptions.cpp; `exception = …`
  // and the older list keys); actorsReplaced: private_actors was given, the
  // shipped actors are dropped first.
  std::vector<std::string> exceptions;
  bool actorsReplaced{false};
  // Quest interactions (Interact.reds): a guest's use of the host's objects
  // goes to the host's game, which judges each choice.
  bool questInteract{true};
  // Scene privacy (engine/scenes.cpp): private scenes are not watched.
  bool scenePrivacy{true};
  bool sceneReplay{true};
  bool scenePoses{true}; // with sceneReplay
  // With sceneReplay: a guest in the host's moment sees a cutscene through
  // the host's camera; what the scene's streams may take on a link (0: the
  // default, scene::kSceneBytesPerSecond).
  bool sceneCamera{true};
  // A guest in the host's scripted moment watches it through the host's
  // camera, its own V parked (docs/architecture/story.md, "Spectating").
  bool spectate{true};
  // A guest grouped with the host loads the quest prefabs the host's quests
  // have on (docs/architecture/story.md, "Quest prefabs"); the host sends
  // them whatever this says.
  bool questPrefabs{true};
  // With sceneReplay and scenePoses: speakers' faces and the bodies of
  // actors on other rigs than the humanoid one (engine/posestream.cpp,
  // "Other rigs"): never run in game, so off unless asked for.
  bool sceneRigs{true};
  std::uint32_t sceneKbps{0};
  // A V's line on a guest: 0 the game picks, 1 locVoiceTagGender, 2 swapped.
  std::uint8_t sceneVoiceGender{1};
  // How the host's own time dilations are played (Time.reds): its world in
  // bubbles only (false), or the whole single-player slow motion with what
  // is shared exempted (true).
  bool timeHostFull{true};
  // The startup check (game version, needed mods) keeps co-op off on a problem.
  bool compat{true};
  // The settings page's own (applied by the scripts as they change).
  // The session's rule when we host (proto::Rules; the settings page edits it):
  // the Vs hurt each other.
  bool friendlyFire{true};
  // Enemy scaling (scripts/tandem/Scaling.reds; the settings page edits the
  // first): on, and the health added per extra player near an NPC.
  bool enemyScaling{true};
  float enemyScalingHealth{scaling::kHealthPerPlayer};
  // Stealth scaling (scripts/tandem/StealthScaling.reds; the settings page
  // edits it): the NPCs notice the Vs faster for each extra player.
  bool stealthScaling{true};
  float stealthScalingDetection{scaling::kDetectionPerPlayer};
  // What enemies' hits on a V are multiplied by with two players or more
  // (scripts/tandem/EnemyDamage.reds; the settings page edits it).
  float enemyDamage{1.f};
  // The session's level, at most this far above its lowest player (0: the
  // plain mean; the settings page edits it; the host's, taken at a start).
  std::uint8_t levelGap{progress::kDefaultLevelGap};
  std::string notices{"all"};
  // A partner's street race (scripts/tandem/Races.reds): "own", our garage's
  // active car on the grid; "copy", a copy of the starter's.
  std::string raceCar{"own"};
  bool markers{true};
  presence::Nameplates nameplates{presence::Nameplates::Near};
  bool partyHud{true};
  // The death ledger (regions.md §14): our own copies of the placed NPCs the
  // session says died are kept out of our world, and a body lies where a
  // recent one fell.
  bool deathLedger{true};
  bool deathBodies{true};
  // The overlap (regions.md §6): how our game keeps its own crowd and traffic
  // out of a higher-ranked linked player's region. "density": the crowd's
  // density follows how much of our region is covered; "area": a crowd null
  // area over each cover (untested on 2.50); "off": as before (density 0
  // only deep inside). And whether our own crowd cars left inside a cover
  // are asked to despawn (a probe, untested).
  std::string overlap{"density"};
  // Whether our game holds its own crowd back at all there: "suppress" (the
  // overlap above, overlapDespawn) or "keep" (left as the engine runs it).
  // keep was the default while the crash in the crowd's walk was fixed
  // (2026-11-29, vehicles.md §13.192, §13.194).
  std::string ownCrowd{"suppress"};
  // Our own vehicles in another game's area (traffic.md, "One street"):
  // "remove" (gone from our world at once), "ask" (the game's own despawn,
  // which waits until nobody looks), "off" (left as they are).
  std::string overlapDespawn{"remove"};
  // The prompts on another player's body (Trade, Revive) and on a partner's
  // vendor are the game's own interactions (scripts/tandem/Prompts.reds);
  // off: all drawn by us, as before.
  bool nativePrompts{true};
  bool pillion{true};
  // A boss's grab of another player: decided by our own sweep on their
  // puppet's capsule, our boss playing its half against the puppet
  // (combat::OwnersGrab, bosses.md); off: handed to their game at once.
  bool ownerGrab{true};
  // How the vehicles other games run are moved here (vehicles.md, "How a
  // copy is moved"): "kinematic" (a kinematic body put where its owner says
  // by the engine's own move: the default since 2026-11-23's rides),
  // "teleport" (every frame) or "velocity" (the engine's move on a simulated body: the
  // 2026-11-22 kinematic_ride = on). kinematic_ride = on is read as
  // "velocity".
  std::string vehicleMove{"kinematic"};
  // off: a test game, which never saves (tools/instance.sh, tools/game.sh).
  bool saves{true};
  // on: a test game (the test roles of tools/game.sh, tools/instance.sh),
  // whatever its saves: test-only code runs (NewGameTest.reds). Never on in
  // a player's game.
  bool test{false};
  // Where it was read from (the settings page writes there).
  std::filesystem::path file;
  // What a guest's game does once it is out of a session (Saves.reds).
  progress::LeaveMode leave{progress::LeaveMode::Stay};
  // A guest's checkpoint (Saves.reds): every this many minutes in a session,
  // at a safe moment, leave, save and join again. 0: off.
  std::uint32_t checkpointMinutes{0};
  // Trade between players (Trade.reds): on since 0.2.1 (trade-peer passed in
  // game, 2026-12-07); off refuses every request.
  bool trade{true};
  // A vehicle a host's quest gave while we took part (Garage.reds): credited
  // in our ledger (false), or unlocked in our own garage too (true).
  bool vehicleRewardsKept{false};
  // Who may drive our cars (Vehicles.reds, garage.md): any partner (crew),
  // only with us aboard, or nobody.
  proto::Lend lend{proto::Lend::Crew};
  // Comms (docs/architecture/comms.md): the link's default, and pings.
  enum class Link { Auto, Ask, Off };
  Link link{Link::Auto};
  bool pings{true};
  bool pingTip{true}; // the ping key's hint still to show (Tips.reds saves off)
  // The co-op menu's Join by address: the last address joined ("host:port").
  std::string lastAddress;
  // A host's co-op campaign (a playthrough the co-op menu hosted; Coop.reds,
  // docs/architecture/coop-menu.md "Campaigns") as it loads: open (hosted,
  // the relay's kept code with a host token), invite (hosted, a new code
  // each session), closed (played alone until Host this game).
  enum class Campaign { Open, Invite, Closed };
  Campaign campaign{Campaign::Open};
  // Host: the players a session takes at most, the host with them (2..4;
  // Timing::guests is one fewer). From the next session.
  int maxPlayers{4};
  // A session we host on a relay is listed in its lobby list (the co-op
  // menu's Public sessions; docs/architecture/relay.md, "The lobby list").
  bool lobbyPublic{false};
  // The log's level: 1 warn, 2 info, 3 debug (log::Level).
  int logLevel{2};
  // Not from the file: tandem.cmd next to it, a command for the running game;
  // recent.txt, the hosts this game joined (tandem/hosts.hpp).
  std::filesystem::path commandFile;
  // pilot.state next to the command file: what the test pilot reads
  // (pilot_natives.cpp).
  std::filesystem::path pilotStateFile;
  std::filesystem::path recentFile;
  // campaigns.txt, the co-op playthroughs (tandem/campaigns.hpp).
  std::filesystem::path campaignsFile;
  // host.key, this game's permanent host key (net::HostKey, 32 hex digits;
  // made at its first hosting on a relay, never in the repository).
  std::filesystem::path hostKeyFile;
  // Guest: the host's world on ours (docs/architecture/story.md, "The
  // host's world"), every way out loading our own save (progression.md,
  // "The trip home"); off: our own world and the `leave` steps.
  bool hostWorld{true};
  // With it: the host's story community entries set too (off: its facts alone).
  bool hostEntries{true};
  // Where the V's records of the trip home are, one file a session
  // (vrecord-<stamp>.txt): beside tandem.ini.
  std::filesystem::path vrecordDir;
  // Not from the file: join: the host's ID (32 hex digits), joined by it
  // through the relay (a recent host, one click), else "".
  std::string hostId;
};

// Whether a session hosted now asks the relay for its token's kept code: a
// co-op campaign's rule decides (open keeps it, invite never), else `code`.
bool KeepsCode(const Config &config);

// The session's rules these settings ask for when we host.
proto::Rules RulesOf(const Config &config);

// Missing file: the defaults (off). Unknown keys and bad values are logged.
Config LoadConfig(const std::filesystem::path &path);
// One key's value into `config` (line: tandem.ini's line, for the log; 0: the
// settings page). False, and logged, when it is not a value of that key.
bool ApplySetting(Config &config, const std::string &key, const std::string &value, int line);
// A settings page key's value as tandem.ini writes it ("" unknown; the relay
// token is only "set" or "").
std::string SettingOf(const Config &config, std::string_view key);
const char *NameOf(Config::Role role);
} // namespace tandem::plugin
