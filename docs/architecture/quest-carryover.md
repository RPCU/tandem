# Quest carry-over: what a guest brings home

**Status: 2026-11-19, stage A1 built** (the ledger in the guest's save,
rewards paid through it, quest props given back on leave: "Built" below);
the rest is a proposal. Nothing here ran in game yet. It re-evaluates the
story architecture (`story.md`, `../research/coop-quests-design.md`) for the
user's request: _a player joins to help another in their world, and brings
back what they earned when they play solo again; the host's progress should
show in the guest's quests where that is safe; careful with a host that is
further ahead._

Engine facts are in `../research/engine/story.md` §13.29, cited as `E§13.29`.

## What does not change

The host's game runs the story. A guest's own story waits (the per-phase
quest freeze), its journal shows the host's, and it is put back when the
guest leaves. That stays: it is what keeps two stories from running in one
game. Carry-over is about **what is written into the guest's own save
afterwards**, nothing else.

## The rule in one paragraph

A guest's V keeps everything that is the V's (tier 1). Its own world is
changed by co-op only where the game's own content is self-contained
(tier 2), and only once an in-game spike shows it can be done completely.
Its own story is never advanced by co-op (tier 3): it is told what it did
with whom, is not paid twice, and holds none of the host's quest props.
Every decision is recorded in a **ledger that lives in the guest's own
save**.

## Tiers

**Decided by the user 2026-11-21: tier 1 only.** A guest's save gets what
its V earned (tier 1) and the ledger's records; nothing of tiers 2 and 3
is ever applied to the guest's world (no completed gigs, no skip offers),
so co-op stays out of the guest's own story. Stages B, C1 and C below are
dropped; tier 2 and 3 stay recorded and credited (never paid twice).
**Reopened by the user 2026-12-06 for the guest's own content**: a gig or
activity the guest did itself, apart, is kept in its save with its
completion (`progression.md`, "A guest's save in a session"; with the
host's world on: "A guest's own content at home", below).

<!-- prettier-ignore -->
| Tier | What | In the guest's own save | Risk |
| --- | --- | --- | --- |
| 1 | XP, level, street cred, skill progress, perk points, money, loot, crafting parts, ammo, non-quest reward items (iconics included), achievements | kept: they are in the V's running game and reach the save with the first save after the session | low |
| 2 | gigs (`StreetStory`, `Contract`), cyberpsycho sightings, courier jobs, NCPD scanner hustles | **credited** now (recorded, never paid twice); **completed in the guest's world** only after spike C1 proves each type (stage B, dropped); an NCPD activity the host's world finishes is shown done on a grouped guest's map for the session only (`story.md`, "Open-world activities") | medium to high: a half-set completion soft-locks |
| 3 | main, side and minor quests; quests that unlock a vehicle or an apartment (`VehicleQuest`, `ApartmentQuest`); everything a quest decides (romance, endings) | recorded ("done in co-op with NAME"); nothing applied; quest props removed on leave; an optional skip offer much later, never for main quests | low as proposed |

The tier of a quest comes from the game's own sorting, the journal's
quest type (`JournalManager.GetQuestType`, `E§13.29`); `carry::TierOf` is
the table. An NCPD hustle has no journal quest: it is tier 2 with kind
`Unknown`, keyed by its map pin's journal path hash
(`TandemStorySystem.NoteActivity`).

### Tier 1: the V's own

Already true by construction: rewards are given by the guest's game to the
guest's V (`RPGManager.GiveReward`), kills are per player, loot its taker's
(`loot.md`). Achievements come with reward records (`GiveReward` sends
them, `E§13.29`). What is missing is only durability: the save after the
session. That is the `progression` branch's work (`Saves.reds`,
`core/include/tandem/progress.hpp`: stay, save or reload on leave), not repeated here.

**One correction to today's behaviour.** `loot.md` shares every item
tagged `Quest`, every keycard and every iconic into every V's inventory
so that no quest breaks in the session. The iconics are tier 1 and stay.
The **quest props** (tag `Quest`, keycards) must not reach the guest's
save: the game's quests test the player's inventory by item id or tag
(`questInventory_ConditionType`, `E§13.29`), so a key from the host's quest
could open the guest's own quest later, or a shard could satisfy an
objective out of order. Rule: they are **session items**. The guest holds
them while in the session (so the host's doors open for it too), and they
are taken back out when it leaves, before saving unlocks
(`Ledger::NoteSessionItem`, `TakeSessionItems`). Its own story gives its
own copy when it gets there. On the trip home (the host's world on:
`progression.md`) the leave's take-back does not reach the save that
loads, and the V's record would carry them there with the loot: the
session items are counted out of the record's "V now", by record, as
many as were noted (`TandemVRecord.SnapshotItems`), so none is given at
home (before 2026-12-13 the record gave them to the guest's save; read
offline, not run).

**Decided by the user 2026-11-19, and built** (`Story.reds`, `Loot.reds`):
when a quest prop (`TandemLoot.QuestProp`: tag `Quest`, or a keycard)
comes into a guest's inventory in a session, whether shared by the host
or picked up from a proxy's corpse, it is noted as a session item, in a
persistent list of the story system, unless it is a second copy that
co-op takes back out at once. Nothing is noted for a host, a player
alone, or a guest apart (its own gig's props are its own, and are not sent
to the host or anyone), but what co-op gives a guest apart is noted all
the same (until 2026-12-26 it was not: a guest elsewhere in the city as the
host took a quest item kept it at home). Leaving the
session (by choice, or because the host vanished: both run
`GuestLeave`) takes every noted item back out, first thing in the leave
step and so before saving unlocks (`tools/game.sh cmd story items` says
how many are held). **A crash** leaves
nothing to do: no save was made in the session, so the last save has
neither the items nor the list. Should a save ever hold them (a session
that did not end cleanly and saved anyway), the list is in that save too
and the items are removed when it is next loaded, once its world plays
(2 s after the load). The same check, outside a session, catches a leave
that found no V to take them from. An item already gone (used, sold) is
not looked for again.
Iconics and every other reward stay. A host keeps its quest items: they
are its story's. Not yet run in game.

### Tier 2: self-contained open-world content

How each type's completion is stored (`E§13.29`):

<!-- prettier-ignore -->
| Type | Stored as | Setting it from outside |
| --- | --- | --- |
| NCPD hustle | a child phase of `open_world_minor_activities`; its point-of-interest mappin's phase (`CompletedPhase`); its community and loot containers; facts | Codeware models all of it and can _reset_ one (`OpenWorldSystem`); marking one done is the same list the other way. No script API for the mappin phase (`SetPoiMappinPhase` is native) |
| gig, cyberpsycho, courier | a quest: its phase graph's position, journal entries (quest, objectives), its `*_done` facts, fixer counters (facts the fixer's phase counts), the district bar (`GetMetaQuestData`) | journal and facts have script setters; **the phase graph does not**: a gig marked done in the journal still sits at its start node and starts when the guest walks in |
| fixer reputation, calls, reward car | driven by the fixer's own phase from the counters above | follows if the counters are right; a wrong counter gives the fixer's reward twice or never |

So tier 2 completion by writing state is **not safe today**. The journal
and the facts alone leave the quest graph where it was, and a quest graph
that disagrees with its journal is exactly how saves break. Two ways
forward, to try in this order:

1. **Hustles first (spike C1a).** They are the smallest and Codeware
   already lists every piece of state. On a solo game: mark one hustle
   done from outside (mappin phase, community off, the facts its phase
   waits on), save, load, walk there. Done when: it stays done, no
   enemies, the district bar counts it.
2. **Gigs by their own facts (spike C1b).** A gig's phase waits on
   conditions; if its end conditions are facts we can set (the target
   dead, the item delivered), setting them lets the guest's own graph
   finish the gig itself, with its own fixer call, and the ledger stops it
   paying twice. Done when: three gigs of different shapes (kill, steal,
   rescue) finish cleanly this way, or it is shown they cannot.

Until a type passes its spike it is **credited only**: the ledger says the
guest did it with NAME, rewards are not paid again, and the gig stays
playable in its own world. That is honest and cannot break a save.
`Ledger::Pending()` is the list stage B will apply.

"Available in the guest's world" means: its own journal has the quest not
started or active when the guest first takes part (`OwnState`, recorded
then). Content the guest's world has not unlocked (a district, Phantom
Liberty) is credited but never applied.

### Tier 3: story quests

- **Recorded**, per quest: the host's name, completed or not, rewards paid.
  Shown in the pause menu's Co-op page as "Done in co-op" (`DoneCoop`, in a
  game whose ledger has a story quest: `carry::DoneInCoop`, those seen to
  their end first; each line the quest's title from the guest's own
  journal and its host's name, which the ledger keeps by `HostHash`,
  `Ledger::NoteHostName`: 32 names of 64 bytes at most; `JoinNotes.reds`
  `TandemDoneCoop`; built 2026-12-19, not run). The journal itself is the
  guest's own again.
- **Nothing is applied**: choices, scenes, romance and prerequisites
  differ, and the guest's V was not the V in those scenes.
- **Not paid twice.** When the guest's own story reaches the quest, the
  reward records co-op already paid are skipped (`PayInOwnStory`; built in
  `Story.reds` today as a per-reward list, to be replaced by the ledger).
- **A skip offer** ("already done with NAME, skip?") only where a quest is
  provably self-contained: a later stage, behind its own spike, and never
  for main quests or anything with a choice.

## Whose gig is it

**Decided by the user 2026-11-19: rule (a), and the helper's copy stays
playable at home**; again 2026-12-06: a guest may do gigs on its own,
apart from the host. Built: the freeze by ownership, the journal and
phone rules below, and the spike's tooling. The one switch is
`TandemStorySystem.SetApart(apart)` (script, guest only; leaving sets it
back): `TandemStory.Grouped(!apart)` for the freeze, and the gig journal
entries change hands. `OpenWorld.reds` calls it every 3 s
(`TandemStorySystem.FollowLead`) with the regions' leader alone
(`openworld::LeadOf` as if grouped: apart when our world leads where we
stand; not with `Grouped()`, the state it sets); the test commands
`quest apart` and `quest grouped` set it by hand, which wins for the
rest of the session. Not yet run in game.

**Interface for `regions`** (that branch's `regions.md`, "Gigs: grouped
or apart, and holding a region", read on 2026-11-19): it gives
`TandemRegions.IsApart()`, `TandemRegions.Leader()` and a
`RegionsChanged` event, and states that a guest's gig phases wait exactly
when `Leader() != you`. When it merges, the story system calls
`SetApart(TandemRegions.Leader() == You())` at each change of links or
leader, so "apart" here means "our world's gigs are the ones played where
we stand": alone, or leading the group by a hold. The hold
(`TandemRegions.Hold(true)` when a gig phase of our own world starts where
our V stands, `false` when it ends) needs a gig phase to be recognised at
its start: spike C2 first.

The user's follow-up (2026-11-19): _a gig done by a guest is a gig less
for the host: its reward and its story are gone for the host, who neither
saw nor chose it._ The players may split up and do gigs apart (decided
earlier), so the question is which world a gig done apart belongs to.

<!-- prettier-ignore -->
| Rule | For the host | For the guest | Verdict |
| --- | --- | --- | --- |
| (a) a gig belongs to the world of the player who starts it | its own gig untouched, still there to play | done in its own save natively: no carry-over | **decided** (2026-11-19) |
| (b) a guest can never start a host's gig alone (needs the host near) | nothing lost | cannot play gigs apart: contradicts "gigs apart" | the fallback until (a) is built: it is what the freeze does today |
| (c) it completes in the host's world; the host is paid too | paid for content it never saw; the gig is gone from its map | needs the outcome merged into the host's quest graph | rejected: the user's complaint exactly, and the riskiest engineering (`coop-quests-design.md` §5.2) |

### Rule (a), worked out

**Ownership.** One world owns each run of a gig: the world of the game
that runs its quest phase.

- **Apart** (each game owns the region around its V, the `regions`
  branch's design): a gig is started by the game whose V walks into it or
  takes its fixer's call. A guest alone starts **its own world's** gig; a
  host alone starts its own, as today. Symmetric.
- **Together at the start**: the game that owns the region owns the gig:
  the host's when the players are grouped (one owner per region, the core
  authority rule). The other player is a helper from the first second. No
  prompt: a prompt at every gig door would not feel like the game. A guest
  who wants the gig to be _theirs_ walks in first, alone, or the players
  swap who hosts.
- **A partner arriving later** joins the owner's run. It becomes a helper
  when it enters the owner's region: it sees the owner's gig NPCs (the
  owner's game shares them, as the host shares its NPCs today), its own
  copy of that gig is held (below), and it is paid once by the existing
  rule (`QuestReward`, "took part", the ledger).
- **The helper's own copy** stays as it was in its own world: tier 2
  credit in its ledger ("done with NAME"), playable at home, not paid
  twice. For the host helping a guest this is the answer to the user's
  worry: the host's gig is still there.

**What each sees.**

<!-- prettier-ignore -->
| Thing | Owner | Helper |
| --- | --- | --- |
| fixer's call, texts | its own phone, its own fixer phase | hears nothing of it apart; near the owner, the owner's call is shared like the host's calls today (`Phone.reds`) |
| journal and tracker | its own entries | the owner's entries for that gig while helping, then back |
| map | its own gig pin, gone when done | its own world's pin for that gig stays (its copy is not done) |
| gig NPCs, doors, loot | its own game's, shared to the helper | proxies of the owner's; loot its first taker's; quest props as session items |
| reward | the game's own | the same record through its own game, once |
| district and fixer progress | counts in its world | unchanged in its world |

**Does this make tier 2 carry-over unnecessary?** For a gig the guest
owns: yes. It ran in the guest's own quest graph and lands in the guest's
save like any solo gig, with no state written from outside. Tier 2 credit
remains only for the helper's copy, and stage B (applying completion
elsewhere) becomes optional comfort rather than a need. That is the main
reason to prefer (a): it replaces the riskiest stage with the game's own
code.

### Feasibility

How gigs start (`E§13.29`, and the freeze's first run in game): a gig is
a quest phase that waits on a trigger area around its place or on a
fixer's call; the fixer's calls and counters come from
`open_world_fixers`, which already keeps running on a frozen guest. In
that first run the frozen phases had **no resource of their own**
(`resource 0x0`, depth 9 to 11): they are embedded in a parent's file, so
a gig cannot be recognised by its resource path alone.

What must change:

1. **The freeze, from "story phases" to "phases this game does not
   own".** Today everything but the open-world list waits. A guest's own
   gigs must run while it is apart, and be held while it is helping.
   - _Which phases are gigs._ Proposed: by the journal. A gig's phase
     graph holds journal nodes (`questJournalNodeDefinition`) naming its
     journal quest, and the journal gives the quest's type
     (`StreetStory`, `Contract`, `CyberPsycho`, courier). The freeze
     classifies a phase once, by the first journal node found in it or
     its ancestors, and caches it by node path. Fallback and override:
     a list of gig resource paths in `tandem.ini`
     (the exception file exists). Needs a spike (C2): log, for ten
     known gigs, the phase chain and its journal nodes. **Built:** the
     gig roots, `phase … gig` of `dist/exceptions.txt` (the street stories, Night
     City's and Dogtown's: every gig phase hangs under one, research
     `engine/story.md` §13.249), and the
     override, `exception = phase PATH gig` (a phase under one of these
     resources, by its own resource, an ancestor's on the phase stack or
     a known gig phase's node path, is a gig phase; the open-world list
     wins over it), and the spike's log, `tools/game.sh cmd quest trace
on`: one `quest trace: phase` line per phase met (its node path, its
     resource, the chain of resources on its stack) and one `quest trace:
... journal` line per journal node run in it (the journal path it
     names, its class). Works with the freeze off, so a solo game can
     run it.
   - _When they run._ Gig phases run when the guest is **apart** from the
     host (its own region) and wait when it is **grouped** (the owner's
     run is the one being played). The held signals are given back when
     the guest is apart again, as the freeze does on leave. Main, side
     and minor quests wait for the whole session, as now.
   - A gig the guest started and then leaves half done, to regroup with
     the host, waits and resumes: the freeze already does that.
   - **Built** (`engine/quests.cpp`, `SetQuestGrouped`): a held signal
     remembers whether its phase was a gig's; going apart gives the gig
     ones back in the order they came, the story's stay held. The log
     says `quest: freezing gig phase` or `story phase`.
2. **The journal mirror** (`Story.reds`) hides the guest's own entries
   and shows the host's. Entries of the guest's own gigs (by quest type)
   must stay visible and trackable; the host's gig entries reach a guest
   only while it helps. **Built:** a gig entry is one whose journal quest
   is a street story, contract, cyberpsycho or courier quest
   (`GetQuestType`). Apart, the mirror leaves those alone (no host change
   applied, none hidden by a snapshot). Going apart gives every gig entry
   the mirror touched back its state from before (ours come back; the
   host's go back to hidden), and they leave the list restored on leave,
   so the leave never undoes what our own gig did apart. Going grouped
   again hides our gig entries the host's journal lacks and shows the
   host's as last heard (the guest keeps the host's journal as its
   snapshot plus every change since).
3. **The phone mirror** must tell the guest's own fixer call (its own
   phase, apart) from a mirrored one: it already does by a flag while a
   mirrored call is up; the rule to add is that a mirrored call does not
   start while the guest's own is up, and the other way round. **Built,
   apart only** (grouped, the host's call is shown as before): the host's
   call waits while our own rings or talks and is shown once it ends
   (dropped if the host's ended meanwhile); our own call that starts
   while the host's is on our phone is retried every 5 s
   (`DelaySystem.DelayScriptableSystemRequest`).
4. **Rewards and the ledger**: unchanged. `OwnState::Done` already stops
   a second payment when the host later runs a gig the guest finished at
   home, and the other way round through the host's game.

What the `regions` work must provide (`../research/coop-regions.md` is
its research; [`regions.md`](regions.md), "Gigs: grouped or apart, and
holding a region", is how each point is met: `TandemRegions.IsApart()`,
`TandemRegions.Leader()`, `TandemRegions.Hold(true)` when a gig phase of
our own world starts where our V stands):

- **grouped or apart**, per player, as one fact both the freeze and the
  mirrors can read, with hysteresis (a gig must not flip owner at a
  doorway);
- the guest's game **owning the NPCs around its V while apart**: no
  hiding of its own NPCs there, so its gig's enemies exist; and sharing
  them to a partner who arrives (the host's NPC sharing, run by a guest);
- the owner of a region staying its owner while a gig phase of its world
  is active there, even if the other player arrives first at the next
  room;
- quest NPCs never handed over between games (its research says so
  already).

Risks: the classification spike may show that some gigs share phases
with side quests (then those stay held: rule (b) for them); a gig whose
area the two worlds disagree about (a door one world already opened) is
the owner's as its world has it, and the helper sees proxies.

**Until regions and the classification exist, rule (b) is what happens**:
a frozen guest starts nothing of its own, and gigs run in the host's
world with the guest as helper. Nothing in today's build takes a gig from
the host.

## The ledger

`core/include/tandem/carryover.hpp`, tested in `tests/carryover_test.cpp`.

- **Where it lives: in the guest's own save**, as one persistent field of
  a scriptable system (`persistent let m_ledger: array<Uint64>`, the
  packed words of `Ledger::Pack`). Not in the host's save, and
  deliberately **not in a side file**. A file would outlive a save: load a
  save from before the session and the file would still say "paid", with
  the items gone. In the save, the ledger and the inventory it describes
  are written by the same save and lost by the same load. That is the
  transaction the request asks for, with no code.
- **What commits when.** No save of the game is made in a session (the
  guest's save lock). Everything the session earned sits in the running
  game and in the ledger in memory. The first save after the guest's own
  world is back writes both. With the host's world on, the V's record
  carries both too (`progression.md`, "The trip home": every 5 s, and
  whole when the guest saves, its save keys saving its V alone: "A guest's
  save in a session"), given together at the next load of the join's
  save. Without it, a crash, a vanished host followed by a crash, or a load
  before that save loses both, together.
- **Idempotent.** Paying is keyed on (quest, reward): a resend, a rejoin
  or the same gig with another host pays once. Loading the words twice, or
  merging two ledgers of the same character, changes nothing.
- **Bounded.** A host's word adds at most `kMaxEntries` (4096) quests,
  `kMaxPaid` (8192) rewards and `kMaxVehicles` (1024) in all: past it a
  reward is not paid, since it could not be kept as paid. A host may name
  any number, and each stays in the guest's save.
- **Mid-quest.** A quest left before its end is in the ledger as taken
  part in, not completed: rewards already paid stay paid, nothing is
  pending for the guest's world.

### The script side (built)

Natives on `TandemStory` (`plugin/src/story_natives.cpp`, game thread), all
thin calls into one `carry::Ledger`; the script is `Story.reds` (the
persistent `m_ledger`); the session items are script state of their own
(the rows marked "script"):

<!-- prettier-ignore -->
| Native | When |
| --- | --- |
| `CarryLoad(words: array<Uint64>)` | the story system starts (a load): the save's ledger; an older save's `m_rewarded` pairs move into it once (`MigrateRewards`) |
| `CarryWords() -> array<Uint64>` | after any change: stored back into the persistent field (`Persist`) |
| `CarryQuest(questHash, kind, own, host)` | a guest takes part in a quest's step: a `QuestReward`, or a mirrored journal change of the host's quest within 150 m of the host (`NoteJournal`); `own` is the guest's journal state before the mirror touched it (`OwnStateOf`), `kind` the journal's quest type, `host` the host's name (kept as `carry::HostHash`) |
| `CarryCompleted(questHash)` | the host's quest entry itself goes Succeeded with the guest within 150 m |
| `CarryPay(questHash, reward) -> Int32` | before `GiveReward` on a guest: 0 pay, 1 already paid, 2 done alone: the helper's pay |
| `CarryOwnPays(questHash, reward) -> Bool` | the `OnRewardEvent` wrap in the guest's own story (`AlreadyRewarded`) |
| `CarryWith(questHash, host) -> Bool`, `CarryReport() -> String` | "done with NAME"; `tools/game.sh cmd story carry` |
| (script, built) `TandemStorySystem.NoteSessionItem(record, quantity)` | `Loot.reds`: a quest prop came into a guest's inventory (shared, or picked up) |
| (script, built) `RemoveSessionItems()` | the guest's leave, first thing; and a load of a save that holds the list. These two replace the first draft's natives `CarrySessionItem(record, quantity)` and `CarryTakeSessionItems() -> array<…>`: the list must be in the save, so it is script state |

Order on leave (inside `TandemStorySystem.GuestLeave`, so `LeftOver` bit 1
still covers it): close the mirrors, **give the session props back**,
release the holds, restore the journal, store the ledger's words, end the
freeze, then unlock. `Saves.reds` saves after that, by its own rules.

As proposed before it was built, the calls were `CarryQuest(quest, kind, own, host)`,
`CarryCompleted(quest)`, `CarryPay(quest, reward) -> Int32` and
`CarryOwnPays(quest, reward) -> Bool`: the parameters are named `questHash`
now (`quest` is a redscript keyword).

## A guest's own content at home

**Built 2026-12-06**. In game: an NCPD activity (`own-hustle-home`, passed
2026-12-22); of a gig, only that its phase stays refused at home
(`own-gig-home`, passed 2026-12-21). (The user's decision of 2026-12-06:
a guest may do gigs, NCPD hustles and open-world activities on its own,
apart from the host, and its save keeps what it did itself; only the
story stays the host's). With the host's world on, the trip home loads the
join's save (`progression.md`, "The trip home"): what the guest finished
itself in the session would be open again at home, and pay again. Two
steps close it. Rules: `core/include/tandem/owncontent.hpp` (`own::`),
the ledger's `Own` records (`carryover.hpp`), tested in
`tests/owncontent_test.cpp`; script `scripts/tandem/OwnContent.reds`
(`tests/scripts/OwnContent.reds`).

**1. Noted in the session, credited at home.** A guest's own completion:

- _an activity_ (the open world's pins: NCPD, Dogtown): a pin our own game
  sets `CompletedPhase` while our world leads where we stand
  (`own::Watch`, asked by `OpenWorld.reds`' 3 s check before the mirror's
  steps: seen open at the check before while ours led, done now while ours
  still lead, never a pin the mirror set; the host's world, a put-back or
  a first sight never count). Keyed by its pin's journal path hash; its
  own journal quest (some activities have one, the catalogue's) noted
  done when ours has it Succeeded;
- _a gig_ (street story, cyberpsycho, contract, courier): its journal
  quest entry Succeeded in our journal while we are apart
  (`own::GigDone`; the journal hook only queues, `OwnJournalSeen`; an
  entry the apart switch gave back as Succeeded is not one,
  `GivenBackDone`). Keyed by the quest's hash (`SetApart` follows the
  same lead as the activities, `OpenWorld.reds`).

Each is a `carry::Own` record (`NoteOwn`, tag 4 of the packed words), with
the rewards our own world paid for it: the reward hook queues every
reward of a guest's V (`OwnRewardSeen`, any thread), the host's and a
partner's race's are told apart (`OwnHostGave`, before their
`GiveReward`), and `own::Tally` gives each to the completion seen within
10 s after it (a hustle's reward runs just before its pin is seen done),
else the latest within 120 s before it (a fixer's loop pays a gig's
threshold after it). Noted as paid under the content's key
(`NoteOwnReward`). The ledger's words reach the V record every 5 s, and
home with it (`LedgerFromRecord`); the leave settles what waits
(`Leave`).

**2. Made to stand at home, the game's own way.** Out of a session, the
world playing (a load, the trip home, a restart that gives the record),
every 5 s until each noted piece stands (`Home`, `Stand`;
`own::StepAtHome`): its pin on our map is waited for 12 passes (a
minute), then it is set with or without it, once (`Own.applied`, saved):

- **its facts**, each at 1 at least (the value its own phase adds once):
  the facts its own phases set when it is done that the rest of the game
  reads. For an NCPD activity, the one the game's own bugfixing pairs with
  its pin (`open_world_bugfixing.questphase`: that fact at 0 puts the pin
  back to discovered) and its district's community phase waits on (the
  scene after the activity); for a gig, the one its fixer's loop counts
  (`street_stories_new_fixer_loop.questphase`: each gig's `*_finished`
  raises the district counter, and the fixer's tiers and reward follow,
  run by the game). Engine facts: `../research/engine/story.md` §13.248;
- **its journal quest** Succeeded (`ChangeEntryStateByHash`, no
  notification): a gig's, an activity's own when it had one done;
- **its pin** `CompletedPhase`, the engine's own setter (§13.167: the
  system's saved state, the save keeps it), read back.

Not set: the district achievement's count (its guard fact,
`*_achievement_finished`, is left for the game's own bugfixing, which
reads the journal: unverified), and **the quest graph's position** (no
script call moves a phase: E§13.29). So an activity's graph still waits
where the join's save left it. A piece is made to
stand in our own world only (`TandemStorySystem.Solo`: never between a
session's end and the load of our own save, the host's world still in memory),
and counted in the ledger only once its pin, facts and journal quest read as
done there (no pin on our map after a minute: the other two alone); one a save counts while its pin is open is put right. At a load
with no session a tick of its own does it (`BeginOwnAtHome`), at rest again
within a minute. Until 2026-12-27 the pass could run in that gap: counted in
the host's world, the activity stayed open at home, its people gone
(`own-hustle-saved`). **Its people are sent away** (2026-12-27; `own-hustle-gone`
and two soaks of 48 switches passed in game): its phase activates its communities and spawners as it starts,
long before a V comes by, and deactivates them at its end, so the join's save
has them out and the fight stood there again under a done pin. The pass sends
away each of them its phase switches both ways (`own::PeopleOf`,
`core/src/own_people.inc`: 416 of 154 of the 160 NCPD activities with a phase
of their own, by the same tool), at every load until each is off, asked the
way the game's own quest node asks (`People.reds`,
`plugin/src/engine/communities.cpp`: queued for the community system's own
pass; Codeware's call runs that pass beside it, and crashed the game with
people out). Never before our V's eyes (`own::PeopleGo`): none of them stands
as a body, or none within 40 m nor in its picture. The engine's active ids
say nothing of it: they stay with our V 1.7 km off and every body gone. That
every reference is a node of the world: `owncontent.py --offline
--check-people`; how they are now: `cmd story own people`; why they wait: a
debug line at each look (`own: people not sent away yet`; `own-hustle-home`,
2026-12-27: home near one, nothing sent in 80 s while the ids were asked). Its loot stays; taking it runs the graph's end, which pays
nothing and tidies up. A completed activity's phase refused as a gig's is
would leave its people out for good: not done. **Dogtown's airdrops** have no
such state: they come again by design, in solo as at home. A gig's own quest phase is
refused at home instead (`progression.md`, "The graph position"): its
scene is not set again. **It pays nothing
again**: a reward the session's own world paid for a piece is held back
at home (`AlreadyRewarded`, `Holds`; `own::HomeHolds`) within 120 s of the
piece being made to stand (the game's loops answering its facts: a
fixer's threshold) and whenever our V is within 150 m of its pin (its
scene played again). A gig's rewards are its quest's paid rewards too
(`PayInOwnStory`, when its journal moves). A piece not in the catalogue,
or whose pin will not take done, is the fallback `own content partly done`
(`degradations.md`).

**The catalogue** (`core/src/own_catalog.inc`, from the 2.50 game data by
`tools/archive/owncontent.py`, run on a machine that reads the game:
`python3 -I tools/archive/owncontent.py`): 241 pieces (77 gigs) by their
pin's journal id (`JournalEntry.GetId`), each with its pin's and journal
quest's paths and its facts; 48 have no fact of their own (their pin is
their state). The 87 pin-fact pairs of the game's own bugfixing agree with
it (checked when it was generated).

Only the guest's own content, done apart: what the host's world finished
with the guest is credited as before (`NoteActivity`) and never applied.
With `host_world = off` the guest's own world was its save's all along:
the pass finds each piece done there and only marks it.

## Edge cases, ruled

<!-- prettier-ignore -->
| Case | Rule | Why |
| --- | --- | --- |
| host further ahead | the guest is told once at its join ("NAME is further in the story: spoilers") when the host has 3 or more main quests more (`carry::NoteFor`); it may join | spoilers are the player's call; nothing of the host's story is applied to the guest anyway |
| items and vehicles from quests the guest has not reached | reward items (iconics) are kept: tier 1. Quest props are removed on leave. Apartments are the host's only. A vehicle the host's garage gets while the guest takes part is **credited** in the ledger, and unlocked in the guest's garage only with `vehicle_rewards = keep` (`garage.md`) | a vehicle unlock is world state of a tier 3 quest (`questEnablePlayerVehicle` from a quest node, not a reward record), and quests test the garage (`questVehicleAvailable_ConditionType`) |
| the host is past the point of no return | told once at its join ("NAME is playing the ending"); it may join and watch; tier 1 only; the ending's reward screen is the host's | the ending is one save's (`inkSaveType.PointOfNoReturn`); a guest's V returns to its own world as it was |
| Phantom Liberty | **required for every player** (decided by the user 2026-11-19): a game without it cannot join, checked at join by a flag in `Hello` (protocol 7, the release work). Both own it but only the host's story has begun it: a spoiler like any other, warned (`carry::NoteFor`), allowed; Dogtown rewards are tier 1, its gigs tier 2 credit, applied only once the guest's own story has opened Dogtown | no mixed ownership to handle (`IsEP1`, `IsEp1Entry` answer the same everywhere): journal hashes, reward and item records are the same in every game |
| host behind: the guest already did the quest | its helper's pay (the user, 2026-12-26; until then nothing): the reward's XP and eddies by its own rules, never its items or recipes, once per (quest, reward) whoever hosts and however often the host plays its end (`Pay::Helper`, the ledger's tag 6). `HelperPay.reds` gives the game's own record when it holds no item, which is nearly always: 3 of 2.51's 1208 reward records do (`q001_reward`, a street cred reward with a recipe, `ProgramParts`), quests hand their items over by other nodes (read from the game's TweakDB, 2026-12-26). For one that does, a copy without them (TweakXL, made once a game run), checked empty before it is given; no copy, no pay: `helper pay`. A reward worth no XP and no eddies (175 of them, `q001_reward` too) is given without a word. Every other pair stays "never paid twice"; a street race done alone still pays nothing (`activities.md`). In game 2026-12-26 the scenario gave `q001_reward` alone, worth 0, and proved nothing; `helper-pay` now decides by a reward of a known worth, not run since | helping a friend through a quest is worth an evening; items twice are not |
| divergent choices, romance, lifepath | never carried: tier 3. A choice made in the host's world is the host's | `story.md`, private scenes |
| a quest failed or missed in the guest's world | credited, never applied (`OwnState::Failed` is not "available") | reviving a failed quest is writing quest state |
| the same gig with two hosts | paid once (the ledger outlives the host); the first host's name stays | keyed on the quest, not the session |
| unique rewards later given again by the guest's own story | reward records: skipped, they were paid. Items a quest hands over without a reward record: a second copy arrives; proposed: accept it for now, detect and drop iconic duplicates in stage B | duplicates are harmless to quests; dropping needs the list of which quests give items by node |
| leaving mid-quest, the host vanishes | what was paid is kept; the quest is "taken part in"; session items removed; the save follows the leave flow | the ledger's commit is the save |
| a crash | the session's gains and its ledger entries are lost together (the last save is from before) | accepted in `story.md`; a periodic safe checkpoint is the later fix, and it would write both |
| farming by rejoining | nothing to farm: (quest, reward) pays once per character, ever; repeatable content pays as the game repeats it | the ledger is in the save, so deleting a file does not reset it |
| three or more players | each guest has its own ledger and its own "took part"; nothing is shared between guests | no cross-guest state |

## Differences from the starting proposal, and from other branches

- **The ledger is in the save, not a file** (see above). The proposal's
  "applied at leave or at the next solo load" needs no apply step for
  tier 1: the game already holds it.
- **Tier 2 is credit first, completion after a spike.** The proposal's
  "completion carries" is right as a goal; the evidence says journal and
  facts are not the whole state of a gig.
- **Quest props are removed on leave.** This narrows `loot.md`'s "quest and
  important items are every player's" to the length of the session for
  items tagged `Quest` and keycards. Iconics stay. Decided by the user
  2026-11-19.
- **`progression` branch** (merged with this on 2026-11-19): it owns
  _when_ the guest saves (`Saves.reds`, `core/include/tandem/progress.hpp`); this owns
  _what must be true before_ (session items out, ledger words stored).
  `TandemStorySystem.LeftOver` bit 1 counts `this.SessionItemsLeft() > 0`, so no
  save is made while the removal has not run (no V at that moment); the
  story's `Tick` retries it outside a session. Its `Begin` loads the ledger
  (`CarryLoad`, the garage) beside the session items' note; the
  `carryover_test.cpp` checks of `Ep1Missing` are gone (Phantom Liberty is
  required).
- **`Story.reds`'s `m_rewarded` / `m_rewardedQuests`**: replaced by the
  ledger (same rule, plus the host-behind case); an older save's pairs move
  into it once (`MigrateRewards`).

## Stages

<!-- prettier-ignore -->
| Stage | What | Needs |
| --- | --- | --- |
| A0 | the ledger and its rules (`core/include/tandem/carryover.hpp`) with tests | done |
| A1 | natives and script: the ledger in the save, pay rules through it (`Story.reds`, the natives above); session items removed on leave (script, persistent list) | **built** (in game: scenarios `story-session-items`, `garage-guest`); the "Done in co-op" list built 2026-12-19, not run |
| A2 | join notes: the host's story mark in a story message, the spoiler and ending notices (Phantom Liberty itself is required at join: the release work, protocol 7) | **built 2026-12-19, not run**: `proto::StoryProgress` (protocol 55: main quests succeeded, Phantom Liberty begun, past the point of no return), said by the host every 10 s when it changed and kept for joiners; the guest reads its own mark from its journal at its welcome, before the host's replaces it; `carry::NoteFor` picks the note, told once (`JoinNotes.reds`, `TandemStory.JoinNote`); scenario `story-join-notes` (mock) |
| C2 | spike on a solo game: gig phases by their journal nodes. Tooling done: `tools/game.sh cmd quest trace on` logs each phase's chain and journal nodes. The freeze by ownership (gig phases run apart, wait grouped), the journal and phone rules for owned gigs: built behind "always grouped", so nothing changes until `regions` calls `TandemStorySystem.SetApart`; scenarios `quest-trace` (the spike's log), `story-gigs-apart` (the switch by hand) | the game machine for the spike; `regions` for grouped or apart |
| C1 | dropped (tier 1 only, 2026-11-21) for the host's content; for the guest's own (2026-12-06): built by the game data instead of a spike ("A guest's own content at home"), not run in game; scenario `own-hustle-home` | the game machine |
| B | dropped (tier 1 only, 2026-11-21): applying `Pending()` in the guest's world | — |
| C | dropped (tier 1 only, 2026-11-21): skip offers | — |

## Decisions

Decided by the user:

- **2. Quest props leave the guest's inventory when it leaves the
  session** (2026-11-19): items tagged `Quest` and keycards got from the
  host's quests; iconics and every other reward stay. This narrows "quest
  and important items are every player's" (2026-11-18) to the length of
  the session for those items.
- **6. A gig belongs to the world of the player who starts it**
  (2026-11-19). Grouped at the start, it is the host's, with no prompt.
- **7. A helper's own copy of a gig stays playable at home, paying nothing
  again** (2026-11-19).
- **Phantom Liberty is required for every player** (2026-11-19), enforced
  at join.

Decided by the user 2026-11-19, the recommendations accepted:

- **1. Tier 2: credit only now, completion after the spikes.** The
  alternative (write journal and facts now) risks the guest's save for a
  convenience.
- **3. A host behind: no quest reward for a quest the guest already
  finished alone**; loot and kill XP remain. (Rejected: a reduced reward,
  money and XP only.)
- **4. A host ahead: warn and let the guest join, never refuse.** This
  includes a host whose story is in Phantom Liberty when the guest's is
  not yet.
- **5. Duplicate unique items from the guest's own story later: accept a
  second copy for now**; revisit in stage B.
- **8. Skip offers (stage C): not for main quests**; the rest is decided
  after stage B.
