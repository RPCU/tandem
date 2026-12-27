// scripts/tandem/OpenWorld.reds outside the game: what a guest's tick reads
// of its NCPD pins, asks the rules (TandemStory's natives,
// core/include/tandem/openworld.hpp) and does with their answers.

// LeadOf, Credited and OwnState as core/src/openworld.cpp answers them; the
// plugin's Mirror (what to set, what was added) answers what the test
// queued (VmOpenWorld); every call recorded.
public abstract class VmStubsOpenWorld {
  // 0 run, 1 wait, 2 mirror.
  public static func TandemStory_ActivitiesLead(grouped: Bool, leader: Uint32, you: Uint32, host: Uint32) -> Int32 {
    TandemVmSetStr("lead", s"\(grouped) \(leader) \(you) \(host)");
    if !grouped || leader == you {
      return 0;
    }
    return leader == host ? 2 : 1;
  }

  // story::kNearMetres = 150.
  public static func TandemStory_ActivityCredited(mirrored: Bool, distance: Float) -> Bool {
    return mirrored && distance >= 0.0 && distance <= 150.0;
  }

  // openworld::IsActivityPin: the NCPD scanner's variants (MinorActivity 75,
  // NCPD gig 126, gang watch 56, outpost 85, hidden stash 64), Dogtown's
  // world encounters (133), its sandbox activities' pins but the repeating
  // drops' (129).
  public static func TandemStory_ActivityPin(variant: Int32, folder: String) -> Bool {
    if variant == 75 || variant == 126 || variant == 56 || variant == 85 || variant == 64 || variant == 133 {
      return true;
    }
    return Equals(folder, "sandbox_activities") && variant != 129;
  }

  // 3 done in our world, else 1; the kept phase (VmOpenWorld.Kept) first.
  public static func TandemStory_ActivityOwnState(marker: Uint32, phase: Int32) -> Int32 {
    let kept = VmOpenWorld.Get().KeptOf(marker);
    let done = kept >= 0 ? kept == 0 : phase == 0;
    return done ? 3 : 1;
  }

  public static func TandemStory_ActivitiesSend(markers: array<Uint32>, phases: array<Int32>) -> Int32 {
    TandemVmSetStr("send", VmOpenWorld.Pairs(markers, phases));
    return 0;
  }

  // openworld::IsRunningPin: the courier variant (129) in a
  // sandbox_activities folder.
  public static func TandemStory_RunningPin(variant: Int32, folder: String) -> Bool {
    return variant == 129 && Equals(folder, "sandbox_activities");
  }

  public static func TandemStory_ActivitiesRunning(markers: array<Uint32>, x: array<Float>, y: array<Float>, z: array<Float>) -> Void {
    TandemVmSetInt("running reads", TandemVmGetInt("running reads") + 1);
    TandemVmSetInt("running", ArraySize(markers));
  }

  // The host's running pins the test queued (VmOpenWorld.running), none
  // unless mirrored.
  public static func TandemStory_ActivitiesHostRunning(mirrored: Bool) -> array<TandemActivityAt> {
    let none: array<TandemActivityAt>;
    return mirrored ? VmOpenWorld.Get().running : none;
  }

  public static func TandemStory_ActivitiesGrouped(waiting: Bool) -> Void {
    TandemVmSetStr("grouped", s"\(waiting)");
  }

  // engine/conversations.cpp: the mixed scenes' quest options closed.
  public static func TandemStory_KeepConversations() -> Int32 {
    TandemVmSetInt("conversations", TandemVmGetInt("conversations") + 1);
    return 0;
  }

  public static func TandemStory_ActivitiesSteps(mirrored: Bool, markers: array<Uint32>, phases: array<Int32>, tracked: array<Bool>) -> array<TandemActivityStep> {
    let world = VmOpenWorld.Get();
    TandemVmSetStr("steps", s"\(mirrored) \(VmOpenWorld.Pairs(markers, phases)) tracked \(ArraySize(tracked))");
    let steps = world.steps;
    ArrayClear(world.steps);
    return steps;
  }

  public static func TandemStory_ActivitiesAdded() -> array<Uint32> {
    let world = VmOpenWorld.Get();
    let added = world.added;
    ArrayClear(world.added);
    return added;
  }

  public static func TandemStory_ActivitiesLift() -> array<TandemActivityStep> {
    let none: array<TandemActivityStep>;
    return none;
  }

  // The engine's setter: a pin takes the phase unless it refuses.
  public static func TandemStory_SetPoiPhase(mappin: ref<IMappin>, phase: Int32) -> Bool {
    let pin = mappin as VmPin;
    if !IsDefined(pin) || pin.vmRefuses {
      return false;
    }
    pin.vmPhase = phase;
    if phase == 0 {
      pin.vmTracked = false;
    }
    return true;
  }

  public static func TandemStory_TrackPin(system: ref<IScriptable>, id: Uint64) -> Bool {
    let mappins = system as VmMappins;
    for mappin in mappins.vmPins {
      let pin = mappin as VmPin;
      if pin.vmId == id {
        pin.vmTracked = true;
        mappins.vmTracked = id;
        return true;
      }
    }
    return false;
  }

  public static func TandemRegions_Leader() -> Uint32 {
    return Cast<Uint32>(TandemVmGetInt("leader"));
  }
}

// The plugin's Mirror's answers a test sets.
public class VmOpenWorld {
  public let steps: array<TandemActivityStep>;
  public let added: array<Uint32>;
  public let keptMarkers: array<Uint32>;
  public let keptPhases: array<Int32>;
  public let running: array<TandemActivityAt>;

  public static func Get() -> ref<VmOpenWorld> {
    let world = TandemVmGet("openworld") as VmOpenWorld;
    if !IsDefined(world) {
      world = new VmOpenWorld();
      TandemVmSet("openworld", world);
    }
    return world;
  }

  public func Step(marker: Uint32, phase: Int32, track: Bool) -> Void {
    let step: TandemActivityStep;
    step.marker = marker;
    step.phase = phase;
    step.track = track;
    ArrayPush(this.steps, step);
  }

  public func KeptOf(marker: Uint32) -> Int32 {
    let i = ArrayFindFirst(this.keptMarkers, marker);
    return i >= 0 ? this.keptPhases[i] : -1;
  }

  public static func Pairs(markers: array<Uint32>, phases: array<Int32>) -> String {
    let out = "";
    let i = 0;
    while i < ArraySize(markers) {
      out += s"\(i > 0 ? " " : "")\(markers[i]):\(i < ArraySize(phases) ? phases[i] : -9)";
      i += 1;
    }
    return StrLen(out) > 0 ? out : "none";
  }
}

public class VmPin extends PointOfInterestMappin {
  public let vmMarker: Uint32;
  public let vmVariant: gamedataMappinVariant;
  public let vmPhase: Int32;
  public let vmTracked: Bool;
  public let vmId: Uint64;
  public let vmRefuses: Bool;

  public func GetJournalPathHash() -> Uint32 {
    return this.vmMarker;
  }

  public func GetVariant() -> gamedataMappinVariant {
    return this.vmVariant;
  }

  public func GetPhase() -> gamedataMappinPhase {
    return IntEnum<gamedataMappinPhase>(this.vmPhase);
  }

  public func IsPlayerTracked() -> Bool {
    return this.vmTracked;
  }

  public func IsActive() -> Bool {
    return true;
  }

  public func IsVisible() -> Bool {
    return true;
  }

  public func GetWorldPosition() -> Vector4 {
    return new Vector4(Cast<Float>(this.vmMarker), 0.0, 0.0, 1.0);
  }

  public func GetNewMappinID() -> NewMappinID {
    let id: NewMappinID;
    id.value = this.vmId;
    return id;
  }
}

public class VmMappins extends MappinSystem {
  public let vmPins: array<ref<IMappin>>;
  public let vmTracked: Uint64;

  public func GetAllMappins() -> array<ref<IMappin>> {
    return this.vmPins;
  }

  public func GetMappin(mappinId: NewMappinID) -> ref<IMappin> {
    for mappin in this.vmPins {
      let pin = mappin as VmPin;
      if pin.vmId == mappinId.value {
        return pin;
      }
    }
    return null;
  }

  public func GetManuallyTrackedMappinID() -> NewMappinID {
    let id: NewMappinID;
    id.value = this.vmTracked;
    return id;
  }

  public func Pin(marker: Uint32, variant: gamedataMappinVariant, phase: Int32) -> ref<VmPin> {
    let pin = new VmPin();
    pin.vmMarker = marker;
    pin.vmVariant = variant;
    pin.vmPhase = phase;
    pin.vmId = Cast<Uint64>(marker) + 1000ul;
    ArrayPush(this.vmPins, pin);
    return pin;
  }
}

// The story system as the open world reads it.
public class VmStory extends TandemStorySystem {
  public let vmYou: Uint32;
  public let vmHost: Uint32;
  public let vmDistance: Float;
  public let vmTier: Int32;
  public let vmNoted: array<String>;

  public func TierOf(player: Uint32) -> Int32 {
    return this.vmTier;
  }

  public func You() -> Uint32 {
    return this.vmYou;
  }

  public func HostPlayer() -> Uint32 {
    return this.vmHost;
  }

  public func DistanceToHost() -> Float {
    return this.vmDistance;
  }

  // Our gigs' owner (Story.reds FollowLead, SetApart): the journal's side
  // of it is Story.reds' own.
  public func FollowLead(ours: Bool) -> Void {
    TandemVmSetStr("apart", s"\(ours)");
  }

  public func NoteActivity(marker: Uint32, own: Int32) -> Void {
    ArrayPush(this.vmNoted, s"\(marker):\(own)");
  }
}

public abstract class VmOpenWorldScene {
  // A guest (player 2) of host 1, with an outpost (11, done here), a hustle
  // (12, open) and a pin that is no NCPD activity (13).
  public static func Guest(out mappins: ref<VmMappins>, out story: ref<VmStory>) -> ref<TandemOpenWorld> {
    VmScene.Reset();
    mappins = new VmMappins();
    TandemVmSet("GetMappinSystem", mappins);
    mappins.Pin(11u, gamedataMappinVariant.OutpostVariant, 0);
    mappins.Pin(12u, gamedataMappinVariant.MinorActivityVariant, 1);
    mappins.Pin(13u, gamedataMappinVariant.FastTravelVariant, 1);
    story = new VmStory();
    story.vmYou = 2u;
    story.vmHost = 1u;
    story.vmDistance = 40.0;
    let world = new TandemOpenWorld();
    world.Start(GetGameInstance(), story);
    return world;
  }
}

public class TandemVmTestOpenWorld {
  // The host sends its NCPD pins' phases (only those), each check.
  public static func TestHostSends() -> Void {
    let mappins: ref<VmMappins>;
    let story: ref<VmStory>;
    let world = VmOpenWorldScene.Guest(mappins, story);
    world.Tick(10.0, true, false);
    TandemVmEqualStr(TandemVmGetStr("send"), "11:0 12:1", "the NCPD pins (not the fast travel one), their phases");
    TandemVmEqualStr(TandemVmGetStr("lead"), "", "the host asks no lead");
  }

  // The host reads its running pins (airdrops) every ten seconds, before
  // its send; none of these pins is one.
  public static func TestHostReadsRunning() -> Void {
    let mappins: ref<VmMappins>;
    let story: ref<VmStory>;
    let world = VmOpenWorldScene.Guest(mappins, story);
    world.Tick(10.0, true, false);
    TandemVmEqualInt(TandemVmGetInt("running reads"), 1, "read at the first check");
    TandemVmEqualInt(TandemVmGetInt("running"), 0, "no running pin among an outpost, a hustle, a fast travel point");
    world.Tick(13.0, true, false);
    TandemVmEqualInt(TandemVmGetInt("running reads"), 1, "not again within 10 s");
    world.Tick(21.0, true, false);
    TandemVmEqualInt(TandemVmGetInt("running reads"), 2, "again after 10 s");
  }

  // A guest asks who leads (grouped, the leader, itself, the host): its
  // activities wait under another's lead, run under its own; the pins show
  // the host's only under the host's.
  public static func TestGuestLead() -> Void {
    let mappins: ref<VmMappins>;
    let story: ref<VmStory>;
    let world = VmOpenWorldScene.Guest(mappins, story);
    TandemVmSetInt("leader", 1);
    world.Tick(10.0, false, true);
    TandemVmEqualStr(TandemVmGetStr("lead"), "true 1 2 1", "grouped, the host leads");
    TandemVmEqualStr(TandemVmGetStr("grouped"), "true", "our activities wait");
    TandemVmEqualStr(TandemVmGetStr("apart"), "false", "and our gigs");
    TandemVmEqualInt(TandemVmGetInt("conversations"), 1, "the side characters' quest options kept closed");
    TandemVmEqualStr(TandemVmGetStr("steps"), "true 11:0 12:1 tracked 2", "the Mirror asked with the host's lead, our pins' phases and tracks");
    TandemVmEqualStr(TandemVmGetStr("log"), "openworld: our NCPD activities wait: the host's world leads here (leader 1)", "said");

    TandemVmSetInt("leader", 3);
    world.Tick(13.0, false, true);
    TandemVmEqualStr(TandemVmGetStr("grouped"), "true", "a third player leads: ours still wait");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("steps"), "false "), "but our pins stay ours");

    TandemVmSetInt("leader", 2);
    world.Tick(16.0, false, true);
    TandemVmEqualStr(TandemVmGetStr("grouped"), "false", "we lead: ours run");
    TandemVmEqualStr(TandemVmGetStr("apart"), "true", "our gigs too (quest-carryover.md, rule (a))");
    TandemVmEqualStr(TandemVmGetStr("log"), "openworld: our NCPD activities run: ours lead here (leader 2)", "said on the change");
    world.Tick(17.0, false, true);
    TandemVmEqualStr(TandemVmGetStr("lead"), "true 2 2 1", "within 3 s: no check");
  }

  // The steps the Mirror answers are applied the engine's way and read back;
  // a pin that will not take its phase is a fallback, once.
  public static func TestStepsApplied() -> Void {
    let mappins: ref<VmMappins>;
    let story: ref<VmStory>;
    let world = VmOpenWorldScene.Guest(mappins, story);
    TandemVmSetInt("leader", 1);
    let refusing = mappins.vmPins[0] as VmPin;
    refusing.vmRefuses = true;
    VmOpenWorld.Get().Step(12u, 0, false);
    VmOpenWorld.Get().Step(11u, 2, false);
    world.Tick(10.0, false, true);
    TandemVmEqualInt((mappins.vmPins[1] as VmPin).vmPhase, 0, "the hustle shows the host's done");
    TandemVmEqualStr(TandemVmGetStr("log"), "openworld: 1 of 2 pin(s) set to the host's", "how many took");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "the outpost would not");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "activity not marked: pin 11 would not take phase 2", "which");
    VmOpenWorld.Get().Step(11u, 2, false);
    world.Tick(13.0, false, true);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said once a pin");
  }

  // What the host's world finished is credited when we were mirrored and
  // within 150 m, with our own state of it (OwnState).
  public static func TestCredit() -> Void {
    let mappins: ref<VmMappins>;
    let story: ref<VmStory>;
    let world = VmOpenWorldScene.Guest(mappins, story);
    TandemVmSetInt("leader", 1);
    ArrayPush(VmOpenWorld.Get().added, 11u);
    ArrayPush(VmOpenWorld.Get().added, 12u);
    world.Tick(10.0, false, true);
    TandemVmEqualStr(s"\(story.vmNoted[0]) \(story.vmNoted[1])", "11:3 12:1", "the outpost done in our world (3), the hustle not (1)");

    ArrayClear(story.vmNoted);
    ArrayPush(VmOpenWorld.Get().keptMarkers, 12u);
    ArrayPush(VmOpenWorld.Get().keptPhases, 0);
    ArrayPush(VmOpenWorld.Get().added, 12u);
    world.Tick(13.0, false, true);
    TandemVmEqualStr(story.vmNoted[0], "12:3", "the phase we kept of a pin we set is ours, not what it shows");

    ArrayClear(story.vmNoted);
    story.vmDistance = 400.0;
    ArrayPush(VmOpenWorld.Get().added, 11u);
    world.Tick(16.0, false, true);
    TandemVmEqualInt(ArraySize(story.vmNoted), 0, "400 m from the host: not ours");
    TandemVmEqualStr(TandemVmGetStr("log"), "openworld: the host's world finished activity 11, we were not with it (400 m)", "said");
  }

  // A pin given back its own phase that the player tracked is tracked again
  // at the next check, the system's way, unless the player tracks another.
  public static func TestTrackGivenBack() -> Void {
    let mappins: ref<VmMappins>;
    let story: ref<VmStory>;
    let world = VmOpenWorldScene.Guest(mappins, story);
    TandemVmSetInt("leader", 2);
    VmOpenWorld.Get().Step(12u, 1, true);
    world.Tick(10.0, false, true);
    TandemVmAssert(!(mappins.vmPins[1] as VmPin).vmTracked, "not in the same call as the phase");
    world.Tick(13.0, false, true);
    TandemVmAssert((mappins.vmPins[1] as VmPin).vmTracked, "tracked again at the next check");
    TandemVmEqualStr(TandemVmGetStr("log"), "openworld: activity 12 tracked again", "said");

    VmOpenWorld.Get().Step(11u, 0, true);
    mappins.vmTracked = 5555ul;
    world.Tick(16.0, false, true);
    world.Tick(19.0, false, true);
    TandemVmAssert(!(mappins.vmPins[0] as VmPin).vmTracked, "the player tracks another pin: theirs wins");
    TandemVmEqualStr(TandemVmGetStr("log"), "openworld: activity 11 left untracked: the player tracks another pin", "said");
  }
}
