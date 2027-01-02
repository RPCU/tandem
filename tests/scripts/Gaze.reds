// Our own look through another's eyes (scripts/tandem/Gaze.reds): what the script
// tells core and what it does with its answer. How a look turns, holds and goes
// back: tests/gaze_test.cpp.

public abstract class VmStubsGaze {
  public static func TandemGazeRules_Clear() -> Void {
    TandemVmSetStr("gaze", TandemVmGetStr("gaze") + "clear ");
  }

  public static func TandemGazeRules_Tune(mouseX: Float, mouseY: Float, mouseInvertX: Bool, mouseInvertY: Bool, padX: Float, padY: Float, padInvertX: Bool, padInvertY: Bool, mouseScale: Float, padScale: Float, fov: Float) -> Void {}

  public static func TandemGazeRules_Input(vertical: Bool, mouse: Bool, value: Float) -> Void {
    TandemVmSetStr("gaze", TandemVmGetStr("gaze") + s"\(mouse ? "mouse" : "stick") \(vertical ? "up" : "right") \(value) ");
  }

  public static func TandemGazeRules_Toward(from: Vector4, to: Vector4) -> Void {
    TandemVmSetStr("gaze", TandemVmGetStr("gaze") + s"toward \(to.X) from \(from.X) ");
  }

  public static func TandemGazeRules_Ride(i: Float, j: Float, k: Float, r: Float) -> Void {
    TandemVmSetStr("gaze", TandemVmGetStr("gaze") + "rides ");
  }

  // (Core's, core/src/gaze.cpp.)
  public static func TandemGazeRules_Allowed(inHead: Bool, tier: Int32) -> Bool {
    return tier < 5 && (inHead || tier < 3);
  }

  // Turned as the test says ("gazeState": 0 theirs, 1 ours, 2 going back).
  public static func TandemGazeRules_Step(x: Float, y: Float, z: Float, i: Float, j: Float, k: Float, r: Float, allowed: Bool, holds: Bool, ahead: Float) -> TandemGazeView {
    TandemVmSetStr("gaze", TandemVmGetStr("gaze") + s"step\(allowed ? "" : " not ours")\(holds ? " holds" : "") ");
    let view: TandemGazeView;
    view.x = x;
    view.y = y + ahead;
    view.z = z;
    view.r = 1.0;
    view.turned = TandemVmGetInt("gazeState") == 1;
    view.theirs = TandemVmGetInt("gazeState") == 0;
    view.yaw = view.theirs ? 0.0 : 30.0;
    return view;
  }
}

// The game's settings and the frame's widgets are the game's: none here.
@replaceMethod(TandemGaze)
private func Tune() -> Void {
  this.m_tunedAt = TandemClock.Real(this.m_game);
}

@replaceMethod(TandemGazeFrame)
public func Show(name: String, leave: String) -> Bool {
  this.m_shown = true;
  TandemVmSetStr("frame", name);
  return TandemVmGetInt("gazeKey") == 1;
}

@replaceMethod(TandemGazeFrame)
public func Hide() -> Void {
  this.m_shown = false;
  TandemVmSetStr("frame", "");
}

@replaceMethod(TandemGazeFrame)
public static func Sweep() -> Void {}

@replaceMethod(TandemGazeFrame)
public func Query() -> String {
  return TandemVmGetStr("frame");
}

@addMethod(TandemGaze)
public func VmAxis(name: CName, value: Float) -> Void {
  let consumer: ListenerActionConsumer;
  this.OnAction(TandemVmAction(name, gameinputActionType.AXIS_CHANGE, value), consumer);
}

public class TandemVmTestGaze {
  private static func Made() -> ref<TandemGaze> {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetStr("gaze", "");
    TandemVmSetInt("gazeState", 0);
    return TandemGaze.New(GetGameInstance());
  }

  // What came on the axes, told to core: which axis, whose.
  public static func TestTheAxes() -> Void {
    let gaze = TandemVmTestGaze.Made();
    gaze.VmAxis(n"CameraMouseX", 12.0);
    gaze.VmAxis(n"CameraMouseY", -3.0);
    gaze.VmAxis(n"CameraX", 0.5);
    gaze.VmAxis(n"CameraY", 1.0);
    TandemVmEqualStr(TandemVmGetStr("gaze"), s"mouse right \(12.0) mouse up \(-3.0) stick right \(0.5) stick up \(1.0) ", "each axis");
  }

  // The frame is up with the picture, once, and gone at once with it.
  public static func TestTheFrameLastsAsThePicture() -> Void {
    let gaze = TandemVmTestGaze.Made();
    TandemVmEqualStr(gaze.Query(), "off", "our own eyes");
    gaze.Begin("Judy", n"TandemOptics", "Optics-Leave");
    TandemVmEqualStr(TandemVmGetStr("frame"), "Judy", "whose eyes");
    gaze.Begin("Panam", n"TandemOptics", "Optics-Leave");
    TandemVmEqualStr(TandemVmGetStr("frame"), "Judy", "begun once");
    gaze.End();
    TandemVmEqualStr(TandemVmGetStr("frame"), "", "gone");
    TandemVmEqualStr(gaze.Query(), "off", "over");
  }

  // A frame on foot, one in a car, one that is the scene's.
  public static func TestAStep() -> Void {
    let gaze = TandemVmTestGaze.Made();
    gaze.Begin("Judy", n"TandemSpectate", "Spectate-Leave");
    TandemVmSetStr("gaze", "");
    let at = new Vector4(1.0, 2.0, 3.0, 1.0);
    let turn = new Quaternion(0.0, 0.0, 0.0, 1.0);
    let view = gaze.Step(at, turn, null, true, 0.5);
    TandemVmEqualStr(TandemVmGetStr("gaze"), "step ", "on foot");
    TandemVmAssert(AbsF(view.y - 2.5) < 0.001, "before their eyes");
    TandemVmSetStr("gaze", "");
    let car = VmScene.Car(3ul, t"Vehicle.Test", at);
    TandemVmSetInt("gazeState", 1);
    gaze.Step(at, turn, car, false, 0.0);
    TandemVmEqualStr(TandemVmGetStr("gaze"), "rides step not ours ", "in a car, a cutscene");
    TandemVmAssert(StrBeginsWith(gaze.Query(), "our own 30"), gaze.Query());
    TandemVmSetInt("gazeState", 2);
    gaze.Step(at, turn, null, true, 0.0);
    TandemVmAssert(StrBeginsWith(gaze.Query(), "going back 30"), gaze.Query());
    TandemVmSetInt("gazeState", 0);
  }
}
