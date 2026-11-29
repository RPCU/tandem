// Records as the rules read them, asked of the plugin
// (plugin/src/record_natives.cpp, tandem/records.hpp, its doctests;
// docs/architecture/mod-compat.md, "Record names"): by id and by the
// record's own data, never by a name, which only another mod gives
// (TDBID.ToStringDEBUG is empty on a clean install). Keep the two in sync:
// tools/check-natives.py checks them. Pure: any thread.

public native class TandemRecords extends IScriptable {
  // What a status effect or character record is to the rules, from its id
  // and its gameplay tags: a mask, 1 a hold on the V's body or camera
  // (NoMovement, NoCameraControl, ForceCrouch), 2 the V's own activity (a
  // body carried, a call, a braindance, a time skip, focus, driving in
  // combat, a locker, a contest, a menu or fast travel blocked, infinite
  // ammo), 4 the phone kept away, 8 weapons away, 16 the story's look
  // (Johnny's relic, Songbird's Blackwall), 32 a crippled or dismembered
  // limb, 64 Johnny.
  public static native func Kinds(id: TweakDBID, tags: array<CName>) -> Int32
  // A record's name from our own table (core/src/record_names.inc), "" when
  // not ours: for the logs, through TandemNames.Of.
  public static native func Name(id: TweakDBID) -> String
  // Its id as text, "<TDBID:XXXXXXXX:XX>", for one without a name.
  public static native func Hash(id: TweakDBID) -> String
}
