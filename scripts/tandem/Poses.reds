// V's first-person-only poses on another player's puppet
// (docs/architecture/fpp-poses.md; research engine/story.md §13.183). Owned
// by TandemSystem, ticked four times a second on the game thread.
//
// Many of V's scene and workspot poses have no third-person animation (the
// wheelchair of q101, a ripperdoc's chair, the beds and floors of scenes):
// the puppet, a third-person body, must not show them posed by an animation
// made for another rig. Decided from the game's own data, never a list:
// - a player in a workspot (its Activity): the workspot resource is loaded
//   here (Codeware's depot) and its final anim sets' rigs are matched
//   against the puppet's own (TandemPoses.WorkspotPose): authored for it,
//   the puppet plays it (Activities.reds asks Plays); not, it is hidden,
//   unless its game says its V plays its half of a pair with an NPC (a
//   boss's grab of it: Activity flag 8), which the pose stream shows;
// - the host's V in tier 4 (Tier4_FPPCinematic, the scene's own tier): a
//   conversation; the scene animates its first-person body. The puppet
//   idles on its own graph (its pose stream paused: TandemStory.PausePose),
//   seated where a workspot is authored for it. Its player actor's body
//   sets are read from the scene the replay names (TandemPoses.HostScene)
//   and their rigs from each set: one for the puppet's rig is a third-person
//   animation nothing plays outside the scene (`pose not playable`);
// - any player's V that its game says a scene animates outside a workspot
//   (PlayerState's flag, kMoveSceneAnim: a tier-3 scene's animation, first
//   person only as every scene's): the same idle (PoseUpdate reads it).
// A guest that shares the host's moment watches a first-person-only
// workspot through the host's eyes (spectating, reason f: Spectate.reds asks
// HostFirstPerson); a conversation only when the player chooses (g).

public class TandemPoseBody {
  public let player: Uint32;
  // The puppet's body rig (its root animated component's), 0 until read.
  public let rig: Uint64;
  public let rigTries: Int32;
  // The workspot it is in (0: none), read or being read.
  public let workspot: Uint64;
  public let spotToken: ref<ResourceToken>;
  // TandemPoses.WorkspotPose's answer (0 while loading).
  public let spot: Int32;
  // The host's scene, read or being read, and its player body sets.
  public let scene: Uint64;
  public let sceneToken: ref<ResourceToken>;
  public let setTokens: array<ref<ResourceToken>>;
  public let sceneAuthored: Int32;
  // TandemPoses.PoseUpdate's last answer, whether we hid it, whether we
  // paused its pose stream (its own idle).
  public let bits: Int32;
  public let hidden: Bool;
  public let idle: Bool;
  public let toldUnread: Uint64;
  public let toldUnplayable: Uint64;
}

public class TandemFppPoses {
  private let m_game: GameInstance;
  private let m_system: wref<TandemSystem>;
  private let m_bodies: array<ref<TandemPoseBody>>;
  private let m_last: Float;
  private let m_hostFirstPerson: Bool;

  public func Start(game: GameInstance, system: ref<TandemSystem>) -> Void {
    this.m_game = game;
    this.m_system = system;
  }

  public func Stop() -> Void {
    for body in this.m_bodies {
      this.Release(body);
    }
    ArrayClear(this.m_bodies);
    TandemPoses.PoseForget(0u);
    this.m_hostFirstPerson = false;
  }

  // The host's V is in a pose only its first-person body has (held as the
  // rule holds it): a guest that shares the moment watches it (reason f).
  public func HostFirstPerson() -> Bool {
    return this.m_hostFirstPerson;
  }

  // The puppet of `player` may play `workspot` on its own graph: one of its
  // anim sets is for the puppet's rig. False while it is being read.
  public func Plays(player: Uint32, workspot: Uint64) -> Bool {
    let body = this.Find(player);
    return IsDefined(body) && body.workspot == workspot && (body.bits & 3) == 1;
  }

  public func Tick(now: Float, you: Uint32) -> Void {
    if now - this.m_last < 0.25 {
      return;
    }
    this.m_last = now;
    let system = this.m_system;
    if !IsDefined(system) {
      return;
    }
    let story = TandemStorySystem.Get(this.m_game);
    let host = IsDefined(story) ? story.HostPlayer() : 0u;
    let players = system.PuppetPlayers();
    let states = TandemActivity.Others();
    let kept: array<ref<TandemPoseBody>>;
    for body in this.m_bodies {
      if ArrayContains(players, body.player) {
        ArrayPush(kept, body);
      } else {
        this.Release(body);
        TandemPoses.PoseForget(body.player);
      }
    }
    this.m_bodies = kept;
    let hostFirst = false;
    for player in players {
      if player != you {
        let body = this.Find(player);
        if !IsDefined(body) {
          body = new TandemPoseBody();
          body.player = player;
          ArrayPush(this.m_bodies, body);
        }
        this.Step(body, states, story, host, host != you && player == host);
        if player == host && (body.bits & 4) != 0 {
          hostFirst = true;
        }
      }
    }
    this.m_hostFirstPerson = hostFirst;
  }

  private func Step(body: ref<TandemPoseBody>, states: array<TandemBusyState>, story: ref<TandemStorySystem>, host: Uint32, isHost: Bool) -> Void {
    let puppet = this.m_system.PuppetOf(body.player);
    if !IsDefined(puppet) {
      return;
    }
    if body.rig == 0ul && body.rigTries < 20 {
      body.rigTries += 1;
      let root = TandemBodies.RootOf(puppet.GetComponents());
      if IsDefined(root) {
        body.rig = ResourceRef.GetHash(root.rig);
        if body.rig != 0ul {
          TandemNative.Log(s"poses: player \(body.player)'s puppet animates rig \(body.rig)");
          // A workspot or scene read before the rig was known was matched
          // against no rig (unreadable, hidden for good): read again for it.
          body.workspot = 0ul;
          body.scene = 0ul;
        }
      }
    }
    // Its workspot, as Activities.reds plays it (a workspot, a bed, a
    // minigame, a shop; a tablet's idle at a screen or a minigame whose
    // poses stop).
    let workspot = 0ul;
    let paired = false;
    let remote = false;
    for state in states {
      if state.player == body.player {
        remote = state.kind == 9;
        workspot = TandemActivity.ShownWorkspot(state.kind, state.flags, state.workspot);
        // Its half of a pair with an NPC (a boss's grab of it): the pose
        // stream shows it (kActivityPaired, activity::Paired on its game).
        paired = (state.flags & 8) != 0;
      }
    }
    // While its rig is still being looked for, a workspot is not read: it
    // would be read against no rig (unreadable: hidden, a fallback said)
    // the moment before the rig is found. The rule hears "not read yet".
    let rigPending = body.rig == 0ul && body.rigTries < 20;
    if workspot != body.workspot && !rigPending {
      body.workspot = workspot;
      body.spot = 0;
      body.spotToken = null;
      if workspot != 0ul {
        body.spotToken = GameInstance.GetResourceDepot().LoadResource(TandemStory.PathOf(workspot));
      }
    }
    if IsDefined(body.spotToken) {
      if body.spotToken.IsLoaded() {
        body.spot = TandemPoses.WorkspotPose(body.spotToken.GetResource(), body.rig);
        body.spotToken = null;
        TandemNative.Log(s"poses: player \(body.player)'s workspot \(workspot): \(TandemPoses.PoseName(body.spot))");
      } else if body.spotToken.IsFailed() {
        body.spot = 3;
        body.spotToken = null;
        TandemNative.Log(s"poses: player \(body.player)'s workspot \(workspot) did not load");
      }
    }
    // The host's scene, read when it holds the host's V in tier 4.
    let tier = isHost && IsDefined(story) ? story.TierOf(host) : 0;
    if tier == 4 {
      this.ReadScene(body);
    }
    let shared = isHost && TandemStory.SpectateShared();
    let bits = TandemPoses.PoseUpdate(body.player, workspot != 0ul, rigPending ? 0 : body.spot, tier, body.sceneAuthored, shared, TandemStory.SpectateOn(), body.rig != 0ul, paired);
    if bits != body.bits {
      TandemNative.Log(s"poses: player \(body.player): \(TandemFppPoses.Describe(bits))\(workspot != 0ul ? s" (workspot \(workspot))" : "")\(tier == 4 ? s" (a first-person cinematic, scene \(body.scene))" : "")");
    }
    body.bits = bits;
    // A pose only its first-person body has: out of sight only while we look
    // through its eyes. Else its V's own body by the pose stream, lying or
    // sitting as it does (2027-01-01: idle, the host stood up through Judy's
    // chair; 2026-12-31: hidden, Jackie talked to nobody).
    let through = isHost && IsDefined(story) && story.WatchesHost();
    let unseen = (bits & 3) == 2;
    // In a camera, a turret or a robot (its remote view): its game shows V's other
    // body meanwhile and the pose it sends is none (a host at Konpeki's Flathead was
    // gone from a guest's sight, 2027-01-01: likely why, not measured): its idle.
    let idle = (bits & 3) == 3 || remote;
    if idle && !body.idle || !idle && body.idle {
      body.idle = idle;
      TandemStory.PausePose(body.player, idle);
    }
    let hide = unseen && through;
    if hide && !body.hidden || !hide && body.hidden {
      body.hidden = hide;
      if hide {
        TandemVisibility.Hide(this.m_game, body.player, n"pose", 0.3);
      } else {
        TandemVisibility.Show(this.m_game, body.player, n"pose", 0.3);
      }
    }
    if (bits & 32) != 0 {
      let what = workspot != 0ul ? workspot : body.scene;
      if what != body.toldUnread {
        body.toldUnread = what;
        TandemDegraded.Fallback("pose data unread", s"player \(body.player): \(workspot != 0ul ? "workspot" : "scene") \(what) or its puppet's rig not read: hidden");
      }
    }
    if (bits & 16) != 0 && body.scene != body.toldUnplayable {
      body.toldUnplayable = body.scene;
      TandemDegraded.Fallback("pose not playable", s"player \(body.player): scene \(body.scene) has a third-person animation of V, nothing plays it outside the scene: \(shared ? "watched" : "hidden")");
    }
  }

  // The host's scene (the replay's), its player actors' body sets, their
  // rigs: TandemPoses.RigsPose for the puppet's rig, once all are read.
  private func ReadScene(body: ref<TandemPoseBody>) -> Void {
    let scene = TandemPoses.HostScene();
    if scene <= 1ul {
      return; // none, or unnamed: the tier says it all
    }
    if scene != body.scene {
      body.scene = scene;
      body.sceneAuthored = 0;
      ArrayClear(body.setTokens);
      body.sceneToken = GameInstance.GetResourceDepot().LoadResource(TandemStory.PathOf(scene));
    }
    if IsDefined(body.sceneToken) {
      if body.sceneToken.IsFailed() {
        body.sceneToken = null;
        body.sceneAuthored = 3;
        return;
      }
      if !body.sceneToken.IsLoaded() {
        return;
      }
      let sets = TandemPoses.SceneBodySets(body.sceneToken.GetResource());
      body.sceneToken = null;
      if ArraySize(sets) == 1 && sets[0] == 0ul {
        body.sceneAuthored = 3;
        return;
      }
      if ArraySize(sets) == 0 {
        body.sceneAuthored = 2;
        TandemNative.Log(s"poses: scene \(scene): no body set of its player actors");
        return;
      }
      for set in sets {
        if ArraySize(body.setTokens) < 8 {
          ArrayPush(body.setTokens, GameInstance.GetResourceDepot().LoadResource(TandemStory.PathOf(set)));
        }
      }
      return;
    }
    if ArraySize(body.setTokens) == 0 {
      return;
    }
    let rigs: array<Uint64>;
    let read = 0;
    for token in body.setTokens {
      if !token.IsFinished() {
        return; // next tick
      }
      if token.IsLoaded() {
        let rig = TandemPoses.AnimSetRig(token.GetResource());
        if rig != 0ul {
          ArrayPush(rigs, rig);
          read += 1;
        }
      }
    }
    body.sceneAuthored = TandemPoses.RigsPose(body.rig, rigs, read > 0);
    TandemNative.Log(s"poses: scene \(scene): \(ArraySize(body.setTokens)) body set(s) of its player, \(read) read: \(TandemPoses.PoseName(body.sceneAuthored))");
    ArrayClear(body.setTokens);
  }

  private func Release(body: ref<TandemPoseBody>) -> Void {
    if body.idle {
      TandemStory.PausePose(body.player, false);
      body.idle = false;
    }
    if body.hidden {
      TandemVisibility.Show(this.m_game, body.player, n"pose", 0.0);
      body.hidden = false;
    }
    body.spotToken = null;
    body.sceneToken = null;
    ArrayClear(body.setTokens);
  }

  private func Find(player: Uint32) -> ref<TandemPoseBody> {
    for body in this.m_bodies {
      if body.player == player {
        return body;
      }
    }
    return null;
  }

  public static func Describe(bits: Int32) -> String {
    let show = bits & 3;
    let said = show == 1 ? "plays its workspot" : show == 2 ? "hidden" : show == 3 ? "idles on its own graph" : "its own body";
    if (bits & 4) != 0 {
      said += ", a first-person pose";
    }
    if (bits & 8) != 0 {
      said += ", watched through its eyes";
    }
    if (bits & 16) != 0 {
      said += ", its third-person animation not playable here";
    }
    if (bits & 32) != 0 {
      said += ", its data unread";
    }
    if (bits & 64) != 0 {
      said += ", a scene's animation plays on its V";
    }
    if (bits & 128) != 0 {
      said += ", its half of a pair with an NPC (the pose stream)";
    }
    return said;
  }

  // cmd poses report: each puppet's state.
  public func Command(command: String) -> Void {
    TandemNative.Log(s"poses: \(ArraySize(this.m_bodies)) puppet(s), host first person \(this.m_hostFirstPerson)");
    for body in this.m_bodies {
      TandemNative.Log(s"poses: player \(body.player): rig \(body.rig), workspot \(body.workspot) (\(TandemPoses.PoseName(body.spot))), scene \(body.scene) (\(TandemPoses.PoseName(body.sceneAuthored))): \(TandemFppPoses.Describe(body.bits))");
    }
  }
}
