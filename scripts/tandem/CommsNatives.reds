// The comms natives (plugin/src/comms_natives.cpp). Keep the two in sync:
// tools/check-natives.py checks them with Natives.reds.

// One change to make on screen (kind 1 show a ping, 2 hide it, 3 outline a
// linked player's tag or reveal, 4 stop, 5 our link with `player` changed,
// 6 `player`'s waypoint, 12 `player`'s ping `id` answered by player
// `before`: they pinged the same thing; 0 nobody any more).
public native struct TandemCommsEvent {
  native let kind: Int32;
  native let player: Uint32;
  // pings: the sender's id for it
  native let id: Uint32;
  // pings: 1 spot, 2 enemy, 3 device, 4 loot, 5 vehicle, 6 danger, 7 team
  // target; tags: 0
  // scan, 1 reveal; links: 0 none, 1 we asked, 2 they ask, 3 linked (before:
  // the state it was; a ping shown, 1: with no sound); waypoints: 0 none, 1 a map pin, 2 a tracked point
  native let type: Int32;
  native let before: Int32;
  // 0 none, 1 a shared NPC, 2 a placed entity, 3 a player, 4 a shared
  // traffic vehicle, 5 a player's car
  native let targetKind: Int32;
  // 1: its NpcId; 3: the player; 4: its TrafficId; 5: whose car
  native let npc: Uint32;
  // 2: the entity (the same in every game)
  native let entity: EntityID;
  // Where (plain floats: the script VM aligns struct locals to 8).
  native let x: Float;
  native let y: Float;
  native let z: Float;
  // pings: how long it shows; reveals: how long (0: until off)
  native let seconds: Float;
  // hacks (kind 7 show an upload, 8 hide it, 9 show an effect, 10 hide it):
  // the program, the status effect
  native let record: TweakDBID;
  native let effect: TweakDBID;
}

public native class TandemCommsNative extends IScriptable {
  public static native func Update() -> array<TandemCommsEvent>
  // Our ping at a shared NPC, a player or a static entity (all 0: a place):
  // 0 not sent (too fast, pings off, no session), 1 marked, 2 made a danger,
  // 3 taken back.
  public static native func Ping(kind: Int32, npc: Uint32, player: Uint32, entity: EntityID, position: Vector4) -> Int32
  // Our team target ("Mark target"): 0 not sent, 1 marked, 3 cleared (the
  // same target again); ClearTarget: it died (false: none).
  public static native func MarkTarget(npc: Uint32, player: Uint32, entity: EntityID, position: Vector4) -> Int32
  public static native func ClearTarget() -> Bool
  // Another player's quickhack on a shared NPC (Hacks.reds): an upload (step
  // 0 started for `seconds`, 1 done, 2 failed), an effect applied (seconds
  // left) or removed. Shown while linked.
  public static native func PartnerUpload(npc: Uint32, player: Uint32, action: TweakDBID, step: Int32, seconds: Float)
  public static native func PartnerEffect(npc: Uint32, player: Uint32, effect: TweakDBID, applied: Bool, seconds: Float)
  // Another player changed a device (Devices.reds: host, a guest's request;
  // guest, the host's live word): its state bits before and after. A
  // quickhack on it shows while linked.
  public static native func PartnerDevice(entity: EntityID, player: Uint32, before: Int32, after: Int32)
  // Our scan tag (reason 0) or reveal (1) of a shared NPC or a static
  // entity, to linked players.
  public static native func Tag(reason: Int32, on: Bool, seconds: Int32, npc: Uint32, entity: EntityID)
  // A tag of a vehicle only one game runs: kind 4 a shared traffic vehicle
  // (id: its TrafficId), 5 a player's car (id: that player).
  public static native func TagVehicle(reason: Int32, on: Bool, seconds: Int32, kind: Int32, id: Uint32)
  public static native func SetLink(player: Uint32, on: Bool) -> Bool
  // Their link request not taken (reason 1: another came after it): they
  // are told why.
  public static native func DeclineLink(player: Uint32, reason: Int32) -> Bool
  public static native func LinkState(player: Uint32) -> Int32
  public static native func AnyLinked() -> Bool
  // tandem.ini: link (0 auto, 1 ask, 2 off), pings
  public static native func LinkSetting() -> Int32
  public static native func PingsOn() -> Bool
  public static native func SetWaypoint(kind: Int32, position: Vector4)
  public static native func Report() -> String
  // A partner's own journal contact for the phone's call UI (Holocall.reds):
  // id tandem_partner_PLAYER, their name, the picture `avatar`; null when the
  // game's contact class is not as measured. Renamed when their name changes.
  public static native func PartnerContact(player: Uint32, name: String, avatar: TweakDBID) -> ref<JournalContact>
  public static native func RenameContact(contact: ref<JournalContact>, name: String)
}

// The phone's call to a partner, a link's change (core/comms.hpp, its doctests
// in tests/comms_rules_test.cpp; plugin/src/comms_natives.cpp). Pure.
// `setting` as LinkSetting (0 auto, 1 ask, 2 off), states as LinkState.
public native class TandemCommsRules extends IScriptable {
  // -1 links off, -2 accept their request on screen; else the link as it
  // stands (0..3), + 4 when our stale request is withdrawn first.
  public static native func PhoneCall(setting: Int32, state: Int32, offeredThem: Bool, ringing: Bool) -> Int32
  public static native func CallsOn(state: Int32) -> Bool
  public static native func CallWhat(state: Int32) -> String
  // 1 Phone-Cancelled, 2 Comms-LinkSent, 0 nothing.
  public static native func CallNotice(done: Bool, state: Int32, setting: Int32) -> Int32
  // The ping key on a partner's V or car: 0 ping there (linked), 1 call
  // them (ask, or accept), 2 links are off, 3 our call still rings.
  public static native func PressOnPartner(setting: Int32, state: Int32, ringing: Bool) -> Int32
  // 0 nothing, 1 gone, 2 linked, 3 broken, 4 their new request, 5 ours sent.
  public static native func NewsOf(inSession: Bool, now: Int32, before: Int32, setting: Int32) -> Int32
  public static native func CallEnds(now: Int32, before: Int32, justCalled: Bool) -> Bool
  // The ping key's hint, once: 0 as it is, 1 show it, 2 take it off, 3 off
  // and seen for good.
  public static native func TipStep(owed: Bool, shown: Bool, calm: Bool, pressed: Bool, now: Float, since: Float) -> Int32
  public static native func TipReach() -> Float
  // A passenger's waypoint offered at the wheel (Follow.reds): 0 it stays, 1
  // over, 2 taken.
  public static native func FollowStep(taken: Bool, stands: Bool, busy: Bool, now: Float, since: Float) -> Int32
  // The call view's time is up (Holocall.reds modes 2 calling, 3 on the
  // call, `choices` its choices up, 4 not taken).
  public static native func CallLapsed(mode: Int32, now: Float, since: Float, choices: Bool) -> Bool
}
