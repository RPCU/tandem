// A partner's head hidden from the picture through its eyes
// (scripts/tandem/Spectate.reds HeadParts, IsHeadPart; Optics.reds): the
// mesh names are the game's own, of a man's and a woman's V (research
// appearance.md §13.516).

public class VmMorphMesh extends entMorphTargetSkinnedMeshComponent {
  public let vmHidden: Bool;

  public func TemporaryHide(on: Bool) -> Void {
    this.vmHidden = on;
  }
}

public class VmSkinnedMesh extends entSkinnedMeshComponent {
  public let vmHidden: Bool;

  public func TemporaryHide(on: Bool) -> Void {
    this.vmHidden = on;
  }
}

public class VmMeshedPuppet extends VmNpc {
  public let vmParts: array<ref<IComponent>>;

  public func GetComponents() -> array<ref<IComponent>> {
    return this.vmParts;
  }

  public func VmWear(names: array<String>, morph: Bool) -> Void {
    for name in names {
      let part: ref<IComponent> = morph ? new VmMorphMesh() : new VmSkinnedMesh();
      TandemVmSetNative(part, "name", name);
      ArrayPush(this.vmParts, part);
    }
  }

  // The names of the meshes drawn (or hidden).
  public func VmDrawn(drawn: Bool) -> String {
    let names = "";
    for part in this.vmParts {
      let morph = part as VmMorphMesh;
      let hidden = IsDefined(morph) ? morph.vmHidden : (part as VmSkinnedMesh).vmHidden;
      if NotEquals(hidden, drawn) {
        names += NameToString(part.GetName()) + " ";
      }
    }
    return names;
  }
}

@addMethod(TandemOptics)
public func VmTestThrough(system: ref<TandemSystem>, player: Uint32) -> Void {
  this.m_system = system;
  this.m_target = player;
  this.m_headHidden = true;
}

@addMethod(TandemOptics)
public func VmTestKeep() -> Void {
  this.KeepHeadHidden();
}

@addMethod(TandemOptics)
public func VmTestShow(player: Uint32) -> Void {
  this.ShowHead(player);
}

public class TandemVmTestHeadHide {
  // Two looks one over the other: our own V's under a partner's of its sex
  // (own-sex-parts, 2026-12-26: these are its log's names).
  public static func TestTwoHeadsAreCounted() -> Void {
    let one = TandemVmTestHeadHide.Puppet(4001ul);
    TandemVmEqualStr(TandemPuppetParts.TwoHeads(one), "", "a woman's own head and hair");
    let two = new VmMeshedPuppet();
    two.VmWear(["hh_089_ma__thompson_common", "MorphTargetSkinnedMesh7243", "ht_000_pma__basehead", "t0_000_pma_base__full"], false);
    TandemVmEqualStr(TandemPuppetParts.TwoHeads(two), "", "a man's");
    two.VmWear(["MorphTargetSkinnedMesh7243", "ht_000_pma__basehead", "hh_089_ma__thompson_common", "t0_000_pma_base__full"], false);
    TandemVmEqualStr(TandemPuppetParts.TwoHeads(two), " MorphTargetSkinnedMesh7243 ht_000_pma__basehead hh_089_ma__thompson_common", "ours under it");
    // A hair whose own parts share a name is not a second head.
    let mod = new VmMeshedPuppet();
    mod.VmWear(["ht_000_pma__basehead", "hh_999_mod", "hh_999_mod"], false);
    TandemVmEqualStr(TandemPuppetParts.TwoHeads(mod), "", "one head");
  }

  private static func Puppet(id: Uint64) -> ref<VmMeshedPuppet> {
    let puppet = new VmMeshedPuppet();
    TandemVmPlace(puppet, EntityID.FromHash(id), new Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
    // Seen on a woman's puppet (a log, 2026-12-24).
    puppet.VmWear(["ht_000_pwa__basehead", "MorphTargetSkinnedMesh7243", "MorphTargetSkinnedMesh7561", "MorphTargetSkinnedMesh2004", "hx_000_pwa__basehead_makeup_eyes_01", "i1_000_pwa__morphs_earring_01"], true);
    puppet.VmWear(["t0_000_pwa_base__full_seamfix", "hh_083_wa__ponytail_base_01"], false);
    puppet.VmWear(["t0_000_pwa_base__full", "tx_000_pwa_base__full_tattoo_01", "MorphTargetSkinnedMesh0531", "a0_000_pwa_base_nails_l"], true);
    puppet.VmWear(["l0_000_pwa_base__cs_flat", "a0_001_pwa_base_hq__full8640", "a0_001__personal_link_tpp4537", "t2_206_pma_jacket__tw3_coat1761"], false);
    return puppet;
  }

  // The whole head goes: the head itself, whose name says nothing, was left
  // in the picture (optics2, 2026-12-24: its eyelids and lips from inside).
  public static func TestTheWholeHeadIsHidden() -> Void {
    VmScene.Reset();
    let puppet = TandemVmTestHeadHide.Puppet(71ul);
    let body = "t0_000_pwa_base__full tx_000_pwa_base__full_tattoo_01 MorphTargetSkinnedMesh0531 a0_000_pwa_base_nails_l l0_000_pwa_base__cs_flat a0_001_pwa_base_hq__full8640 a0_001__personal_link_tpp4537 t2_206_pma_jacket__tw3_coat1761 ";
    TandemVmEqualInt(TandemSpectate.HideHeadOf(GetGameInstance(), puppet, true), 8, "head parts");
    TandemVmEqualStr(puppet.VmDrawn(true), body, "its body, arms and clothes alone are drawn");
    TandemSpectate.HideHeadOf(GetGameInstance(), puppet, false);
    TandemVmEqualStr(puppet.VmDrawn(false), "", "shown again whole");
  }

  // Every other sort of head mesh of the creators, man's and woman's.
  public static func TestTheNamesOfAHead() -> Void {
    for name in ["MorphTargetSkinnedMesh1265", "MorphTargetSkinnedMesh6675", "he_000_pma__basehead", "heb_000_pma__basehead_morph", "morph_m__tattoo_07", "beard", "beard_shadow_01", "i1_000_pma__morphs_earring_04"] {
      TandemVmAssert(TandemSpectate.IsHeadPart(name, true), name);
    }
    for name in ["hh_045_ma__short_spiked", "h1_012_ma_hat", "h2_001_helmet", "t0_000_pma_base__full_seamfix", "short", "long", "long2", "buzz", "dreads", "pma_dec", "f1_pma_glasses__gogles_shadow", "i1_020_pma_neck__goggles6842"] {
      TandemVmAssert(TandemSpectate.IsHeadPart(name, false), name);
      TandemVmAssert(!TandemSpectate.IsBodyPart(name), name + ": not the body's");
    }
    for name in ["l1_048_ma_shorts__boxers", "left_arm", "s1_004_ma_boots", "g1_001_ma_gloves", "i0_000_pwa_base__nipple", "a0_003_ma__mantisblade_left", "torso"] {
      TandemVmAssert(!TandemSpectate.IsHeadPart(name, false), name);
    }
    // Worn on the body, under names with no area: the check knows them.
    for name in ["i1_133_pma_full__tactical_gear_baton", "i1_114_pwa_neck__dogtag_johnny1520", "SkinnedMesh0612", "cuff", "shadowmesh"] {
      TandemVmAssert(!TandemSpectate.IsHeadPart(name, false), name);
      TandemVmAssert(TandemSpectate.IsBodyPart(name), name + ": the body's");
    }
  }

  // A look or a hat put on while we look is hidden at the next check; what
  // the check has not hidden is counted; leaving shows the whole head.
  public static func TestALatePartIsHiddenToo() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let puppet = TandemVmTestHeadHide.Puppet(72ul);
    system.Puppet(2u, puppet);
    let optics = new TandemOptics();
    TandemVmEqualStr(optics.QueryHead(), "none", "through nobody's eyes");
    optics.VmTestThrough(system, 2u);
    optics.VmTestKeep();
    TandemVmEqualStr(optics.QueryHead(), "hidden 8 still shown 0", "all of it");
    TandemVmEqualStr(TandemVmGetStr("log"), "optics: the partner's puppet's head hidden (8 parts), still shown 0", "said");
    puppet.VmWear(["MorphTargetSkinnedMesh1265"], true);
    TandemVmEqualStr(optics.QueryHead(), "hidden 8 still shown 1 MorphTargetSkinnedMesh1265", "one came");
    optics.VmTestKeep();
    TandemVmEqualStr(optics.QueryHead(), "hidden 9 still shown 0", "hidden at the next check");
    // Its puppet built anew: that one's head goes too, whole again after.
    let anew = TandemVmTestHeadHide.Puppet(73ul);
    system.vmPuppets[0] = anew;
    TandemVmAssert(StrBeginsWith(optics.QueryHead(), "hidden 9 still shown 8 "), "a new body, its head shown");
    optics.VmTestKeep();
    TandemVmEqualStr(optics.QueryHead(), "hidden 8 still shown 0", "the new body's hidden");
    optics.VmTestShow(2u);
    TandemVmEqualStr(anew.VmDrawn(false), "", "shown again whole on leaving");
    TandemVmEqualStr(optics.QueryHead(), "none", "no view any more");
  }
}

public class VmListener extends AudioSystem {
  public let vmOnCamera: Bool;

  public func SetBDCameraListenerOverride(value: Bool) -> Void {
    this.vmOnCamera = value;
  }
}

public class TandemVmTestOpticsLoad {
  // A save loaded while our V looks through a partner's optics: the old world's
  // scripts hear only its end. What V hears is its own again.
  public static func TestTheListenerIsGivenBack() -> Void {
    VmScene.Reset();
    let audio = new VmListener();
    audio.vmOnCamera = true;
    TandemVmSet("GetAudioSystem", audio);
    let system = VmTandemSystem.Register();
    system.m_optics = new TandemOptics();
    system.m_optics.m_game = GetGameInstance();
    system.m_optics.m_gaze = TandemGaze.New(GetGameInstance());
    system.OnDetach();
    TandemVmAssert(audio.vmOnCamera, "not looking: the game's own is left");
    system.m_optics.m_held = true;
    system.OnDetach();
    TandemVmAssert(!audio.vmOnCamera, "looking: given back");
  }
}
