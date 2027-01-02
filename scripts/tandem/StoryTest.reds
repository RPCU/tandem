// (test) "test story ...": a quest played unattended by tools/heist.py (the
// Heist on two games): what the journal asks of our V now and where, what
// the game shows (choices, a prompt, the scene's tier, who detects V), a
// jump to the objective's marker, a manual save as a checkpoint. Solo or in
// a session; reads only, but goto and save.
//
//   test story goal       the tracked quest's active objectives: "ENTRY[*]
//                         X Y Z DISTANCE" (*: the tracked one; no place: -)
//   test story state      our V's moment in one line
//   test story goto [N] [UP] [BACK]  our V to the pin of the tracked
//                         objective (N: the Nth of goal's list), UP m over
//                         it, BACK m short of it on V's side
//   test story look [X Y Z]  our V turns to that place (none: the pin)
//   test story car        the car our V looks at (none: within 6 m), as the
//                         game has it: whose, parked, locked, who drives
//   test story wear       the quest's clothes in the bag put on (a suit the
//                         quest waits for), as from the inventory
//   test story save NAME  a manual save (a test game with saves = on)
public class TandemStoryTest {
  public static func Command(game: GameInstance, command: String) -> Bool {
    if !StrBeginsWith(command, "test story ") || NotEquals(TandemNative.Setting("test"), "on") {
      return false;
    }
    let player = GetPlayer(game);
    if !IsDefined(player) {
      TandemNative.Log("test story: no V");
      return true;
    }
    let words = StrSplit(command, " ");
    let verb = words[2];
    if Equals(verb, "goal") {
      TandemNative.Log(s"test story goal: \(TandemStoryTest.Goals(game, player))");
    } else if Equals(verb, "state") {
      TandemNative.Log(s"test story state: \(TandemStoryTest.State(game, player))");
    } else if Equals(verb, "goto") {
      TandemStoryTest.Goto(game, player, words);
    } else if Equals(verb, "look") {
      let at = Vector4(0.0, 0.0, 0.0, 1.0);
      let found = ArraySize(words) >= 6;
      if found {
        let x = words[3];
        let y = words[4];
        let z = words[5];
        at = Vector4(StringToFloat(x), StringToFloat(y), StringToFloat(z), 1.0);
      } else {
        let entries = TandemStoryTest.Objectives(game);
        found = ArraySize(entries) > 0 && TandemStoryTest.Pin(game, entries[0], at);
      }
      if found {
        TandemPilot.Turn(GameInstance.GetTargetingSystem(game), player, at, 0.4);
      }
      TandemNative.Log(s"test story look: \(found ? TandemStoryTest.Place(at) : "nowhere")");
    } else if Equals(verb, "car") {
      TandemNative.Log(s"test story car: \(TandemStoryTest.Car(game, player))");
    } else if Equals(verb, "wear") {
      TandemStoryTest.Wear(game, player);
    } else if Equals(verb, "save") {
      let locks: array<gameSaveLock>;
      let blocked = GameInstance.IsSavingLocked(game, locks);
      let why = "";
      for lock in locks {
        why += s" \(EnumInt(lock.reason))";
      }
      if !blocked {
        GameInstance.GetSystemRequestsHandler().ManualSave(StrAfterFirst(command, "test story save "));
      }
      TandemNative.Log(s"test story save: \(blocked ? "locked:" + why : "asked")");
    } else {
      TandemNative.Log(s"unknown command: \(command)");
    }
    return true;
  }

  // The active objectives of the tracked entry's quest, the tracked first.
  private static func Objectives(game: GameInstance) -> array<wref<JournalEntry>> {
    let journal = GameInstance.GetJournalManager(game);
    let found: array<wref<JournalEntry>>;
    let tracked = journal.GetTrackedEntry();
    if !IsDefined(tracked) {
      return found;
    }
    ArrayPush(found, tracked);
    let phase = journal.GetParentEntry(tracked);
    let quest: wref<JournalEntry>;
    if IsDefined(phase) {
      quest = journal.GetParentEntry(phase);
    }
    if !IsDefined(quest) {
      return found;
    }
    let filter: JournalRequestStateFilter; // assigned on every path
    filter.active = true;
    let phases: array<wref<JournalEntry>>;
    journal.GetChildren(quest, filter, phases);
    for each in phases {
      let entries: array<wref<JournalEntry>>;
      journal.GetChildren(each, filter, entries);
      for entry in entries {
        if entry != tracked && IsDefined(entry as JournalQuestObjective) {
          ArrayPush(found, entry);
        }
      }
    }
    return found;
  }

  private static func Pin(game: GameInstance, entry: wref<JournalEntry>, out at: Vector4) -> Bool {
    let phase = GameInstance.GetJournalManager(game).GetParentEntry(entry);
    let pin = GameInstance.GetMappinSystem(game).GetMappinFromObjective(phase, entry);
    if !IsDefined(pin) {
      return false;
    }
    at = pin.GetWorldPosition();
    return true;
  }

  private static func Place(at: Vector4) -> String {
    return s"\(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2))";
  }

  private static func Goals(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    let journal = GameInstance.GetJournalManager(game);
    let entries = TandemStoryTest.Objectives(game);
    let value = "";
    let first = true;
    for entry in entries {
      let phase = journal.GetParentEntry(entry);
      let quest: wref<JournalEntry>;
      if IsDefined(phase) {
        quest = journal.GetParentEntry(phase);
      }
      let at = Vector4(0.0, 0.0, 0.0, 1.0);
      let pinned = TandemStoryTest.Pin(game, entry, at);
      value += s"\(first ? "" : " | ")\(IsDefined(quest) ? quest.GetId() : "?")/\(IsDefined(phase) ? phase.GetId() : "?")/\(entry.GetId())\(first ? "*" : "") \(pinned ? TandemStoryTest.Place(at) + " " + FloatToStringPrec(Vector4.Distance(at, player.GetWorldPosition()), 1) : "-")";
      first = false;
    }
    return StrLen(value) > 0 ? value : "none";
  }

  private static func State(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    let defs = GetAllBlackboardDefs();
    let boards = GameInstance.GetBlackboardSystem(game);
    let psm = player.GetPlayerStateMachineBlackboard();
    let prompts = boards.Get(defs.UIInteractions);
    let hubs = FromVariant<DialogChoiceHubs>(prompts.GetVariant(defs.UIInteractions.DialogChoiceHubs));
    let prompt = FromVariant<InteractionChoiceHubData>(prompts.GetVariant(defs.UIInteractions.InteractionChoiceHub));
    let stealth = boards.Get(defs.UI_Stealth);
    let vehicle = player.GetMountedVehicle();
    let mounting = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(player);
    let seat = IsDefined(vehicle) ? s"\(NameToString(vehicle.GetClassName())) \(NameToString(mounting.slotId.id))" : "none";
    let security = FromVariant<SecurityAreaData>(psm.GetVariant(defs.PlayerStateMachine.SecurityZoneData));
    let line = s"at \(TandemStoryTest.Place(player.GetWorldPosition())) yaw \(FloatToStringPrec(player.GetWorldYaw(), 0))";
    line += s" tier \(psm.GetInt(defs.PlayerStateMachine.SceneTier)) combat \(player.IsInCombat()) detected \(FloatToStringPrec(stealth.GetFloat(defs.UI_Stealth.highestDetectionOnPlayer), 0))";
    line += s" zone \(EnumInt(security.securityAreaType)) menu \(boards.Get(defs.UI_System).GetBool(defs.UI_System.IsInMenu))";
    line += s" car \(seat)";
    line += s" selected \(prompts.GetInt(defs.UIInteractions.SelectedIndex)) hubs";
    let shown = hubs.choiceHubs;
    for hub in shown {
      line += s" [\(hub.id) \(hub.title)";
      let choices = hub.choices;
      for choice in choices {
        line += s" / \(choice.localizedName)";
      }
      line += "]";
    }
    if prompt.active {
      line += " prompt";
      let offered = prompt.choices;
      for choice in offered {
        line += s" / \(choice.localizedName)";
      }
    }
    return line;
  }

  private static func Goto(game: GameInstance, player: ref<PlayerPuppet>, words: array<String>) -> Void {
    let entries = TandemStoryTest.Objectives(game);
    let index = 0;
    let up = 0.0;
    if ArraySize(words) > 3 {
      let n = words[3];
      index = StringToInt(n, 1) - 1;
    }
    if ArraySize(words) > 4 {
      let height = words[4];
      up = StringToFloat(height);
    }
    let at = Vector4(0.0, 0.0, 0.0, 1.0);
    if index < 0 || index >= ArraySize(entries) || !TandemStoryTest.Pin(game, entries[index], at) {
      TandemNative.Log("test story goto: no such objective, or it has no place");
      return;
    }
    if ArraySize(words) > 5 {
      let short = words[5];
      let way = player.GetWorldPosition() - at;
      way.Z = 0.0;
      at += Vector4.Normalize(way) * StringToFloat(short);
    }
    at.Z += up;
    TandemTravel.ExpectMove(game, at);
    GameInstance.GetTeleportationFacility(game).Teleport(player, at, TandemYawAngles(player.GetWorldYaw()));
    TandemNative.Log(s"test story goto: \(entries[index].GetId()) \(TandemStoryTest.Place(at))");
  }

  private static func Wear(game: GameInstance, player: ref<PlayerPuppet>) -> Void {
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(game).GetItemList(player, items);
    let equipment = GameInstance.GetScriptableSystemsContainer(game).Get(n"EquipmentSystem") as EquipmentSystem;
    let said = "";
    for item in items {
      if IsDefined(item) && item.HasTag(n"Quest") && RPGManager.IsItemClothing(item.GetID()) {
        let wear = new EquipRequest();
        wear.owner = player;
        wear.itemID = item.GetID();
        equipment.QueueRequest(wear);
        said += " " + TandemNames.Of(ItemID.GetTDBID(item.GetID()));
      }
    }
    TandemNative.Log(s"test story wear:\(StrLen(said) > 0 ? said : " nothing of a quest's in the bag")");
  }

  private static func Sources(gods: ref<GodModeSystem>, id: EntityID, kind: gameGodModeType) -> String {
    let sources = gods.GetGodModeSources(id, kind);
    let value = "";
    for source in sources {
      value += s"\(StrLen(value) > 0 ? "," : "")\(NameToString(source))";
    }
    return StrLen(value) > 0 ? value : "none";
  }

  private static func Door(ps: ref<VehicleComponentPS>, door: EVehicleDoor) -> String {
    return s"\(EnumValueToString("VehicleDoorState", Cast<Int64>(EnumInt(ps.GetDoorState(door))))) \(EnumValueToString("VehicleDoorInteractionState", Cast<Int64>(EnumInt(ps.GetDoorInteractionState(door)))))";
  }

  private static func Car(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    let car = GameInstance.GetTargetingSystem(game).GetLookAtObject(player, false, false) as VehicleObject;
    if !IsDefined(car) {
      return "V looks at no car";
    }
    let id = car.GetEntityID();
    let gods = GameInstance.GetGodModeSystem(game);
    let driver = VehicleComponent.GetDriver(game, car, id) as ScriptedPuppet;
    let ps = car.GetVehiclePS();
    let value = s"\(TandemNames.Of(car.GetRecordID())) \(EntityID.ToDebugString(id)) static \(EntityID.IsStatic(id)) class \(NameToString(car.GetClassName()))";
    value += s" quest \(car.IsQuest()) crowd \(car.IsCrowdVehicle()) parked \(car.IsVehicleParked()) scene physics \(car.IsInQuestOrScenePhysicsState()) player's \(car.IsPlayerVehicle()) on \(car.IsVehicleTurnedOn())";
    value += s" immortal \(TandemStoryTest.Sources(gods, id, gameGodModeType.Immortal)) invulnerable \(TandemStoryTest.Sources(gods, id, gameGodModeType.Invulnerable))";
    value += s" driver \(IsDefined(driver) ? NameToString(driver.GetClassName()) + " " + TandemNames.Of(driver.GetRecordID()) : "nobody")";
    if IsDefined(ps) {
      value += s" doors front left \(TandemStoryTest.Door(ps, EVehicleDoor.seat_front_left)), front right \(TandemStoryTest.Door(ps, EVehicleDoor.seat_front_right)), back left \(TandemStoryTest.Door(ps, EVehicleDoor.seat_back_left)), back right \(TandemStoryTest.Door(ps, EVehicleDoor.seat_back_right))";
    }
    return value;
  }
}
