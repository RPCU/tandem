// The status effects of an NPC taken over, on its body here (Npcs.reds
// RestoreOne): core's npcs::RestoreFromWhom as core has it.

public abstract class VmStubsHandedEffects {
  public static func TandemNpcRules_RestoreFromWhom(damageOverTime: Bool, giverHere: Bool) -> Int32 {
    return !damageOverTime ? 1 : giverHere ? 2 : 0;
  }
}

public class VmHandedEffect extends StatusEffect_Record {
  public let vmTags: array<CName>;

  public func GameplayTagsContains(item: CName) -> Bool {
    return ArrayContains(this.vmTags, item);
  }
}

@addMethod(TandemNpcs)
public func VmTestRestore(body: ref<ScriptedPuppet>, effect: TweakDBID, giver: ref<GameObject>) -> Void {
  this.RestoreOne(body, effect, giver);
}

public class TandemVmTestHandedEffects {
  private static func Record(id: TweakDBID, tags: array<CName>) -> Void {
    let record = new VmHandedEffect();
    record.vmTags = tags;
    TandemVmSet("record:" + TDBID.ToStringDEBUG(id), record);
  }

  // Whom the last effect came from ("none": nothing put on).
  private static func From(npcs: ref<TandemNpcs>, body: ref<ScriptedPuppet>, effect: TweakDBID, giver: ref<GameObject>) -> String {
    let effects = VmScene.Effects();
    let had = ArraySize(effects.vmEffects);
    npcs.VmTestRestore(body, effect, giver);
    if ArraySize(effects.vmEffects) == had {
      return "none";
    }
    let by = effects.vmEffects[had].vmInstigator;
    return EntityID.IsDefined(by) ? s"\(EntityID.ToHash(by))" : "nobody";
  }

  // A burn's ticks are its putter's game's: from its giver's puppet, whose hits
  // are dropped here; its giver gone, not at all. A stun is ours to run.
  public static func TestBurnTicksOnce() -> Void {
    VmScene.Reset();
    let burn = t"BaseStatusEffect.VmBurn";
    let stun = t"BaseStatusEffect.VmHandedStun";
    TandemVmTestHandedEffects.Record(burn, [n"Debuff", n"DoT"]);
    TandemVmTestHandedEffects.Record(stun, [n"Debuff"]);
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let body = VmScene.Npc(9801ul, t"Character.Test", new Vector4(2.0, 0.0, 0.0, 1.0));
    let giver = VmScene.Npc(9802ul, t"Character.Puppet", new Vector4(3.0, 0.0, 0.0, 1.0));
    TandemVmEqualStr(TandemVmTestHandedEffects.From(npcs, body, burn, giver), "9802", "a burn: its giver's");
    TandemVmEqualStr(TandemVmTestHandedEffects.From(npcs, body, burn, null), "none", "its giver gone");
    TandemVmEqualStr(TandemVmTestHandedEffects.From(npcs, body, stun, giver), "nobody", "a stun");
  }
}
