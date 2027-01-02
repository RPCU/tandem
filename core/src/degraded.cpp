#include "tandem/degraded.hpp"

#include <algorithm>
#include <format>

namespace tandem::degraded {
namespace {
using enum Class;
using enum Kind;
// In the order they are listed. Engine features first, by their names in
// plugin/src/engine/access.hpp; then the scripts' own. Append; an id that
// went out of use stays (another build may still say it).
constexpr Info kCatalogue[] = {
    // ---- engine access: a hash or a layout that is not this game's ----
    // Core: without these the other players' bodies stand still, or a
    // guest's own quests run beside the host's (degradations.md argues each).
    {"puppet movement", Core, State, "remote players and NPC proxies do not move"},
    {"pose stream", Core, State, "no body pose is read or shown: puppets do not animate"},
    {"quest nodes", Core, State, "no quest node is seen: no freeze, no scene privacy or replay"},
    {"quest freeze", Core, State, "a guest's own quests run beside the host's"},
    {"clip lengths", Degraded, State, "a puppet's gait keeps its default pace"},
    {"looks", Degraded, State, "nobody is dressed: every V is the stand-in body"},
    {"look keys", Degraded, State, "our own look is not read or sent"},
    {"look shape", Degraded, State,
     "the shape of our own face and body is not read or sent: the default one is seen"},
    {"own look", Degraded, State,
     "a partner of our own V's sex wears our V's hair, face and body under its own"},
    {"look variants", Degraded, State,
     "passers-by and enemies another game runs may wear other clothes here than there"},
    {"arm tint", Degraded, State,
     "a partner's styled arms are drawn in our own V's colours while ours are styled too"},
    {"third-person mark", Degraded, State, "a puppet's clothes may stay first-person ones"},
    {"quest prefabs", Degraded, State, "a guest does not see the host's quest interiors"},
    {"workspots", Degraded, State, "an NPC's workspot is not read: it is not shown working"},
    {"physics watch", Degraded, State, "a long physics pause is not watched"},
    {"transform guard", Degraded, State, "the engine's crash on an expired entity is not guarded"},
    {"dismemberment guard", Degraded, State,
     "the engine's crash on an NPC detached in the middle of an action is not guarded"},
    {"slide guard", Degraded, State,
     "the engine's crash on an NPC proxy seated in a vehicle is not guarded"},
    {"dispose gate", Degraded, State,
     "the engine's crash on a car removed while the world detaches is not guarded"},
    {"anim trace", Degraded, State, "no animation trace, no mirror"},
    {"vehicle move", Degraded, State,
     "vehicles other games run are teleported every frame, not moved by the engine"},
    {"body slots", Degraded, State,
     "a puppet's body gets no grapple slot: a grappled NPC is held in front of it"},
    {"bike seat", Degraded, State,
     "a bike has no seat behind its rider: nobody can ride on the back of a partner's bike"},
    {"crowd spawners", Degraded, State,
     "where another game runs the street, our own traffic and parked cars still spawn there "
     "and are removed out of sight"},
    {"crowd agents", Degraded, State,
     "where another game runs the street, our own crowd's cars and passers-by already there "
     "stay: removed behind the crowd's back, the game crashes"},
    {"node props", Degraded, State,
     "props that are world nodes (most of a street's clutter) are not shared: each game moves "
     "its own"},
    {"ragdoll state", Degraded, State,
     "bodies are neither read nor laid as their owner's lie: each copy lies as its own fall left "
     "it"},
    {"activity marks", Degraded, State,
     "a grouped guest's map shows its own NCPD activities, not the host's world's"},
    {"host world", Degraded, State,
     "a guest's world is its own story's, not the host's: its gates, areas and story people "
     "(the Watson and Dogtown gates are then crossed in the host's car)"},
    {"host entries", Degraded, State,
     "a guest in the host's world sees the host's areas and gates, but the story people "
     "(community entries) of its own story"},
    {"pose data", Degraded, State,
     "workspots and scenes are not read for the rig of their animations: a puppet in a workspot "
     "or a first-person cinematic is hidden"},
    {"scene test", Degraded, State,
     "the scene test commands cannot start a scene (tests only; nothing of a session uses them)"},
    // ---- states the plugin and the scripts find ----
    {"drawn prompts", Degraded, State,
     "prompts on players and vendors are drawn by tandem, not the game's interactions"},
    {"attitude relations", Degraded, State,
     "the declared group relations did not take: attitudes are copied agent by agent"},
    {"scene privacy", Degraded, State, "every scene counts as important: none is private"},
    {"conversation options", Degraded, State,
     "a side character's conversation with a quest's talk choice is refused whole on a guest"},
    {"story choices", Degraded, State,
     "a quest's scene already under way on a guest keeps its talk choices"},
    {"interaction casts", Degraded, State, "every interaction counts as casting its doer"},
    {"scene voice", Degraded, State, "V's voice in a replayed scene is the game's pick"},
    {"nameplate projection", Degraded, State,
     "nameplates are placed by tandem's own projection, not the engine's"},
    // ---- fallbacks: a lesser path taken for one body, once ----
    {"prop velocity", Degraded, Fallback,
     "a push on one prop another game runs was given as an impulse of a nominal mass"},
    {"prompt drawn", Degraded, Fallback, "one body's prompt is drawn, not the game's own"},
    {"vehicle teleported", Degraded, Fallback,
     "one vehicle another game runs is teleported, not moved"},
    {"ram too fast", Degraded, Fallback,
     "a partner's car ours ran into went faster than any car on our screen: held again, a wall"},
    {"street body respawned", Degraded, Fallback,
     "a street vehicle's body was gone and was spawned again"},
    {"proxy respawned", Degraded, Fallback,
     "an NPC proxy lost its body or never woke up: spawned again"},
    {"npc state polled", Degraded, Fallback,
     "an NPC's change came from the safety poll: its event was missed"},
    {"loot not shared", Degraded, Fallback, "items dropped the game's usual way, not shared"},
    {"vending can", Degraded, Fallback,
     "another V's can from a vending machine our game did not have there: it lies in a bag where "
     "it fell"},
    {"record substituted", Degraded, Fallback,
     "another game's record is unknown here: a substitute, or nothing"},
    {"trade unheld", Degraded, Fallback,
     "a trade's commit gave items our game did not hold for it (taken out as there were)"},
    {"look not received", Degraded, Fallback,
     "a player sent no look: a stand-in body (the mock player's case)"},
    {"stand-in look", Degraded, Fallback, "a player's look could not be put on: a stand-in body"},
    {"face shape", Degraded, Fallback,
     "a player's face and body shape could not be put on: the default one"},
    {"clothes late", Degraded, Fallback,
     "a player's clothes were not on its new body in time: shown without some of them"},
    {"look twice", Degraded, Fallback,
     "a partner's body wears two looks, one over the other: our own V's under theirs"},
    {"arms look", Degraded, Fallback,
     "our V's arm cyberware has no third-person arms here: the plain arms sent"},
    {"johnny look", Degraded, Fallback,
     "a player playing as Johnny shows its V: Johnny's body could not be built"},
    {"partner call", Degraded, Fallback,
     "the call of a partner could not be placed on the phone: their request is a notice and hints "
     "only"},
    {"wanted stars", Degraded, Fallback,
     "a wanted partner's stars are written as a number, not drawn in the game's art"},
    {"placed entry shared", Degraded, Fallback,
     "every member id of an NPC's community entry is taken: shared as an ordinary NPC, no twin, "
     "its death not kept"},
    {"corpse pose", Degraded, Fallback,
     "a body's ragdoll was not read or laid: its copy lies as its own ragdoll left it"},
    {"downed pose", Degraded, Fallback,
     "a downed partner is to lie in a workspot and would not enter it: it stands"},
    {"limb cut unshared", Degraded, Fallback,
     "an NPC's cut was not of whole limbs: its copies keep the bodies it lost"},
    {"body incomplete", Degraded, Fallback,
     "a puppet's body misses a part of its donor's or our V's (it glides, NPCs do not see it, or "
     "our NPCs walk through it)"},
    {"workspot not entered", Degraded, Fallback, "an NPC could not enter its workspot: it stands"},
    {"workspot unread", Degraded, Fallback,
     "an NPC's workspot could not be read: its copies stand where it sits"},
    {"pose data unread", Degraded, Fallback,
     "a player's workspot or scene, or its puppet's rig, could not be read: its puppet is "
     "hidden there"},
    {"v lipsync", Degraded, Fallback,
     "a V's line on its puppet: its own lipsync clip could not be had (its mouth moves plainly, "
     "or not at all)"},
    {"pose not playable", Degraded, Fallback,
     "a scene has a third-person animation of V that nothing plays on a puppet outside the "
     "scene: watched through the host's eyes, or hidden"},
    {"seat move", Degraded, Fallback,
     "the engine's entry of a seat did not seat a player's puppet: seated again at once, popping "
     "into its seat"},
    {"scene camera missing", Degraded, Fallback,
     "a scene's camera body has no camera: our own eyes stay"},
    {"scene prop not held", Degraded, Fallback,
     "a scene's prop would not go in its holder's hand (its slot refused the item): not shown"},
    {"carried by placement", Degraded, Fallback,
     "no free trunk body slot to carry our V: placed at the car's seat slot four times a second"},
    {"revive ended by hand", Degraded, Fallback, "a revived V's death effects were ended by hand"},
    {"race watched", Degraded, Fallback, "our V could not get into the race car: we watch"},
    {"v slowed as entity", Degraded, Fallback,
     "our V is slowed as an entity, not by the player's own time factor"},
    {"radio not matched", Degraded, Fallback, "a car's radio would not take its driver's station"},
    {"radio song unmatched", Degraded, Fallback,
     "a car's song plays from another point than its driver's"},
    {"device not matched", Degraded, Fallback, "a device would not become what the host has"},
    {"device not recorded", Degraded, Fallback,
     "the session's record of devices is full: a new one is each game's own"},
    {"device hack not played", Degraded, Fallback,
     "another player's device quickhack has no action here: only its state follows"},
    {"device hack unattributed", Degraded, Fallback,
     "another player's device quickhack played with no puppet: its stimulus names nobody"},
    {"police not spawned", Degraded, Fallback, "a police unit could not spawn"},
    {"quest signals dropped", Degraded, Fallback,
     "signals held for a guest's frozen story were dropped"},
    {"no room", Degraded, Fallback, "no slot left for another puppet, pose or rig"},
    {"events dropped", Degraded, Fallback,
     "a queue between the session and the game was full: events were dropped (a guest asks "
     "the host's state again)"},
    {"puppet not driven", Degraded, Fallback, "a puppet has no move component to drive"},
    {"hit shown by twitch", Degraded, Fallback,
     "a hit a V took is shown as the body's twitch: the game's pipeline played nothing"},
    {"summoned car unseen", Degraded, Fallback,
     "a partner's summoned car has no copy here: it appears when they get in"},
    {"activity not marked", Degraded, Fallback,
     "one NCPD activity's map pin would not take the host's state: it shows our own"},
    {"glitch missing", Degraded, Fallback,
     "a player's going to another shows no glitch at the place: the game gave no effect for it"},
    {"stranded", Degraded, Fallback,
     "a guest left where its own story has not opened (past one of its gates, in a prefab of "
     "the host's) with no place of its own to go back to: it stays there"},
    {"host entry", Degraded, Fallback,
     "one of the host's story community entries is not set in a guest's world: its people stand "
     "as the guest's own story has them"},
    {"v record held", Degraded, Fallback,
     "a guest's co-op gains wait on disk: the V loaded is not the one they were taken from"},
    {"v record failed", Degraded, Fallback,
     "some of a guest's co-op gains were not given back after the trip home, or not saved"},
    {"activity untracked", Degraded, Fallback,
     "an NCPD activity the player tracked, shown done during the session, is not tracked again"},
    {"own content partly done", Degraded, Fallback,
     "a gig or activity the guest finished apart from the host is done at home without all of "
     "its state (not in the catalogue, its pin would not take done, or its gig's quest phase "
     "still runs: its scene may play again)"},
    {"helper pay", Degraded, Fallback,
     "a guest who had done the quest at home got nothing for the help: the copy of the reward "
     "without its items did not take"},
    {"prop not held", Degraded, Fallback,
     "another game's moving prop has no such body here: ours stays where it is"},
    {"prop put back", Degraded, Fallback,
     "a prop our game touched in another game's area got no word from it: put back"},
    {"prop not recorded", Degraded, Fallback,
     "the session's record of moved props is full: a player who comes later sees it unmoved"},
    {"break not relayed", Degraded, Fallback,
     "a guest's game told more breaks a second than the host relays: those pieces stay whole in "
     "the other games"},
    {"prop held colliding", Degraded, Fallback,
     "a street prop held to another game's word keeps its collisions (its node has no filter to "
     "put back): it may shove what it passes"},
    {"prop awake", Degraded, Fallback,
     "one of our props that would not come to rest was told at rest where it stood but not put "
     "to sleep there: it may drift from the other games' copy"},
    {"boss state", Degraded, Fallback,
     "a boss proxy could not wear its owner's phase or weak spots: it shows its own"},
    {"weak spot scaling", Degraded, Fallback,
     "an enemy's weak spots kept their solo health while its health is scaled for the players "
     "near it: they break faster than the rest of it"},
    {"held device unshared", Degraded, Fallback,
     "a device in a V's hands is no sensor device: the other games' copies do not turn with it"},
    {"stray lock", Degraded, Fallback,
     "a guest's V was kept from something (weapons, phone, movement, fast travel) with no reason "
     "left: lifted by the net, something else should have"},
    {"listen hub", Degraded, Fallback,
     "a conversation listened in waits on its speaker's choice: its lines and the pick, not the "
     "options"},
    {"listen face", Degraded, Fallback,
     "an NPC of a conversation listened in: its body follows, its face stays its own"},
    {"own crowd kept", Degraded, State,
     "where another game runs the street, our own passers-by and traffic stay as the engine runs "
     "them: some are seen twice"},
    {"body not removed", Degraded, Fallback,
     "a vehicle or a rider of ours where another game runs the street could not be removed: it "
     "stays on our screen only"},
    {"body not hidden", Degraded, Fallback,
     "a body of ours held back was not hidden (a scene request pending on it for 10 s, or 512 "
     "waiting): it may show again"},
    {"car left behind", Degraded, Fallback,
     "a car of ours could not be removed safely (its scene refused it, or the dispose gate is "
     "off for one someone sat in): it stays where it stood until a save loads"},
    {"body deleted late", Degraded, Fallback,
     "a character's body of ours whose scene would not let it go for 2 s was deleted all the "
     "same, hidden by then: the engine may still have been busy with it"},
    // The engine's world state (engine/worldstate.cpp), then its fallback.
    {"world nodes", Degraded, State,
     "a guest in the host's world keeps its own story's world nodes and prefab variants (a "
     "quest's barricades and set dressing)"},
    // The engine's community system (engine/communities.cpp).
    {"community switch", Degraded, State,
     "people whom the story has moved on are not switched on or off: an activity our own game "
     "finished in a session stands there again at home, and a guest's own story people stay in "
     "the host's world"},
    {"host prefabs cut", Degraded, Fallback,
     "the host's quests have more interiors and props loaded than one message holds: a guest "
     "lacks some of them"},
    {"host world node", Degraded, Fallback,
     "one of the host's story world nodes or prefab variants is not set in a guest's world: it "
     "stands as the guest's own story has it, for now or for good"},
    // An engine guard (engine/guards.cpp), off when its code is not 2.50's.
    {"vehicle teleport guard", Degraded, State,
     "the engine's crash on a vehicle teleported while its physics are not ready (a car just "
     "spawned or being removed) is not guarded"},
    // PhysX's check of a force on a kinematic body (engine/forceguard.cpp).
    {"kinematic force guard", Degraded, State,
     "a force on a body held kinematic (another game's car, a prop another game moves) is not "
     "stopped: the physics step can crash"},
    // The installed scripts' natives differ from this DLL's (scripts_check.cpp):
    // stale scripts beside a new DLL.
    {"scripts natives", Degraded, State,
     "the installed scripts declare natives this DLL does not register as they say: another "
     "release's scripts; install the same release's files again"},
    // V's count of who hunts it, kept through a down (engine/guards.cpp).
    {"hunter count", Degraded, State,
     "after our V went down, the engine no longer says who hunts it: tandem looks for its hunters "
     "around it instead"},
    // V's own fire on another V's body (engine/guards.cpp).
    {"partner hits", Degraded, State,
     "with friendly fire on, our V's guns and most of its blows pass a partner by, as they do any "
     "friend: only grenades, explosions, thrown blades and some melee weapons hurt them"},
    // An engine guard (engine/guards.cpp), off when its code is not 2.50's.
    {"targeting guard", Degraded, State,
     "the engine's crash on V taking control before the targeting system is attached to the "
     "world (at a load) is not guarded"},
    // The riders of our crowd cars near another V (engine/riders.cpp).
    {"partner riders", Degraded, State,
     "a crowd car of ours near another V and far from ours shows nobody at its wheel, on "
     "either game"},
    // An NPC body's rarity (engine/rarity.cpp).
    {"npc rarity", Degraded, State,
     "an NPC's copy keeps the rarity its own body got: boss bars, boss rules and the damage a "
     "rarity scales can differ from the game that runs it"},
    // A V's line's own lipsync clip on its puppet (engine/lipsync.cpp).
    {"lipsync", Degraded, State,
     "a V's line on its puppet leaves its mouth still: the face graph's lipsync slot or the "
     "animation events are not as measured"},
    // The rain's wetness (engine/weather.cpp).
    {"rain wetness", Degraded, State,
     "a guest's streets are as wet and its puddles as big as its own rain made them since it "
     "joined, not the host's"},
    // Where a change of weather is (engine/weather.cpp).
    {"weather change", Degraded, State,
     "a guest whose own weather was changing as it joined may see another sky than the host's for "
     "a minute, and blends into the host's changes at its own pace"},
    // A vehicle's lamps (engine/lamps.cpp).
    {"vehicle lamps", Degraded, State,
     "the brake and reverse lamps and the indicators of a vehicle another game runs stay dark "
     "here, and ours are not said (its horn and doors still are)"},
    // Our updates in the frame's PreBuckets and PreRenderUpdate (engine/ride_frame.cpp).
    {"ride frame", Degraded, State,
     "the car our V rides in that another game drives is moved after the game placed V in it, "
     "one frame late against the camera"},
    // The engine's undilated time read in our PreBuckets update (engine/ride_frame.cpp).
    {"engine time", Degraded, State,
     "a car another game drives is moved here by our own frame's time as our clock read it, "
     "its spread of a millisecond or so drawn as a slight unevenness at speed"},
    // The game's drawn fade for a proxy car come into sight (engine/dissolve.cpp).
    {"dissolve", Degraded, State,
     "a proxy car that comes into our sight near us (a link formed, a car newly shared) appears "
     "at once instead of dissolving in"},
    // A vehicle's guns turned to a remote gunner's aim (engine/turret.cpp).
    {"vehicle turret aim", Degraded, State,
     "a vehicle's own guns turn to a remote gunner's aim only when they fire; between shots "
     "they follow their driver's camera"},
    // A car radio's song point read and set through the sound engine
    // (engine/radio_song.cpp).
    {"radio song position", Degraded, State,
     "a passenger hears the driver's song from where its own game starts it, not at the "
     "driver's point"},
    // A proxy's own shots reaching a guest's V (Shots.reds, SayRounds).
    {"shot rounds", Degraded, State,
     "an NPC proxy's own shots reach our V by another path than the one dropped at its shot: "
     "within 3 s of a shot its owner handed us, they hurt our V too"},
    // The main menu's read of its saves (campaign_natives.cpp, SavesCheck).
    {"saves unread", Degraded, Fallback,
     "the main menu's saves did not all answer for their metadata: the co-op campaign and a "
     "host's V from last time are offered from those that did"},
    {"stealth scaling", Degraded, State,
     "the session's stealth scaling does not take on our V: the NPCs our game runs notice it at "
     "single-player speed"},
    // The exception file (dist/exceptions.txt; plugin exceptions.cpp).
    {"story exception stale", Degraded, Fallback,
     "an entry of the exception file names nothing this game has (a path, a record): it is not "
     "applied, and the moment it was written for goes by the general rule"},
    // The routers' node classes by RTTI (engine/quests.cpp, story::Router).
    {"quest routers", Degraded, State,
     "a story phase that only gates the open world is not told from the story: what it starts "
     "(Dogtown's vendors, encounters, activities and gigs) waits on a guest as the story does"},
    // The running quest phases' tree (engine/quests.cpp RunningPhases: a
    // phase's children, research story.md §13.422).
    {"quest phase tree", Degraded, State,
     "a gig the guest finished apart, standing at home, has its quest phase refused only once one "
     "of its nodes runs, not as soon as it is told"},
    // A side character's journal node by the path it names (engine/quests.cpp
    // CharacterNodeOf, story::CharacterJournal).
    {"vendor pins", Degraded, State,
     "a named vendor whose shop pin comes just before his conversation (the Japantown junk "
     "shops, Christine Markov's, Fingers') does not talk to a guest's V"},
    // The checkpoint's pointOfNoReturn flag by RTTI, in a phase's node or a
    // scene's (the scene node hook; engine/quests.cpp).
    {"story no return", Degraded, State,
     "the host passing the point of no return is not told to its guests: they hear of the ending "
     "only at its credits"},
    // A partner's V in a street car never said taken (Seats.reds OwnCar).
    {"taken car copied", Degraded, Fallback,
     "a partner got into a street car whose taking we never heard: a copy of its car stands in "
     "that car's place"},
    // The game's choice widget and our hub (Dialogue.reds, story::ChoiceDrawFailed).
    {"choice widget", Degraded, Fallback,
     "the game's choice widget did not draw the host's hub, or the other players' marks on it: "
     "the options or the cursors are missing on screen"},
    // A game newer than the one this build was checked on (compat::Check,
    // main.cpp CheckInstallation): run behind the engine's self-checks.
    {"game version", Degraded, State,
     "this game is a newer patch than tandem was checked against: what its startup checks found "
     "changed is off, the rest runs unproven"},
    // A boss's grab of a remote V not decided by the owner's sweep
    // (combat::OwnersGrab: owner_grab = off, a puppet without V's capsule,
    // its capsule never found), and one so decided that missed our V here.
    {"boss grab handed", Degraded, State,
     "a boss's grab of another player is played on their game only: our boss does not hold "
     "their body"},
    {"boss grab missed", Degraded, Fallback,
     "a boss's grab its owner's game decided missed our V here: the others see our V held, we "
     "do not"},
    // Through a partner's optics, the targeting look-at measured (Optics.reds).
    {"optics own eyes", Degraded, State,
     "through a partner's optics, the game aims from our own V's eyes: scans and quickhacks reach "
     "what our V sees, not the view"},
    // The scene system's section listeners, its quests' fades (engine/scenelook.cpp).
    {"scene sections", Degraded, State,
     "a watching guest is not told which section of the host's scene plays, nor since when"},
    {"scene fades", Degraded, State, "a watching guest does not see the host's scene fade"},
    // A held prop's grip that did not take on a guest's proxy (Scenes.reds ApplyGrip).
    {"scene grip", Degraded, Fallback,
     "a prop of the host's scene sits in a proxy's hand as the item's own grip puts it, not as "
     "the host's actor holds it"},
    // Our armed vehicle's guns, still while a remote gunner aims (Wheels.reds WatchGuns).
    {"gunner guns idle", Degraded, Fallback,
     "our vehicle's guns do not turn to a remote gunner's aim (nor fire, while its weapons are "
     "not in their slots)"},
    {"npc hack lost", Degraded, Fallback,
     "an NPC's quickhack on our V came before our copy of that NPC, which did not come in time: "
     "not played"},
    // engine/journal.cpp: a journal entry written alone at a guest's leave.
    {"journal set alone", Degraded, State,
     "a guest's journal goes back at its leave through the game's own calls, which cannot put "
     "an Active entry back under a finished one: such a story stays locked until a save is "
     "loaded"},
    // engine/nodeprops.cpp: a held world node body's filter read before it is zeroed.
    {"prop filters", Degraded, State,
     "a held prop whose node names no filter of its own (dynamic debris, most pieces) keeps its "
     "collisions: it may shove its neighbours"},
    // Landing.reds: our V fell through ground not yet streamed after a teleport of ours.
    {"landing lost", Degraded, Fallback,
     "our V fell through ground not streamed in 60 s after a teleport of ours, with no ground "
     "it knows to go back to: left to the game's own rescue (where it last stood)"},
    // Landing.reds: a teleport of ours whose ground never came, our V put on ground it knows.
    {"landing returned", Degraded, Fallback,
     "a teleport of ours found no ground under its spot in 60 s: our V put back where it stood "
     "before it, or beside its partner"},
    // hostworld_natives.cpp WriteVRecordFile: a guest's record in the host's world not written.
    {"v record unwritten", Degraded, State,
     "a guest's co-op record could not be written beside tandem.ini: the gains since its last "
     "write would be lost to a crash"},
    // System.reds WatchStill: our world's time standing still in a session
    // while our tick runs (no loading screen, no menu): sessionrules::StillFor.
    {"world stopped", Degraded, State,
     "our world's time stands still (the game's time system stopped it, not a menu): nothing of "
     "co-op that waits for the world runs, the arrival waits"},
    {"world still", Degraded, State,
     "our world's time stands still and the game says nothing of why: nothing of co-op that "
     "waits for the world runs, the arrival waits"},
    // Time.reds GiveBackMenuStop: a shop's screen out of view, its stop of
    // the world (VendorStash) still on after 5 s of standing still.
    {"menu stop left", Degraded, Fallback,
     "a shop's screen left our view without its close and its stop of our world stayed: unset "
     "by hand"},
    // Screens.reds: a move of our V that cannot wait (a respawn, a scripted
    // kill, a landing's put-back) over a screen that refused its close.
    {"screen not closed", Degraded, Fallback,
     "a move of our V that could not wait went over a screen that did not close"},
    // engine/quests.cpp: a side character's conversation met while our V was
    // on its way to a place not said (a fast travel's node), where it stands
    // not known: not started (openworld::ConversationLeadOf's NotKnown).
    {"conversation not judged", Degraded, Fallback,
     "a side character's conversation met as our V fast travelled was not started: where our V "
     "landed was not known yet"},
    // natives.cpp ScriptTickBegin: TandemSystem's tick twice in one engine
    // frame, frame after frame (observer::TickTwice): a second chain.
    {"tick twice", Degraded, Fallback,
     "co-op's tick ran twice in every frame: everything it does ran twice"},
    {"seat stuck", Degraded, Fallback,
     "the engine would not put a player's puppet in its seat, or not take it out, or kept its body "
     "from our controller: its body was built again"},
    // A guest's clock (net_thread.cpp, Endpoint::ClockUnsure).
    {"host clock", Degraded, State,
     "the host's time is a late welcome's, no ping answered yet: what each game shows of the "
     "other can be seconds old"},
    // Our V in a vehicle that goes (engine/guards.cpp, Aboard.reds).
    {"vehicle camera guard", Degraded, State,
     "the engine's crash on V's vehicle camera when the vehicle under V is gone is not guarded"},
    // A vehicle's part coming off (engine/guards.cpp).
    {"root owner guard", Degraded, State,
     "the engine's crash on an entity whose root has no owner, seen as a vehicle's part came off, "
     "is not guarded"},
    // A body with many parts (engine/partsguard.cpp).
    {"parts guard", Degraded, State,
     "the engine's crash on a body with more than 192 parts that hang from no other is not "
     "guarded"},
    {"seat lost", Degraded, Fallback,
     "our V's vehicle is gone and V's state stays seated: neither of the game's ways out took"},
    {"bike seat kept", Degraded, Fallback,
     "a bike kept the seat behind its rider after the session: it is not the game's own until it "
     "goes"},
    // runtime.cpp HostKey: what a seat token (Hello::seat) and a host ID are of.
    {"game key", Degraded, Fallback,
     "this game's key file could not be read or kept: back after a crash it joins as a new "
     "player, and hosts without a host ID"},
    {"held back acts", Degraded, Fallback,
     "one of our own NPCs held back for another game's copy walks, fights or aims on, its brain "
     "off: kept unseen, its shots dropped"},
    {"held back stays away", Degraded, Fallback,
     "one of our own NPCs held back, ours again: a part of it stays switched off (it may not be "
     "hit, or stands still)"},
    // Npcs.reds ShowSitting (npcs::DrawsRider): the seat's pose did not take.
    {"rider upright", Degraded, Fallback,
     "a rider of the other game's traffic stood in its seat instead of sitting: not drawn, its car "
     "looks driverless"},
};

constexpr std::string_view kPassingLooks[] = {"arms look",    "clothes late", "corpse pose",
                                              "face shape",   "game key",     "seat stuck",
                                              "rider upright"};

std::size_t OrderOf(std::string_view id) {
  for (std::size_t i = 0; i < std::size(kCatalogue); ++i)
    if (kCatalogue[i].id == id)
      return i;
  return std::size(kCatalogue);
}

void Sort(std::vector<Entry> &entries) {
  std::ranges::stable_sort(entries, [](const Entry &a, const Entry &b) {
    const auto x = OrderOf(a.id), y = OrderOf(b.id);
    return x != y ? x < y : a.id < b.id;
  });
}

Entry *Of(std::vector<Entry> &entries, std::string_view id) {
  for (auto &entry : entries)
    if (entry.id == id)
      return &entry;
  return nullptr;
}

Entry Make(std::string_view id, Kind kind, std::string_view reason, bool chosen) {
  const auto *info = Find(id);
  return {.id = std::string(id),
          .klass = info ? info->klass : Degraded,
          .kind = kind,
          .chosen = chosen,
          .known = info != nullptr && info->kind == kind,
          .reason = std::string(reason),
          .count = 1};
}

std::string Tags(const Entry &entry) {
  std::string tags = entry.klass == Core ? "core" : "degraded";
  if (entry.chosen)
    tags += ", chosen";
  if (!entry.known)
    tags += ", unknown id";
  return tags;
}
} // namespace

std::span<const Info> Catalogue() { return kCatalogue; }

const Info *Find(std::string_view id) {
  for (const auto &info : kCatalogue)
    if (info.id == id)
      return &info;
  return nullptr;
}

std::span<const std::string_view> PassingLooks() { return kPassingLooks; }

bool Notices(std::string_view id) { return !std::ranges::contains(kPassingLooks, id); }

bool Registry::Start(std::string_view id, std::string_view reason, bool chosen) {
  std::lock_guard _(m_lock);
  if (auto *held = Of(m_states, id)) {
    // Really off beats switched off: the reason that is no choice is kept.
    if (!held->chosen || chosen)
      return false;
    held->chosen = false;
    held->reason = std::string(reason);
    ++m_changes;
    return true;
  }
  m_states.push_back(Make(id, State, reason, chosen));
  ++m_changes;
  return true;
}

bool Registry::End(std::string_view id) {
  std::lock_guard _(m_lock);
  const auto erased = std::erase_if(m_states, [&](const Entry &entry) { return entry.id == id; });
  if (erased)
    ++m_changes;
  return erased != 0;
}

std::uint32_t Registry::Count(std::string_view id, std::string_view reason) {
  std::lock_guard _(m_lock);
  ++m_changes;
  if (auto *taken = Of(m_fallbacks, id)) {
    taken->reason = std::string(reason);
    return ++taken->count;
  }
  m_fallbacks.push_back(Make(id, Fallback, reason, false));
  return 1;
}

void Registry::ResetFallbacks() {
  std::lock_guard _(m_lock);
  if (!m_fallbacks.empty())
    ++m_changes;
  m_fallbacks.clear();
}

std::vector<Entry> Registry::ListLocked() const {
  auto states = m_states, fallbacks = m_fallbacks;
  Sort(states);
  Sort(fallbacks);
  states.insert(states.end(), fallbacks.begin(), fallbacks.end());
  return states;
}

std::vector<Entry> Registry::List() const {
  std::lock_guard _(m_lock);
  return ListLocked();
}

std::vector<Entry> Registry::CoreOff() const {
  std::lock_guard _(m_lock);
  std::vector<Entry> out;
  for (const auto &entry : m_states)
    if (entry.klass == Core && !entry.chosen)
      out.push_back(entry);
  Sort(out);
  return out;
}

std::uint64_t Registry::Changes() const {
  std::lock_guard _(m_lock);
  return m_changes;
}

proto::Degraded Registry::Wire() const {
  std::lock_guard _(m_lock);
  proto::Degraded out;
  for (const auto &entry : m_states) {
    auto id = WireId(entry.id);
    if (id.empty() || std::ranges::any_of(out.entries, [&](const proto::DegradedEntry &said) {
          return said.id == id;
        }))
      continue;
    out.entries.push_back(
        {.id = std::move(id),
         .flags = static_cast<std::uint8_t>((entry.chosen ? proto::kDegradedChosen : 0) |
                                            (entry.klass == Core ? proto::kDegradedCore : 0))});
  }
  std::ranges::sort(out.entries, {}, &proto::DegradedEntry::id);
  if (out.entries.size() > proto::kMaxDegraded)
    out.entries.resize(proto::kMaxDegraded);
  return out;
}

std::string Registry::Summary() const {
  std::lock_guard _(m_lock);
  std::string states, fallbacks;
  for (const auto &entry : ListLocked()) {
    auto &list = entry.kind == State ? states : fallbacks;
    list += list.empty() ? "" : ", ";
    list += entry.id;
    if (entry.kind == Fallback)
      list += std::format(" x{}", entry.count);
    else if (entry.klass == Core || entry.chosen)
      list += std::format(" ({}{}{})", entry.klass == Core ? "core" : "",
                          entry.klass == Core && entry.chosen ? ", " : "",
                          entry.chosen ? "chosen" : "");
  }
  if (states.empty() && fallbacks.empty())
    return "degraded: none";
  return std::format("degraded: {}{}{}", states, !states.empty() && !fallbacks.empty() ? "; " : "",
                     fallbacks.empty() ? "" : "fallbacks: " + fallbacks);
}

std::vector<std::string> Registry::Report() const {
  std::lock_guard _(m_lock);
  const auto entries = ListLocked();
  std::size_t core = 0, lesser = 0, chosen = 0, fallbacks = 0, times = 0;
  for (const auto &entry : entries) {
    if (entry.kind == Fallback) {
      ++fallbacks;
      times += entry.count;
    } else if (entry.chosen) {
      ++chosen;
    } else if (entry.klass == Core) {
      ++core;
    } else {
      ++lesser;
    }
  }
  std::vector<std::string> lines;
  lines.push_back(
      std::format("degraded: registry: {} core, {} degraded, {} chosen, {} fallbacks ({} times)",
                  core, lesser, chosen, fallbacks, times));
  for (const auto &entry : entries)
    lines.push_back(LineOf(entry));
  lines.push_back("degraded: registry end");
  return lines;
}

std::string CoreProblem(const Entry &entry) {
  const auto *info = Find(entry.id);
  return std::format("{}{} is off ({}){}. tandem does not match this game version: update "
                     "tandem, or the game. Co-op is off.",
                     kCoreProblem, entry.id, entry.reason,
                     info ? std::format(", and without it {}", info->means) : "");
}

std::string LineOf(const Entry &entry) {
  if (entry.kind == Fallback)
    return std::format("degraded: fallback {} [{}] x{}: {}", entry.id, Tags(entry), entry.count,
                       entry.reason);
  return std::format("degraded: state {} [{}]: {}", entry.id, Tags(entry), entry.reason);
}

std::string Describe(const proto::Degraded &said) {
  std::string out;
  for (const auto &entry : said.entries) {
    out += out.empty() ? "" : ", ";
    out += entry.id;
    const bool core = entry.flags & proto::kDegradedCore;
    const bool chosen = entry.flags & proto::kDegradedChosen;
    if (core || chosen)
      out += std::format(" ({}{}{})", core ? "core" : "", core && chosen ? ", " : "",
                         chosen ? "chosen" : "");
  }
  return out.empty() ? "nothing" : out;
}

std::string WireId(std::string_view id) {
  std::string out;
  for (const char c : id.substr(0, proto::kMaxDegradedId)) {
    if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == ' ' || c == '-')
      out += c;
    else if (c >= 'A' && c <= 'Z')
      out += static_cast<char>(c - 'A' + 'a');
    else
      out += '-';
  }
  return out;
}
} // namespace tandem::degraded
