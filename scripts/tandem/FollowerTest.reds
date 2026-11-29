// (test) Companions and a guest (combat-coverage.md, "Companions and
// allies"; scenario companions-guest), kept out of TandemSystem.RunCommand
// (tools/scripts-size.py):
//   test follower         the nearest test NPC (Tandem.Test, within 30 m)
//                         that follows nobody becomes our V's follower, the
//                         game's own way (AIFollowerRole, its follow target
//                         our V: vanilla's AddFlathead, final.reds 178277)
//   test follower foe     each follower made hostile to every other test
//                         NPC, as a companion is to our V's enemies (its
//                         attitude only: the foe's own is left as it is)
//   test follower report  each follower: companion or not, its attitude to
//                         our V and to each puppet, its combat target
public abstract class TandemFollowerTest {
  // True: the command was one of ours (TandemSystem.RunCommand returns).
  public static func Command(game: GameInstance, command: String) -> Bool {
    if !StrBeginsWith(command, "test follower") {
      return false;
    }
    let player = GetPlayer(game);
    if !IsDefined(player) {
      TandemNative.Log("test follower: no V");
      return true;
    }
    if Equals(command, "test follower") {
      TandemFollowerTest.Make(game, player);
    } else if Equals(command, "test follower foe") {
      TandemFollowerTest.Foe(game);
    } else if Equals(command, "test follower report") {
      TandemFollowerTest.Report(game, player);
    } else {
      TandemNative.Log(s"test follower: unknown command: \(command)");
    }
    return true;
  }

  private static func TestNpcs() -> array<ref<ScriptedPuppet>> {
    let out: array<ref<ScriptedPuppet>>;
    let ids = GameInstance.GetDynamicEntitySystem().GetTaggedIDs(n"Tandem.Test");
    for id in ids {
      let npc = GameInstance.GetDynamicEntitySystem().GetEntity(id) as ScriptedPuppet;
      if IsDefined(npc) && !npc.IsDead() {
        ArrayPush(out, npc);
      }
    }
    return out;
  }

  private static func Follows(npc: ref<ScriptedPuppet>) -> Bool {
    let ai = npc.GetAIControllerComponent();
    if !IsDefined(ai) {
      return false;
    }
    let role = ai.GetAIRole();
    return IsDefined(role) && Equals(role.GetRoleEnum(), EAIRole.Follower);
  }

  private static func Name(game: GameInstance, npc: ref<ScriptedPuppet>) -> String {
    let system = TandemCombat.System(game);
    let shared = IsDefined(system) ? system.SharedNpcOf(npc.GetEntityID()) : 0u;
    return s"npc \(shared) (\(TDBID.ToStringDEBUG(npc.GetRecordID())))";
  }

  private static func Make(game: GameInstance, player: ref<PlayerPuppet>) -> Void {
    let here = player.GetWorldPosition();
    let best: ref<ScriptedPuppet>;
    let bestFar = 30.0;
    let npcs = TandemFollowerTest.TestNpcs();
    for npc in npcs {
      let far = Vector4.Distance(here, npc.GetWorldPosition());
      if far < bestFar && !TandemFollowerTest.Follows(npc) {
        best = npc;
        bestFar = far;
      }
    }
    if !IsDefined(best) {
      TandemNative.Log("test follower: no test NPC within 30 m to follow our V");
      return;
    }
    let role = new AIFollowerRole();
    role.SetFollowTarget(player);
    // The role finds whom it follows by its reference (OnRoleSet:
    // FindFollowTarget), not by SetFollowTarget: without it the NPC got no
    // FriendlyTarget, no attitude, no squad, and was no companion
    // (companions-guest, 2026-11-29).
    role.TandemFollow(CreateEntityReference("#player", []));
    AIHumanComponent.SetCurrentRole(best, role);
    // Not asked here: the role takes a moment, and an NPC caches its
    // answer 10 s (NPCPuppet.IsPlayerCompanion): asked now, "false" stayed
    // for the report (companions-guest, 2026-11-29). The report asks.
    TandemNative.Log(s"test follower: \(TandemFollowerTest.Name(game, best)) follows our V (its follower role set)");
  }

  private static func Foe(game: GameInstance) -> Void {
    let npcs = TandemFollowerTest.TestNpcs();
    let followers = 0;
    let foes = 0;
    for follower in npcs {
      if TandemFollowerTest.Follows(follower) {
        followers += 1;
        for other in npcs {
          if other != follower && !TandemFollowerTest.Follows(other) {
            GameObject.ChangeAttitudeToHostile(follower, other);
            foes += 1;
          }
        }
      }
    }
    TandemNative.Log(s"test follower: \(followers) follower(s) hostile to \(foes) other test NPC(s)");
  }

  private static func Report(game: GameInstance, player: ref<PlayerPuppet>) -> Void {
    let system = TandemCombat.System(game);
    let players: array<Uint32>;
    if IsDefined(system) {
      players = system.PuppetPlayers();
    }
    let count = 0;
    let npcs = TandemFollowerTest.TestNpcs();
    for npc in npcs {
      if TandemFollowerTest.Follows(npc) {
        count += 1;
        let line = s"test follower: \(TandemFollowerTest.Name(game, npc)) companion \(npc.IsPlayerCompanion()), to our V \(TandemFollowerTest.Word(GameObject.GetAttitudeBetween(npc, player)))";
        for id in players {
          let puppet = system.PuppetOf(id);
          if IsDefined(puppet) {
            line += s", to player \(id)'s puppet \(TandemFollowerTest.Word(GameObject.GetAttitudeBetween(npc, puppet)))";
          }
        }
        let target = FromVariant<wref<GameObject>>(npc.GetAIControllerComponent().GetBehaviorArgument(n"CombatTarget"));
        let named = "none";
        if IsDefined(target) {
          let foe = target as ScriptedPuppet;
          named = target == player ? "our V" : IsDefined(foe) ? TandemFollowerTest.Name(game, foe) : "another";
        }
        line += s", combat target \(named)";
        TandemNative.Log(line);
      }
    }
    TandemNative.Log(s"test follower: \(count) follower(s)");
  }

  private static func Word(attitude: EAIAttitude) -> String {
    switch attitude {
      case EAIAttitude.AIA_Friendly:
        return "friendly";
      case EAIAttitude.AIA_Neutral:
        return "neutral";
      default:
        return "hostile";
    }
  }
}

// (test) The follower role's reference to whom it follows, as a quest's
// node sets it (AIFollowerRole.followerRef: #player).
@addMethod(AIFollowerRole)
public func TandemFollow(target: EntityReference) -> Void {
  this.followerRef = target;
}
