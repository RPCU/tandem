// The golden recorder's layout check (tandem.ini golden = on:
// plugin/src/engine/boundary.cpp, docs/architecture/recordings.md, "Golden
// traces"): ArmBoundary finds each call opcode in these functions' bytecode
// with its operand (the callee, its name) where the hooks read it. Never
// called.
public class TandemGoldenProbe {
  public static func ProbeStatic() -> Int32 {
    return TandemGoldenProbe.Target(7);
  }

  public static func Target(n: Int32) -> Int32 {
    return n;
  }

  public func ProbeVirtual() -> Int32 {
    return this.Target2();
  }

  public func Target2() -> Int32 {
    return 2;
  }
}
