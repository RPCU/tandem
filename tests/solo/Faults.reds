// What tools/scripts-solo.py must see, each done here on purpose with nobody
// in a session: run beside the real places every time, so that a script machine
// gone blind fails instead of passing everything. Never part of the mod.
public class TandemSoloFaults extends ScriptableSystem {
  // A body of the game's told to do something.
  protected cb func OnOrder(car: ref<VehicleObject>) -> Void {
    if IsDefined(car) {
      car.ToggleHorn(true);
    }
  }

  // A widget of our own, put into a page of the game's.
  protected cb func OnPanel(page: ref<inkCompoundWidget>) -> Void {
    let panel = new inkVerticalPanel();
    panel.SetVisible(true);
    if IsDefined(page) {
      panel.Reparent(page);
    }
  }

  // A body taken out of the world: the plugin does it on its next frame.
  protected cb func OnDispose(car: ref<VehicleObject>) -> Void {
    if IsDefined(car) {
      TandemWheels.Dispose(car);
    }
  }

  // A field of the game's written.
  protected cb func OnField(event: ref<StimuliEvent>) -> Void {
    if IsDefined(event) {
      event.radius = 100.0;
    }
  }

  // Never at its end: nothing of it is known.
  protected cb func OnNever(car: ref<VehicleObject>) -> Void {
    let k = 0;
    while k >= 0 {
      k = IsDefined(GetPlayer(this.GetGameInstance())) ? 1 : 2;
    }
  }

  // Ends its own process: calls itself until the machine has no stack left.
  protected cb func OnDies() -> Void {
    this.OnDies();
    this.OnDies();
  }

  // Only asks: nothing to say.
  protected cb func OnQuiet(car: ref<VehicleObject>) -> Void {
    if IsDefined(car) && car.IsDestroyed() {
      TandemNative.LogDebug("quiet");
    }
  }
}
