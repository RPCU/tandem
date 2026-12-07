// The player's co-op playthroughs (plugin/src/campaign_natives.cpp,
// tandem/campaigns.hpp; docs/architecture/coop-menu.md, "Campaigns"): which
// playthroughs are co-op campaigns of ours, and which V a guest last joined
// each host with. Keep the two in sync: tools/check-natives.py checks them
// with Natives.reds. Each only takes the plugin's own lock: any thread may
// call it (a menu callback too).

// One save of the main menu's list.
public native struct TandemSave {
  // -1: none
  native let index: Int32;
  native let level: Int32;
  native let location: String;
  native let playthrough: String;
  native let modded: Bool;
}

// A co-op page of the main menu (TandemCoopMenu's navigation); valid: false
// when none was kept.
public native struct TandemMenuPage {
  native let valid: Bool;
  native let page: Int32;
  native let cursor: Int32;
  native let port: Int32;
  native let target: String;
  native let hostKey: String;
  native let hostName: String;
  native let lastCode: String;
  native let joinHostId: String;
}

public native class TandemCampaignNative extends IScriptable {
  // The main menu's list starts over: this many saves, the newest being read.
  public static native func SavesReset(listed: Int32)
  // One save's metadata, as the main menu's callback has it.
  public static native func SaveSeen(index: Int32, playthrough: String, seconds: Float, level: Float, location: String, stamp: Uint64, modded: Bool)
  // A save answered without metadata.
  public static native func SaveInvalid(index: Int32)
  // The main menu's tick: a read whose answers stopped coming gives up, said.
  public static native func SavesCheck()
  // The main menu closes: a read still running is cut, said.
  public static native func SavesStop()
  // The main menu loads this save of its list (-1: a new game, or one it
  // does not know).
  public static native func Loading(index: Int32)
  // A main menu closes on this co-op page: kept a moment for the menu the
  // game may open again at once (TakePage: it, taken; none after a load or
  // once older than a moment).
  public static native func KeepPage(page: TandemMenuPage)
  public static native func TakePage() -> TandemMenuPage
  // A world is loaded: its playthrough time now, whether its save says it is
  // a co-op campaign. True: it is one.
  public static native func WorldLoaded(seconds: Float, marked: Bool) -> Bool
  // The world was saved (its playthrough time then).
  public static native func WorldSaved(seconds: Float)
  // This world is a co-op campaign from now on, or no longer.
  public static native func Mark(on: Bool)
  public static native func IsCampaign() -> Bool
  // The newest save of a co-op campaign in the main menu's list.
  public static native func CampaignSave() -> TandemSave
  // The newest save of the V this host (TandemHost.key) was last joined with.
  public static native func LastV(host: String) -> TandemSave
  // (tests: coop campaign next) The next world loads as a co-op campaign.
  public static native func TestNext()
  // What is known, in one line (coop campaign).
  public static native func CampaignReport() -> String
}
