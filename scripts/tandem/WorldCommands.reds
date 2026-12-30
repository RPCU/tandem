// The world's test commands in a session (tried by TandemSystem.RunCommand
// after the probes): the NPCs, the street's vehicles, the police, the
// puppets' attitudes, hits, hacks, breaches, turrets, glass, props,
// takedowns; and the bosses' (first of all, solo too). Out of System.reds,
// so that a change here re-runs only the scenarios that send them
// (tools/scenario-inputs.py).
public abstract class TandemWorldCommands {
  // (test, record-drain) "npc hostile weapons": standing test NPCs and their
  // guns, each gun watched.
  // script logic: (test) a report line of a test command, no rule of play
  private static func HostileWeapons(system: ref<TandemSystem>) -> Void {
    let transactions = GameInstance.GetTransactionSystem(system.GetGameInstance());
    let standing = 0;
    let held = "";
    for id in system.m_testNpcs {
      let npc = GameInstance.GetDynamicEntitySystem().GetEntity(id) as ScriptedPuppet;
      if IsDefined(npc) && !npc.IsDead() && !ScriptedPuppet.IsDefeated(npc) {
        standing += 1;
        let item = transactions.GetItemInSlot(npc, t"AttachmentSlots.WeaponRight");
        let record = TDBID.None();
        if IsDefined(item) {
          record = ItemID.GetTDBID(item.GetItemID());
          TandemNative.WatchRecord(record);
        }
        held += s" \(IsDefined(item) ? TandemNames.Of(record) : "nothing")";
      }
    }
    // The gun each target's TargetShootComponent last took (vanilla's
    // HandleBeingShot on V, ours too on a puppet: TandemShouldHitAsPlayer):
    // read as its id, no reference taken.
    let player = GetPlayer(system.GetGameInstance());
    let shot = IsDefined(player.GetTargetShootComponent()) ? TandemNames.Of(player.GetTargetShootComponent().TandemLastShotWeapon()) : "no component";
    let shots = s"; our V last shot with \(shot)";
    for puppet in system.m_puppets {
      let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
      if IsDefined(body) && IsDefined(body.GetTargetShootComponent()) {
        shots += s"; player \(puppet.player)'s puppet last shot with \(TandemNames.Of(body.GetTargetShootComponent().TandemLastShotWeapon()))";
      }
    }
    TandemNative.Log(s"npc hostile weapons: \(standing) of \(ArraySize(system.m_testNpcs)) standing, holding:\(held)\(shots)");
  }

  // (test, record-drain) "npc hostile wake [puppets]": each standing test
  // NPC turned to face our V (or the first puppet) and given it as a threat
  // (TargetTrackingExtension.InjectThreat, as Police.reds does): spawned
  // with our V's facing, they stood with their backs to it and never looked
  // round (record-drain 2026-12-24 02:26, no combat target in 30 s).
  // script logic: (test) a test command's loop, no rule of play
  private static func HostileWake(system: ref<TandemSystem>, toPuppets: Bool) -> Void {
    let target: ref<GameObject> = GetPlayer(system.GetGameInstance());
    let named = "our V";
    if toPuppets {
      target = null;
      let puppets = system.m_puppets;
      for puppet in puppets {
        let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
        if !IsDefined(target) && IsDefined(body) {
          target = body;
          named = s"player \(puppet.player)'s puppet";
        }
      }
    }
    if !IsDefined(target) {
      TandemNative.Log("npc hostile wake: no target");
      return;
    }
    let to = target.GetWorldPosition();
    let woken = 0;
    for id in system.m_testNpcs {
      let npc = GameInstance.GetDynamicEntitySystem().GetEntity(id) as NPCPuppet;
      if IsDefined(npc) && !npc.IsDead() && !ScriptedPuppet.IsDefeated(npc) {
        let at = npc.GetWorldPosition();
        GameInstance.GetTeleportationFacility(system.GetGameInstance()).Teleport(npc, at, Vector4.ToRotation(Vector4.Normalize2D(to - at)));
        TargetTrackingExtension.InjectThreat(npc, target);
        woken += 1;
      }
    }
    TandemNative.Log(s"npc hostile wake: \(woken) of \(ArraySize(system.m_testNpcs)) turned to \(named), told of it");
  }

  // (test, record-drain) "npc hostile arm [RECORD …]": each standing test
  // NPC in turn given one of the guns (without RECORDs: Pulsar Neon,
  // Lexington, Yukimura, Overture Kerry) in its right hand, each watched: gangers
  // firing different guns at one target rewrite its TargetShootComponent's
  // record (the host crash of 2026-12-23: research re.md §13.406). A RECORD
  // "-" leaves that NPC the gun it spawned with; "!RECORD" gives RECORD and
  // takes every other weapon it carries (TakeOtherGuns).
  // script logic: (test) a test command's loop, no rule of play
  private static func HostileArm(system: ref<TandemSystem>, asked: String) -> Void {
    let names = StrLen(asked) > 0 ? StrSplit(asked, " ") : ["Items.Preset_Pulsar_Neon", "Items.Preset_Lexington_Default", "Items.Preset_Yukimura_Default", "Items.Preset_Overture_Kerry"];
    let armed = 0;
    let standing = 0;
    let taken = 0;
    let given = "";
    for id in system.m_testNpcs {
      let npc = GameInstance.GetDynamicEntitySystem().GetEntity(id) as ScriptedPuppet;
      if IsDefined(npc) && !npc.IsDead() && !ScriptedPuppet.IsDefeated(npc) {
        let name = names[standing % ArraySize(names)];
        if Equals(name, "-") {
          given += " -";
        } else {
          let only = StrBeginsWith(name, "!");
          let gun = TDBID.Create(only ? StrAfterFirst(name, "!") : name);
          TandemNative.WatchRecord(gun);
          if TandemWeapons.Hold(npc, t"AttachmentSlots.WeaponRight", gun) {
            armed += 1;
          }
          if only {
            taken += TandemWorldCommands.TakeOtherGuns(npc, gun);
          }
          given += s" \(TandemNames.Of(gun))";
        }
        standing += 1;
      }
    }
    TandemNative.Log(s"npc hostile arm: \(armed) of \(standing) standing given:\(given); \(taken) other weapon(s) taken");
  }

  // (test, record-drain) The weapons `npc` carries other than `keep` taken
  // from it, worn or not: its AI then has nothing to change back to (the
  // game equips an NPC's primary only from what it holds:
  // AIActionTransactionSystem.GetEquipment asks HasItem; a holder of Pulsar
  // Neon changed back to its own Saratoga 20 times in 11 minutes,
  // 2026-12-24). How many were taken.
  // script logic: (test) a test command's loop, no rule of play
  private static func TakeOtherGuns(npc: ref<ScriptedPuppet>, keep: TweakDBID) -> Int32 {
    let transactions = GameInstance.GetTransactionSystem(npc.GetGame());
    let items: array<wref<gameItemData>>; // assigned on every path
    transactions.GetItemList(npc, items);
    let taken = 0;
    for data in items {
      if IsDefined(data) {
        let id = data.GetID();
        if RPGManager.IsItemWeapon(id) && ItemID.GetTDBID(id) != keep {
          transactions.RemoveItemFromAnySlot(npc, id);
          if transactions.RemoveItem(npc, id, data.GetQuantity()) {
            taken += 1;
          }
        }
      }
    }
    return taken;
  }

  // (test, record-drain) "npc hostile kill [N]": N standing test NPCs (all
  // of them without N) killed by our V as a lethal hit kills, each
  // dropping its gun; the bodies stay until "npc hostile clear".
  // script logic: (test) a test command's loop, no rule of play
  private static func HostileKill(system: ref<TandemSystem>, most: Int32) -> Void {
    let player = GetPlayer(system.GetGameInstance());
    let killed = 0;
    let standing = 0;
    for id in system.m_testNpcs {
      let npc = GameInstance.GetDynamicEntitySystem().GetEntity(id) as ScriptedPuppet;
      if IsDefined(npc) && !npc.IsDead() && !ScriptedPuppet.IsDefeated(npc) {
        if most <= 0 || killed < most {
          npc.Kill(player, false, false);
          killed += 1;
        } else {
          standing += 1;
        }
      }
    }
    TandemNative.Log(s"npc hostile kill: \(killed) killed, \(standing) standing");
  }

  // (test, combat-shared-xp) "npc hostile hurt N": our V hits each standing
  // test NPC for N physical, through the damage pipeline as a real hit goes
  // ("npc punch" is for another game's).
  // script logic: (test) a test command, no rule of play
  private static func HostileHurt(system: ref<TandemSystem>, amount: Float) -> Void {
    let player = GetPlayer(system.GetGameInstance());
    let context: AttackInitContext;
    context.record = TweakDBInterface.GetAttackRecord(t"Attacks.VehicleImpact");
    context.instigator = player;
    context.source = player;
    let struck = 0;
    for id in system.m_testNpcs {
      let npc = GameInstance.GetDynamicEntitySystem().GetEntity(id) as ScriptedPuppet;
      if IsDefined(npc) && !npc.IsDead() && !ScriptedPuppet.IsDefeated(npc) {
        let hit = new gameHitEvent();
        hit.target = npc;
        hit.attackData = new AttackData();
        hit.attackData.SetSource(player);
        hit.attackData.SetInstigator(player);
        hit.attackData.SetAttackDefinition(IAttack.Create(context));
        hit.attackComputed = new gameAttackComputed();
        hit.attackComputed.SetAttackValue(amount, gamedataDamageType.Physical);
        GameInstance.GetDamageSystem(system.GetGameInstance()).QueueHitEvent(hit, npc);
        struck += 1;
      }
    }
    TandemNative.Log(s"npc hostile hurt: our V hits \(struck) for \(amount)");
  }

  // (test, pair-enemy-damage) "npc hostile blast [puppet]": the first
  // standing test NPC's frag grenade goes off at our V, or at the first
  // partner's puppet: a blast of an enemy, with no weapon.
  // script logic: (test) a test command, no rule of play
  private static func HostileBlast(system: ref<TandemSystem>, puppet: Bool) -> Void {
    let game = system.GetGameInstance();
    let target: ref<GameObject> = GetPlayer(game);
    if puppet {
      let puppets = system.PuppetPlayers();
      target = ArraySize(puppets) > 0 ? system.PuppetOf(puppets[0]) : null;
    }
    for id in system.m_testNpcs {
      let npc = GameInstance.GetDynamicEntitySystem().GetEntity(id) as ScriptedPuppet;
      if IsDefined(npc) && IsDefined(target) && !npc.IsDead() && !ScriptedPuppet.IsDefeated(npc) {
        let flags: array<SHitFlag>;
        let attack = RPGManager.PrepareGameEffectAttack(game, npc, npc, t"Attacks.FragGrenade", target.GetWorldPosition(), flags);
        let started = IsDefined(attack) && attack.StartAttack();
        TandemNative.Log(s"npc hostile blast: at \(puppet ? "the partner's puppet" : "our V"), started \(started)");
        return;
      }
    }
    TandemNative.Log("npc hostile blast: no test NPC standing, or nobody to hit");
  }

  // (test, npcs-burn-alone) "npc hostile burn": a hit of the first standing
  // test NPC's incendiary grenade on our V, 30 physical, put in the game's
  // damage pipeline: alone, everything after it is the game's own.
  private static func HostileBurn(system: ref<TandemSystem>, attack: TweakDBID) -> Void {
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    for id in system.m_testNpcs {
      let npc = GameInstance.GetDynamicEntitySystem().GetEntity(id) as ScriptedPuppet;
      if IsDefined(npc) && !npc.IsDead() {
        let context: AttackInitContext;
        context.record = TweakDBInterface.GetAttackRecord(attack);
        context.instigator = npc;
        context.source = npc;
        let hit = new gameHitEvent();
        hit.target = player;
        hit.hitPosition = player.GetWorldPosition();
        hit.attackData = new AttackData();
        hit.attackData.SetAttackDefinition(IAttack.Create(context));
        hit.attackData.SetInstigator(npc);
        hit.attackData.SetSource(npc);
        hit.attackData.SetAttackType(gamedataAttackType.Explosion);
        hit.attackData.SetAttackPosition(player.GetWorldPosition());
        hit.attackData.AddFlag(hitFlag.FriendlyFire, n"tandem_test");
        hit.attackComputed = new gameAttackComputed();
        hit.attackComputed.SetAttackValue(30.0, gamedataDamageType.Physical);
        GameInstance.GetDamageSystem(game).QueueHitEvent(hit, player);
        TandemNative.Log(s"npc hostile burn: \(TandemNames.Of(npc.GetRecordID())) sets our V on fire");
        return;
      }
    }
    TandemNative.Log("npc hostile burn: no test NPC standing");
  }

  public static func Command(system: ref<TandemSystem>, command: String) -> Bool {
    if Equals(command, "test reload") {
      // (test) our last save loaded again: a test game never saves (saves =
      // off), so what the trip home gave lives only in memory, and the next
      // scenario's join would take it as our V's (hostworld-leave).
      TandemNative.Log("test reload: loading our last save");
      GameInstance.GetSystemRequestsHandler().LoadLastCheckpoint(true);
    } else if Equals(command, "npc count") {
      TandemNative.Log(s"npcs shared: \(IsDefined(system.m_npcs) ? system.m_npcs.Count() : 0), own hidden: \(IsDefined(system.m_npcs) ? system.m_npcs.Hidden() : 0), in the session's record: \(IsDefined(system.m_npcs) ? system.m_npcs.SharedCount() : 0) (\(IsDefined(system.m_npcs) ? system.m_npcs.SharedListed() : 0) listed), ours \(IsDefined(system.m_npcs) ? system.m_npcs.OwnedCount() : 0), proxies \(IsDefined(system.m_npcs) ? system.m_npcs.ProxyCount() : 0)");
    } else if StrBeginsWith(command, "wheels") {
      // (test, Wheels.reds) "wheels": vehicle combat as we have it; "wheels
      // shoot": our shot on the first remote car copy; "wheels gun": our V
      // on the gun of the first remote car copy.
      if IsDefined(system.m_wheels) {
        system.m_wheels.Command(command, system);
      }
    } else if Equals(command, "street count") {
      // (test) the world vehicles shared in the session, as we have them.
      TandemNative.Log(s"street \(IsDefined(system.m_traffic) ? system.m_traffic.Report() : "count: no vehicles"); \(system.Moves().MoveReport())");
    } else if Equals(command, "vehicle moves") {
      // (test) how the vehicles other games run were moved here.
      TandemNative.Log(s"vehicle \(system.Moves().MoveReport())");
    } else if Equals(command, "street list") {
      // (test) every shared vehicle as we have it, to compare two games.
      if IsDefined(system.m_traffic) {
        system.m_traffic.ListReport();
      }
    } else if Equals(command, "street leave untracked") {
      // (test) every spawned vehicle body off our lists, left by an older
      // build in this world, left over to go once settled and out of sight.
      if IsDefined(system.m_traffic) {
        system.m_traffic.LeaveUntracked();
      }
    } else if StrBeginsWith(command, "street join ") {
      // (test, JoinProbe.reds) a standing car sent into the traffic.
      TandemJoinProbe.Command(system.GetGameInstance(), command);
    } else if Equals(command, "street lanes") {
      // (test) our driven traffic round our V, and what stopped for whom.
      if IsDefined(system.m_traffic) {
        system.m_traffic.LanesReport();
      }
    } else if Equals(command, "npc parity") || Equals(command, "npc list") || Equals(command, "npc placed") || StrBeginsWith(command, "npc sense ") || StrBeginsWith(command, "npc seats ") || StrBeginsWith(command, "npc hide ") || Equals(command, "npc riders") || Equals(command, "npc riders near") || StrBeginsWith(command, "npc rider ") {
      // (test) "npc parity": how far each NPC we run is in detecting each V
      // (ours against the puppets'); "npc sense player|npc": the puppets'
      // visible object as a player's, or as the NPC body's (the default);
      // "npc list": every NPC as we have it (tools/npc-compare.py);
      // "npc placed": the placed ones by entry and member id.
      if IsDefined(system.m_npcs) {
        system.m_npcs.SenseCommand(command, system);
      }
    } else if StrBeginsWith(command, "police") {
      // (test) "police report", "police heat N" (our V wanted at N stars,
      // the quests' own way), "police calm", "police deed|saw|call NPC"
      // (Police.reds DeedCommand).
      if IsDefined(system.m_police) {
        system.m_police.Command(command, system);
      }
    } else if Equals(command, "npc scale") {
      // (test) enemy scaling (Scaling.reds): the rule, and each NPC we
      // scale or show, with its health, poise, armour and thresholds.
      if IsDefined(system.m_npcs) {
        system.m_npcs.Scaling().Report();
      } else {
        TandemNative.Log("scaling: no NPCs (not in a world)");
      }
    } else if Equals(command, "stealth scale") {
      // (test) stealth scaling (StealthScaling.reds): the rule, the
      // session's count, each V's visible object as our NPCs see it.
      let stealth = system.Stealth();
      let player = GetPlayer(system.GetGameInstance());
      if IsDefined(stealth) && IsDefined(player) {
        stealth.Scaling().Report(player, system, system.You());
      } else {
        TandemNative.Log("stealth scale: no session");
      }
    } else if StrBeginsWith(command, "npc threats") {
      // (test) whom our NPCs attack (Threats.reds): "npc threats",
      // "npc threats npc|player", "npc threats spawn".
      TandemThreats.Command(system.GetGameInstance(), system, command);
    } else if Equals(command, "npc anims") {
      TandemNative.Log(s"npc \(IsDefined(system.m_npcs) ? system.m_npcs.AnimsReport() : "anims: no session")");
    } else if StrBeginsWith(command, "npc seek") {
      // (test) "npc seek [RANGE]": the nearest NPC in a workspot within
      // RANGE m (150), V moved within sharing range of it.
      let range = StrLen(command) > 9 ? StringToFloat(StrAfterFirst(command, "seek ")) : 150.0;
      if IsDefined(system.m_npcs) {
        system.m_npcs.SeekWorkspot(range > 0.0 ? range : 150.0);
      }
    } else if Equals(command, "proxy clear") {
      for test in system.m_proxyTests {
        TandemEntities.Delete(test.id);
      }
      ArrayClear(system.m_proxyTests);
    } else if StrBeginsWith(command, "proxy test") {
      let record = StrLen(command) > 11 ? StrAfterFirst(StrAfterFirst(command, " "), " ") : "Character.kab_tyger_claws_biker1_ranged1_saratoga_ma";
      let player = GetPlayer(system.GetGameInstance());
      let forward = player.GetWorldForward();
      let spec = new DynamicEntitySpec();
      spec.recordID = TDBID.Create(record);
      spec.position = player.GetWorldPosition();
      spec.position.X += forward.X * 8.0;
      spec.position.Y += forward.Y * 8.0;
      spec.orientation = player.GetWorldOrientation();
      spec.alwaysSpawned = true;
      spec.persistState = false;
      spec.persistSpawn = false;
      spec.spawnInView = true;
      spec.active = true;
      ArrayPush(spec.tags, n"Tandem.Proxy");
      let test = new TandemProxyTest();
      test.id = TandemEntities.Create(spec);
      test.since = system.Now();
      ArrayPush(system.m_proxyTests, test);
      TandemNative.Log(s"proxy test: \(record) spawning (\(EntityID.IsDefined(test.id)))");
    } else if StrBeginsWith(command, "npcs") {
      // (measure) the NPCs around V and how they are named: a placed NPC
      // should have the same static id in every game (ARCHITECTURE, identity).
      let player = GetPlayer(system.GetGameInstance());
      let range = 40.0;
      if StrLen(command) > 5 {
        let text = StrAfterFirst(command, " ");
        range = StringToFloat(text, 40.0);
      }
      let npcs = player.GetNPCsAroundObject(range);
      TandemNative.Log(s"npcs: \(ArraySize(npcs)) within \(range) m");
      for npc in npcs {
        let id = npc.GetEntityID();
        let at = npc.GetWorldPosition();
        TandemNative.Log(s"npcs: \(EntityID.ToDebugStringDecimal(id)) static \(EntityID.IsStatic(id)) \(TandemNames.Of(npc.GetRecordID())) \(NameToString(npc.GetCurrentAppearanceName())) at (\(at.X), \(at.Y), \(at.Z))");
      }
    } else if StrBeginsWith(command, "loot") {
      TandemLoot.Command(system.GetGameInstance(), command);
    } else if Equals(command, "puppet attitude") {
      system.ReportAttitudes();
    } else if StrBeginsWith(command, "npc attitude") {
      // (test) "npc attitude hostile|neutral|report" (Attitudes.reds).
      if IsDefined(system.m_attitudes) {
        system.m_attitudes.Command(command, system);
      }
    } else if Equals(command, "puppet relations") {
      // (test) whether the engine took the declared relations, again.
      if IsDefined(system.m_attitudes) {
        TandemNative.Log(system.m_attitudes.Declared());
      }
    } else if StrBeginsWith(command, "puppet group") {
      // (test) the puppets' attitude group, now and for those to come
      // ("puppet group" alone: each its own again).
      system.m_puppetGroup = StrLen(command) > 13 ? StringToName(StrAfterFirst(command, "group ")) : n"";
      for puppet in system.m_puppets {
        puppet.grouped = false;
        system.Group(puppet);
      }
      TandemNative.Log(s"puppet group: \(IsNameValid(system.m_puppetGroup) ? NameToString(system.m_puppetGroup) : "their own")");
    } else if StrBeginsWith(command, "npc bodies hold ") {
      // (test, pair-armed-leave) "npc bodies hold S": each character's body of
      // ours waits S seconds before it is deleted, hidden as for a busy scene
      // (a wait is a frame or two in play: no time for a picture). 0: off, as
      // after every test reset.
      let hold = StringToFloat(StrAfterFirst(command, "hold "), 0.0);
      TandemWheels.HoldBodies(hold);
      TandemNative.Log(s"npc bodies hold: \(hold) s");
    } else if Equals(command, "npc spawn clear") {
      // (test) the "npc spawn" gangers gone ("npc hostile clear" leaves
      // them): a ganger of an earlier step that fights on takes the next
      // step's place (pair-aggro's hooligan, 5.9 m from our V, the target
      // of its pilot instead of the hostiles 12 m off; pair-arms' takedown
      // ganger shot the partner through its MaxTac round, 2026-12-06).
      let ids = GameInstance.GetDynamicEntitySystem().GetTaggedIDs(n"Tandem.Test");
      let gone = 0;
      for id in ids {
        if !ArrayContains(system.m_testNpcs, id) {
          TandemEntities.Delete(id);
          gone += 1;
        }
      }
      TandemNative.Log(s"npc spawn clear: \(gone) test body(ies) deleted");
    } else if StrBeginsWith(command, "npc spawn") {
      // (test) "npc spawn [N]": N gangers (3) standing 6 m ahead, 2 m apart,
      // brain on, left as they are: NPCs to share when the street is empty
      // (rain, night), for recordings and takedown tests.
      // "npc spawn N RECORD": that character instead (6th Street's are
      // neutral to V at the test field: pair-aggro's first-attack case).
      let spawnArgs = StrLen(command) > 10 ? StrAfterFirst(command, "spawn ") : "";
      let count = StrLen(spawnArgs) > 0 ? StringToInt(StrContains(spawnArgs, " ") ? StrBeforeFirst(spawnArgs, " ") : spawnArgs, 3) : 3;
      let spawnRecord = StrContains(spawnArgs, " ") ? TDBID.Create(StrAfterFirst(spawnArgs, " ")) : t"Character.kab_tyger_claws_biker1_ranged1_saratoga_ma";
      let spawner = GetPlayer(system.GetGameInstance());
      let ahead = spawner.GetWorldForward();
      let side = spawner.GetWorldRight();
      let n = 0;
      while n < count {
        let offset = (Cast<Float>(n) - Cast<Float>(count - 1) * 0.5) * 2.0;
        let spec = new DynamicEntitySpec();
        spec.recordID = spawnRecord;
        spec.position = spawner.GetWorldPosition();
        spec.position.X += ahead.X * 6.0 + side.X * offset;
        spec.position.Y += ahead.Y * 6.0 + side.Y * offset;
        spec.orientation = spawner.GetWorldOrientation();
        spec.alwaysSpawned = true;
        spec.persistState = false;
        spec.persistSpawn = false;
        spec.spawnInView = true;
        spec.active = true;
        ArrayPush(spec.tags, n"Tandem.Test");
        TandemEntities.Create(spec);
        n += 1;
      }
      TandemNative.Log(s"npc spawn: \(count) gangers ahead");
    } else if Equals(command, "npc hostile immortal") {
      // (test) every test NPC kept from dying (its health stops at 1): a
      // target that fights on under fire (pair-shot-shape).
      let gods = GameInstance.GetGodModeSystem(system.GetGameInstance());
      for id in system.m_testNpcs {
        gods.AddGodMode(id, gameGodModeType.Immortal, n"TandemTest");
      }
      TandemNative.Log(s"npc hostile immortal: \(ArraySize(system.m_testNpcs)) test NPC(s)");
    } else if StrBeginsWith(command, "npc hostile blast") {
      TandemWorldCommands.HostileBlast(system, Equals(command, "npc hostile blast puppet"));
    } else if StrBeginsWith(command, "npc hostile burn") {
      // (test, npcs-burn-alone) "npc hostile burn [NUMBER]": the first one's
      // incendiary grenade hits our V, or the attack whose TweakDB id is NUMBER.
      TandemWorldCommands.HostileBurn(system, StrLen(command) > 17 ? TDBID.FromNumber(StringToUint64(StrAfterFirst(command, "burn "), 0ul)) : t"Attacks.IncendiaryGrenade");
    } else if Equals(command, "npc hostile weapons") {
      // (test, record-drain) how many test NPCs still stand, and the gun in
      // each one's right hand, each watched by the record watch (a test
      // game's TweakDB counts, engine/record_watch.hpp).
      TandemWorldCommands.HostileWeapons(system);
    } else if StrBeginsWith(command, "npc hostile arm") {
      // (test, record-drain) "npc hostile arm [RECORD …]": different guns.
      TandemWorldCommands.HostileArm(system, StrLen(command) > 16 ? StrAfterFirst(command, "arm ") : "");
    } else if StrBeginsWith(command, "npc hostile wake") {
      // (test, record-drain) "npc hostile wake [puppets]": each turned to its target, which it is told of.
      TandemWorldCommands.HostileWake(system, StrContains(command, "puppets"));
    } else if StrBeginsWith(command, "npc hostile hurt ") {
      // (test, combat-shared-xp) "npc hostile hurt N": our V's hit of N.
      TandemWorldCommands.HostileHurt(system, StringToFloat(StrAfterFirst(command, "hurt "), 0.0));
    } else if StrBeginsWith(command, "npc hostile kill") {
      // (test, record-drain) "npc hostile kill [N]": guns dropped by deaths.
      TandemWorldCommands.HostileKill(system, StrLen(command) > 17 ? StringToInt(StrAfterFirst(command, "kill "), 0) : 0);
    } else if StrBeginsWith(command, "record watch ") {
      // (test) "record watch RECORD": one more record for the record watch.
      let watched = TDBID.Create(StrAfterFirst(command, "watch "));
      TandemNative.Log(s"record watch: \(TandemNames.Of(watched)): \(TandemNative.WatchRecord(watched))");
    } else if Equals(command, "npc hostile open") {
      // (test) every test NPC fights in the open: its CanUseCovers stat
      // at 0, the stat the AI's cover ability is gated on (vanilla's
      // PassiveCoverSelectionConditions listens to it). Its cover behind a
      // container hid the ganger from the partner's shots (pair-shot-shape).
      let stats = GameInstance.GetStatsSystem(system.GetGameInstance());
      let open = 0;
      for id in system.m_testNpcs {
        let statsId = Cast<StatsObjectID>(id);
        stats.AddModifier(statsId, RPGManager.CreateStatModifier(gamedataStatType.CanUseCovers, gameStatModifierType.Multiplier, 0.0));
        if stats.GetStatValue(statsId, gamedataStatType.CanUseCovers) == 0.0 {
          open += 1;
        }
      }
      TandemNative.Log(s"npc hostile open: \(open) of \(ArraySize(system.m_testNpcs)) test NPC(s) use no cover");
    } else if StrBeginsWith(command, "npc hostile") && !Equals(command, "npc hostile clear") {
      // (test) a hostile ganger 12 m ahead, brain on: does it see, target
      // and shoot a remote player's puppet? (milestone 5) "npc hostile
      // puppets": neutral to our V, hostile to the puppets only. "… in
      // sight": 12 m off where nothing static stands between our V and it
      // (InSight), not straight ahead: a car parked against a container
      // hid the ganger from the seat's shots (pair-car-gunfight).
      // "npc hostile puppets late": a puppet that comes after the NPC was
      // set up is left to the reports (npcs-shoot-puppet-late).
      // "npc hostile unaware …": hostile to our V alone, and told of nobody:
      // it finds our V with its own eyes. Any other is given every puppet as a
      // threat at its spawn and at each report, and fights the partner before
      // it has looked at our V (pair-noticed, 2026-12-26).
      // "… standing [RANGE]": RANGE m (12) ahead and 3 m to the right, or as
      // near that as the ground allows, facing our V, told to hold its
      // position as the game tells its road blocks' police: it fights, it
      // does not walk (pair-seat-hacks).
      let standing = StrContains(command, " standing");
      let range = StrContains(command, " standing ") ? MaxF(5.0, StringToFloat(StrAfterFirst(command, " standing "), 12.0)) : 12.0;
      let inSight = StrContains(command, " in sight");
      let asked = standing ? StrBeforeFirst(command, " standing") : inSight ? StrBeforeFirst(command, " in sight") : command;
      system.m_hostileStands = standing;
      system.m_hostileLate = Equals(asked, "npc hostile puppets late");
      if system.m_hostileLate {
        asked = "npc hostile puppets";
      }
      system.m_hostileUnaware = Equals(asked, "npc hostile unaware");
      if system.m_hostileUnaware {
        asked = "npc hostile";
      }
      system.m_hostileToV = !Equals(asked, "npc hostile puppets");
      let record = StrLen(asked) > 12 && system.m_hostileToV ? StrAfterFirst(asked, "hostile ") : "Character.kab_tyger_claws_biker1_ranged1_saratoga_ma";
      let player = GetPlayer(system.GetGameInstance());
      let forward = player.GetWorldForward();
      let at = player.GetWorldPosition();
      at.X += forward.X * 12.0;
      at.Y += forward.Y * 12.0;
      if inSight || standing {
        let seen = standing ? TandemWorldCommands.StandingSpot(system, player, range) : TandemWorldCommands.InSight(system, player, 12.0);
        if seen.W > 0.0 {
          at = Vector4(seen.X, seen.Y, seen.Z, 1.0);
          TandemNative.Log(s"npc hostile: in sight at (\(at.X), \(at.Y), \(at.Z)), \(Cast<Int32>(seen.W) - 1) direction(s) blocked before it");
        } else {
          TandemNative.Log(s"npc hostile: nothing in sight \(range) m around, straight ahead 12 m");
        }
      }
      let facing = player.GetWorldOrientation();
      if standing {
        let turned = Vector4.ToRotation(player.GetWorldPosition() - at);
        facing = EulerAngles.ToQuat(turned);
      }
      let id = system.SpawnTestHostile(TDBID.Create(record), at, facing, system.m_hostileToV);
      TandemNative.Log(s"npc hostile: \(record) spawning (\(EntityID.IsDefined(id)))");
    } else if Equals(command, "npc hostile clear") {
      TandemNative.Log(s"npc hostile clear: \(ArraySize(system.m_testNpcs)) test NPC(s) deleted");
      for id in system.m_testNpcs {
        TandemEntities.Delete(id);
      }
      ArrayClear(system.m_testNpcs);
      ArrayClear(system.m_testHostile);
      ArrayClear(system.m_testPairNpc);
      ArrayClear(system.m_testPairBody);
      system.m_hostileLate = false;
      system.m_hostileUnaware = false;
      system.m_hostileStands = false;
      system.m_hostileReports = 0;
    } else if Equals(command, "relic mark") {
      // (test, coop-perks.md §4) the Relic's Gorilla Arms mark on the
      // nearest proxy, put as the game does it: with no instigator.
      let marker = GetPlayer(system.GetGameInstance());
      let marked = IsDefined(system.m_npcs) ? system.m_npcs.NearestProxy(marker.GetWorldPosition()) : null;
      if IsDefined(marked) {
        StatusEffectHelper.ApplyStatusEffect(marked, t"BaseStatusEffect.GorillaArmsOnePunchNPCMark");
        TandemNative.Log("relic mark: on the nearest proxy");
      } else {
        TandemNative.Log("relic mark: no proxy");
      }
    } else if StrBeginsWith(command, "npc weakspot") {
      // (test, Combat.reds TandemWeakSpots) "npc weakspot [N | draw | behind | front | shot]".
      let spotPlayer = GetPlayer(system.GetGameInstance());
      let spotHow = StrLen(command) > 13 ? StrAfterFirst(command, "weakspot ") : "";
      let spotAmount = StringToFloat(spotHow, 40.0);
      TandemWeakSpots.Test(system.GetGameInstance(), IsDefined(system.m_npcs) && IsDefined(spotPlayer) ? system.m_npcs.NearestProxy(spotPlayer.GetWorldPosition()) : null, spotAmount, spotHow);
    } else if StrBeginsWith(command, "npc punch") {
      // (test) a hit from our V on the nearest proxy, through the game's
      // damage pipeline as a real one would go (Combat.reds): lethal
      // ("npc punch"), or N physical damage ("npc punch N").
      // "npc punch burn": 10 damage that also sets it on fire.
      // "npc punch N npc ID": on that NPC's proxy instead of the nearest.
      // "npc punch ganger": lethal, on the nearest standing proxy that is
      // no civilian (NearestStandingProxy; loot-corpse: a crowd NPC's
      // record rolls no loot, and a fresh npcs.rec may put one nearest).
      // "npc punch N by npc": made by the nearest NPC we run instead of our
      // V (an NPC's strike to the proxy's owner: combat.md, "Hits between
      // NPCs").
      let burn = Equals(command, "npc punch burn");
      let ganger = Equals(command, "npc punch ganger");
      let byNpc = StrEndsWith(command, " by npc");
      let rest = StrAfterFirst(byNpc ? StrBeforeLast(command, " by npc") : command, "punch ");
      // "npc punch soft N npc ID": the same, non-lethal (it knocks out).
      let soft = StrBeginsWith(rest, "soft ");
      if soft {
        rest = StrAfterFirst(rest, "soft ");
      }
      let on = 0u;
      if StrContains(rest, " npc ") {
        on = Cast<Uint32>(StringToInt(StrAfterFirst(rest, " npc "), 0));
        rest = StrBeforeFirst(rest, " npc ");
      }
      let amount = burn ? 10.0 : StrLen(rest) > 0 && !ganger ? StringToFloat(rest, 0.0) : 0.0;
      let player = GetPlayer(system.GetGameInstance());
      let striker: ref<GameObject> = player;
      if byNpc {
        striker = IsDefined(system.m_npcs) ? system.m_npcs.NearestOwn(player.GetWorldPosition()) : null;
      }
      let target: ref<ScriptedPuppet>;
      if IsDefined(system.m_npcs) {
        target = on != 0u ? system.m_npcs.ReadyProxy(on) : ganger ? system.m_npcs.NearestStandingProxy(player.GetWorldPosition()) : system.m_npcs.NearestProxy(player.GetWorldPosition());
      }
      if IsDefined(target) && IsDefined(striker) {
        let context: AttackInitContext;
        context.record = TweakDBInterface.GetAttackRecord(t"Attacks.VehicleImpact");
        context.instigator = striker;
        context.source = striker;
        let hit = new gameHitEvent();
        hit.attackData = new AttackData();
        hit.target = target;
        if amount > 0.0 {
          if !IsDefined(hit.attackComputed) {
            hit.attackComputed = new gameAttackComputed();
          }
          hit.attackComputed.SetAttackValue(amount, gamedataDamageType.Physical);
          if burn {
            hit.attackData.AddStatusEffect(t"BaseStatusEffect.Burning", 1.0);
          }
        } else {
          hit.attackData.AddFlag(hitFlag.Kill, n"tandem_test");
        }
        hit.attackData.SetSource(striker);
        hit.attackData.SetInstigator(striker);
        hit.attackData.SetAttackDefinition(IAttack.Create(context));
        if soft {
          hit.attackData.AddFlag(hitFlag.Nonlethal, n"tandem_test");
        }
        if byNpc {
          // Forced whatever the two think of each other: the pipeline drops
          // a hit between friends before its damage (CheckForQuickExit), and
          // the nearest NPC we run may be no enemy of the proxy's
          // (regions-npc-fight, 2026-12-20). A real one fights only enemies.
          hit.attackData.AddFlag(hitFlag.FriendlyFire, n"tandem_test");
        }
        GameInstance.GetDamageSystem(system.GetGameInstance()).QueueHitEvent(hit, target);
        TandemNative.Log(s"npc punch: \(EntityID.ToDebugStringDecimal(target.GetEntityID())) \(TandemNames.Of(target.GetRecordID()))\(byNpc ? s" by our npc \(system.SharedNpcOf(striker.GetEntityID()))" : "")");
      } else {
        TandemNative.Log(IsDefined(striker) ? "npc punch: no proxy" : "npc punch: no NPC of ours to strike with");
      }
    } else if Equals(command, "npc down here") || Equals(command, "npc defeat") || Equals(command, "npc defeat off") || StrBeginsWith(command, "npc defeat by ") {
      // (test, npcs.md "Outcomes") "npc down here": the nearest proxy put
      // down here alone, no word to its owner; "npc defeat [off]": the
      // nearest NPC we run lies defeated, alive, or gets up; "npc defeat by
      // N": defeated as by player N's hit (its credit said, NpcDefeat).
      let outcomePlayer = GetPlayer(system.GetGameInstance());
      let outcomeAt = outcomePlayer.GetWorldPosition();
      if IsDefined(system.m_npcs) && Equals(command, "npc down here") {
        system.m_npcs.DownHereTest(outcomeAt);
      } else if IsDefined(system.m_npcs) {
        let defeatBy = StrBeginsWith(command, "npc defeat by ") ? Cast<Uint32>(StringToInt(StrAfterFirst(command, "npc defeat by "))) : 0u;
        system.m_npcs.DefeatTest(outcomeAt, Equals(command, "npc defeat off"), defeatBy);
      }
    } else if StrBeginsWith(command, "hack ") {
      // (test, Hacks.reds) "hack npc [RECORD]": our V quickhacks the nearest
      // proxy; "hack car": brakes on the first remote player's car copy.
      let hacker = GetPlayer(system.GetGameInstance());
      let proxy = IsDefined(system.m_npcs) && IsDefined(hacker) ? system.m_npcs.NearestProxy(hacker.GetWorldPosition()) : null;
      let copy: ref<VehicleObject>;
      for puppet in system.m_puppets {
        if !IsDefined(copy) && EntityID.IsDefined(puppet.car) {
          copy = TandemTraffic.Body(system.GetGameInstance(), puppet.car);
        }
      }
      TandemHacksTest.Run(system.GetGameInstance(), command, proxy, copy);
    } else if StrBeginsWith(command, "breach") {
      // (test, Breach.reds) "breach": counts; "breach ap|npc [PROGRAMS]",
      // "breach fail ap|npc": a breach of the nearest access point or
      // proxy, its outcome faked as a minigame-skipping mod does.
      let breacher = GetPlayer(system.GetGameInstance());
      let near = IsDefined(system.m_npcs) && IsDefined(breacher) ? system.m_npcs.NearestProxy(breacher.GetWorldPosition()) : null;
      TandemBreach.Get(system.GetGameInstance()).Command(command, near);
    } else if StrBeginsWith(command, "turret") {
      // (test, Turrets.reds) "turret": counts; "turret aim|shot|engage".
      TandemTurrets.Get(system.GetGameInstance()).Command(command, EngineTime.ToFloat(GameInstance.GetEngineTime(system.GetGameInstance())));
    } else if StrBeginsWith(command, "glass") {
      // (test, Objects.reds) "glass": counts; "glass break|part": the
      // replay of a break at what V looks at.
      TandemObjectSync.Get(system.GetGameInstance()).Command(command);
    } else if StrBeginsWith(command, "props") {
      // (test, Props.reds) "props": counts; "props look [HEX]|push [M/S] [HEX]|at HEX|find [M]".
      TandemPropSync.Get(system.GetGameInstance()).Command(command);
    } else if StrBeginsWith(command, "takedown") {
      TandemTakedowns.Get(system.GetGameInstance()).Command(command);
    } else if StrBeginsWith(command, "weather mod ") {
      // (test, mod-compat.md "Weather is the host's") "weather mod NAME":
      // our weather set as another mod sets it (WeatherSwitcher, a CET
      // console call): the native setter, at once, its usual priority.
      // "… over S": in S seconds, as a slow change of the game's own.
      let asked = StrAfterFirst(command, "weather mod ");
      let over = StrContains(asked, " over ") ? StringToFloat(StrAfterFirst(asked, " over ")) : 0.0;
      let name = StringToName(over > 0.0 ? StrBeforeFirst(asked, " over ") : asked);
      let ok = GameInstance.GetWeatherSystem(system.GetGameInstance()).SetWeather(name, over, 9u);
      TandemNative.Log(s"weather mod: \(NameToString(name)) set as a mod would (\(ok))");
    } else {
      return false;
    }
    return true;
  }

  // (test) A spot `range` m from our V on the navmesh with nothing static
  // between our V's eyes and its chest, tried in 16 directions, straight
  // ahead first then alternating sides. W: 1 + the directions tried before
  // it; 0: none.
  private static func InSight(system: ref<TandemSystem>, player: ref<PlayerPuppet>, range: Float) -> Vector4 {
    let forward = player.GetWorldForward();
    let from = player.GetWorldPosition();
    let tried = 0;
    while tried < 16 {
      // 0, +22.5°, -22.5°, +45°… (radians).
      let angle = Cast<Float>((tried + 1) / 2) * (tried % 2 == 1 ? 0.3926991 : -0.3926991);
      let s = SinF(angle);
      let c = CosF(angle);
      let there = Vector4(from.X + (forward.X * c - forward.Y * s) * range, from.Y + (forward.X * s + forward.Y * c) * range, from.Z, 1.0);
      let seen = TandemWorldCommands.SeenAt(system, player, there);
      if seen.W > 0.0 {
        return Vector4(seen.X, seen.Y, seen.Z, Cast<Float>(tried + 1));
      }
      tried += 1;
    }
    return Vector4(0.0, 0.0, 0.0, 0.0);
  }

  // (test) The ground within 2 m of `there` an NPC can stand on, with nothing
  // static between our V's eyes and its chest. W: 1; 0: none.
  private static func SeenAt(system: ref<TandemSystem>, player: ref<PlayerPuppet>, there: Vector4) -> Vector4 {
    let navigation = GameInstance.GetAINavigationSystem(system.GetGameInstance());
    let queries = GameInstance.GetSpatialQueriesSystem(system.GetGameInstance());
    let from = player.GetWorldPosition();
    let eyes = Vector4(from.X, from.Y, from.Z + 1.2, 1.0);
    let ground = navigation.FindPointInSphereForCharacter(there, 2.0, player);
    if Equals(ground.status, worldNavigationRequestStatus.OK) {
      let hit: TraceResult;
      let chest = Vector4(ground.point.X, ground.point.Y, ground.point.Z + 1.2, 1.0);
      if !queries.SyncRaycastByCollisionGroup(eyes, chest, n"Static", hit, true, false) || !TraceResult.IsValid(hit) {
        return Vector4(ground.point.X, ground.point.Y, ground.point.Z, 1.0);
      }
    }
    return Vector4(0.0, 0.0, 0.0, 0.0);
  }

  // (test) "npc hostile … standing": `range` m ahead and 3 m to the right (out
  // of the way of a car driving off), to the left, straight ahead, else as
  // InSight. W as InSight's.
  private static func StandingSpot(system: ref<TandemSystem>, player: ref<PlayerPuppet>, range: Float) -> Vector4 {
    let forward = player.GetWorldForward();
    let right = player.GetWorldRight();
    let from = player.GetWorldPosition();
    let tried = 0;
    while tried < 3 {
      let side = tried == 0 ? 3.0 : tried == 1 ? -3.0 : 0.0;
      let there = Vector4(from.X + forward.X * range + right.X * side, from.Y + forward.Y * range + right.Y * side, from.Z, 1.0);
      let seen = TandemWorldCommands.SeenAt(system, player, there);
      if seen.W > 0.0 {
        return Vector4(seen.X, seen.Y, seen.Z, Cast<Float>(tried + 1));
      }
      tried += 1;
    }
    return TandemWorldCommands.InSight(system, player, range);
  }

  // (test) "npc hostile … standing": the order to hold its position, given
  // again if something ended it.
  public static func HoldStill(npc: ref<ScriptedPuppet>) -> Void {
    let ai = npc.GetAIControllerComponent();
    if !IsDefined(ai) || npc.IsDead() || ai.IsCommandExecuting(n"AIHoldPositionCommand", true) || ai.IsCommandWaiting(n"AIHoldPositionCommand", true) {
      return;
    }
    let hold = new AIHoldPositionCommand();
    hold.duration = 600.0;
    TandemNative.Log(s"npc hostile: told to hold its position: \(ai.SendCommand(hold))");
  }

  // (test, Bosses.reds) "boss catalogue | find kind:K|name:S | spawn
  // RECORD|kind:K|name:S | kill | health P | effect RECORD | spot N |
  // report"; the catalogue and find solo too.
  public static func BossCommand(system: ref<TandemSystem>, command: String) -> Bool {
    if !StrBeginsWith(command, "boss ") && !Equals(command, "boss") {
      return false;
    }
    if Equals(command, "boss catalogue") {
      TandemBosses.Catalogue("");
    } else if StrBeginsWith(command, "boss find ") {
      TandemBosses.Catalogue(StrAfterFirst(command, "boss find "));
    } else if IsDefined(system.Npcs()) {
      system.Npcs().Bosses().Command(command, system);
    } else {
      TandemNative.Log(s"bosses: not in a session: \(command)");
    }
    return true;
  }
}

// (test, record-drain) the gun this target's component last took a shot
// of: its id, read without taking a reference to its record.
@addMethod(TargetShootComponent)
public final func TandemLastShotWeapon() -> TweakDBID {
  return this.m_weaponTDBID;
}
