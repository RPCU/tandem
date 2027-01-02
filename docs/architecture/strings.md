# Player-facing text

Every word tandem shows the player comes from one keyed table,
`scripts/tandem/Text.reds`, in English and French. Names (players, NPCs,
places) and what comes from another game are data, not text.

## Inside the plugin

- **The table** (`Text.reds`): one package per language, a
  `ModLocalizationPackage` of Codeware's (`Codeware.Localization`, 1.21.4 on
  the game machine). Keys are `Tandem-Area-Name`; the scripts name them
  without the prefix (`"Revive-Down"`). `TandemTextProvider` gives the
  package of the game's on-screen language (`/language OnScreen`: `en-us`,
  `fr-fr`), English for any other. Codeware merges the packages into the
  game's own on-screen texts as a language loads (its native side calls
  `ModLocalizationProvider.GetOnScreenEntries`), so a key also works where
  the game takes one (`GetLocalizedTextByKey`, `LocKey#` fields).
- **Reading a text**: `TandemText.Get(key)`, `F(key, a, b)` with `{1}` and
  `{2}` filled (names, addresses, numbers), `AnyOf(names)` for "A, B or
  C". A key the merged texts do not know (texts loaded before Codeware saw
  us) falls back to the English package, so a text is never empty.
- **Notices** (`TandemText.Notice`, `NoticeAs` with a type and a duration,
  `NoticeReason`), by kind (2026-11-27, not yet run in game): news (a
  neutral notice of `Importance` under 2, not a `Revive-` one, 5 s or
  less: a join, a leave, a regroup's word, a loot) is the game's own side
  notification (`UIInGameNotificationEvent`, `GenericNotification`, its
  title our text: the toast of its "can't save now"); a question,
  something gone wrong, a life or a text to read longer (the join code) is
  the HUD's warning line, the game's own short message
  (`UI_Notifications.WarningMessage`). Every notice is logged in English
  with its key, `coop notice: NAME joined the session
[Session-PlayerJoined]`: scenarios read the log whatever the game's
  language. The other logs stay English too.
- **The warning line** (2026-12-13, not yet run in game; scenario
  `notices-line`, `tools/game.sh cmd notices line`): the game shows one
  message there, and one written while another is up takes its place
  unread. `TandemText.Say` asks `TandemNoticeLine` (core
  `tandem/notices.hpp`, doctests `tests/notices_test.cpp`; the plugin
  keeps the line, `degraded_natives.cpp`) before it writes: a free line
  shows at once; a notice on the line keeps it for its reading time (2.5 s
  at least, 1 s and 50 ms a byte, never past its own duration), and what is
  said meanwhile waits, the most important first (`Importance`), each in
  the order it came, written by `TandemText.Tick` (every tick, session or
  not). The same words again are dropped, the same key with other words
  takes its place; a more important notice takes the line at once, and one
  it cut short within its first second is shown again after it. Six wait
  at most (the oldest of the least important makes room, `notices: [KEY]
never shown` in the log). With no tick for 1 s (a menu, a loading screen)
  nothing waits: a notice is written at once, as before. A notice that
  waited more than 20 s (`kWaitUs`: a long menu held the line), or was
  said in another session than the one we are in when its turn comes
  (stamped with our player id; one said out of a session keeps its turn),
  is dropped, counted in the log (`notices: N waiting notice(s) dropped as
past`). The side notification has the game's own queue.
- **A guest's notes** (`GuestNotes.reds`, `tests/scripts/GuestNotes.reds`;
  not run in game): how the host's world works, on the warning line for 8 s,
  each once a session, at the moment it is true. `HostWorld-In` (or
  `-Carried`) 1 s after the arrival beside the host is over; `Story-OnYourOwn`
  after 20 s in a row apart; `Dialogue-HostPicks` at the host's
  first choice on our screen.
- **Input hints** (`TandemText.Hint`): the game's hint bar
  (`UpdateInputHintEvent` to `GameplayInputHelper`) with an input action;
  the game draws the key or button the player bound to it, for the device
  in their hands. Never a key name in a text. In use: a ride's question
  (`PhoneInteract` press: ride along, `PhoneReject` hold: follow), a regroup
  offer (`PhoneInteract`), a link request (`PhoneInteract` press: link,
  `PhoneReject` hold: decline), the world map's Join (`world_map_menu_fast_travel`
  hold, `WorldMapInputHints`), the host's scene offer and the scene replay's
  watch offer (`Choice1`, which also takes them). The revive prompt is the game's interaction hub
  (`InteractionChoiceHub`, `Choice1` held), which draws its own binding.
- **The plugin's words** (`core/src/endpoint.cpp`, `relay.cpp`,
  `plugin/src/net_thread.cpp`): a session's end, a refusal, a relay
  problem and the resync notice arrive in English. `TandemText.Reason`
  maps each one it knows to a key (`Reason-*`, `refused: …`, `protocol
version …`); an unknown one is shown as it came.
- **Over the wire**: a regroup offer's label is a key of ours when it is
  one (`Transit-RideOver`), shown by each game in its own language
  (`TandemText.OfWire`); a quest title from the host is shown as it came.
- **Vanilla texts reused** (`TandemText.Vanilla`, the game's keys):
  `UI-ScriptExports-Continue0`, `UI-ScriptExports-LoadGame0` (the co-op
  menu's save pages), `UI-UserActions-Yes`, `UI-UserActions-No` (the test
  choice hub), the NCART stations (`LocKey#95259`…`#95277`,
  `TandemTransit.StationName`), a fast travel point's `DisplayName`.
- **The lint** (`tools/check-strings.py`, `task strings:check`, run by
  `task scripts:check`, so by every deploy, and by `task check`): a literal
  with words in a player-facing place is refused (a notice, a widget's
  `SetText`, a popup, a hint, a button hint, a choice, the progress bar, a
  regroup label, the status panel's `ArrayPush(lines, …)`, a variable
  named `text`, `label`, `header`, `bottom` or `title`, and a literal
  returned as is by a function named `…Text`, `…Label`, `…Title` or
  `…Line(s)` that such a line calls, as `TandemCoop.ReportText`); every
  key the scripts name exists; every English key has a French one with the
  same placeholders, and back. A line only for tests says
  `// text: test only` (the `story hub` and `story line` commands). It
  reads lines, not data flow: a text built in a variable with another
  name escapes it, so build texts with `TandemText.F`.

### ArchiveXL or a redscript table

Weighed 2026-11-19 (the user asked for a recommendation):

- **ArchiveXL**: an `.xl` file naming one JSON resource per language
  (`localization: onscreens: en-us: …`), packed into an `.archive` with
  WolvenKit (a Windows tool; no Linux build step we have), installed under
  `archive/pc/mod`. Its texts are native everywhere, TweakDB fields
  included, and translators get plain JSON.
- **Codeware's redscript table** (chosen): plain `.reds`, compiled and
  checked with the rest of the scripts (`task scripts:check`, the lint),
  no archive and no tool. Codeware is already required; it merges the
  texts into the native on-screen texts too, and offers gendered
  variants. What it lacks today: texts for TweakDB records (ours have
  none: a puppet's name fields are empty on purpose).

Decided (the recommendation, accepted 2026-11-19): the redscript table. Revisit if a TweakDB record needs a
text, or if translators want files: the table can be written out as
ArchiveXL's JSON by a script.

**Texts from the host's game** (subtitles, dialogue choices, quest titles,
a station or a shop's name a guest gets as text) come in the host's
language: decided by the user 2026-11-19 (no per-message keys). Showing
them in a guest's own would need their keys on the wire instead (a line's
or a choice's `LocKey`), message by message.

## Open problems

- **French for a player**: worded so that nothing agrees with them ("{1} est
  de nouveau debout", "{1} a quitté le NCART"), never "(e)": a V's body is
  known (`Body`), the person playing it is not.
- **The game's own French for its own things** (2.51's localisation, base
  and Phantom Liberty, read 2026-12-24): cyberware "matériel
  cybernétique", its capacity "cyber-capacité", perks "avantages", the
  Relic "la Relic", quickhack "piratage rapide", health bar "jauge de
  santé", weak spot "point faible", street cred "réputation", ripperdoc
  "charcudoc", braindance "danse sensorielle", gig "contrat"; optics
  "optiques", eddies, netrunner and scanner as in English. "Revive" is
  "Ranimer" once in the game: ours says "réanimer" everywhere. Our own
  word "coop" is feminine: "la coop est désactivée".
- More languages: one package each, the lint keeps them complete.
- Not yet checked in game: that Codeware's merge reaches the main menu
  (else the English fallback shows there in every language), and the French
  texts' lengths in the menu and the hint bar.

## Inventory

Every text, with what shows it (`Text.reds` alone: built at run time
there, as the plugin's reasons). `{1}`, `{2}`: names, places, numbers.

### The co-op menu

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Menu-Coop` | Co-op | Coop | Coop.reds |
| `Menu-RecentReachable` | {1} (online) | {1} (en ligne) | Coop.reds |
| `Session-NoGameHasCode` | No game has the code {1}. Ask your friend for their current one, then pause menu, Co-op, to try again | Aucune partie n'a le code {1}. Demandez à votre ami son code actuel, puis menu pause, Coop, pour réessayer | System.reds |
| `Session-CodeCopied` | Co-op join code: {1}, copied: paste it to your friends | Code d'invitation coop : {1}, copié : collez-le à vos amis | System.reds |
| `Menu-Host` | Host a game | Héberger une partie | Coop.reds |
| `Status-HostingOpen` | Your game is open to friends | Votre partie est ouverte à vos amis | Coop.reds |
| `Status-CodeUse` | Friends type it in Co-op, Join a game | Vos amis le saisissent dans Coop, Rejoindre une partie | Coop.reds |
| `Status-CodeUseKept` | Friends type it in Co-op, Join a game: the same every time | Vos amis le saisissent dans Coop, Rejoindre une partie : le même à chaque fois | Coop.reds |
| `Status-CodeSeen` | Seen by others? More options, New join code changes it | Vu par d'autres ? Autres options, Nouveau code d'invitation le change | Coop.reds |
| `Menu-Join` | Join a game | Rejoindre une partie | Coop.reds |
| `Menu-Solo` | Play solo | Jouer en solo | Coop.reds |
| `Menu-HostNow` | Host this game | Héberger cette partie | Coop.reds |
| `Menu-Invite` | Invite | Inviter | Coop.reds |
| `Menu-Leave` | Leave session | Quitter la session | Coop.reds |
| `Menu-EnterCode` | Enter a code or an address | Saisir un code ou une adresse | Coop.reds |
| `Menu-JoinAddress` | Join by address | Rejoindre par adresse | Coop.reds |
| `Menu-Back` | Back | Retour | Coop.reds |
| `Menu-Report` | Write a bug report | Écrire un rapport de bug | Coop.reds |
| `Popup-CoopOff` | Co-op is off | Coop désactivée | Coop.reds |
| `Popup-Report` | Bug report | Rapport de bug | Coop.reds |
| `Report-Failed` | The report could not be written. tandem's log in red4ext/logs says why. | Le rapport n'a pas pu être écrit. Le journal de tandem dans red4ext/logs dit pourquoi. | Coop.reds |
| `Report-Written` | Written in the game's folder: {1} It holds tandem's logs, … Attach it to a new issue at github.com/RPCU/tandem/issues. | Écrit dans le dossier du jeu : {1} Il contient les journaux, … Joignez-le à un nouveau ticket sur github.com/RPCU/tandem/issues. | Coop.reds |
| `Menu-Settings` | Settings | Paramètres | Coop.reds |
| `Menu-Screen` | Name and screen | Nom et affichage | Coop.reds |
| `Menu-CopyCode` | Copy the join code | Copier le code d'invitation | Coop.reds |
| `Menu-JoinCopied` | Join with {1} (copied) | Rejoindre avec {1} (copié) | Coop.reds |
| `Invite-Copied` | Copied: paste it to your friends | Copié : collez-le à vos amis | Coop.reds |
| `Status-FindingGame` | Looking for the game with code {1}… | Recherche de la partie au code {1}… | Coop.reds |
| `Status-GameFound` | Found their game: pick your V to join it | Partie trouvée : choisissez votre V pour la rejoindre | Coop.reds |
| `Status-WhatYouKeep` | Your V keeps what it earns. The world and its story are the host's | Votre V garde ce qu'il gagne. Le monde et son histoire sont ceux de l'hôte | Coop.reds |
| `Reason-CodeNoSession` | no game answers this code: ask your friend for their current one | aucune partie ne répond à ce code : demandez à votre ami son code actuel | Text.reds |
| `Popup-NoGameHasCode` | No game has the code {1}. Ask your friend for their current one: | Aucune partie n'a le code {1}. Demandez à votre ami son code actuel : | Coop.reds |
| `Menu-More` | More options | Autres options | Coop.reds |

### Its status panel

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Status-HostAtLoad` | Your game opens to friends when it loads | Votre partie s'ouvre à vos amis dès son chargement | Coop.reds |
| `Status-HostFailed` | Could not host: {1} | Hébergement impossible : {1} | Coop.reds |
| `Status-Hosting` | Hosting on port {1} | Hébergement sur le port {1} | Coop.reds |
| `Status-Code` | Join code: {1} | Code d'invitation : {1} | Coop.reds |
| `Status-Relay` | Relay: {1} | Relais : {1} | Coop.reds |
| `Status-JoinAtLoad` | You join {1} when your game loads | Vous rejoignez {1} dès le chargement de votre partie | Coop.reds |
| `Status-InSessionOf` | In {1}'s session | Dans la session de {1} | Coop.reds |
| `Status-InSessionAt` | In the session at {1} | Dans la session {1} | Coop.reds |
| `Status-HostRules` | Host's rules: {1} | Règles de l'hôte : {1} | Settings.reds |
| `Rule-FriendlyFire` | friendly fire {1} | tirs alliés : {1} | Settings.reds |
| `Rule-EnemyHealth` | enemy health {1} | santé ennemie {1} | Settings.reds |
| `Rule-EnemyDamage` | enemy damage {1} | dégâts ennemis {1} | Settings.reds |
| `Rule-Detection` | detection {1} | détection {1} | Settings.reds |
| `Rule-LevelGap` | level gap {1} | écart de niveau {1} | Settings.reds |
| `Status-Retrying` | {1} does not answer yet: {2}. Trying again… | {1} ne répond pas encore : {2}. Nouvel essai… | Coop.reds |
| `Status-Connecting` | Joining {1}… | Vous rejoignez {1}… | Coop.reds |
| `Status-JoinFailed` | Could not join {1} | Impossible de rejoindre {1} | Coop.reds |
| `Party-Metres` | {1} m | {1} m | PartyHud.reds |
| `Party-Kilometres` | {1} km | {1} km | PartyHud.reds |
| `Session-NeedsExpansion` | Co-op is off: tandem needs Phantom Liberty on every player's game | Coop désactivée : tandem demande Phantom Liberty dans le jeu de chaque joueur | System.reds |
| `Status-None` | Not in a session: host one for your friends, or join theirs with the code they send you | Aucune session : hébergez-en une pour vos amis, ou rejoignez la leur avec le code qu'ils vous envoient | Coop.reds |
| `Status-CompatOff` | Co-op is off: a startup check failed | Coop désactivée : une vérification au démarrage a échoué | Coop.reds |
| `Status-Host` | {1} (host) | {1} (hôte) | Coop.reds |
| `Status-You` | {1} (you) | {1} (vous) | Coop.reds |
| `Status-Ping` | {1} - {2} ms | {1} - {2} ms | Coop.reds |
| `Status-Recorder` | Recorder: {1} | Enregistreur : {1} | Coop.reds |
| `Status-CodeTarget` | code {1} | code {1} | Coop.reds |
| `Status-ChooseHostSave` | Which game do you open to your friends? | Quelle partie ouvrez-vous à vos amis ? | Coop.reds |
| `Status-ChooseJoinSave` | Choose the save your V comes from, to join {1} | Choisissez la sauvegarde de votre V pour rejoindre {1} | Coop.reds |
| `Status-PickHost` | Copy the code a friend sent you: it shows here | Copiez le code que votre ami vous a envoyé : il apparaît ici | Coop.reds |

### The party HUD

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Party-Down` | Down | À terre | PartyHud.reds |
| `Party-Reviving` | Reviving {1} s | Réanimation {1} s | PartyHud.reds |
| `Party-Out` | Out | Hors combat | PartyHud.reds |
| `Party-Scene` | In a scene | Dans une scène | PartyHud.reds |
| `Party-Menu` | In a menu | Dans un menu | PartyHud.reds |
| `Party-Loading` | Loading | Chargement | PartyHud.reds |
| `Party-Scanning` | Scanning | Scan en cours | PartyHud.reds |
| `Party-Combat` | In combat | En combat | PartyHud.reds |
| `Party-Noticed` | Being noticed | Attire l'attention | PartyHud.reds |
| `Party-Silent` | Waiting for signal... | En attente du signal... | PartyHud.reds |
| `Party-Cyberspace` | Cyberspace | Cyberespace | PartyHud.reds |
| `Party-Braindance` | Braindance | Danse sensorielle | PartyHud.reds |
| `Party-Johnny` | As Johnny | Dans la peau de Johnny | PartyHud.reds |
| `Party-OtherBody` | As someone else | Dans la peau d'un autre | PartyHud.reds |
| `Party-Elsewhere` | Elsewhere | Ailleurs | PartyHud.reds |

### Names

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Name-Title` | Your co-op name | Votre nom en coop | Coop.reds |
| `Name-Ask` | The name the other players see over your V and in their party list: 1 to 16 characters (cancel: V for now) | Le nom que les autres joueurs voient au-dessus de votre V et dans leur liste d'équipe : 1 à 16 caractères (annuler : V pour l'instant) | Coop.reds, Settings.reds |
| `Name-Invalid` | Not a name: {1}. 1 to 16 characters, without ; or # | Nom refusé : {1}. 1 à 16 caractères, sans ; ni # | Coop.reds, Settings.reds |
| `Session-Renamed` | {1} is taken in this session: the others see you as {2} | {1} est déjà pris dans cette session : les autres vous voient comme {2} | System.reds |

### What the game runs without

`Degraded-Id-<id>`: one per id of the catalogue (`degradations.md`), filled
into the others as `{1}` or `{2}`.

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Session-CoreOff` | Co-op did not start: this game version cannot run it without {1}. See the co-op menu | La coop n'a pas démarré : cette version du jeu ne peut pas la faire fonctionner sans {1}. Voir le menu coop | System.reds |
| `Degraded-CoreOff` | This game cannot run co-op without {1}. tandem does not match this game version ({2}): update tandem, or the game. | Ce jeu ne peut pas faire fonctionner la coop sans {1}. tandem ne correspond pas à cette version du jeu ({2}) : mettez à jour tandem, ou le jeu. | Degraded.reds |
| `Degraded-CoreEnded` | Co-op stopped: this game can no longer run it right. See the co-op menu | Coop arrêtée : ce jeu ne peut plus la faire fonctionner correctement. Voir le menu coop | System.reds |
| `Degraded-Off` | Co-op runs without: {1} | La coop fonctionne sans : {1} | Degraded.reds |
| `Degraded-Chosen` | By your settings, co-op runs without: {1} | Selon vos réglages, la coop fonctionne sans : {1} | Degraded.reds |
| `Degraded-Back` | Back to normal: {1} | De retour à la normale : {1} | Degraded.reds |
| `Degraded-Fallback` | Co-op hiccup: {1} | Petit raté de la coop : {1} | Degraded.reds |
| `Degraded-Other` | {1}'s game runs without: {2} | Le jeu de {1} fonctionne sans : {2} | Degraded.reds |
| `Degraded-OtherChosen` | {1} plays with this off, by their settings: {2} | {1} joue avec ceci désactivé, selon ses réglages : {2} | Degraded.reds |
| `Degraded-Theirs-host-world` | the host's world in place of theirs (they see their own story's areas and people) | le monde de l'hôte à la place du sien (son jeu montre les zones et les personnages de sa propre histoire) | Degraded.reds |
| `Degraded-Theirs-host-entries` | the host's story people and crowds in their world (they see their own story's) | les personnages et les foules de l'histoire de l'hôte dans son monde (son jeu montre ceux de sa propre histoire) | Degraded.reds |
| `Degraded-Theirs-own-crowd-kept` | a partner's street in place of their own passers-by and traffic (they see some twice) | la rue d'un partenaire à la place de ses propres passants et de sa circulation (son jeu en montre certains en double) | Degraded.reds |
| `Degraded-Theirs-boss-grab-handed` | a boss's grab of another player shown on their screen | la saisie d'un autre joueur par un boss, montrée sur son écran | Degraded.reds |
| `Degraded-OtherBack` | {1}'s game is back to normal: {2} | Le jeu de {1} est revenu à la normale : {2} | Degraded.reds |
| `Degraded-StatusOff` | Runs without: {1} | Fonctionne sans : {1} | Degraded.reds |
| `Degraded-StatusChosen` | Runs without (your setting): {1} | Fonctionne sans (votre réglage) : {1} | Degraded.reds |
| `Degraded-StatusFallback` | Hiccup, {2} time(s): {1} | Raté, {2} fois : {1} | Degraded.reds |
| `Degraded-Id-puppet-movement` | the movement of other players and shared NPCs | le déplacement des autres joueurs et des PNJ partagés | Degraded.reds |
| `Degraded-Id-pose-stream` | the other players' body animation | l'animation du corps des autres joueurs | Degraded.reds |
| `Degraded-Id-quest-nodes` | the reading of quests (story sync, private scenes) | la lecture des quêtes (synchro de l'histoire, scènes privées) | Degraded.reds |
| `Degraded-Id-quest-freeze` | the pause of your own story while you play the host's | la mise en pause de votre propre histoire pendant celle de l'hôte | Degraded.reds |
| `Degraded-Id-clip-lengths` | the exact pace of other players' steps | le rythme exact des pas des autres joueurs | Degraded.reds |
| `Degraded-Id-looks` | the other players' looks (stand-in bodies instead) | l'apparence des autres joueurs (corps de substitution à la place) | Degraded.reds |
| `Degraded-Id-look-keys` | your own look sent to the others | l'envoi de votre apparence aux autres | Degraded.reds |
| `Degraded-Id-third-person-mark` | third-person clothes on other players | les vêtements à la troisième personne des autres joueurs | Degraded.reds |
| `Degraded-Id-quest-prefabs` | the host's quest interiors | les intérieurs de quête de l'hôte | Degraded.reds |
| `Degraded-Id-workspots` | NPCs shown at their work spots | les PNJ affichés à leur poste d'activité | Degraded.reds |
| `Degraded-Id-physics-watch` | the watch on long physics pauses | la surveillance des longues pauses de la physique | Degraded.reds |
| `Degraded-Id-transform-guard` | the guard against an engine crash | la protection contre un plantage du moteur | Degraded.reds |
| `Degraded-Id-anim-trace` | the animation trace | la trace des animations | Degraded.reds |
| `Degraded-Id-vehicle-move` | smooth movement of other players' vehicles (they are teleported) | le déplacement fluide des véhicules des autres joueurs (ils sont téléportés) | Degraded.reds |
| `Degraded-Id-drawn-prompts` | the game's own prompts on players and vendors (tandem draws them) | les invites natives du jeu sur les joueurs et les marchands (tandem les dessine) | Degraded.reds |
| `Degraded-Id-attitude-relations` | declared faction relations (copied NPC by NPC instead) | les relations de faction déclarées (copiées PNJ par PNJ à la place) | Degraded.reds |
| `Degraded-Id-scene-privacy` | private scenes (every scene counts as important) | les scènes privées (toute scène compte comme importante) | Degraded.reds |
| `Degraded-Id-interaction-casts` | the reading of who an interaction involves | la lecture de qui participe à une interaction | Degraded.reds |
| `Degraded-Id-scene-voice` | V's own voice in replayed scenes | la voix de V dans les scènes rejouées | Degraded.reds |
| `Degraded-Id-nameplate-projection` | name plates placed by the game's engine (tandem places them itself) | les plaques de nom placées par le moteur du jeu (tandem les place lui-même) | Degraded.reds |
| `Degraded-Id-hit-shown-by-twitch` | a hit on a player shown as a plain twitch, not the game's own reaction | un coup reçu par un joueur affiché comme un simple sursaut, pas la réaction du jeu | Degraded.reds |
| `Degraded-Id-prompt-drawn` | a prompt drawn by tandem instead of the game's own | une invite dessinée par tandem au lieu de celle du jeu | Degraded.reds |
| `Degraded-Id-vehicle-teleported` | a vehicle teleported instead of moved smoothly | un véhicule téléporté au lieu d'être déplacé en douceur | Degraded.reds |
| `Degraded-Id-street-body-respawned` | a street vehicle that vanished was spawned again | un véhicule de rue disparu a été recréé | Degraded.reds |
| `Degraded-Id-proxy-respawned` | a shared NPC that vanished was spawned again | un PNJ partagé disparu a été recréé | Degraded.reds |
| `Degraded-Id-npc-state-polled` | an NPC's change of state was caught late | un changement d'état d'un PNJ a été détecté en retard | Degraded.reds |
| `Degraded-Id-loot-not-shared` | dropped items were not shared | des objets lâchés n'ont pas été partagés | Degraded.reds |
| `Degraded-Id-record-substituted` | something from another player's mods is shown otherwise here | un élément des mods d'un autre joueur est affiché autrement ici | Degraded.reds |
| `Degraded-Id-look-not-received` | a player sent no look: a stand-in body | un joueur n'a envoyé aucune apparence : corps de substitution | Degraded.reds |
| `Degraded-Id-stand-in-look` | a player's look could not be applied: a stand-in body | l'apparence d'un joueur n'a pas pu être appliquée : corps de substitution | Degraded.reds |
| `Degraded-Id-look-twice` | a partner's own look alone (parts of your V's are under it) | l'apparence d'un partenaire seule (des parties de celle de votre V sont dessous) | Degraded.reds |
| `Degraded-Id-own-look` | a partner's own look (one of your V's sex may show your V's hair and face with theirs) | l'apparence propre d'un partenaire (celle de votre V peut se mêler à la sienne s'il est du même sexe) | Degraded.reds |
| `Degraded-Id-look-variants` | the same clothes on both screens for passers-by and enemies | les mêmes vêtements sur les deux écrans pour les passants et les ennemis | Degraded.reds |
| `Degraded-Id-arm-tint` | a partner's styled arms in the partner's own colours | les bras stylés d'un partenaire dans ses propres couleurs | Degraded.reds |
| `Degraded-Id-look-shape` | the shape of your face sent to the others | l'envoi de la forme de votre visage aux autres | Degraded.reds |
| `Degraded-Id-face-shape` | a player's own face could not be shown: a default one | le visage d'un joueur n'a pas pu être montré : un visage par défaut | Degraded.reds |
| `Degraded-Id-clothes-late` | a player's clothes came late: seen without some of them for a moment | les vêtements d'un joueur ont tardé : vu un moment sans certains d'entre eux | Degraded.reds |
| `Degraded-Id-body-incomplete` | a player's body is missing a part | il manque un élément au corps d'un joueur | Degraded.reds |
| `Degraded-Id-workspot-not-entered` | an NPC could not take its work spot | un PNJ n'a pas pu prendre son poste d'activité | Degraded.reds |
| `Degraded-Id-scene-camera-missing` | a scene's camera was missing: your own view stays | la caméra d'une scène manquait : votre propre vue reste | Degraded.reds |
| `Degraded-Id-carried-by-placement` | your V is carried in a vehicle by repeated placement | votre V est transporté dans un véhicule par placements répétés | Degraded.reds |
| `Degraded-Id-revive-ended-by-hand` | a revive's death effects were ended by hand | les effets de mort d'une réanimation ont été retirés manuellement | Degraded.reds |
| `Degraded-Id-race-watched` | you could not get into the race car: you watch | impossible de monter dans la voiture de course : vous regardez | Degraded.reds |
| `Degraded-Id-v-slowed-as-entity` | your V is slowed another way than intended | votre V est ralenti autrement que prévu | Degraded.reds |
| `Degraded-Id-radio-not-matched` | a car radio did not take its driver's station | un autoradio n'a pas pris la station du conducteur | Degraded.reds |
| `Degraded-Id-device-not-matched` | a device did not take the host's state | un appareil n'a pas pris l'état de l'hôte | Degraded.reds |
| `Degraded-Id-police-not-spawned` | a police unit could not appear | une unité de police n'a pas pu apparaître | Degraded.reds |
| `Degraded-Id-quest-signals-dropped` | part of your paused story was lost: load your last save after leaving | une partie de votre histoire en pause a été perdue : chargez votre dernière sauvegarde en quittant | Degraded.reds |
| `Degraded-Id-no-room` | no room left for another body or animation | plus de place pour un autre corps ou une autre animation | Degraded.reds |
| `Degraded-Id-puppet-not-driven` | a player's body could not be moved | le corps d'un joueur n'a pas pu être déplacé | Degraded.reds |

### Shared words

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Common-On` | on | oui | Settings.reds |
| `Common-Off` | off | non | Settings.reds |

### Invites

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Invite-Code` | Join code {1}.  | Code d'invitation {1}.  | Coop.reds |
| `Invite-NoAddress` | Friends join you on port {1} (no network address found) | Vos amis vous rejoignent sur le port {1} (aucune adresse réseau trouvée) | Coop.reds |
| `Invite-Addresses` | Friends on your network join you at {1} | Vos amis sur votre réseau vous rejoignent à {1} | Coop.reds |

### Popups

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Popup-NeedsRelay` | Joining by code needs a relay: set it in tandem.ini as relay = HOST:PORT (the public one: relay = relay.rpcu.io:27460) | Rejoindre par code demande un relais : indiquez-le dans tandem.ini, relay = HÔTE:PORT (le public : relay = relay.rpcu.io:27460) | Coop.reds |
| `Popup-EnterCode` | The host's join code (K7Q-2M9) or address (192.168.1.20, or 192.168.1.20:27450), as their Co-op menu shows it | Le code d'invitation de l'hôte (K7Q-2M9) ou son adresse (192.168.1.20, ou 192.168.1.20:27450), comme l'affiche son menu Coop | Coop.reds |
| `Popup-NotATarget` | Not a join code or an address: {1} | Ni un code d'invitation ni une adresse : {1} | Coop.reds |
| `Popup-JoinAddress` | The host's address on your network or VPN (Tailscale, NetBird...): host or host:port, port {1} if none. A direct connection, without the relay: the host's port must be open to you. Over the internet, a join code is easier. | L'adresse de l'hôte sur votre réseau ou votre VPN (Tailscale, NetBird...) : hôte ou hôte:port, port {1} par défaut. Une connexion directe, sans le relais : le port de l'hôte doit vous être ouvert. Par Internet, un code d'invitation est plus simple. | Coop.reds |
| `Popup-JoinAddressLast` | Leave it empty to join {1} again. | Laissez vide pour rejoindre {1} de nouveau. | Coop.reds |
| `Address-Empty` | Type the host's address (192.168.1.20, or 192.168.1.20:27450) | Saisissez l'adresse de l'hôte (192.168.1.20, ou 192.168.1.20:27450) | Coop.reds |
| `Address-Port` | Not a port in {1}: 1 to 65535 after the colon | Port refusé dans {1} : 1 à 65535 après les deux-points | Coop.reds |
| `Address-Name` | Not a host name or an IPv4 address: {1} | Ni un nom d'hôte ni une adresse IPv4 : {1} | Coop.reds |
| `Address-Ipv6` | {1} is an IPv6 address: tandem connects over IPv4 only. Use the host's IPv4 address (Tailscale and NetBird give one, 100.x.y.z) | {1} est une adresse IPv6 : tandem se connecte en IPv4 seulement. Utilisez l'adresse IPv4 de l'hôte (Tailscale et NetBird en donnent une, 100.x.y.z) | Coop.reds |

### The session

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Session-Hosting` | Hosting co-op. {1} | Partie coop hébergée. {1} | Coop.reds |
| `Session-JoinedOf` | Joined {1}'s session | Vous avez rejoint la session de {1} | Coop.reds |
| `Session-JoinedApart` | Joined {1}'s session. To go to them: your phone, {1}, Join | Session de {1} rejointe. Pour aller à ses côtés : votre téléphone, {1}, Rejoindre | Travel.reds |
| `Session-Joined` | Joined the co-op session | Vous avez rejoint la session coop | Coop.reds |
| `Session-HomeFirst` | Your own save loads first, then the session you chose starts | Votre sauvegarde se charge d'abord, puis la session choisie commence | System.reds |
| `Session-YouLeft` | You left the co-op session | Vous avez quitté la session coop | System.reds |
| `Session-PlayerJoined` | {1} joined the session | {1} a rejoint la session | System.reds |
| `Session-PlayerLeft` | {1} left the session | {1} a quitté la session | System.reds |
| `Session-Ended` | Co-op session ended: {1} | Session coop terminée : {1} | System.reds, Text.reds |
| `Session-Waiting` | Connection to {1} lost: trying again ({2} s) | Connexion avec {1} perdue : nouvel essai ({2} s) | System.reds |
| `Session-WaitingDown` | Connection to {1} lost, and you're down: your own save loads in {2} s, with what you earned, unless they come back | Connexion avec {1} perdue, et vous êtes à terre : sans son retour, votre sauvegarde se charge dans {2} s, avec vos gains | System.reds |
| `Session-BackWith` | Back with {1} | De retour avec {1} | System.reds |
| `Session-Resync` | Resyncing with the host... | Resynchronisation avec l'hôte... | Text.reds |

### The plugin's sentences (`TandemText.Said`)

Sentences `core/` builds in English with their parts (who, a build, a
version) reach the scripts as text. `wording::Of`
(`core/include/tandem/wording.hpp`, native `TandemSessionRules.SaidKey` /
`SaidPart`) names the one a text is and the two parts its translation
shows; `TandemText.Said` (the end of `TandemText.Reason`, and the co-op
menu's problems popup) shows the key's text, or the sentence as it came
when it is none of them. `tests/wording_test.cpp` passes what the real
producers say (`compat::RefusalForHost`, `compat::Differences`,
`compat::Check`) through it. Still English: `mods::Describe` (the partner's
mods by category), a startup warning, the core feature sentences that
`TandemDegradedSay` words itself.

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Said-StrangerVersion` | A player could not join: their tandem and yours are different releases. Both players need the same one. | Un joueur n'a pas pu rejoindre : son tandem et le vôtre sont deux versions différentes. Les deux joueurs doivent installer la même. | Text.reds |
| `Said-RefusedVersion` | {1} could not join: their tandem ({2}) and yours are different releases. Both players need the same one. | {1} n'a pas pu rejoindre : son tandem ({2}) et le vôtre sont deux versions différentes. Les deux joueurs doivent installer la même. | Text.reds |
| `Said-RefusedVersionNoBuild` | {1} could not join: their tandem and yours are different releases. Both players need the same one. | {1} n'a pas pu rejoindre : son tandem et le vôtre sont deux versions différentes. Les deux joueurs doivent installer la même. | Text.reds |
| `Said-RefusedTheirExpansion` | {1} could not join: their game has no Phantom Liberty (tandem needs the expansion on every player's game) | {1} n'a pas pu rejoindre : son jeu n'a pas Phantom Liberty (tandem a besoin de l'extension sur le jeu de chaque joueur) | Text.reds |
| `Said-RefusedOurExpansion` | {1} could not join: your game has no Phantom Liberty (tandem needs the expansion on every player's game) | {1} n'a pas pu rejoindre : votre jeu n'a pas Phantom Liberty (tandem a besoin de l'extension sur le jeu de chaque joueur) | Text.reds |
| `Said-DiffersBuild` | {1} runs tandem {2}, not your release: install the same release on both games | {1} utilise tandem {2}, pas votre version : installez la même version sur les deux jeux | Text.reds |
| `Said-DiffersGame` | {1}'s game is version {2}, not yours | le jeu de {1} est en version {2}, pas le vôtre | Text.reds |
| `Said-DiffersScriptsTweaks` | {1}'s tandem scripts and tweaks differ from yours: install the whole release again on both games | les scripts et les tweaks tandem de {1} diffèrent des vôtres : réinstallez la version complète sur les deux jeux | Text.reds |
| `Said-DiffersScripts` | {1}'s tandem scripts differ from yours: install the whole release again on both games | les scripts tandem de {1} diffèrent des vôtres : réinstallez la version complète sur les deux jeux | Text.reds |
| `Said-DiffersTweaks` | {1}'s tandem tweaks differ from yours: install the whole release again on both games | les tweaks tandem de {1} diffèrent des vôtres : réinstallez la version complète sur les deux jeux | Text.reds |
| `Said-GameVersion` | This tandem is made for Cyberpunk 2077 patch {1}; your game is version {2}. Co-op is off. Update your game, or install the tandem release made for it. | Ce tandem est fait pour le patch {1} de Cyberpunk 2077 ; votre jeu est en version {2}. La coop est désactivée. Mettez votre jeu à jour, ou installez la version de tandem faite pour lui. | Text.reds |
| `Said-ModMissing` | {1} is not installed: tandem needs it, {2} or newer. Co-op is off. Close the game and extract the whole tandem zip into the game's folder again: {1} is in it. | {1} n'est pas installé : tandem en a besoin, en version {2} ou plus récente. La coop est désactivée. Fermez le jeu et extrayez de nouveau tout le zip de tandem dans le dossier du jeu : {1} est dedans. | Text.reds |
| `Said-ModOld` | {1} is too old: tandem needs {2} or newer. Co-op is off. Close the game and extract the whole tandem zip into the game's folder again: the right {1} is in it. | {1} est trop ancien : tandem a besoin de la version {2} ou plus récente. La coop est désactivée. Fermez le jeu et extrayez de nouveau tout le zip de tandem dans le dossier du jeu : le bon {1} est dedans. | Text.reds |
| `Said-ScriptsMissing` | Some of tandem's files are missing (red4ext/plugins/tandem/scripts). Co-op is off. Close the game and extract the whole tandem zip into the game's folder again. | Des fichiers de tandem sont absents (red4ext/plugins/tandem/scripts). La coop est désactivée. Fermez le jeu et extrayez de nouveau tout le zip de tandem dans le dossier du jeu. | Text.reds |
| `Said-TweaksMissing` | Some of tandem's files are missing (r6/tweaks/tandem). Co-op is off. Close the game and extract the whole tandem zip into the game's folder again. | Des fichiers de tandem sont absents (r6/tweaks/tandem). La coop est désactivée. Fermez le jeu et extrayez de nouveau tout le zip de tandem dans le dossier du jeu. | Text.reds |
| `Said-ExpansionDisabled` | Phantom Liberty is owned but not installed or not enabled in this game. tandem needs it on every player's game (the items, vehicles and Relic perks a V brings only exist with it). Install and enable it. Co-op is off. | Phantom Liberty est possédé mais pas installé ou pas activé dans ce jeu. tandem en a besoin sur le jeu de chaque joueur (les objets, véhicules et avantages de la Relic qu'un V apporte n'existent qu'avec). Installez-le et activez-le. La coop est désactivée. | Text.reds |
| `Said-ExpansionMissing` | This game does not have the Phantom Liberty expansion. tandem needs it on every player's game (the items, vehicles and Relic perks a V brings only exist with it). Co-op is off. | Ce jeu n'a pas l'extension Phantom Liberty. tandem en a besoin sur le jeu de chaque joueur (les objets, véhicules et avantages de la Relic qu'un V apporte n'existent qu'avec). La coop est désactivée. | Text.reds |
| `Reason-ListenPort` | UDP port {1} is in use: close the other program or the other game that has it, then host again | le port UDP {1} est déjà pris : fermez l'autre programme ou l'autre jeu qui l'utilise, puis hébergez de nouveau | Text.reds |
| `Reason-UnknownHost` | no computer named {1} was found: check the address | aucun ordinateur nommé {1} : vérifiez l'adresse | Text.reds |
| `Reason-UnknownRelay` | the server that finds games ({1}) was not found: check your connection | le serveur qui trouve les parties ({1}) est introuvable : vérifiez votre connexion | Text.reds |
| `Reason-Socket` | could not open a network socket | impossible d'ouvrir une connexion réseau | Text.reds |
| `Reason-NeedsRelay` | a join code needs a relay (relay = host:port in tandem.ini) | un code a besoin d'un relais (relay = hôte:port dans tandem.ini) | Text.reds |
| `Reason-RelayError` | the relay refused us (error {1}) | le relais nous a refusés (erreur {1}) | Text.reds |
| `Reason-Ended` | the session ended | la session est terminée | Text.reds |

### The plugin's reasons (shown as `Reason-Refused`, `Session-Ended`, the status panel)

`TandemText.Reason` knows a reason by its exact English sentence
(`ReasonKey`) or by its start; `tools/check-reasons.py` (run by
`task strings:check` and CI) refuses one no C++ literal says any more. Not
in either: `TandemText.Said`, above.

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Reason-Refused` | refused: {1} | refusé : {1} | Text.reds |
| `Reason-Full` | the session is full | la session est complète | Text.reds |
| `Reason-FullMax` | the session is full (4 players at most) | la session est complète (4 joueurs au plus) | Text.reds |
| `Reason-Version` | your tandem and the host's are different releases: both players need the same one | votre tandem et celui de l'hôte sont deux versions différentes : les deux joueurs doivent installer la même | Text.reds |
| `Reason-NoExpansion` | your game has no Phantom Liberty: tandem needs the expansion on every player's game | votre jeu n'a pas Phantom Liberty : tandem a besoin de l'extension sur le jeu de chaque joueur | Text.reds |
| `Reason-HostNoExpansion` | the host's game has no Phantom Liberty: tandem needs the expansion on every player's game | le jeu de l'hôte n'a pas Phantom Liberty : tandem a besoin de l'extension sur le jeu de chaque joueur | Text.reds |
| `Reason-HostGone` | the connection to the host was lost | la connexion avec l'hôte est perdue | Text.reds |
| `Reason-HostLeft` | the host left | l'hôte est parti | Text.reds |
| `Reason-HostClosed` | the host's game closed | le jeu de l'hôte s'est fermé | Text.reds |
| `Reason-Unreachable` | their game did not answer | leur jeu n'a pas répondu | Text.reds |
| `Reason-Connecting` | connecting | connexion | Text.reds |
| `Reason-RelaySilent` | no answer from the server that finds games: check your connection | le serveur qui trouve les parties ne répond pas : vérifiez votre connexion | Text.reds |
| `Reason-RelayToken` | the relay refused our host token | le relais a refusé notre jeton d'hôte | Text.reds |
| `Reason-RelayNoSession` | the host left | l'hôte est parti | Text.reds |
| `Reason-RelayBusy` | the server that finds games is full: try again in a minute | le serveur qui trouve les parties est plein : réessayez dans une minute | Text.reds |
| `Reason-RelayTaken` | another host holds this session on the relay | un autre hôte tient cette session sur le relais | Text.reds |
| `Reason-RelayNoCode` | no game has this code: ask your friend for their current one | aucune partie n'a ce code : demandez à votre ami son code actuel | Text.reds |
| `Reason-RelayThrottled` | too many join attempts: try again in a minute | trop de tentatives : réessayez dans une minute | Text.reds |
| `Reason-RelaySocket` | could not open a socket to the relay | impossible d'ouvrir une connexion vers le relais | Text.reds |
| `Reason-RelaySourceBusy` | too many sessions are hosted from your internet connection: end one, or try again in a minute | trop de sessions sont hébergées depuis votre connexion Internet : fermez-en une, ou réessayez dans une minute | Text.reds |

### Players

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Player-Unnamed` | Player {1} | Joueur {1} | Text.reds |

### Lists

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `List-Or` |  or  |  ou  | Text.reds |
| `List-And` |  and  |  et  | Coop.reds |

### Players elsewhere

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Elsewhere-Back` | {1} is back | {1} est de retour | Elsewhere.reds |
| `Elsewhere-Cyberspace` | {1} is in cyberspace | {1} est dans le cyberespace | Elsewhere.reds |
| `Elsewhere-Braindance` | {1} is in a braindance | {1} est dans une danse sensorielle | Elsewhere.reds |
| `Elsewhere-JohnnyMemory` | {1} is living one of Johnny's memories | {1} revit un souvenir de Johnny | Elsewhere.reds |
| `Elsewhere-Johnny` | {1} is Johnny Silverhand now | {1} est Johnny Silverhand pour l'instant | Elsewhere.reds |
| `Elsewhere-Somewhere` | {1} is somewhere else for now | {1} est ailleurs pour l'instant | Elsewhere.reds |
| `Elsewhere-Someone` | {1} is someone else for now | {1} est quelqu'un d'autre pour l'instant | Elsewhere.reds |

### Pause

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Pause-By` | {1} paused the game | {1} a mis le jeu en pause | Pause.reds |

### Calls

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Phone-Declined` | {1} declined the call | {1} a refusé l'appel | Phone.reds |
| `Phone-CallsOn` | Listen to {1}'s calls | Écouter les appels de {1} | PhoneContacts.reds |
| `Phone-CallsOff` | Stop listening to {1}'s calls | Ne plus écouter les appels de {1} | PhoneContacts.reds |
| `Phone-CallsAbout` | Hear and read the story's calls, and answer them | Entendre et lire les appels de l'histoire, et y répondre | PhoneContacts.reds |
| `Phone-HostOnCall` | {1} is on a call. To listen in: your phone, {1} | {1} est en appel. Pour écouter : votre téléphone, {1} | Phone.reds |
| `Phone-Answered` | {1} answered the call | {1} a répondu à l'appel | Phone.reds |

### Dialogue

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Dialogue-Suggests` | {1} suggests: {2} | {1} suggère : {2} | Dialogue.reds |
| `Dialogue-Suggested` | You suggest: {1}. {2} chooses | Vous suggérez : {1}. {2} choisit | Dialogue.reds |
| `Dialogue-HostPicks` | {1} chooses the answers here. Pick one to suggest it | {1} choisit les réponses ici. Choisissez-en une pour la suggérer | GuestNotes.reds |

### Story

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Story-NotRestored` | Co-op: your story could not be restored exactly. Load your last save | Coop : votre histoire n'a pas pu être restaurée à l'identique. Chargez votre dernière sauvegarde | Story.reds, Text.reds |
| `Story-SceneStarted` | {1} started a scene | {1} a lancé une scène | Story.reds, Text.reds |
| `Story-OnYourOwn` | Away from {1}, gigs and NCPD work are your own and count in your game. Near {1}, yours wait | Loin de {1}, contrats et missions NCPD sont à vous et comptent dans votre partie. Près de {1}, les vôtres attendent | GuestNotes.reds |
| `Gig-OursWaits` | {1} is near: your gig, {2}, stops here and their game's is played. It goes on where you left it, 200 m apart | {1} est tout près : votre contrat, {2}, s'arrête ici et celui de sa partie se joue. Il reprendra où vous en étiez, à 200 m de distance | GigNotes.reds |
| `Gig-OursGoesOn` | {1} is near and has done this gig, {2}: yours goes on, together | {1} est tout près et a déjà fait ce contrat, {2} : le vôtre continue, ensemble | GigNotes.reds |
| `Gig-TheirsWaits` | {1} is in the middle of a gig, {2}. It stops while you are within 200 m: stay back to let them finish it | {1} est en plein contrat, {2}. Il s'arrête tant que vous êtes à moins de 200 m : gardez vos distances pour laisser {1} le finir | GigNotes.reds |
| `Gig-TheirsGoesOn` | {1} is in the middle of a gig you have done, {2}: join in. The reward is theirs | {1} est en plein contrat, {2}, que vous avez déjà fait : joignez-vous à la partie. La récompense est pour {1} | GigNotes.reds |
| `Reward-Helped` | You have done this quest before: XP and eddies for your help, no items | Vous avez déjà fait cette quête : XP et eddies pour votre aide, pas d'objets | Story.reds |
| `Reward-PaidInCoop` | This reward was already yours in co-op: it is not paid twice | Vous avez déjà eu cette récompense en coop : elle n'est pas versée deux fois | Story.reds |
| `Story-Busy` | {1} is busy | {1} n'est pas disponible | Story.reds |
| `Story-Join` | Join {1} | Rejoindre {1} | Story.reds |

### Scene replay

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Scene-InScene` | {1} is in a scene | {1} est dans une scène | Scenes.reds, Text.reds |
| `Scene-Watch` | Watch the scene | Regarder la scène | Scenes.reds |
| `Scene-LeaveCamera` | Leave the camera | Quitter la caméra | Scenes.reds |
| `Spectate-Watching` | Watching through {1}'s eyes. | Vous regardez par les yeux de {1}. | Spectate.reds |
| `Spectate-Leave` | Stop watching | Arrêter de regarder | Spectate.reds |
| `Spectate-Mark` | Mark this for {1} | Signaler ceci à {1} | WatchPing.reds |

### Loot

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Loot-Taken` | Someone already took it | Quelqu'un l'a déjà pris | Loot.reds |
| `Loot-TakenBy` | {1} picked it up first | {1} l'a ramassé avant vous | Loot.reds |

### Markers

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Marker-Description` | Another V, in your city | Un autre V, dans votre ville | Markers.reds |
| `Marker-Distance` | {1}  {2} | {1}  {2} | Markers.reds |
| `Marker-Metres` | {1}M | {1}M | Markers.reds |
| `Marker-Kilometres` | {1}KM | {1}KM | Markers.reds |

### Down, revive, respawn

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Revive-Down` | You are down. {1} can revive you | Vous êtes à terre. {1} peut vous réanimer | Revive.reds, Text.reds |
| `Revive-DownAlone` | You are down | Vous êtes à terre | Revive.reds, Text.reds |
| `Revive-Out` | You are out. You get up beside {1} once their fight is over, in about 30 s at most | Vous êtes hors combat. Vous vous relèverez près de {1} à la fin du combat, dans 30 s environ au plus | Revive.reds, Text.reds |
| `Revive-OutAgain` | Down again within 5 minutes: no revive this time. You get up beside {1} in about 30 s at most | Encore à terre en moins de 5 minutes : pas de réanimation. Vous vous relèverez près de {1} dans 30 s environ au plus | Revive.reds, Text.reds |
| `Revive-AllDown` | Everyone is down | Tout le monde est à terre | Revive.reds, Text.reds |
| `Revive-WaitHost` | Everyone is down. Waiting for {1} to load the last checkpoint | Tout le monde est à terre. En attente du dernier point de contrôle de {1} | Revive.reds, Text.reds |
| `Revive-RevivedBy` | {1} revived you. Fall again within 5 minutes and nobody can revive you | Vous revoilà sur pied, grâce à {1}. Une nouvelle chute dans les 5 minutes sera sans réanimation | Revive.reds |
| `Revive-BackBeside` | Back beside {1} | De retour près de {1} | Revive.reds |
| `Revive-PlayerDown` | {1} is down | {1} est à terre | Revive.reds |
| `Revive-PlayerOut` | {1} is out | {1} est hors combat | Revive.reds |
| `Revive-PlayerOutUp` | {1} is out, and will get up without your help | {1} est hors combat, et se relèvera sans votre aide | Revive.reds |
| `Revive-PlayerUp` | {1} is back up | {1} est de nouveau debout | Revive.reds |
| `Revive-Prompt` | Revive | Réanimer | Revive.reds |
| `Revive-Reviving` | Reviving {1} | Réanimation de {1} | Revive.reds |
| `Revive-KeepHolding` | Hold to revive | Maintenez pour réanimer | Revive.reds |
| `Revive-RevivingYou` | {1} is reviving you | {1} vous réanime | Revive.reds |
| `Revive-StayDown` | Stay down | Restez à terre | Revive.reds |
| `Revive-UpIn` | You are down. Up beside {1} in {2} s | Vous êtes à terre. Debout près de {1} dans {2} s | Revive.reds |
| `Revive-UpInAny` | You are down. Up beside a partner in {1} s | Vous êtes à terre. Debout près d'un partenaire dans {1} s | Revive.reds |
| `Revive-UpInHold` | You are down. Up beside {1} in {2} s, or hold the phone key | Vous êtes à terre. Debout près de {1} dans {2} s, ou maintenez la touche du téléphone | Revive.reds |
| `Revive-UpInAnyHold` | You are down. Up beside a partner in {1} s, or hold the phone key | Vous êtes à terre. Debout près d'un partenaire dans {1} s, ou maintenez la touche du téléphone | Revive.reds |
| `Revive-HoldUp` | Hold: get up beside {1} | Maintenir : se relever près de {1} | Revive.reds (the game's hint draws the key, a hold as a notch on it alone) |
| `Revive-HoldUpAny` | Hold: get up beside a partner | Maintenir : se relever près d'un partenaire | Revive.reds |
| `Revive-Done` | Revived | Réanimation réussie | Revive.reds |

### Rides and the NCART

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Transit-GotOffAt` | {1} got off the NCART at {2} | {1} a quitté le NCART à {2} | Transit.reds |
| `Transit-GotOff` | {1} got off the NCART | {1} a quitté le NCART | Transit.reds |
| `Transit-RidingToward` | {1} is riding the NCART toward {2} | {1} prend le NCART vers {2} | Transit.reds |
| `Transit-Riding` | {1} is riding the NCART | {1} prend le NCART | Transit.reds |
| `Transit-Skipping` | {1} is skipping the NCART ride | {1} passe le trajet en NCART | Transit.reds |
| `Transit-Leaving` | {1}'s ride is leaving: ride along, or follow | Le véhicule de {1} part : montez, ou suivez | Text.reds, Transit.reds |
| `Transit-RideWith` | Ride with {1} | Monter avec {1} | Transit.reds |
| `Transit-Follow` | Follow | Suivre | Transit.reds |
| `Transit-Following` | Following {1}: join them when the ride is over | Vous suivez {1} : retrouvez-vous à la fin du trajet | Transit.reds |
| `Transit-YouRide` | You ride with {1} | Vous voyagez avec {1} | Transit.reds |
| `Transit-Full` | No seat for you in {1}'s ride: follow it, and join them when it is over | Pas de place pour vous dans le véhicule de {1} : suivez-le, et retrouvez-vous à la fin du trajet | Transit.reds |
| `Transit-RideOver` | the ride is over | le trajet est terminé | Transit.reds |

### Fast travel and regroup

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Travel-OnTheWay` | {1} is on the way | {1} arrive | Travel.reds |
| `Travel-Stays` | {1} stays where they are | {1} reste sur place | Travel.reds |
| `Travel-FastTravelledTo` | {1} fast travelled to {2} | {1} a fait un voyage rapide vers {2} | Text.reds, Travel.reds |
| `Travel-FastTravelled` | {1} fast travelled | {1} a utilisé le voyage rapide | Text.reds, Travel.reds |
| `Travel-Labelled` | {1}: {2} | {1} : {2} | Text.reds, Travel.reds |
| `Travel-Scene` | {1} is starting a scene | {1} lance une scène | Text.reds, Travel.reds |
| `Travel-Taken` | {1} was taken somewhere else | On a emmené {1} ailleurs | Text.reds, Travel.reds |
| `Travel-ShutIn` | The story shut a door behind {1}. Join {1}? | L'histoire a fermé une porte derrière {1}. Rejoindre {1} ? | Travel.reds |
| `Lift-Waits` | The lift waits a moment for {1} | L'ascenseur attend {1} un instant | Lifts.reds |
| `Seats-StoryFirst` | This one is the story's: your partner gets in first | C'est le véhicule de l'histoire : votre partenaire monte d'abord | PillionSeat.reds |
| `Seats-StoryDrives` | The story drives this one: you ride along | C'est l'histoire qui conduit : vous êtes passager | PillionSeat.reds, System.reds |
| `Travel-Along` | The story took {1} elsewhere, and you with them | L'histoire a mené {1} ailleurs, et vous avec | Travel.reds |
| `Company-Unseen` | {1}'s story: nobody sees you | Histoire de {1} : personne ne vous voit | StoryCard.reds |
| `Company-Watched` | Seeing through your eyes: {1} | Par vos yeux : {1} | Spectate.reds |
| `Company-Along` | The story moves on | L'histoire continue | Company.reds |
| `Company-AlongAbout` | You are back beside {1} | Vous voilà de nouveau auprès de {1} | Company.reds |
| `Company-Eyes` | Through {1}'s eyes | Par les yeux de {1} | Spectate.reds |
| `Company-EyesAbout` | The story plays here, and you are in it | L'histoire se joue ici, et vous y êtes | Spectate.reds |
| `Travel-Asks` | {1} asks you to join them | {1} vous demande de venir | Text.reds, Travel.reds |
| `Travel-Join` | Join {1} | Rejoindre {1} | Travel.reds |
| `Activities-WaitingAll` | Waiting for the others to agree... | En attente de l'accord des autres... | Activities.reds |
| `Activities-WaitingSleep` | Waiting for the others to agree to sleep until {1}... | En attente de l'accord des autres pour dormir jusqu'à {1}... | Activities.reds |
| `Activities-WaitingWait` | Waiting for the others to agree to wait until {1}... | En attente de l'accord des autres pour attendre jusqu'à {1}... | Activities.reds |
| `Activities-Agrees` | {1} agrees | {1} est d'accord | Activities.reds |
| `Activities-MovedOn` | {1} moved on to {2} | {1} est passé à {2} | Activities.reds |
| `Activities-Slept` | {1} slept until {2} | {1} a dormi jusqu'à {2} | Activities.reds |
| `Activities-Waited` | {1} waited until {2} | {1} a attendu jusqu'à {2} | Activities.reds |
| `Activities-CannotSkip` | {1} wants to skip time: you can't right now | {1} veut passer le temps : impossible pour vous en ce moment | Activities.reds |
| `Activities-AsksSleep` | {1} wants to sleep until {2} | {1} veut dormir jusqu'à {2} | Activities.reds |
| `Activities-AsksWait` | {1} wants to wait until {2} | {1} veut attendre jusqu'à {2} | Activities.reds |
| `Activities-AgreeSleep` | Agree to sleep until {1} | Accepter de dormir jusqu'à {1} | Activities.reds |
| `Activities-AgreeWait` | Agree to wait until {1} | Accepter d'attendre jusqu'à {1} | Activities.reds |
| `Activities-WaitingFor` | Waiting for {1}... | En attente de {1}... | Activities.reds |
| `Activities-Photo` | {1} is in photo mode | {1} est en mode photo | Activities.reds |
| `Exit-HostTitle` | End the session? | Terminer la session ? | Coop.reds |
| `Exit-HostAsk` | You are hosting: the session ends for {1} too. They keep what they earned. Exit? | Vous hébergez la partie : la session se termine aussi pour {1}, sans rien perdre de ce qui a été gagné. Quitter ? | Coop.reds |
| `Activities-Back` | {1} is back | {1} est de retour | Activities.reds |
| `Activities-CantNow` | {1} can't skip time right now | {1} ne peut pas passer le temps pour l'instant | Activities.reds |
| `Activities-Declined` | {1} declined | {1} a refusé | Activities.reds |
| `Activities-NoAnswer` | {1} didn't answer | {1} n'a pas répondu | Activities.reds |
| `Activities-Cancelled` | Time skip cancelled | Passage du temps annulé | Activities.reds |
| `Activities-AlreadyAsking` | {1} is already asking to skip time | {1} demande déjà à passer le temps | Activities.reds |
| `Activities-IsDown` | {1} is down | {1} est à terre | Activities.reds |
| `Activities-Bending` | {1} is bending time | {1} ralentit le temps | Activities.reds |
| `Activities-Elsewhere` | {1} is somewhere else | {1} est ailleurs | Activities.reds |
| `Activities-Paused` | {1} paused the game | {1} a mis le jeu en pause | Activities.reds |
| `Activities-CantSkip` | Time can't be skipped now | Impossible de passer le temps maintenant | Activities.reds |
| `Trade-Prompt` | Trade | Échanger | Trade.reds |
| `Trade-Asked` | Asked {1} to trade | Échange proposé à {1} | Trade.reds |
| `Trade-Asks` | {1} wants to trade | {1} veut échanger | Trade.reds |
| `Trade-HintWith` | Trade with {1} | Échanger avec {1} | Trade.reds |
| `Trade-PriceMissing` | Trade: the asked price is not on the table | Échange : le prix demandé n'est pas sur la table | Trade.reds |
| `Trade-Done` | Trade with {1} done | Échange avec {1} effectué | Trade.reds |
| `HostWorld-HomeLost` | The connection to {1} was lost. You are back in your own world, and your V keeps what it earned: saved. To go back: pause menu, Co-op, Join a game | La connexion avec {1} est perdue. Vous êtes de retour dans votre monde, et votre V garde ce qu'il a gagné : sauvegardé. Pour y retourner : menu pause, Coop, Rejoindre une partie | VRecord.reds |
| `HostWorld-HomeEnded` | {1} ended the session. You are back in your own world, and your V keeps what it earned: saved | {1} a mis fin à la session. Vous êtes de retour dans votre monde, et votre V garde ce qu'il a gagné : sauvegardé | VRecord.reds |
| `Evening-Sum` | Your time with {1}: {2} | Votre moment avec {1} : {2} | Evening.reds |
| `Evening-Level` | level {1} > {2} | niveau {1} > {2} | Evening.reds |
| `Evening-Cred` | street cred {1} > {2} | réputation {1} > {2} | Evening.reds |
| `Evening-Money` | +{1} eddies | +{1} eddies | Evening.reds |
| `Evening-Items` | new items: {1} | nouveaux objets : {1} | Evening.reds |
| `Evening-Quests` | quests done: {1} | quêtes terminées : {1} | Evening.reds |
| `Trade-Theirs` | That is {1}'s until you both agree | C'est à {1} tant que vous n'êtes pas d'accord tous les deux | Trade.reds |
| `Trade-NotForTrade` | Not for trade: {1} | Pas échangeable : {1} | Trade.reds |
| `Trade-OnTable` | It is on the table already | C'est déjà sur la table | Trade.reds |
| `Trade-TableFull` | The table is full | La table est pleine | Trade.reds |
| `Trade-YouHave` | You have {1} eddies | Vous avez {1} eddies | Trade.reds |
| `Trade-InputGive` | Eddies you give (now {1}) | Eddies que vous donnez (actuellement {1}) | Trade.reds |
| `Trade-InputAsk` | Eddies you ask for in return (now {1}) | Eddies que vous demandez en retour (actuellement {1}) | Trade.reds |
| `Trade-SideOf` | {1}: {2} | {1} : {2} | Trade.reds |
| `Trade-SideYou` | You: {1} | Vous : {1} | Trade.reds |
| `Trade-SideHolds` | {1} items, {2} eddies | {1} objets, {2} eddies | Trade.reds |
| `Trade-SideAsks` | {1}, asks {2} | {1}, demande {2} | Trade.reds |
| `Trade-SideAgreed` | {1} - AGREED | {1} - D'ACCORD | Trade.reds |
| `Trade-Agree` | Agree to the trade | Accepter l'échange | Trade.reds |
| `Trade-AgreeBack` | Take back your agreement | Retirer votre accord | Trade.reds |
| `Trade-Agreeing` | Agreeing... (keeping your side safe) | Accord en cours... (votre part est mise à l'abri) | Trade.reds |
| `Trade-NotKept` | Not agreed: your V's record could not be written to the disk | Pas d'accord donné : la fiche de votre V n'a pas pu être écrite sur le disque | Trade.reds |
| `Trade-LeftShort` | A trade that was cut off is over: you no longer have your side of it as it was. Nothing more changes hands | Un échange interrompu est annulé : vous n'avez plus votre part telle quelle. Plus rien ne change de mains | Trade.reds |
| `Trade-TheyShort` | The trade with {1} that was cut off is over: they no longer have their side of it. Nothing more changes hands | L'échange interrompu avec {1} est annulé : sa part n'est plus là. Plus rien ne change de mains | Trade.reds, trade_rules.cpp |
| `Trade-DoneLate` | Your trade with {1} that was cut off is done now: your side is theirs, theirs is yours | Votre échange interrompu avec {1} est terminé : chacun a la part de l'autre | Trade.reds |
| `Trade-HintGive` | Eddies you give | Eddies que vous donnez | Trade.reds |
| `Trade-HintAsk` | Eddies you ask for | Eddies que vous demandez | Trade.reds |
| `Trade-Declined` | {1} declined to trade | {1} a refusé l'échange | Trade.reds |
| `Trade-NoAnswer` | {1} did not answer | {1} n'a pas répondu | Trade.reds |
| `Trade-TooFar` | Trade ended: {1} is too far | Échange terminé : {1} est trop loin | Trade.reds |
| `Trade-Combat` | Trade ended: combat | Échange terminé : combat | Trade.reds |
| `Trade-Down` | Trade ended: a player is down | Échange terminé : un joueur est à terre | Trade.reds |
| `Trade-Left` | Trade ended: {1} left | Échange terminé : {1} est parti | Trade.reds |
| `Trade-Busy` | {1} is trading with someone else | {1} échange déjà avec quelqu'un d'autre | Trade.reds |
| `Trade-Refuses` | {1} does not trade | {1} n'échange pas | Trade.reds |
| `Trade-Cancelled` | Trade cancelled | Échange annulé | Trade.reds |
| `Trade-Not-Inventory` | not in your inventory | pas dans votre inventaire | Trade.reds |
| `Trade-Not-Item` | not an item | pas un objet | Trade.reds |
| `Trade-Not-Eddies` | eddies have their own line | les eddies ont leur propre ligne | Trade.reds |
| `Trade-Not-Quest` | a quest item | un objet de quête | Trade.reds |
| `Trade-Not-Iconic` | an iconic or important item | un objet iconique ou important | Trade.reds |
| `Trade-Not-Hidden` | not an item to trade | pas un objet à échanger | Trade.reds |
| `Trade-Not-Unsellable` | it cannot be sold | il ne peut pas être vendu | Trade.reds |
| `Trade-Not-Equipped` | unequip it first | déséquipez-le d'abord | Trade.reds |
| `Trade-Not-Single` | it cannot be given | il ne peut pas être donné | Trade.reds |
| `Trade-Not-UsedUp` | it would be used up | il serait consommé | Trade.reds |
| `Trade-Not-Charges` | it is counted in charges | il se compte en charges | Trade.reds |
| `Garage-Credited` | {1} got a vehicle: noted as earned with them | {1} a obtenu un véhicule : noté comme gagné ensemble | Garage.reds, System.reds |
| `Garage-Kept` | New vehicle in your garage, earned with {1} | Nouveau véhicule dans votre garage, gagné avec {1} | Garage.reds, System.reds |
| `Garage-LendLeft` | {1}'s car: they left the session | Voiture de {1}, qui a quitté la session | Garage.reds, System.reds |
| `Garage-LendAboard` | {1}'s car: only with them aboard | Voiture de {1} : seulement avec {1} à bord | Garage.reds, System.reds |
| `Garage-LendKept` | {1}'s car: they keep it to themselves | Voiture de {1}, qui ne la prête pas | Garage.reds, System.reds |
| `Levels-Scaled` | Co-op: enemies are scaled to level {1} | Coop : les ennemis sont ajustés au niveau {1} | Levels.reds |
| `Saves-Failed` | Co-op: the game could not be saved. Save it yourself to keep what your V earned. | Coop : la partie n'a pas pu être sauvegardée. Sauvegardez vous-même pour garder ce que votre V a gagné. | Saves.reds |
| `Saves-WhenYouCan` | Co-op: save your game when you can, to keep what your V earned. | Coop : sauvegardez dès que possible, pour garder ce que votre V a gagné. | Saves.reds |
| `Saves-NotRestored` | Co-op: your game could not be put back as it was. Load your last save. | Coop : votre partie n'a pas pu être remise comme avant. Chargez votre dernière sauvegarde. | Saves.reds |
| `Comms-Enemy` | Enemy | Ennemi | Comms.reds |
| `Comms-Device` | Device | Appareil | Comms.reds |
| `Comms-Loot` | Loot | Butin | Comms.reds |
| `Comms-Vehicle` | Vehicle | Véhicule | Comms.reds |
| `Comms-Danger` | Danger | Danger | Comms.reds |
| `Comms-Target` | Target | Cible | Comms.reds |
| `Comms-Here` | Here | Ici | Comms.reds |
| `Tip-Ping` | Mark what you look at for your partners | Signaler à vos partenaires ce que vous regardez | Tips.reds, DownPing.reds |
| `Tip-PingPad` | In the scanner: mark what you look at for your partners | Dans le scanner : signaler à vos partenaires ce que vous regardez | Tips.reds |
| `Seat-Scan` | Scan and quickhack | Scanner et pirater | SeatHacks.reds |
| `Comms-PingOf` | {1}: {2} | {1} : {2} | Comms.reds |
| `Comms-Answered` | {1} ({2} is on it) | {1} ({2} s'en occupe) | Comms.reds |
| `Comms-AnsweredByYou` | {1} (you are on it) | {1} (vous vous en occupez) | Comms.reds |
| `Comms-YourPing` | Your ping | Votre signal | Comms.reds |
| `Comms-TheirPing` | {1}'s ping | Signal de {1} | Comms.reds |
| `Comms-YourTarget` | Your team target | Votre cible d'équipe | Comms.reds |
| `Comms-TheirTarget` | {1}'s target: focus it | Cible de {1} : concentrez-vous dessus | Comms.reds |
| `Comms-MarkTitle` | Mark target | Marquer la cible | Comms.reds |
| `Comms-ClearTitle` | Clear the team mark | Retirer la marque d'équipe | Comms.reds |
| `Comms-MarkDescription` | Show your linked partners this target to focus: marked on their HUD and outlined, until it goes down, you mark another or you choose it again. No RAM, no trace. | Montre cette cible à vos partenaires liés : marquée sur leur ATH et soulignée, jusqu'à ce qu'elle tombe, que vous en marquiez une autre ou que vous la choisissiez de nouveau. Sans RAM, sans traçage. | Comms.reds |
| `Comms-ClearDescription` | Take this target's mark off your partners' HUDs. | Retire la marque de cette cible de l'ATH de vos partenaires. | Comms.reds |
| `Comms-OnlyShared` | Only shared targets can be marked | Seules les cibles partagées peuvent être marquées | Comms.reds |
| `Comms-LinksOff` | Links are off (tandem.ini) | Les liens sont désactivés (tandem.ini) | Comms.reds |
| `Mods-DifferWhere` | Your mods and {1}'s differ: some things may look or act otherwise here. Which: pause menu, Co-op, More options, Partners' mods | Vos mods et ceux de {1} diffèrent : certaines choses peuvent paraître ou agir autrement ici. Lesquelles : menu pause, Coop, Autres options, Mods des partenaires | Mods.reds |
| `Comms-Linked` | Linked with {1}: scans and pings are shared | Lié à {1} : analyses et signaux partagés | Comms.reds |
| `Comms-LinkBroken` | Link with {1} broken | Lien avec {1} rompu | Comms.reds |
| `Comms-LinkSent` | Link request sent to {1} | Demande de lien envoyée à {1} | Comms.reds |
| `Comms-LinkAsked` | {1} is calling: link to share scans and pings | {1} vous appelle : se lier pour partager analyses et signaux | Comms.reds |
| `Comms-LinkWith` | Link with {1} | Se lier à {1} | Comms.reds |
| `Comms-WaypointOf` | {1}'s waypoint | Point de passage de {1} | Comms.reds |
| `Comms-PinPlaced` | The map pin {1} placed | Le repère placé par {1} | Comms.reds |
| `Comms-PlaceTracked` | The place {1} tracks | Le lieu que suit {1} | Comms.reds |
| `Comms-WaypointSet` | {1} set a waypoint | {1} a placé un point de passage | Comms.reds |
| `Follow-Waypoint` | Follow {1}'s waypoint | Suivre le point de passage de {1} | Follow.reds |
| `Follow-Failed` | No route to {1}'s waypoint could be set: track it on your map | Itinéraire vers le point de passage de {1} impossible : suivez-le depuis votre carte | Follow.reds |
| `Comms-ObjectiveOf` | {1}'s objective | Objectif de {1} | Comms.reds |
| `Comms-ObjectiveTracked` | The objective {1} tracks | L'objectif que suit {1} | Comms.reds |
| `Comms-Decline` | Decline | Refuser | Comms.reds |
| `Phone-NotLinked` | Not linked | Pas de lien | PhoneContacts.reds |
| `Phone-Calling` | Calling... | Appel en cours... | PhoneContacts.reds |
| `Phone-CallingYou` | Calling you | Vous appelle | PhoneContacts.reds |
| `Phone-Linked` | Linked | Lien actif | PhoneContacts.reds |
| `Phone-Call` | Call | Appeler | PhoneContacts.reds |
| `Phone-CallAbout` | Ask {1} to link: share scans, pings and health | Demander un lien à {1} : partager analyses, signaux et santé | PhoneContacts.reds |
| `Phone-Answer` | Answer | Répondre | PhoneContacts.reds |
| `Phone-AnswerAbout` | {1} is calling: link up | {1} vous appelle : se lier | PhoneContacts.reds |
| `Phone-Cancel` | Cancel the call | Annuler l'appel | PhoneContacts.reds |
| `Phone-CancelAbout` | Calling {1}... | Appel à {1} en cours... | PhoneContacts.reds |
| `Phone-HangUp` | Hang up | Raccrocher | PhoneContacts.reds |
| `Phone-HangUpAbout` | Break the link with {1} | Rompre le lien avec {1} | PhoneContacts.reds |
| `Phone-TradeAbout` | Give, swap or sell items and eddies, wherever you both are | Donner, échanger ou vendre objets et eddies, où que vous soyez | PhoneContacts.reds |
| `Phone-JoinAbout` | Fast travel to {1} | Voyage rapide jusqu'à {1} | PhoneContacts.reds |
| `Panel-Join` | Join them | Rejoindre | PartnerPanel.reds |
| `Panel-Invite` | Ask them to join you | Faire venir | PartnerPanel.reds |
| `Panel-Optics` | See through their eyes | Voir par ses yeux | PartnerPanel.reds |
| `Phone-Invite` | Ask {1} to join you | Proposer à {1} de vous rejoindre | PhoneContacts.reds |
| `Phone-InviteAbout` | {1} is offered a fast travel to you | {1} se voit proposer un voyage rapide jusqu'à vous | PhoneContacts.reds |
| `Phone-Cancelled` | Call to {1} cancelled | Appel à {1} annulé | Comms.reds |
| `Phone-Invited` | Asked {1} to join you | Invitation envoyée à {1} | PhoneContacts.reds |
| `Phone-Unreachable` | {1} can't be reached right now | {1} est injoignable pour l'instant | Trade.reds |
| `Trade-NotNow` | You can't trade right now | Échange impossible pour l'instant | Trade.reds |
| `Story-RestrictHolstered` | {1}'s scene: weapons away. | Scène de {1} : armes rangées. | Restrictions.reds |
| `Story-RestrictSlow` | {1}'s scene: take it slow. | Scène de {1} : doucement. | Restrictions.reds |
| `Travel-InVehicle` | Get out of the vehicle first, then join {1} | Descendez d'abord du véhicule, puis rejoignez {1} | Text.reds, Travel.reds |
| `Travel-WaitVehicle` | In {1}'s session: get out of the vehicle to go to them | Dans la session de {1} : descendez du véhicule pour aller à ses côtés | Text.reds, Travel.reds |
| `Travel-WaitScene` | In {1}'s session: you go to them once this scene lets you go | Dans la session de {1} : vous irez à ses côtés dès la fin de cette scène | Text.reds, Travel.reds |
| `Travel-WaitedOut` | You're no longer joining {1}: two minutes went by. Join them from your phone | Vous n'allez plus rejoindre {1} : deux minutes ont passé. Rejoignez {1} depuis votre téléphone | Travel.reds |

### The settings page

<!-- prettier-ignore -->
| Key | English | French | Shown by |
| --- | --- | --- | --- |
| `Settings-Item` | {1}: {2} | {1} : {2} | Settings.reds |
| `Settings-ForEveryone` | For everyone in the games you host | Pour tous dans les parties que vous hébergez | Coop.reds |
| `Settings-ForYou` | For you alone | Ne valent que pour vous | Coop.reds |
| `Settings-OnTop` | With more players, these multiply your game's difficulty | À plusieurs, ces valeurs multiplient la difficulté de votre jeu | Settings.reds |
| `Settings-OnTopOf` | With more players, these multiply your game's difficulty ({1}) | À plusieurs, ces valeurs multiplient la difficulté de votre jeu ({1}) | Settings.reds |
| `Settings-Recommended` | Recommended | Recommandé | Settings.reds |
| `Settings-RecommendedIs` | Recommended: {1} | Recommandé : {1} | Settings.reds |
| `Settings-NoLimit` | no limit | sans limite | Settings.reds |
| `Settings-Now` | {1} with two players, {2} with three. | {1} à deux joueurs, {2} à trois. | Settings.reds |
| `Settings-NowEach` | {1} for each of you, two players or more. | {1} pour chacun de vous, dès deux joueurs. | Settings.reds |
| `Settings-EnemyHealth` | Enemy health | Santé ennemie | Settings.reds |
| `Settings-EnemyDamage` | Enemy damage | Dégâts ennemis | Settings.reds |
| `Settings-Detection` | Detection | Détection | Settings.reds |
| `Settings-LevelGap` | Level gap | Écart de niveau | Settings.reds |
| `Settings-About-EnemyHealth` | An enemy's health with several of you near it. x1.0: as in solo. | La santé d'un ennemi avec plusieurs d'entre vous près de lui. x1.0 : comme en solo. | Settings.reds |
| `Settings-About-EnemyDamage` | How much enemies' shots, blades and explosives hurt you. x1.0: as in solo. | Ce que vous font les tirs, lames et explosifs des ennemis. x1.0 : comme en solo. | Settings.reds |
| `Settings-About-Detection` | How fast enemies, cameras and turrets notice you. x1.0: as in solo. | La vitesse à laquelle ennemis, caméras et tourelles vous repèrent. x1.0 : comme en solo. | Settings.reds |
| `Settings-About-LevelGap` | Enemies follow the group's average level, at most this many levels above the lowest player. | Les ennemis suivent le niveau moyen du groupe, au plus à ce nombre de niveaux au-dessus du joueur le plus bas. | Settings.reds |
| `Settings-About-FriendlyFire` | Your shots, blades and grenades hurt the other players, and theirs you. | Vos tirs, lames et grenades blessent les autres joueurs, et les leurs vous. | Settings.reds |
| `Settings-Campaign` | Friends may join | Vos amis entrent | Settings.reds |
| `Settings-Campaign-Open` | any time | librement | Settings.reds |
| `Settings-Campaign-Invite` | with a new code | avec un nouveau code | Settings.reds |
| `Settings-Campaign-Closed` | when I host | si j'héberge | Settings.reds |
| `Settings-About-Campaign` | For the games you have hosted once, as you load them. | Pour les parties déjà hébergées une fois, à leur chargement. | Settings.reds |
| `Settings-About-CampaignOpen` | It opens as it loads, with the same code every time. | Elle s'ouvre dès son chargement, avec le même code à chaque fois. | Settings.reds |
| `Settings-About-CampaignInvite` | It opens as it loads, with a new code each time, for those you send it to. | Elle s'ouvre dès son chargement, avec un nouveau code à chaque fois, pour ceux à qui vous l'envoyez. | Settings.reds |
| `Settings-About-CampaignClosed` | You play alone until you pick Host this game. | Vous jouez seul jusqu'à Héberger cette partie. | Settings.reds |
| `Settings-NextSession` | A change applies from the next session. | Un changement s'applique à la prochaine session. | Settings.reds |
| `Settings-AfterRestart` | A change applies after the game restarts. | Un changement s'applique après un redémarrage du jeu. | Settings.reds |
| `Settings-Type` | Type the new value (empty: none) | Saisissez la nouvelle valeur (vide : aucune) | Coop.reds |
| `Settings-Invalid` | Not a value for this setting: {1} | Valeur refusée pour ce paramètre : {1} | Coop.reds |
| `Settings-NotSet` | not set | non défini | Settings.reds |
| `Settings-Name` | Name | Nom | Settings.reds |
| `Settings-FriendlyFire` | Friendly fire | Tirs alliés | Settings.reds |
| `Settings-Notices` | Notices | Alertes | Settings.reds |
| `Settings-Notices-All` | all | toutes | Settings.reds |
| `Settings-Notices-Important` | important | importantes | Settings.reds |
| `Settings-Notices-Minimal` | minimal | minimales | Settings.reds |
| `Settings-Markers` | Markers | Marqueurs | Settings.reds |
| `Settings-Nameplates` | Names | Noms | Settings.reds |
| `Settings-Nameplates-Near` | near | de près | Settings.reds |
| `Settings-Nameplates-Always` | always | toujours | Settings.reds |
| `Settings-PartyHud` | Party list | Liste du groupe | Settings.reds |
