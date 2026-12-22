# The shared world: time of day, weather, rain, police, saves

## Inside the plugin

- **World** (`scripts/tandem/World.reds`): the host sends `World` (game
  time in seconds, the weather state's name, paused) on a weather change or
  a clock jump and every 10 s; guests set their clock to the host's when it
  is more than a minute off and blend to the host's weather over 10 s
  (Codeware's `WeatherSystem.SetWeather`); never, for 20 s, to a host time
  from before a skip both just made (`TandemActivities.UndoesSkip`: the
  host's endpoint sent its pre-skip `World` again behind the host's own
  loading screen and set the partner back 3 h, pair-world 2026-11-29);
  never to one that came while the guest's ticks stood (over 3 s of real
  time since its last look: a loading screen, its clock stopped while the
  host's ran on), the next one taken instead: set to it, the guest stayed
  as far behind as the screen was long, under the minute (pair-world
  2026-12-22: 63 game s apart after an 11.5 s screen). After its ticks
  stood the guest looks every tick for the host's next time and sets its
  clock to it when more than 5 game s off (`world: time set to the host's
(…) after our loading screen`): a set just after a screen is not seen.
  The guest's own slow
  motions (a time bubble, its perks) slow its clock alone: it is set again
  once that adds up to a minute. Verified 2026-11-18 with the game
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
- **Saves**: the world is the host's save, a guest's save keeps its own
  story and its V, nothing of co-op is ever saved, and what a guest keeps
  of a session: [`progression.md`](progression.md), "Saves" (built). A
  world ledger on the server, for players apart, stays an option for
  later: the server would hold the world's lasting facts (quest facts,
  the dead, loot, heat, clock) and each game replay what it has not seen;
  until then the host's save is the source.
