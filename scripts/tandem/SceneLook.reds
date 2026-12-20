// Guest: the host's scene fades drawn over the watch camera's picture
// (docs/architecture/scene-replay.md, "Look"). The host's quest began a
// fade (SceneLook); the plugin says what to draw at each moment
// (TandemStory.SceneLookNow, core scene::LookAt): a full-screen rectangle of
// its colour on the HUD layer, at its opacity, set on each camera frame
// (TandemScenes.GuestFrame) and taken off with the camera. Not run in game.

public class TandemSceneFade {
  private let m_widget: ref<inkRectangle>;
  private let m_shown: Bool;

  // What the host's fade is now, drawn (nothing: hidden).
  public func Draw(look: TandemSceneLook) -> Void {
    if !look.on {
      this.Clear();
      return;
    }
    if !this.Build() {
      return;
    }
    this.m_widget.SetTintColor(HDRColor(look.red, look.green, look.blue, 1.0));
    this.m_widget.SetOpacity(ClampF(look.fade, 0.0, 1.0));
    this.m_widget.SetVisible(true);
    if !this.m_shown {
      this.m_shown = true;
      TandemNative.Log(s"scene: the host's fade drawn over our picture (\(look.fade))");
    }
  }

  public func Clear() -> Void {
    if IsDefined(this.m_widget) {
      this.m_widget.SetOpacity(0.0);
      this.m_widget.SetVisible(false);
    }
    if this.m_shown {
      this.m_shown = false;
      TandemNative.Log("scene: the host's fade taken off our picture");
    }
  }

  private func Build() -> Bool {
    if IsDefined(this.m_widget) {
      return true;
    }
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    // No conditional's null into a wref (re.md §13.406).
    let window: wref<inkVirtualWindow> = null;
    if IsDefined(layer) {
      window = layer.GetVirtualWindow();
    }
    if !IsDefined(window) {
      return false;
    }
    // One left by the world before (a load keeps the layer): taken off.
    let stale = 0;
    while stale < 4 && IsDefined(window.GetWidgetByPathName(n"tandem_scene_fade")) {
      window.RemoveChildByName(n"tandem_scene_fade");
      stale += 1;
    }
    let veil = new inkRectangle();
    veil.SetName(n"tandem_scene_fade");
    veil.SetAnchor(inkEAnchor.Fill);
    veil.SetSize(Vector2(3840.0, 2160.0));
    veil.SetTintColor(HDRColor(0.0, 0.0, 0.0, 1.0));
    veil.SetOpacity(0.0);
    veil.SetVisible(false);
    veil.SetInteractive(false);
    veil.Reparent(window);
    this.m_widget = veil;
    return true;
  }
}
