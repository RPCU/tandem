// scripts/tandem/Poses.reds outside the game: what each tick passes
// TandemPoses.PoseUpdate (the rule, core/include/tandem/poses.hpp) and does
// with its bits (show & 3: 1 plays its workspot, 2 hidden, 3 idles; 4 a
// first-person pose, 8 watched, 16 not playable, 32 unread, 64 a pair with
// an NPC: the pose stream). The rule holds
// its answers over time (core's Rules::Update): here it answers what the
// test sets ("bits:PLAYER"), and records what it was asked.

public abstract class VmStubsPoses {
  // Its own workspot, as core activity::ShownWorkspotOf for these tests'
  // kinds (no screen or minigame idles here).
  public static func TandemActivity_WorkspotActivity(inWorkspot: Bool, inVehicle: Bool) -> Bool {
    return inWorkspot && !inVehicle;
  }

  public static func TandemActivity_PlacedByActivity(inVehicle: Bool) -> Bool {
    return !inVehicle;
  }

  public static func TandemActivity_ShownWorkspot(kind: Int32, flags: Int32, workspot: Uint64) -> Uint64 {
    return kind == 1 || kind == 2 || kind == 4 || kind == 5 ? workspot : 0ul;
  }

  public static func TandemPoses_PoseUpdate(player: Uint32, workspot: Bool, spot: Int32, tier: Int32, scene: Int32, shared: Bool, spectate: Bool, rigKnown: Bool, paired: Bool) -> Int32 {
    TandemVmSetStr("pose", s"\(player) \(workspot) \(spot) \(tier) \(scene) \(shared) \(spectate) \(rigKnown)");
    TandemVmSetStr("paired", s"\(paired)");
    return TandemVmGetInt(s"bits:\(player)");
  }

  // The workspot's anim sets against the rig (the plugin reads the resource).
  public static func TandemPoses_WorkspotPose(resource: ref<CResource>, bodyRig: Uint64) -> Int32 {
    return TandemVmGetInt("spot");
  }

  public static func TandemPoses_PoseName(authored: Int32) -> String {
    return s"authored \(authored)";
  }

  public static func TandemPoses_PoseForget(player: Uint32) -> Void {
    TandemVmSetStr("forgot", s"\(player)");
  }

  public static func TandemStory_PausePose(player: Uint32, paused: Bool) -> Void {
    TandemVmSetInt("pauses", TandemVmGetInt("pauses") + 1);
    TandemVmSetStr("pause", s"\(player) \(paused)");
  }

  public static func TandemStory_SpectateOn() -> Bool {
    return TandemVmGetInt("spectate") != 0;
  }

  public static func TandemStory_SpectateShared() -> Bool {
    return TandemVmGetInt("shared") != 0;
  }

  public static func TandemStory_PathOf(hash: Uint64) -> ResRef {
    let path: ResRef;
    return path;
  }

  public static func TandemActivity_Others() -> array<TandemBusyState> {
    return VmPoses.Get().states;
  }
}

public class VmPoses {
  public let states: array<TandemBusyState>;

  public static func Get() -> ref<VmPoses> {
    let poses = TandemVmGet("poses") as VmPoses;
    if !IsDefined(poses) {
      poses = new VmPoses();
      TandemVmSet("poses", poses);
    }
    return poses;
  }

  // Another player in a workspot (an Activity of kind 1).
  public static func InWorkspot(player: Uint32, workspot: Uint64) -> Void {
    VmPoses.InWorkspotFlags(player, workspot, 0);
  }

  // ... with its flags (8: its half of a pair with an NPC).
  public static func InWorkspotFlags(player: Uint32, workspot: Uint64, flags: Int32) -> Void {
    let state: TandemBusyState;
    state.player = player;
    state.kind = 1;
    state.flags = flags;
    state.workspot = workspot;
    ArrayClear(VmPoses.Get().states);
    ArrayPush(VmPoses.Get().states, state);
  }

  // Our game with player 1 (us) and player 2's puppet; the depot loads at once.
  public static func Scene(out system: ref<VmTandemSystem>, out story: ref<VmStory>) -> ref<TandemFppPoses> {
    VmScene.Reset();
    system = VmTandemSystem.Register();
    system.Puppet(2u, VmScene.Npc(7002ul, t"Character.Puppet", new Vector4(0.0, 5.0, 0.0, 1.0)));
    story = new VmStory();
    story.vmYou = 1u;
    story.vmHost = 1u;
    TandemVmSet("system:TandemStorySystem", story);
    TandemVmSet("GetResourceDepot", new VmDepot());
    let poses = new TandemFppPoses();
    poses.Start(GetGameInstance(), system);
    return poses;
  }
}

public class VmDepot extends ResourceDepot {
  public func LoadResource(path: ResRef) -> ref<ResourceToken> {
    TandemVmSetInt("loads", TandemVmGetInt("loads") + 1);
    let token = new VmToken();
    token.vmFailed = TandemVmGetInt("failLoads") != 0;
    return token;
  }
}

public class VmToken extends ResourceToken {
  public let vmFailed: Bool;

  public func IsFinished() -> Bool {
    return true;
  }

  public func IsLoaded() -> Bool {
    return !this.vmFailed;
  }

  public func IsFailed() -> Bool {
    return this.vmFailed;
  }

  public func GetResource() -> ref<CResource> {
    return null;
  }
}

// The puppet of `player` with its rig read (the VM's puppets have no
// animated root component to read it from).
@addMethod(TandemFppPoses)
public func VmTestRig(player: Uint32, rig: Uint64) -> Void {
  let body = new TandemPoseBody();
  body.player = player;
  body.rig = rig;
  ArrayPush(this.m_bodies, body);
}

public class TandemVmTestPoses {
  // A puppet in a workspot: the workspot is read once (WorkspotPose), the
  // rule asked with it; it plays, then hidden (shown again after), as the
  // rule's bits say, each change logged.
  public static func TestWorkspotPlaysThenHides() -> Void {
    let system: ref<VmTandemSystem>;
    let story: ref<VmStory>;
    let poses = VmPoses.Scene(system, story);
    poses.VmTestRig(2u, 4242ul);
    VmPoses.InWorkspot(2u, 777ul);
    TandemVmSetInt("spot", 1);
    TandemVmSetInt("bits:2", 1);
    poses.Tick(1.0, 1u);
    TandemVmEqualInt(TandemVmGetInt("loads"), 1, "the workspot's resource loaded");
    TandemVmEqualStr(TandemVmGetStr("pose"), "2 true 1 0 0 false false true", "asked: in a workspot, authored for the rig (1), no tier, no scene, the rig known");
    TandemVmEqualStr(TandemVmGetStr("log"), "poses: player 2: plays its workspot (workspot 777)", "said");
    TandemVmAssert(poses.Plays(2u, 777ul), "Activities.reds may play it");
    TandemVmAssert(!poses.Plays(2u, 778ul), "not another workspot");

    poses.Tick(1.1, 1u);
    TandemVmEqualInt(TandemVmGetInt("loads"), 1, "within 0.25 s: no tick");
    poses.Tick(1.3, 1u);
    TandemVmEqualInt(TandemVmGetInt("loads"), 1, "read once");

    TandemVmSetInt("bits:2", 2);
    poses.Tick(1.6, 1u);
    TandemVmAssert(!IsDefined(system.vmVisibility), "nobody looks through its eyes: never hidden");
    TandemVmEqualStr(TandemVmGetStr("pause"), "", "its V's own body, by the pose stream");
    TandemVmAssert(!poses.Plays(2u, 777ul), "not played");
    TandemVmSetInt("bits:2", 0);
    poses.Tick(1.9, 1u);
    TandemVmEqualStr(TandemVmGetStr("pause"), "", "its own body still");
  }

  // A boss's grab of that V (its Activity's flag 8): the rule asked with the
  // pair, which it answers with its stream (128), never hidden.
  public static func TestPairShowsTheStream() -> Void {
    let system: ref<VmTandemSystem>;
    let story: ref<VmStory>;
    let poses = VmPoses.Scene(system, story);
    poses.VmTestRig(2u, 4242ul);
    VmPoses.InWorkspotFlags(2u, 5844984721276190742ul, 9);
    TandemVmSetInt("spot", 2);
    TandemVmSetInt("bits:2", 128);
    poses.Tick(1.0, 1u);
    TandemVmEqualStr(TandemVmGetStr("paired"), "true", "asked with the pair");
    TandemVmEqualStr(TandemVmGetStr("log"), "poses: player 2: its own body, its half of a pair with an NPC (the pose stream) (workspot 5844984721276190742)", "said");
    TandemVmAssert(!IsDefined(system.vmVisibility) || ArraySize(system.vmVisibility.vmLog) == 0, "never hidden");
    TandemVmAssert(!poses.Plays(2u, 5844984721276190742ul), "not played on its own graph");
    // Without the flag: asked without it.
    VmPoses.InWorkspotFlags(2u, 5844984721276190742ul, 1);
    poses.Tick(1.3, 1u);
    TandemVmEqualStr(TandemVmGetStr("paired"), "false", "no pair said");
  }

  // Idle (3): its pose stream paused while it idles; unread data (32) is a
  // fallback, once for that workspot.
  public static func TestIdleAndUnread() -> Void {
    let system: ref<VmTandemSystem>;
    let story: ref<VmStory>;
    let poses = VmPoses.Scene(system, story);
    VmPoses.InWorkspot(2u, 778ul);
    TandemVmSetInt("bits:2", 3);
    poses.Tick(1.0, 1u);
    TandemVmEqualStr(TandemVmGetStr("pause"), "2 true", "its pose stream paused");
    poses.Tick(1.3, 1u);
    TandemVmEqualInt(TandemVmGetInt("pauses"), 1, "once");
    TandemVmSetInt("bits:2", 2 | 32);
    poses.Tick(1.6, 1u);
    TandemVmEqualStr(TandemVmGetStr("pause"), "2 false", "nobody looks through its eyes: its V's own body");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "pose data unread: player 2: workspot 778 or its puppet's rig not read: hidden", "registered");
    poses.Tick(1.9, 1u);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "once for that workspot");
  }

  // A workspot before the puppet's rig is found: not read (it would be read
  // against no rig, unreadable), the rule told "not read yet" (0), nothing
  // hidden or said; once the rig is given up (20 tries) it is read and
  // passed as the rig not known.
  public static func TestRigPending() -> Void {
    let system: ref<VmTandemSystem>;
    let story: ref<VmStory>;
    let poses = VmPoses.Scene(system, story);
    VmPoses.InWorkspot(2u, 780ul);
    TandemVmSetInt("spot", 3);
    poses.Tick(1.0, 1u);
    TandemVmEqualInt(TandemVmGetInt("loads"), 0, "not read while the rig is looked for");
    TandemVmEqualStr(TandemVmGetStr("pose"), "2 true 0 0 0 false false false", "asked: in a workspot, not read yet");
    let now = 1.0;
    let i = 0;
    while i < 20 {
      now += 0.3;
      poses.Tick(now, 1u);
      i += 1;
    }
    TandemVmEqualInt(TandemVmGetInt("loads"), 1, "given up: read");
    TandemVmEqualStr(TandemVmGetStr("pose"), "2 true 3 0 0 false false false", "read against no rig: unreadable (3), the rig not known");
  }

  // The host's puppet in a first-person pose (4): a guest that shares the
  // moment watches it (HostFirstPerson); a workspot that would not load is
  // passed as such (3).
  public static func TestHostFirstPerson() -> Void {
    let system: ref<VmTandemSystem>;
    let story: ref<VmStory>;
    let poses = VmPoses.Scene(system, story);
    poses.VmTestRig(2u, 4242ul);
    story.vmHost = 2u;
    TandemVmSetInt("shared", 1);
    TandemVmSetInt("failLoads", 1);
    VmPoses.InWorkspot(2u, 779ul);
    TandemVmSetInt("bits:2", 2 | 4 | 8);
    poses.Tick(1.0, 1u);
    TandemVmEqualStr(TandemVmGetStr("pose"), "2 true 3 0 0 true false true", "the host's: shared; its workspot did not load (3)");
    TandemVmAssert(poses.HostFirstPerson(), "the host's V in a first-person pose");
    TandemVmEqualStr(TandemVmGetStr("log"), "poses: player 2: hidden, a first-person pose, watched through its eyes (workspot 779)", "said");
    VmPoses.InWorkspot(3u, 0ul);
    ArrayClear(system.vmPlayers);
    ArrayClear(system.vmPuppets);
    poses.Tick(1.3, 1u);
    TandemVmAssert(!poses.HostFirstPerson(), "gone: not");
    TandemVmEqualStr(TandemVmGetStr("forgot"), "2", "its rule forgotten");
  }
}
