// scripts/tandem/Lights.reds outside the game: the lights another game's
// colours were followed on go back to our game when the session ends.

public abstract class VmStubsLights {
  // Which lights the hook is told follow (the count, "followLights").
  public static func TandemStreet_FollowLights(entities: array<EntityID>) -> Void {
    TandemVmSetInt("followLights", ArraySize(entities));
    TandemVmSetInt("followCalls", TandemVmGetInt("followCalls") + 1);
  }
}

@addMethod(TandemLights)
public func VmTestFollowed(entity: EntityID, now: Float) -> Void {
  this.NoteTheirs(entity, 1, now);
  this.Follow(now);
}

@addMethod(TandemLights)
public func VmTestTheirs() -> Int32 {
  return ArraySize(this.m_theirs);
}

public class TandemVmTestLights {
  // A guest's lights on its area owner's colours: the session's end says
  // none follow, and forgets them.
  public static func TestEndLetsGo() -> Void {
    VmScene.Reset();
    let lights = new TandemLights();
    lights.Start(GetGameInstance());
    lights.VmTestFollowed(EntityID.FromHash(9301ul), 10.0);
    TandemVmEqualInt(TandemVmGetInt("followLights"), 1, "one light follows the owner's colours");
    lights.End();
    TandemVmEqualInt(TandemVmGetInt("followLights"), 0, "the session over: none follows");
    TandemVmEqualInt(lights.VmTestTheirs(), 0, "forgotten");
    let calls = TandemVmGetInt("followCalls");
    lights.End();
    TandemVmEqualInt(TandemVmGetInt("followCalls"), calls, "said once");
  }
}
