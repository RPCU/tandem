// scripts/tandem/Coop.reds' join targets outside the game: what the co-op
// menu passes the plugin and makes of its answers (a join code or an
// address, the host's key in campaigns.txt: core's hosts::KeyOfTarget).

// The rules as core answers them: net::NormalizeJoinCode (relay.cpp: six
// of "0123456789ABCDEFGHJKMNPQRSTVWXYZ", dashes and spaces skipped, O read
// 0, I and L read 1), hosts::KeyOfTarget (hosts.cpp: an address is its own
// key; a code, the key of the recent host whose last code it is, "" else).
public abstract class VmStubsCoop {
  public static func TandemNative_IsJoinCode(text: String) -> Bool {
    return StrLen(VmCoop.Normalized(text)) == 6;
  }

  public static func TandemNative_HostKeyOf(target: String) -> String {
    TandemVmSetStr("keyOf", target);
    let wanted = VmCoop.Normalized(target);
    if StrLen(wanted) != 6 {
      return target;
    }
    let hosts = TandemNative.RecentHosts();
    for host in hosts {
      if StrLen(host.code) > 0 && Equals(VmCoop.Normalized(host.code), wanted) {
        return host.key;
      }
    }
    return "";
  }

  public static func TandemNative_RecentHosts() -> array<TandemHost> {
    return VmCoop.Get().recent;
  }

  // "HOST:PORT" or "HOST" (the default port); no dot: not an address here.
  public static func TandemNative_ParseAddress(text: String) -> TandemHost {
    let host: TandemHost;
    if !StrContains(text, ".") {
      return host;
    }
    host.address = StrContains(text, ":") ? StrBeforeFirst(text, ":") : text;
    host.port = StrContains(text, ":") ? StringToInt(StrAfterFirst(text, ":")) : 7777;
    return host;
  }
}

public class VmCoop {
  public let recent: array<TandemHost>;

  public static func Get() -> ref<VmCoop> {
    let coop = TandemVmGet("coop") as VmCoop;
    if !IsDefined(coop) {
      coop = new VmCoop();
      TandemVmSet("coop", coop);
    }
    return coop;
  }

  public static func Recent(name: String, code: String, key: String, hostId: String) -> Void {
    let host: TandemHost;
    host.name = name;
    host.code = code;
    host.key = key;
    host.hostId = hostId;
    ArrayPush(VmCoop.Get().recent, host);
  }

  // net::NormalizeJoinCode; "" when not a code.
  public static func Normalized(text: String) -> String {
    let alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
    let code = "";
    let upper = StrUpper(text);
    let i = 0;
    while i < StrLen(upper) {
      let c = StrMid(upper, i, 1);
      i += 1;
      if NotEquals(c, "-") && NotEquals(c, " ") {
        if Equals(c, "O") {
          c = "0";
        } else if Equals(c, "I") || Equals(c, "L") {
          c = "1";
        }
        if StrFindFirst(alphabet, c) < 0 || StrLen(code) == 6 {
          return "";
        }
        code += c;
      }
    }
    return StrLen(code) == 6 ? code : "";
  }
}

public class TandemVmTestCoop {
  // A code is what the plugin calls one and has no dot or colon (an address
  // of six base32 characters is still an address).
  public static func TestIsCode() -> Void {
    TandemVmAssert(TandemCoop.IsCode("k7q-2m9"), "a code as typed, lower case and dash");
    TandemVmAssert(TandemCoop.IsCode("K7Q 2M9"), "with a space");
    TandemVmAssert(!TandemCoop.IsCode("K7Q2M9X"), "seven characters");
    TandemVmAssert(!TandemCoop.IsCode("198.51.100.7:7777"), "an address");
    TandemVmAssert(!TandemCoop.IsCode("a.bcde"), "six characters with a dot: a host name");
  }

  // Resolve keeps a code as typed and makes an address "address:port".
  public static func TestResolve() -> Void {
    TandemVmEqualStr(TandemCoop.Resolve("k7q-2m9"), "k7q-2m9", "a code as typed");
    TandemVmEqualStr(TandemCoop.Resolve("198.51.100.7"), "198.51.100.7:7777", "an address, the default port");
    TandemVmEqualStr(TandemCoop.Resolve("198.51.100.7:9000"), "198.51.100.7:9000", "its own port");
    TandemVmEqualStr(TandemCoop.Resolve("nothing"), "", "neither");
  }

  // KeyOf passes the target as it is; the rule answers the recent host's key
  // for its code, an address's own, "" for a code no recent host had.
  public static func TestKeyOf() -> Void {
    VmCoop.Recent("Judy", "K7Q-2M9", "name:Judy", "");
    VmCoop.Recent("Panam", "", "198.51.100.9:7777", "");
    TandemVmEqualStr(TandemCoop.KeyOf("k7q2m9"), "name:Judy", "the recent host's key for its last code");
    TandemVmEqualStr(TandemVmGetStr("keyOf"), "k7q2m9", "passed as typed");
    TandemVmEqualStr(TandemCoop.KeyOf("ZZZ-ZZZ"), "", "a code no recent host had");
    TandemVmEqualStr(TandemCoop.KeyOf("198.51.100.9:7777"), "198.51.100.9:7777", "an address is its own key");
  }

  // The menu's words: a code shown as one (upper case), an address as typed;
  // a recent host's name by its host ID.
  public static func TestShownAndNames() -> Void {
    TandemVmEqualStr(TandemCoop.Shown("k7q-2m9"), "code K7Q-2M9", "Status-CodeTarget, filled");
    TandemVmEqualStr(TandemCoop.Shown("198.51.100.7:7777"), "198.51.100.7:7777", "an address as it is");
    VmCoop.Recent("Judy", "K7Q-2M9", "id:abc", "abc");
    TandemVmEqualStr(TandemCoop.NameOfHostId("abc"), "Judy", "by host ID");
    TandemVmEqualStr(TandemCoop.NameOfHostId("zzz"), "", "unknown");
  }

  // Whom the host's exit sends home (the pause menu's question): nobody for a
  // guest, whose exit ends its own session alone.
  public static func TestWhomTheHostsExitSendsHome() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmEqualStr(TandemCoop.GuestNames(), "", "alone: no question");
    VmSession.Join(2u, "Rook");
    TandemVmEqualStr(TandemCoop.GuestNames(), "Rook", "one");
    VmSession.Join(3u, "Nova");
    VmSession.Join(4u, "");
    TandemVmEqualStr(TandemCoop.GuestNames(), "Rook, Nova and Player 4", "three, one with no name yet");
    TandemVmSetInt("host", 0);
    TandemVmEqualStr(TandemCoop.GuestNames(), "", "a guest: its own exit alone");
  }
}
