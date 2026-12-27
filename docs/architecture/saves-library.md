# The library of saves for tests

A scenario starts from one save and a test reset, then places its V. A save
that starts nearer to the test spares staging, or gives a state no test
command reaches. **Nothing here has run in game yet** (written 2026-12-26).

## What it is worth

1,093 runs of 2026-12-24 to 26, 2,052 min: test 40 %, game starts 32 %, join
10 %, staging 7 %, reset 7 %, end 3 %, before 1 %. Median staging of a run
0 s; 59 runs over 35 s, their excess 55 min. A save loaded in the running game
is reckoned at 35 s, so one save per scenario would lose time: a sweep keeps
the scenarios of one save together.

The test reset brings V to the test field, on foot, healed, whatever the save.
So a save carries what V **is** (level, perks, items, cars, story, what it
knows); where V stands comes from `place`, a teleport after the reset, and
that much a fixture gives too. Whether `crowd` and `sentry` earn their place
is to be measured.

## Use

**Off unless `TANDEM_USE_SAVES=1`** (`tools/scenario.sh`, `tools/sweep.sh`):
without it no header below is read, no save is moved, and the order of a
sweep and every scenario's start are what they were.

In a scenario's header:

- `# save: NAME`: our game starts from it.
- `# save: NAME fresh`: loaded again for this scenario, for what only a load
  forgets (a network once scanned: `comms-scan-npc`).
- `# partner save: NAME`: the partner's, apart from ours.

`tools/scenario.sh` (`save_ready`) puts the save in the instance's folder and
loads it in the running game (`tools/game.sh load-save`: out to the main menu,
the game's own Continue). A game that must start anyway loads it then. A step
that fails stops the game, whose start loads the save. A save that is not in
the library here: `harness: save NAME is not here`, and the scenario runs from
the instance's own as before. A scenario without the line gets the instance's
own save loaded back.

`tools/saves.sh` (`list`, `have`, `put`, `back`, `take`): the saves are in
`~/.cache/tandem/saves`, under 1 GB, never in git; `tools/saves/NAME.save`,
in git, says of each its story point, place, scenarios, recipe, level, game
version and checksum. A file that is not the one of the checksum is not used.

## The instances' own saves

While a library save is in place, the instance's own are in its
`run/saves-own`; they come back at the end of `tools/scenario.sh` or of the
sweep, and a game that still plays a library save is stopped, so that no
later run meets that V (by hand, after a run that was killed: `tools/game.sh
saves-end`). `run/saves-kept` is a copy made before
the first move. What a test wrote beside a library save goes to
`run/saves-made/`. `tests/tools_saves.sh` stops it half way both ways.

An instance's own saves began as a copy of the player's: `take` refuses while
they are in place, so none enters the library. The Steam game is refused.

## Making them

One block of game time, on an instance nobody uses, from a tree with the
scripts of `scripts/tandem/SaveMake.reds`:

```sh
TANDEM_USE_SAVES=1 TANDEM_SCENARIO_DIR=tools/saves tools/scenario.sh make-base make-rest
```

`make-base` plays the game's own New Game straight to Phantom Liberty (`coop
newgame`, `coop newv next expansion`) and takes `field`; `make-rest` loads it
and takes the others, V made one of the game's own builds (`test make build`:
`MaxStealthHacker`, `MaxSkillsAllWeapons`). Look at `save-NAME.png` of each in
the evidence folder, then commit the manifests. After a game patch: the same
again.
