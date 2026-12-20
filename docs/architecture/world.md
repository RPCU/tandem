# The shared world: time of day, weather, rain, police, saves

## Inside the plugin

- **World** (`scripts/tandem/World.reds`): the host sends `World` (game
  time in seconds, the weather state's name, paused) on a weather change or
  a clock jump and every 10 s; guests set their clock to the host's when it
  is more than a minute off and blend to the host's weather over 10 s
  (Codeware's `WeatherSystem.SetWeather`); never, for 20 s, to a host time
  from before a skip both just made (`TandemActivities.UndoesSkip`: the
  host's endpoint sent its pre-skip `World` again behind the host's own
  loading screen and set the partner back 3 h, pair-world 2026-11-29). Verified 2026-11-18 with the game
  as a guest of `tandem-peer host --time 06:30 --weather 24h_weather_rain`;
  on two games, read off both (`compare world`): scenario `pair-world`
  (not yet run in game).
  Open: a guest whose own quest pins its clock (the guest's quest phases
  are to be suppressed: milestone 6) is corrected again every 10 s.
- **Rain** (`World.reds`, `engine/weather.cpp`, core `weather.hpp`;
  research `time.md` §13.341, §13.342; built 2026-12-11, not run in game):
  how wet the streets are and how big the puddles have grown are the
  weather system's own history of its rain, so a guest that joined or
  blended into the host's weather had its own. `World` carries the host's
  two values (`rainMoisture`, `rainPuddles`, 0..1; `proto::kNoWetness`
  when its game cannot read them; protocol 47); at each `World` a guest
  sets its own to the host's when more than 0.02 off
  (`weather::SetsWetness`, `TandemNative.FollowRainWetness`), and its
  weather system dries or wets them from there with the same rain. Engine
  feature `rain wetness` (degradation of that name: its own history
  stays). There is no lightning to share: no open-world weather state
  strikes (§13.342). Mock player `--rain-wetness M,P`; scenarios
  `rain-wetness`, `pair-world` (`compare world`: puddles and moisture
  within 0.1).

## Open problems

- **The second player acts on the world too.** A guest is not a spectator:
  it shoots, hits and kills NPCs, pushes physics objects, opens doors, uses
  devices and terminals, loots, hacks, drives — and every other game sees
  the result. By the authority table these become requests to the state's
  owner (NPCs, devices, physics props, quest objects: the host), which
  applies them and replicates the outcome; the guest's own game shows its
  action at once (its V's animation, sound and effects) so it feels local.
  Physics props: decided 2026-11-28, the placed props something moved,
  near a V, are the area owner's, their motion and rest shown by the
  others; debris with no shared name (car parts, limbs) stays each
  game's own effect of a shared cause (`props.md`, "Which ones"; built,
  not run in game). Bodies and cars hit: NPCs and traffic. Done for takedowns, grapples, finishers
  and carried, thrown and disposed bodies (see `stealth.md`; to verify in
  game with scenarios `takedowns-host` and `takedowns-guest`). A disposal
  container's own state (the bodies it still takes, its light, door and
  frost) is the device record's (`devices.md`, protocol 55), and each game
  drops its own copy's loot bag where the body goes in, as vanilla's
  disposal does (`TandemTakedowns.Dispose`; built 2026-12-20, not run in
  game).
- **NCPD chases**: heat is per player, police units are the area owner's
  NPCs (`police.md`; research: `research/coop-quests-world.md` §9). Sirens,
  radio chatter and the wanted bar follow the "seen and heard" rule.
- **Saves** (decided 2026-11-18): **quest progress, NPC lives and the state
  of the city belong to the host's save; guests join it.** Whatever happens
  in a session (quests advanced, NPCs killed, doors opened, cars parked,
  time of day) is recorded by the host's game in the host's save. A guest's
  game neither saves that world nor brings its own: its world-state saving
  is locked while in a session, and leaving puts it back in its own world
  as its save had it. The guest's own, in its own save: its V (level, XP,
  perks, inventory, money, appearance, as the authority table says). Open:
  what a guest keeps of a session it played (loot it picked up, XP it
  earned: yes; quest progress: no, unless it plays that quest in its own
  game), and rejoining a host's save later.

  Option for later, when players play apart (region limits): **a world
  ledger on the server.** The simulation cannot leave the players' games
  (no headless game: NPC AI, physics and fights run only in a copy of
  Cyberpunk), but the server (the relay, grown) can hold the world's
  lasting facts: quest facts, the dead, what was looted or destroyed,
  heat, the clock and weather. It can also decide which game runs which
  region. Each game writes what happens around its V, and applies on load
  or on entering a region what it has not seen yet. Each player's save
  then keeps only their V. Cost: persistent storage, accounts, conflict
  rules between facts, and replaying facts into a game (quest facts via
  the quests system; deaths, loot and destroyed objects via their
  persistent states). Until then the host's save is the source.
