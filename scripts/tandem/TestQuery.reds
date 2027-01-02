// tools/game.sh cmd test query WHAT [ARGS]: the game's own state, read from
// its systems (not from what our code says it did), for a scenario's
// before/after checks (tools/scenario.sh query, expect_value,
// expect_changed; docs/architecture/testing.md, "Queries"). One line per
// query, the question echoed: "test query: WHAT [ARGS] = VALUE", VALUE
// "none" when there is nothing to read (no V, not mounted, no such NPC or
// entry). Solo or in a session.
//
//   health [points]       our V's health, percent (2 decimals); points: in
//                         health points; percent starts the watch "health low" reads
//   health low            the lowest our V's health went since the last
//                         "health", read every tick: a hit's dip that
//                         regeneration fills again within a second
//   restrictions          what blocks our V's menus and phone: "BlockAllMenu
//                         N, NoPhone N, phone view V" (stacks; the phone's
//                         worlduiEntryVisibility, 2 forced hidden)
//   revive note           the line a downed V reads, how long before it gets
//                         up by itself, as it is on screen
//   hud game              the game's own widgets the list yields to, as they
//                         are drawn (not what `presence hud` forces): "call
//                         HOW|boss HOW|choices HOW", HOW hidden, or shown
//                         LEFT TOP RIGHT BOTTOM
//   hud rects             the down line's text and the party list's, as
//                         laid out: "NAME LEFT TOP RIGHT BOTTOM", "|"
//                         between; the bar's in its own widget's units
//   popup                 the game's own tutorial popup, from its widget as it
//                         is drawn (not the blackboard, which asks for one):
//                         hidden, or "shown LEFT TOP RIGHT BOTTOM: TITLE"
//   hour                  the game's hour of the day, 0 to 23
//   parts                 what is there to see of the first partner's puppet:
//                         "meshes N worn M: ITEMS" (PuppetParts.reds)
//   phone open            yes: the phone's contact list is on screen
//   stamina               our V's stamina, percent (2 decimals)
//   dilation              yes: time dilation is on in our game (a
//                         Sandevistan, a deflect's bullet time), else no
//   item RECORD           how many of RECORD our inventory holds (0: none)
//   money                 our eddies
//   xp | cred             all the level XP, or street cred, our V ever earned
//                         (each level's and this one's so far)
//   fact NAME             a quest fact's value (0: never set)
//   journal PATH [CLASS]  a journal entry's state (Inactive, Active, ...)
//   position              our V's X Y Z (2 decimals)
//   drawn                 the first remote player's puppet: shown, or hidden
//                         (TandemVisibility, for any reason)
//   mounted [player N | puppet]  the vehicle and seat our V (or player N's
//                         puppet, or the first remote player's) is mounted
//                         in: RECORD SLOT ENTITYHASH
//   loose [puppet]        our V's parts (or the first remote player's
//                         puppet's): all, and those that hang from no other,
//                         which the engine has room for 192 of (-1: not
//                         known); their names go to the log
//   arms                  the first remote player's puppet, its arms as they
//                         show: "RECORD own N hands N other N", the arm
//                         cyberware in its hand (none), its own arm parts on,
//                         the item's hands on, its other parts (Arms.reds)
//   hands                 the first remote player's puppet's hands, metres
//                         off its feet: "left UP AHEAD ASIDE right UP AHEAD
//                         ASIDE" (aside: to its right; Arms.reds)
//   held [player N | puppet]  what our V (or player N's puppet, or the
//                         first remote player's) holds: RIGHT LEFT HOW, the
//                         records in its right and left hand slots (none:
//                         empty) and dual (the game dual wields them: our
//                         V's state machine's word, a puppet's two paired
//                         weapons in hand) or single
//   weapons [player N]    our V's weapons in a vehicle as we last said
//                         them (VehicleCombat: 0 none, 1 driver, 2 a
//                         passenger, 3 driver combat just mounted, 4 a
//                         gunner), or player N's as we last heard them
//   npc ID health         a shared NPC's health, percent: our own NPC or
//                         our proxy of it
//   npc ID hurt           the share of its health our V's hits took, percent
//   npc ID bounty         the street cred the game drew for it
//   npc ID position       where it stands here, our own or our proxy of it:
//                         X Y Z (2 decimals)
//   threat puppet         the largest threat value an NPC we run near our V
//                         holds on the first remote player's puppet
//   device KIND WHAT      the nearest device of KIND (camera, turret...)
//                         within 40 m: attitude (to our V: friendly, neutral,
//                         hostile), puppet (to the first puppet), target (what
//                         it follows: none, V, puppet, other), alarm (its
//                         security system: SAFE, ALERTED, COMBAT; none), mark
//                         (the player whose hack is marked on it; 0: none)
//   remote [player N]     our V's remote view (player N's): "SORT X Y Z
//                         TRAFFIC", SORT camera, turret, vehicle, device or
//                         other, where the view is, the shared vehicle it
//                         drives (0: none); none: in its body
//   car speed N           the speed the engine reads of it here (m/s)
//   car player N          our copy of player N's car (driven, or the last it
//                         left parked): X Y Z
//   traffic ID position   our body of shared vehicle ID (ours or its proxy):
//                         X Y Z
//   car marks             the shared vehicles another player's quickhack is
//                         marked on now (their traffic ids), or none
//   paint [puppet]        the custom paint the car's own state says: our
//                         V's car (the one it sits in, else its last), or
//                         the first remote player's car copy here: stock,
//                         "primary R,G,B [secondary R,G,B] [lights HUE]",
//                         "unique RECORD"; none: no such car
//   leftovers [removed|why]  the bodies someone sat in a session left over,
//                         waiting (Leftovers.reds); removed: how many went
//                         since the test reset; why: what keeps the first
//                         (none: no body waits)
//   attitude group NAME   "V a/b puppet c/d": the group's relation to V's
//                         group / V's to it, then to the first puppet's
//                         group / its to it (the engine's group table;
//                         0 friendly, 1 neutral, 2 hostile)
//   attitude npc WHICH    the same between agents, with the NPC's group:
//                         WHICH is a shared NPC's id, `fresh` (the last NPC
//                         that came into the world beside a puppet) or
//                         `nearest` (to our V, within 60 m)
//   attitude fresh        "N same M differ": the NPCs that came beside a
//                         puppet, by what the engine's relations alone gave
//                         it next to V's (before any copy of ours)
//   wanted                our V's wanted level, 0..5 (the prevention
//                         system's own)
//   upload                the upload running on our V (an NPC's hack or
//                         trace), percent: its QuickHackUpload pool
//   prompt [player N | npc N]  the prompts on the first remote player's
//                         puppet (player N's, the proxy of NPC N), as
//                         Prompts.reds carries them: "PATH STATE layer on|off
//                         active B shown B choice KIND activations N shows N
//                         presses N". PATH game (the game's own interaction)
//                         or drawn; STATE how far the game's has proven
//                         itself there (unproven, activated, shown,
//                         pressed; drawn); active: our V activates the
//                         layer (the component's own list); shown: the
//                         game's prompt on screen holds our choice. none:
//                         no prompt was ever asked on that body
//   subtitles             what the game's subtitle board shows last
//                         (UIGameData.ShowDialogLine): "ID own|stand-in
//                         TYPE NAME: TEXT" each (" | " between); own: the
//                         game's line under its real id (its voice played
//                         here), stand-in: tandem's copy of another game's
//   choices               what the game's choice board shows
//                         (UIInteractions.DialogChoiceHubs): "N option(s)
//                         in H hub(s), R repeated: ID K[*] | …", R the
//                         options standing there a second time, * the
//                         active hub
//   prop HEX              a placed prop (its entity's id in hex) in our
//                         world: "X Y Z HOW kinematic B entity X Y Z", its
//                         first physical mesh's body (2 decimals), HOW held
//                         (another game moves it), moving (ours, followed)
//                         or still, then its entity's own place; none: not
//                         in our world, or no physical mesh
//   nameplate [path|apart] [player N]  the first remote player's nameplate
//                         (player N's), as PartyHud.reds placed it on its
//                         last tick: "engine X Y of W x H, within B, in
//                         screen B, uv U V, distance D (ours M m), slot
//                         'S', told N times; ours X Y, in view B; apart A
//                         units (P px, Q % of
//                         the height), plate on|off" (the engine's screen
//                         projection, in the HUD's units, beside our own
//                         projection of the same tick), or "script X Y of
//                         W x H px, in view B, plate on|off". path: engine
//                         or script alone; apart: Q alone (none: ours
//                         placed it). none: no such player
//   walk X Y Z            the game's human navmesh walk from our V to X Y Z:
//                         its points "X Y Z|X Y Z|…" (2 decimals), our V's
//                         spot first; none: no such walk (tools/scenario.sh
//                         pwalk turns it into the pilot's steps)
public class TandemTestQuery {
  // The session's players other than ours, "ID NAME" each (", " between),
  // "none" alone or out of a session: tools/scenario.sh asks it before a
  // scenario (no foreign player in its session).
  public static func OtherPlayers() -> String {
    let players = TandemNative.SessionPlayers();
    let value = "";
    for player in players {
      if !player.you {
        value += s"\(StrLen(value) > 0 ? ", " : "")\(player.id) \(player.name)";
      }
    }
    return StrLen(value) > 0 ? value : "none";
  }

  public static func Run(game: GameInstance, system: ref<TandemSystem>, command: String) -> Void {
    // "parity [M]" comes this way too: a command of its own (Parity.reds),
    // kept out of RunCommand, which must not grow (AGENTS.md).
    if StrBeginsWith(command, "parity") {
      TandemParity.Command(game, system, command);
      return;
    }
    // "test query corpses [kill]": Corpses.reds.
    if StrBeginsWith(command, "test query corpses") {
      TandemCorpsesTest.Command(game, command);
      return;
    }
    // "test query sky": where our weather's change is, "TO PERCENT FROM S".
    if StrBeginsWith(command, "test query sky") {
      TandemNative.Log(s"test query: sky = \(TandemNative.SkySays(GameInstance.GetWeatherSystem(game)))");
      return;
    }
    // "test query strand dogtown|where": StrandTest.reds.
    if StrBeginsWith(command, "test query strand") {
      TandemStrandTest.Command(game, command);
      return;
    }
    // "test query vitem change|state|spec": VRecordTest.reds.
    if StrBeginsWith(command, "test query vitem") {
      TandemVRecordTest.Command(game, command);
      return;
    }
    // "test query settle": the settle watch armed from now ("teleport:
    // settled at …" follows, TestReset.reds): after a command that moves
    // our V itself (tools/scenario.sh moved).
    if Equals(command, "test query settle") {
      system.ArmSettle();
      TandemNative.Log("test query: settle = armed");
      return;
    }
    // "test query walk X Y Z": the navmesh's walk to there (Walk below).
    if StrBeginsWith(command, "test query walk ") {
      TandemNative.Log(s"test query: \(StrAfterFirst(command, "test query ")) = \(TandemTestQuery.Walk(game, command))");
      return;
    }
    // "test query subtitles", "test query choices": Listen.reds.
    if StrBeginsWith(command, "test query subtitles") {
      TandemListen.Subtitles(game);
      return;
    }
    if StrBeginsWith(command, "test query choices") {
      TandemListen.Choices(game);
      return;
    }
    let words = StrSplit(command, " ");
    let count = ArraySize(words);
    // (Padded: every word read below exists.)
    while ArraySize(words) < 6 {
      ArrayPush(words, "");
    }
    let what = words[2];
    let arg = words[3];
    let asked = StrAfterFirst(command, "test query ");
    let player = GetPlayer(game);
    let value = "none";
    if Equals(what, "health") && Equals(arg, "low") {
      let low = 0.0;
      if system.HealthLow(low) {
        value = FloatToStringPrec(low, 2);
      }
    } else if Equals(what, "health") {
      if IsDefined(player) && Equals(arg, "points") {
        let points = GameInstance.GetStatPoolsSystem(game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, false);
        value = FloatToStringPrec(points, 2);
      } else if IsDefined(player) {
        let percent = GameInstance.GetStatPoolsSystem(game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
        value = FloatToStringPrec(percent, 2);
        system.StartHealthWatch(percent);
      }
    } else if Equals(what, "restrictions") {
      value = TandemRevive.Restrictions(game);
    } else if Equals(what, "revive") && Equals(arg, "note") {
      value = TandemDownBar.Read();
    } else if Equals(what, "hud") && Equals(arg, "game") {
      value = TandemPartyHud.GameWidgets();
    } else if Equals(what, "hud") && Equals(arg, "rects") {
      let presence = TandemPresenceSync.Of(game);
      let hud = IsDefined(presence) ? presence.Hud() : null;
      if IsDefined(hud) {
        value = hud.Rects();
      }
    } else if Equals(what, "parts") {
      value = TandemPuppetParts.Of(game, system);
    } else if Equals(what, "lies") {
      value = TandemPuppetParts.Lies(game, system);
    } else if Equals(what, "popup") {
      value = TandemTestPopup.Shown();
    } else if Equals(what, "phone") && Equals(arg, "open") {
      let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UI_ComDevice);
      value = IsDefined(board) && board.GetBool(GetAllBlackboardDefs().UI_ComDevice.ContactsActive) ? "yes" : "no";
    } else if Equals(what, "hour") {
      value = s"\((TandemWorld.GameSeconds(game) % 86400) / 3600)";
    } else if Equals(what, "stamina") {
      if IsDefined(player) {
        value = FloatToStringPrec(GameInstance.GetStatPoolsSystem(game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Stamina, true), 2);
      }
    } else if Equals(what, "world") {
      // "running", or "paused": asked from the frame while our tick stands
      // still (a stall, a menu), or the time system paused. A command sent
      // then ran on a world standing still: pair-car-gunfight's passenger
      // drew 2.6 s into a 4.7 s stall after its seat and never leaned out
      // (2026-12-21). `world sim`: the sim time's seconds, which stood
      // still on a guest's world whose tick ran and whose time system was
      // not paused, after pair-listen-guest (2026-12-22).
      if Equals(arg, "sim") {
        value = FloatToStringPrec(TandemClock.World(game), 2);
      } else {
        value = (system.CommandStill() || GameInstance.GetTimeSystem(game).IsPausedState()) ? "paused" : "running";
      }
    } else if Equals(what, "dilation") {
      value = GameInstance.GetTimeSystem(game).IsTimeDilationActive() ? "yes" : "no";
    } else if Equals(what, "item") && count > 3 {
      if IsDefined(player) {
        value = IntToString(TandemTestQuery.ItemCount(game, player, TDBID.Create(arg)));
      }
    } else if Equals(what, "money") {
      if IsDefined(player) {
        value = IntToString(GameInstance.GetTransactionSystem(game).GetItemQuantity(player, MarketSystem.Money()));
      }
    } else if Equals(what, "xp") || Equals(what, "cred") {
      let growth = IsDefined(player) ? PlayerDevelopmentSystem.GetData(player) : null;
      if IsDefined(growth) {
        value = IntToString(growth.TandemEarned(Equals(what, "xp") ? gamedataProficiencyType.Level : gamedataProficiencyType.StreetCred));
      }
    } else if Equals(what, "fact") && count > 3 {
      value = IntToString(GameInstance.GetQuestsSystem(game).GetFactStr(arg));
    } else if Equals(what, "journal") && count > 3 {
      value = TandemTestQuery.JournalState(game, arg, words[4]);
    } else if Equals(what, "position") {
      if IsDefined(player) {
        let at = player.GetWorldPosition();
        value = s"\(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2)) \(FloatToStringPrec(player.GetWorldYaw(), 1))";
      }
    } else if Equals(what, "busy") {
      // "workspot W tier T": our V held by a workspot (1: a stool, a bench,
      // a vehicle's seat) and its scene tier (2 and up: a conversation or
      // a scene holds it). A walk from either never moves V
      // (pair-vendors-apart 2026-12-22: teleported off the barman's stool).
      if IsDefined(player) {
        let spot = GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(player) ? 1 : 0;
        value = s"workspot \(spot) tier \(PlayerPuppet.GetSceneTier(player))";
      }
    } else if Equals(what, "selected") {
      // The dialogue option the cursor is on, 0 first across the hubs, as
      // "test choice" lists them (a scenario moves to an option by it).
      let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIInteractions);
      if IsDefined(board) {
        value = IntToString(board.GetInt(GetAllBlackboardDefs().UIInteractions.SelectedIndex));
      }
    } else if Equals(what, "vstate") {
      // V's vehicle state (gamePSMVehicle: 0 on foot, 3 a passenger, 2 and
      // 6 seated combat).
      value = IntToString(TandemAboard.State(game, player));
    } else if Equals(what, "drawn") {
      let players = system.PuppetPlayers();
      if ArraySize(players) > 0 && IsDefined(system.PuppetOf(players[0])) {
        value = TandemVisibility.IsHidden(game, players[0]) ? "hidden" : "shown";
      }
    } else if Equals(what, "mounted") {
      let who: ref<GameObject> = player;
      if Equals(arg, "puppet") {
        let players = system.PuppetPlayers();
        who = null;
        if ArraySize(players) > 0 {
          who = system.PuppetOf(players[0]);
        }
      } else if Equals(arg, "player") && count > 4 {
        who = system.PuppetOf(Cast<Uint32>(StringToInt(words[4], 0)));
      } else if count > 3 {
        who = null;
        value = "unknown";
      }
      if IsDefined(who) {
        value = TandemTestQuery.Mounted(game, who);
      }
    } else if Equals(what, "loose") {
      let whose: ref<GameObject> = player;
      if Equals(arg, "puppet") {
        let them = system.PuppetPlayers();
        whose = null;
        if ArraySize(them) > 0 {
          whose = system.PuppetOf(them[0]);
        }
      }
      if IsDefined(whose) {
        let all = whose.GetComponents();
        value = s"\(ArraySize(all)) \(TandemNative.LooseParts(whose))";
        TandemNative.Log(s"loose parts\(Equals(arg, "puppet") ? " (puppet)" : ""): \(TandemNative.LoosePartNames(whose))");
      }
    } else if Equals(what, "arms") {
      value = TandemArms.Report(system);
    } else if Equals(what, "hands") {
      value = TandemArms.HandsAt(system);
    } else if Equals(what, "held") {
      let holder: ref<GameObject> = player;
      if Equals(arg, "puppet") {
        let others = system.PuppetPlayers();
        holder = null;
        if ArraySize(others) > 0 {
          holder = system.PuppetOf(others[0]);
        }
      } else if Equals(arg, "player") && count > 4 {
        holder = system.PuppetOf(Cast<Uint32>(StringToInt(words[4], 0)));
      } else if count > 3 {
        holder = null;
        value = "unknown";
      }
      if IsDefined(holder) {
        value = TandemTestQuery.Held(holder);
      }
    } else if Equals(what, "clothes") {
      value = TandemClothesWatch.Query(system, arg);
    } else if Equals(what, "optics") {
      let optics = system.Optics();
      if IsDefined(optics) && Equals(arg, "head") {
        value = optics.QueryHead();
      } else if IsDefined(optics) && Equals(arg, "eyes") {
        value = optics.QueryEyes();
      }
    } else if Equals(what, "gaze") {
      // (Through a partner's optics, else the host's eyes: one picture.)
      let optics = system.Optics();
      let story = TandemStorySystem.Get(system.GetGameInstance());
      if IsDefined(optics) && optics.Gaze().On() {
        value = optics.Gaze().Query();
      } else if IsDefined(story) && IsDefined(story.Spectate()) {
        value = story.Spectate().Gaze().Query();
      }
    } else if Equals(what, "scanned") {
      value = TandemPartnerPanel.Scanned(system.GetGameInstance());
    } else if Equals(what, "scan") {
      value = TandemSeatHacks.Query(system);
    } else if Equals(what, "weapons") {
      let wheels = system.Wheels();
      if Equals(arg, "player") && count > 4 {
        value = IntToString(TandemWheels.SeatCombatOf(Cast<Uint32>(StringToInt(words[4], 0))));
      } else if IsDefined(wheels) {
        value = IntToString(wheels.SentMode());
      }
    } else if Equals(what, "npc") && count > 4 && Equals(words[4], "health") {
      let npcs = system.Npcs();
      if IsDefined(npcs) {
        let id = npcs.EntityOfNpc(Cast<Uint32>(StringToInt(arg, 0)));
        let npc = GameInstance.FindEntityByID(game, id) as GameObject;
        if EntityID.IsDefined(id) && IsDefined(npc) {
          value = TandemTestQuery.Health(game, npc);
        }
      }
    } else if Equals(what, "npc") && count > 4 && Equals(words[4], "hurt") {
      // (combat-shared-xp) The share of its health our V's hits took (Assists.reds).
      let owners = system.Npcs();
      let struck = IsDefined(owners) ? GameInstance.FindEntityByID(game, owners.EntityOfNpc(Cast<Uint32>(StringToInt(arg, 0)))) as NPCPuppet : null;
      if IsDefined(struck) {
        value = FloatToStringPrec(struck.tandemHurt, 1);
      }
    } else if Equals(what, "npc") && count > 4 && Equals(words[4], "bounty") {
      // (combat-shared-xp) The street cred the game drew for it (its Bounty).
      let sharers = system.Npcs();
      let worth = IsDefined(sharers) ? GameInstance.FindEntityByID(game, sharers.EntityOfNpc(Cast<Uint32>(StringToInt(arg, 0)))) as NPCPuppet : null;
      if IsDefined(worth) {
        let bounty = worth.GetBounty();
        value = IntToString(bounty.m_streetCredAmount);
      }
    } else if Equals(what, "npc") && count > 4 && Equals(words[4], "position") {
      let walkers = system.Npcs();
      let walker = IsDefined(walkers) ? GameInstance.FindEntityByID(game, walkers.EntityOfNpc(Cast<Uint32>(StringToInt(arg, 0)))) as GameObject : null;
      if IsDefined(walker) {
        let at = walker.GetWorldPosition();
        value = s"\(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2))";
      }
    } else if Equals(what, "combat") {
      // Our V's combat state, the one a quest's character combat condition
      // reads by default (isPlayer; research story.md §13.396).
      if IsDefined(player) {
        value = player.IsInCombat() ? "combat" : "calm";
      }
    } else if Equals(what, "npc") && count > 4 && Equals(words[4], "combat") {
      // One NPC's combat state here (a quest's condition on a named NPC).
      let fights = system.Npcs();
      if IsDefined(fights) {
        let puppet = GameInstance.FindEntityByID(game, fights.EntityOfNpc(Cast<Uint32>(StringToInt(arg, 0)))) as ScriptedPuppet;
        if IsDefined(puppet) {
          value = NPCPuppet.IsInCombat(puppet) ? "combat" : "calm";
        }
      }
    } else if Equals(what, "npc") && count > 4 && Equals(words[4], "outcome") {
      // Its body here: up, down, dead or none (Npcs.reds OutcomeOf).
      let shown = system.Npcs();
      if IsDefined(shown) {
        value = shown.OutcomeOf(Cast<Uint32>(StringToInt(arg, 0)));
      }
    } else if Equals(what, "threat") && Equals(arg, "puppet") {
      value = TandemThreats.PuppetThreat(game, system);
    } else if Equals(what, "car") && Equals(arg, "marks") {
      let hacks = TandemHacks.Get(game);
      if IsDefined(hacks) {
        value = hacks.CarMarks();
      }
    } else if Equals(what, "remote") {
      value = TandemRemoteView.Query(game, Equals(arg, "player") ? Cast<Uint32>(StringToUint64(words[4])) : 0u);
    } else if Equals(what, "car") && Equals(arg, "player") && count > 4 {
      // Player N's car: our copy (driven, or the last it left parked), or
      // our own (N our id).
      let wheels = system.Wheels();
      let body: ref<GameObject> = IsDefined(wheels) ? wheels.BodyOf(TandemWheels.CarOf(Cast<Uint32>(StringToUint64(words[4]))), system) : null;
      if IsDefined(body) {
        let at = body.GetWorldPosition();
        value = s"\(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2))";
      }
    } else if Equals(what, "car") && Equals(arg, "speed") && count > 4 {
      // The speed the engine reads of player N's car here (m/s): what a hit
      // on our V goes by.
      let wheels = system.Wheels();
      let body: ref<VehicleObject> = IsDefined(wheels) ? wheels.BodyOf(TandemWheels.CarOf(Cast<Uint32>(StringToUint64(words[4]))), system) as VehicleObject : null;
      if IsDefined(body) {
        value = FloatToStringPrec(Vector4.Length(body.GetLinearVelocity()), 2);
      }
    } else if Equals(what, "traffic") && count > 4 && Equals(words[4], "position") {
      let traffic = TandemTraffic.Of(game);
      let body = IsDefined(traffic) ? TandemTraffic.Body(game, traffic.BodyOf(Cast<Uint32>(StringToUint64(arg)))) : null;
      if IsDefined(body) {
        let at = body.GetWorldPosition();
        value = s"\(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2))";
      }
    } else if Equals(what, "device") && count > 4 {
      let devices = TandemDevices.Get(game);
      if IsDefined(devices) {
        value = devices.Query(arg, words[4]);
      }
    } else if Equals(what, "leftovers") {
      value = system.Leftovers().Query(arg);
    } else if Equals(what, "rider") {
      let rider = IsDefined(system.NpcsSync()) ? GameInstance.FindEntityByID(game, system.NpcsSync().ProxyEntity(Cast<Uint32>(StringToInt(arg, 0)))) as ScriptedPuppet : null;
      if IsDefined(rider) {
        value = count > 4 && Equals(words[4], "hidden") ? s"\(rider.tandemMeshesHidden)" : count > 4 && Equals(words[4], "saddle") ? FloatToStringPrec(TandemRiderProbe.Saddle(game, rider), 2) : FloatToStringPrec(Vector4.Distance(GetPlayer(game).GetWorldPosition(), rider.GetWorldPosition()), 1);
      }
    } else if Equals(what, "summons") {
      let summons = system.Summons();
      if IsDefined(summons) {
        value = summons.Query(system, arg);
      }
    } else if Equals(what, "paint") {
      let paints = system.Paint();
      if IsDefined(paints) && (count == 3 || Equals(arg, "puppet")) {
        value = paints.Query(system, Equals(arg, "puppet"));
      } else if IsDefined(paints) {
        value = "unknown";
      }
    } else if Equals(what, "attitude") {
      value = TandemTestQuery.Attitude(game, system, arg, words[4]);
    } else if Equals(what, "wanted") {
      let prevention = GameInstance.GetScriptableSystemsContainer(game).Get(n"PreventionSystem") as PreventionSystem;
      if IsDefined(prevention) {
        value = IntToString(Cast<Int32>(prevention.GetHeatStageAsInt()));
      }
    } else if Equals(what, "prompt") {
      let prompts = system.Prompts();
      let body: ref<GameObject>;
      if Equals(arg, "player") && count > 4 {
        body = system.PuppetOf(Cast<Uint32>(StringToInt(words[4], 0)));
      } else if Equals(arg, "npc") && count > 4 {
        body = GameInstance.FindEntityByID(game, system.ProxyOfNpc(Cast<Uint32>(StringToInt(words[4], 0)))) as GameObject;
      } else {
        let others = system.PuppetPlayers();
        if ArraySize(others) > 0 {
          body = system.PuppetOf(others[0]);
        }
      }
      if IsDefined(prompts) {
        value = prompts.StatusLine(body);
      }
    } else if Equals(what, "nameplate") {
      let presence = TandemPresenceSync.Of(game);
      let hud = IsDefined(presence) ? presence.Hud() : null;
      let part = Equals(arg, "player") ? "" : arg;
      let whose = Equals(arg, "player") ? words[4] : (Equals(words[4], "player") ? words[5] : "0");
      if IsDefined(hud) {
        value = hud.PlateQuery(Cast<Uint32>(StringToInt(whose, 0)), part);
      }
    } else if Equals(what, "prop") && count > 3 {
      value = TandemPropSync.Where(game, TandemObjects.EntityFromHex(TandemPropSync.HexOf(arg)), TandemPropSync.PartIn(arg));
    } else if Equals(what, "boss") {
      // Bosses.reds: bar, effects, spots, target, targets, phase, hits, health, state.
      let npcs = system.Npcs();
      value = IsDefined(npcs) ? npcs.Bosses().Query(arg) : "none";
    } else if Equals(what, "players") {
      value = TandemTestQuery.OtherPlayers();
    } else if Equals(what, "upload") {
      let pools = GameInstance.GetStatPoolsSystem(game);
      if IsDefined(player) && pools.IsStatPoolAdded(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.QuickHackUpload) {
        value = FloatToStringPrec(pools.GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.QuickHackUpload, true), 2);
      }
    } else {
      value = "unknown";
    }
    if Equals(value, "unknown") {
      TandemNative.Log(s"test query: unknown: \(asked) (health [points], health low, restrictions, item RECORD, money, fact NAME, journal PATH, position, mounted [player N | puppet], held [player N | puppet], weapons [player N], npc ID health|position|hurt|bounty, threat puppet, device KIND attitude|puppet|target|alarm|mark, car marks, paint [puppet], attitude group NAME | npc ID|fresh|nearest | fresh, wanted, players, upload, prompt [player N | npc N], nameplate [path|apart] [player N], prop HEX, boss bar|effects|spots|target|targets|phase|hits|health|state)");
      return;
    }
    TandemNative.Log(s"test query: \(asked) = \(value)");
  }

  // The human navmesh's walk from our V to the X Y Z of "test query walk X
  // Y Z" (Devices.reds WalkLength's call): its points, "|" apart.
  private static func Walk(game: GameInstance, command: String) -> String {
    let words = StrSplit(command, " ");
    let player = GetPlayer(game);
    if ArraySize(words) < 6 || !IsDefined(player) {
      return "none";
    }
    let x = words[3];
    let y = words[4];
    let z = words[5];
    let to = Vector4(StringToFloat(x), StringToFloat(y), StringToFloat(z), 1.0);
    let path = GameInstance.GetNavigationSystem(game).CalculatePathOnlyHumanNavmesh(player.GetWorldPosition(), to, NavGenAgentSize.Human, 1.0);
    if !IsDefined(path) {
      return "none";
    }
    let points = path.path;
    let out = "";
    for point in points {
      out += s"\(StrLen(out) > 0 ? "|" : "")\(FloatToStringPrec(point.X, 2)) \(FloatToStringPrec(point.Y, 2)) \(FloatToStringPrec(point.Z, 2))";
    }
    return StrLen(out) > 0 ? out : "none";
  }

  // What `holder` has in its hands, from the transaction system's slots,
  // and whether the game dual wields them: our V's weapon state machine
  // says so itself (the blackboard's IsDualWielding, set by its left hand's
  // equip state); a puppet has no such state, so the game's test of two
  // weapons in hand (GameObject.GetDualWieldWeaponNames: both there, both
  // tagged DualWield).
  private static func Held(holder: ref<GameObject>) -> String {
    let right = TandemWeapons.Held(holder, t"AttachmentSlots.WeaponRight");
    let left = TandemWeapons.Held(holder, t"AttachmentSlots.WeaponLeft");
    let dual = false;
    if holder.IsPlayer() {
      dual = GameObject.IsDualWielding(holder);
    } else {
      let first = TandemPresenceSync.WeaponOf(holder, false);
      let second = TandemPresenceSync.WeaponOf(holder, true);
      dual = IsDefined(first) && IsDefined(second) && first.WeaponHasTag(n"DualWield") && second.WeaponHasTag(n"DualWield");
    }
    let rightName = TDBID.IsValid(right) ? TandemNames.Of(right) : "none";
    let leftName = TDBID.IsValid(left) ? TandemNames.Of(left) : "none";
    return s"\(rightName) \(leftName) \(dual ? "dual" : "single")";
  }

  // The first puppet next to V: with a group, an NPC, or the count of
  // fresh NPCs (Attitudes.reds).
  private static func Attitude(game: GameInstance, system: ref<TandemSystem>, arg: String, which: String) -> String {
    let attitudes = system.Attitudes();
    let players = system.PuppetPlayers();
    if !IsDefined(attitudes) {
      return "none";
    }
    if Equals(arg, "fresh") {
      return attitudes.QueryFresh();
    }
    let body: ref<GameObject>;
    if ArraySize(players) > 0 {
      body = system.PuppetOf(players[0]);
    }
    if !IsDefined(body) || !IsDefined(body.GetAttitudeAgent()) || StrLen(which) == 0 {
      return "none";
    }
    if Equals(arg, "group") {
      return attitudes.QueryGroup(StringToName(which), body.GetAttitudeAgent().GetAttitudeGroup());
    }
    if !Equals(arg, "npc") {
      return "unknown";
    }
    let id = EntityID.FromHash(0ul);
    if Equals(which, "fresh") {
      id = attitudes.LastFresh();
    } else if Equals(which, "nearest") {
      let player = GetPlayer(game);
      let best = 3600.0;
      if IsDefined(player) {
        let around = player.GetNPCsAroundObject(60.0);
        for npc in around {
          let agent = npc.GetAttitudeAgent();
          let distance = Vector4.DistanceSquared(npc.GetWorldPosition(), player.GetWorldPosition());
          if IsDefined(agent) && !TandemAttitudes.IsOurs(agent.GetAttitudeGroup()) && distance < best {
            best = distance;
            id = npc.GetEntityID();
          }
        }
      }
    } else {
      let npcs = system.Npcs();
      if IsDefined(npcs) {
        id = npcs.EntityOfNpc(Cast<Uint32>(StringToInt(which, 0)));
      }
    }
    if !EntityID.IsDefined(id) {
      return "none";
    }
    return attitudes.QueryNpc(GameInstance.FindEntityByID(game, id) as GameObject, body);
  }

  private static func Health(game: GameInstance, object: ref<GameObject>) -> String {
    let id = Cast<StatsObjectID>(object.GetEntityID());
    let percent = GameInstance.GetStatPoolsSystem(game).GetStatPoolValue(id, gamedataStatPoolType.Health, true);
    return FloatToStringPrec(percent, 2);
  }

  // Every stack of the record, whatever its seed (a non-stackable item is a
  // stack of one per copy).
  private static func ItemCount(game: GameInstance, player: ref<GameObject>, record: TweakDBID) -> Int32 {
    let items: array<wref<gameItemData>>;
    let total = 0;
    if !GameInstance.GetTransactionSystem(game).GetItemList(player, items) {
      return 0;
    }
    for data in items {
      if IsDefined(data) && ItemID.GetTDBID(data.GetID()) == record {
        total += data.GetQuantity();
      }
    }
    return total;
  }

  // The path's entry of CLASS, else of the journal's base class or one of
  // the quest classes (GetEntryByString wants the entry's class).
  private static func JournalState(game: GameInstance, path: String, named: String) -> String {
    let journal = GameInstance.GetJournalManager(game);
    let classes: array<String>;
    if StrLen(named) > 0 {
      ArrayPush(classes, named);
    }
    ArrayPush(classes, "gameJournalEntry");
    ArrayPush(classes, "gameJournalQuest");
    ArrayPush(classes, "gameJournalQuestPhase");
    ArrayPush(classes, "gameJournalQuestObjective");
    ArrayPush(classes, "gameJournalQuestSubObjective");
    ArrayPush(classes, "gameJournalPhoneMessage");
    ArrayPush(classes, "gameJournalOnscreen");
    for name in classes {
      let entry = journal.GetEntryByString(path, name);
      if IsDefined(entry) {
        let state = journal.GetEntryState(entry);
        return EnumValueToString("gameJournalEntryState", Cast<Int64>(EnumInt(state)));
      }
    }
    return "none";
  }

  private static func Mounted(game: GameInstance, who: ref<GameObject>) -> String {
    let info = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(who);
    let car = info.parentId;
    if !EntityID.IsDefined(car) {
      return "none";
    }
    let vehicle = GameInstance.FindEntityByID(game, car) as VehicleObject;
    let record = IsDefined(vehicle) ? TandemNames.Of(vehicle.GetRecordID()) : "unknown-record";
    let slot = info.slotId.id;
    return s"\(record) \(NameToString(slot)) \(EntityID.GetHash(car))";
  }
}

// The game's tutorial popup on screen (`test query popup`).
public abstract class TandemTestPopup {
  public static func Shown() -> String {
    let panel: wref<TutorialPopupDisplayController> = null;
    for layer in GameInstance.GetInkSystem().GetLayers() {
      for controller in layer.GetGameControllers() {
        let popup = controller as TutorialPopupGameController;
        if IsDefined(popup) && !IsDefined(panel) {
          panel = TandemTestPopup.Drawn(popup.GetRootWidget(), 8);
        }
      }
      // A layer that does not list it: its widgets are looked through.
      if !IsDefined(panel) && Equals(layer.GetLayerName(), n"inkGameNotificationsLayer") {
        panel = TandemTestPopup.Drawn(layer.GetVirtualWindow(), 16);
      }
    }
    if !IsDefined(panel) {
      return "hidden";
    }
    let widget = panel.GetRootWidget();
    let from = WidgetUtils.LocalToGlobal(widget, Vector2(0.0, 0.0));
    let to = WidgetUtils.LocalToGlobal(widget, widget.GetDesiredSize());
    return s"shown \(RoundF(from.X)) \(RoundF(from.Y)) \(RoundF(to.X)) \(RoundF(to.Y)): \(panel.TandemTitle())";
  }

  // The popup's panel at or under a widget, it and every widget over it
  // visible and not faded out; nothing otherwise.
  public static func Drawn(widget: wref<inkWidget>, depth: Int32) -> wref<TutorialPopupDisplayController> {
    if !IsDefined(widget) || !widget.IsVisible() || widget.GetOpacity() <= 0.0 {
      return null;
    }
    let panel = widget.GetController() as TutorialPopupDisplayController;
    let parent = widget as inkCompoundWidget;
    if IsDefined(panel) || !IsDefined(parent) || depth <= 0 {
      return panel;
    }
    let i = 0;
    while i < parent.GetNumChildren() {
      let found = TandemTestPopup.Drawn(parent.GetWidgetByIndex(i), depth - 1);
      if IsDefined(found) {
        return found;
      }
      i += 1;
    }
    return null;
  }
}

@addMethod(TutorialPopupDisplayController)
public final func TandemTitle() -> String {
  return inkTextRef.GetText(this.m_title);
}

// (test) All the experience of `type` our V ever earned: a level's own count
// starts again at 0 (AddExperience), so what each level it passed took, by the
// game's own curve (GetExperienceForNextLevel), and what it has in this one.
@addMethod(PlayerDevelopmentData)
public final func TandemEarned(type: gamedataProficiencyType) -> Int32 {
  let curves = n"None";
  let column = n"None";
  this.GetProficiencyExpCurveNames(type, curves, column);
  let stats = GameInstance.GetStatsDataSystem(this.m_owner.GetGame());
  let earned = this.GetCurrentLevelProficiencyExp(type);
  let level = this.GetProficiencyLevel(type);
  while level > 1 {
    earned += Cast<Int32>(stats.GetValueFromCurve(curves, Cast<Float>(level), column));
    level -= 1;
  }
  return earned;
}
