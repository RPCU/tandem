// What the VM does where a stand-in had to guess.
public native func ProbeRef(id: script_ref<EntityID>) -> Uint64
public native func ProbeValue(id: EntityID) -> Uint64
public native func ProbeId(h: Uint32) -> EntityID

public class ProbeThing extends IScriptable {
  public let id: EntityID;
  public let list: array<Int32>;
  public func Id() -> EntityID { return this.id; }
  public func List() -> array<Int32> { return this.list; }
  public func Place() -> Vector4 { return new Vector4(1.0, 2.0, 3.0, 4.0); }
}

public static func ProbeMake(h: Uint32) -> ref<ProbeThing> {
  let t = new ProbeThing();
  t.id = ProbeId(h);
  ArrayPush(t.list, 7);
  ArrayPush(t.list, 8);
  ArrayPush(t.list, 9);
  return t;
}
public static func ProbeAdd(a: Int32, b: Int32) -> Int32 { return a * 10 + b; }
public static func ProbeRefLocal(h: Uint32) -> Uint64 {
  let t = ProbeMake(h);
  let id = t.Id();
  return ProbeRef(id);
}
public static func ProbeRefTemporary(h: Uint32) -> Uint64 {
  let t = ProbeMake(h);
  let other: Int32 = 77;
  return ProbeRef(t.Id());
}
public static func ProbeRefTwo(h: Uint32) -> Uint64 {
  let first = ProbeMake(1111u);
  let t = ProbeMake(h);
  let seen = first.Id();
  return ProbeRef(t.Id());
}
public static func ProbeValueTemporary(h: Uint32) -> Uint64 {
  let t = ProbeMake(h);
  return ProbeValue(t.Id());
}
public static func ProbeSizeOfCall() -> Int32 { let t = ProbeMake(1u); let mine: array<Int32>; ArrayPush(mine, 1); return ArraySize(t.List()); }
public static func ProbeIndexOfCall() -> Int32 { let t = ProbeMake(1u); let mine: array<Int32>; ArrayPush(mine, 1); return t.List()[1]; }
public static func ProbeContainsOfCall() -> Bool { let t = ProbeMake(1u); let mine: array<Int32>; ArrayPush(mine, 1); return ArrayContains(t.List(), 9); }
public static func ProbeFieldOfCall() -> Float { let t = ProbeMake(1u); let v = new Vector4(50.0, 60.0, 70.0, 80.0); return t.Place().Y; }
public static func ProbeCast(f: Float) -> Int32 { return Cast<Int32>(f); }
public static func ProbeCastU(f: Float) -> Uint32 { return Cast<Uint32>(f); }
public static func ProbeCast64(f: Float) -> Int64 { return Cast<Int64>(f); }
public static func ProbeCast8(f: Float) -> Int32 { return Cast<Int32>(Cast<Int8>(f)); }
public static func ProbeDirty(n: Int32) -> Int32 { let a = 5921370; let b = 7039851; let c = a + b + n; let id: EntityID = ProbeId(99u); let v = new Vector4(9.0, 9.0, 9.0, 9.0); return c; }
public static func ProbeBareInt() -> Int32 { let x: Int32; return x; }
public static func ProbeBareFloat() -> Float { let x: Float; return x; }
public static func ProbeBareBool() -> Bool { let x: Bool; return x; }
public static func ProbeBareVector() -> Float { let x: Vector4; return x.X + x.Y + x.Z + x.W; }
public static func ProbeBareRecord() -> Uint64 { let x: TweakDBID; return TDBID.ToNumber(x); }
public static func ProbeBareId() -> Uint32 { let x: EntityID; return EntityID.GetHash(x); }
public static func ProbeBareName() -> Bool { let x: CName; return Equals(x, n"None"); }
public static func ProbeBareLoop(n: Int32) -> Int32 { let i = 0; let sum = 0; while i < n { let x: Int32; x += 1; sum = x; i += 1; } return sum; }

// §13.453's own form: the temporary is a native method's answer.
public native class ProbeNative extends IScriptable {
  public native func Id(h: Uint32) -> EntityID;
  public native func IdOf() -> EntityID;
}
public static func ProbeRefNative(h: Uint32) -> Uint64 { let o = new ProbeNative(); return ProbeRef(o.Id(h)); }
public static func ProbeRefNativeBare() -> Uint64 { let o = new ProbeNative(); return ProbeRef(o.IdOf()); }
public static func ProbeRefNativeLocal() -> Uint64 { let o = new ProbeNative(); let id = o.IdOf(); return ProbeRef(id); }
public static func ProbeRefNativeAfter(h: Uint32) -> Uint64 { let o = new ProbeNative(); let id = ProbeId(h); return ProbeRef(id) * 0ul + ProbeRef(o.IdOf()); }
public static func ProbeRefNativeIn(o: ref<ProbeNative>) -> Uint64 { return ProbeRef(o.IdOf()); }
public static func ProbeRefNativeLoop() -> Uint64 {
  let list: array<ref<ProbeNative>>;
  ArrayPush(list, new ProbeNative());
  ArrayPush(list, new ProbeNative());
  let last = 0ul;
  let i = 0;
  while i < ArraySize(list) {
    let o = list[i];
    last = ProbeRef(o.IdOf());
    i += 1;
  }
  return last;
}

// As Codeware's EntityID.ToHash: a struct's own method, its self a script_ref.
@addMethod(EntityID)
public static native func ProbeHash(id: script_ref<EntityID>) -> Uint64
public static func ProbeHashLocal() -> Uint64 { let o = new ProbeNative(); let id = o.IdOf(); return EntityID.ProbeHash(id); }
public static func ProbeHashTemporary() -> Uint64 { let o = new ProbeNative(); return EntityID.ProbeHash(o.IdOf()); }
