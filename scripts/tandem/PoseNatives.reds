// V's first-person-only poses, asked of the plugin (plugin/src/pose_natives.cpp,
// engine/poses.hpp, tandem/poses.hpp; docs/architecture/fpp-poses.md). Keep
// the two in sync: tools/check-natives.py checks them with Natives.reds.
// Game thread (Poses.reds' tick).

public native class TandemPoses extends IScriptable {
  // A loaded workspot, for a body on `bodyRig`: 1 authored for it, 2 first
  // person only, 3 unreadable.
  public static native func WorkspotPose(resource: ref<CResource>, bodyRig: Uint64) -> Int32
  // A loaded scene's player actors' body anim sets (resource path hashes);
  // none: no player actor plays one; [0]: not a scene, or unreadable.
  public static native func SceneBodySets(resource: ref<CResource>) -> array<Uint64>
  // A loaded anim set's rig; 0: not an anim set, or unreadable.
  public static native func AnimSetRig(resource: ref<CResource>) -> Uint64
  // The rigs a scene's sets are for, for a body on `bodyRig`: as WorkspotPose.
  public static native func RigsPose(bodyRig: Uint64, rigs: array<Uint64>, read: Bool) -> Int32
  // One player's puppet, each tick: what it shows (bits 0-1: 0 its body, 1
  // the workspot, 2 hidden), 4 a first-person pose, 8 watched through its
  // eyes, 16 a third-person animation nothing plays here, 32 its data
  // unread, 64 its half of a pair with an NPC (the pose stream shows it).
  // spot, scene: as WorkspotPose (0 not read yet); paired: its Activity's
  // flag 8.
  public static native func PoseUpdate(player: Uint32, workspot: Bool, spot: Int32, tier: Int32, scene: Int32, shared: Bool, spectate: Bool, rigKnown: Bool, paired: Bool) -> Int32
  // Guest: the scene the host's replay names (its resource path hash; 0:
  // none, 1: one with no name).
  public static native func HostScene() -> Uint64
  // That player is gone (0: every one, the session is over).
  public static native func PoseForget(player: Uint32) -> Void
  // WorkspotPose's answer, in words.
  public static native func PoseName(authored: Int32) -> String
}
