// scripts/tandem/Eyes.reds outside the game: which of the game's own effects
// is started, faded or stopped on a partner's body. When which: core's
// presence::EyesOf (presence_test.cpp).

@replaceMethod(TandemEyes)
private func Play(body: ref<GameObject>, effect: CName, how: Int32) -> Void {
  TandemVmSetStr("fx", TandemVmGetStr("fx") + (how > 0 ? "+" : how == 0 ? "~" : "-") + NameToString(effect) + " ");
}

// What a look at `body` finds wanted.
@addMethod(TandemEyes)
public func VmLook(player: Uint32, body: ref<GameObject>, wanted: Int32) -> String {
  TandemVmSetStr("fx", "");
  this.Show(this.Of(player), body, wanted);
  return TandemVmGetStr("fx");
}

@addMethod(TandemHacks)
public func VmUpload(player: Uint32, endsAt: Float, now: Float) -> Void {
  let upload = new TandemUpload();
  upload.player = player;
  upload.endsAt = endsAt;
  ArrayPush(this.m_uploads, upload);
  this.m_now = now;
}

// The game's upload bar on `target`: "bar" is 1.
@replaceMethod(TandemHacks)
private func BarUp(game: GameInstance, target: EntityID) -> Bool {
  return TandemVmGetInt("bar") == 1;
}

public class TandemVmTestEyes {
  private static func Body(id: Uint64) -> ref<GameObject> {
    return VmScene.Npc(id, t"Character.TandemPuppetWa", new Vector4(0.0, 5.0, 0.0, 1.0));
  }

  // One effect at a time, once each; it fades as the game's does.
  public static func TestOneGlowAtATime() -> Void {
    VmScene.Reset();
    let eyes = new TandemEyes();
    let her = TandemVmTestEyes.Body(6001ul);
    TandemVmEqualStr(eyes.VmLook(2u, her, 0), "", "nothing to show");
    TandemVmEqualStr(eyes.VmLook(2u, her, 1), "+eye_glow_gold ", "a call");
    TandemVmEqualStr(eyes.VmLook(2u, her, 1), "", "still on it: started once");
    TandemVmEqualStr(eyes.VmLook(2u, her, 2), "~eye_glow_gold +eye_glow_blue ", "its scanner");
    TandemVmEqualStr(eyes.VmLook(2u, her, 3), "~eye_glow_blue +eye_glow_red ", "its quickhack");
    TandemVmEqualStr(eyes.VmLook(2u, her, 0), "~eye_glow_red ", "done");
  }

  // Down, dead, in a scene, not drawn: dark at once, and lit again after.
  public static func TestDarkAtOnce() -> Void {
    VmScene.Reset();
    let eyes = new TandemEyes();
    let her = TandemVmTestEyes.Body(6001ul);
    eyes.VmLook(2u, her, 1);
    TandemVmEqualStr(eyes.VmLook(2u, her, -1), "-eye_glow_gold ", "stopped, not faded");
    TandemVmEqualStr(eyes.VmLook(2u, her, -1), "", "once");
    TandemVmEqualStr(eyes.VmLook(2u, her, 1), "+eye_glow_gold ", "back, the call still on");
  }

  // A body built again glows itself; another player's is its own.
  public static func TestANewBodyIsLitAgain() -> Void {
    VmScene.Reset();
    let eyes = new TandemEyes();
    eyes.VmLook(2u, TandemVmTestEyes.Body(6001ul), 3);
    TandemVmEqualStr(eyes.VmLook(2u, TandemVmTestEyes.Body(6002ul), 3), "+eye_glow_red ", "the new body");
    TandemVmEqualStr(eyes.VmLook(3u, TandemVmTestEyes.Body(6003ul), 0), "", "another partner does nothing");
    eyes.Forget(2u);
    TandemVmEqualStr(eyes.VmLook(2u, TandemVmTestEyes.Body(6004ul), 0), "", "gone and back, idle");
  }

  // Theirs alone, until its end.
  public static func TestWhoseUpload() -> Void {
    let hacks = new TandemHacks();
    hacks.VmUpload(2u, 12.0, 10.0);
    TandemVmAssert(hacks.Uploads(GetGameInstance(), 2u), "on its way");
    TandemVmAssert(!hacks.Uploads(GetGameInstance(), 3u), "not another's");
    hacks.VmUpload(3u, 11.0, 12.0);
    TandemVmAssert(!hacks.Uploads(GetGameInstance(), 2u), "over");
  }

  // Our own quickhack at anything, while the game's bar is on it.
  public static func TestOurUploadIsTold() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let hacks = new TandemHacks();
    let game = GetGameInstance();
    TandemVmSetInt("bar", 0);
    TandemVmEqualInt(hacks.OurUploads(game, 5.0), 0, "nothing uploads");
    TandemVmSetInt("bar", 1);
    TandemVmTestEyes.Began(700ul, 99ul);
    TandemVmEqualInt(hacks.OurUploads(game, 5.0), 0, "an upload of someone else's");
    TandemVmTestEyes.Began(700ul, EntityID.ToHash(player.GetEntityID()));
    TandemVmEqualInt(hacks.OurUploads(game, 5.0), 16, "ours, to a camera");
    TandemVmEqualInt(hacks.OurUploads(game, 7.0), 16, "still on its way");
    TandemVmSetInt("bar", 0);
    TandemVmEqualInt(hacks.OurUploads(game, 7.1), 0, "done, or cut short");
    TandemVmSetInt("bar", 1);
    TandemVmEqualInt(hacks.OurUploads(game, 7.2), 0, "another's bar on it later is not ours");
  }

  private static func Began(target: Uint64, by: Uint64) -> Void {
    let point: TandemStreamedPoint;
    point.entity = EntityID.FromHash(target);
    point.other = EntityID.FromHash(by);
    VmSession.Queue(TandemPointKind.UploadBegan(), point);
  }
}
