public class ProbeNull extends IScriptable {
  public let next: ref<ProbeNull>;
  public let n: Int32;
  public func Number() -> Int32 { return 5; }
  public func Place() -> Vector4 { return new Vector4(1.0, 2.0, 3.0, 4.0); }
  public func Next() -> ref<ProbeNull> { return this; }
}
public static func ProbeNone() -> ref<ProbeNull> { return null; }
public static func ProbeNullInt() -> String { let o = ProbeNone(); let v = 3; v = o.Number(); return "went on: " + IntToString(v); }
public static func ProbeNullStruct() -> String { let o = ProbeNone(); let v = new Vector4(9.0, 9.0, 9.0, 9.0); v = o.Place(); return "went on: " + FloatToString(v.X); }
public static func ProbeNullRef() -> String { let o = ProbeNone(); let v = o.Next(); return IsDefined(v) ? "went on: something" : "went on: nothing"; }
public static func ProbeNullField() -> String { let o = ProbeNone(); let v = 3; v = o.n; return "went on: " + IntToString(v); }
public static func ProbeDivide(a: Int32, b: Int32) -> Int32 { return a / b; }
public static func ProbeModulo(a: Int32, b: Int32) -> Int32 { return a % b; }
public static func ProbeText(f: Float, b: Bool, d: Double) -> String { return s"\(f) \(b) \(d) \(gamedataStatType.Health) \(n"abc")"; }
public static func ProbeStrings() -> String {
  let parts = StrSplit("", ",");
  let some = StrSplit("a,,b", ",");
  let all = StrSplit("a,,b", ",", true);
  return s"int \(StringToInt("x12", 7)) \(StringToInt("12x", 7)) \(StringToInt("", 7)) float \(StringToFloat("abc", 7.0)) \(StringToFloat("1.5abc", 7.0)) before [\(StrBeforeFirst("abc", "|"))] after [\(StrAfterFirst("abc", "|"))] split empty \(ArraySize(parts)) some \(ArraySize(some)) all \(ArraySize(all))";
}
public static func ProbeAngles(roll: Float, pitch: Float, yaw: Float) -> String {
  let e = new EulerAngles(roll, pitch, yaw);
  let q = EulerAngles.ToQuat(e);
  let back = Quaternion.ToEulerAngles(q);
  let f = Quaternion.GetForward(q);
  let r = Quaternion.GetRight(q);
  return s"q \(q.i) \(q.j) \(q.k) \(q.r) back \(back.Roll) \(back.Pitch) \(back.Yaw) forward \(f.X) \(f.Y) \(f.Z) right \(r.X) \(r.Y) \(r.Z)";
}
public static func ProbeArrays() -> String {
  let a: array<Int32>;
  ArrayPush(a, 1); ArrayPush(a, 2); ArrayPush(a, 3);
  let past = 8;
  let got = 55;
  got = a[past];
  let out = s"past \(got)";
  ArrayErase(a, 7);
  out += s" erase past \(ArraySize(a))";
  ArrayInsert(a, 9, 4);
  out += s" insert past \(ArraySize(a))";
  ArrayErase(a, 0);
  out += s" erase first \(ArraySize(a)) now \(a[0])";
  return out;
}
public static func ProbeStringOfCall() -> String { let mine = "mine"; let o = new ProbeWords(); return "len " + IntToString(StrLen(o.Word())) + " " + StrMid(o.Word(), 0, 3) + " " + NameToString(o.Name()); }
public class ProbeWords extends IScriptable {
  public func Word() -> String { return "words"; }
  public func Name() -> CName { return n"named"; }
}
public static func ProbeEnumBare() -> Int32 { let e: gamedataStatType; return EnumInt(e); }
public static func ProbeDirtyAll() -> Int32 {
  let a = 1111; let b = 2222.0; let c = true; let d = n"dirty"; let e = gamedataStatType.Health; let f = 3333; let g = 4444; let h = 5555; let i = 6666; let j = 7777;
  if c && Equals(d, n"dirty") { return a + f + g + h + i + j + EnumInt(e) + Cast<Int32>(b); }
  return 0;
}
