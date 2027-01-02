// Our short messages on the game's own side notification (strings.md,
// "Notices"): the small one of its "can't save now", at the side of the
// screen, by its own queue (UIInGameNotificationQueue), with its own look.
// Ours are silent but for an offer, last as long as their words need, and can be
// taken off. One at a time: TandemNoticeLine's turns.

public abstract class TandemToast {
  // `over`: ours that is up goes first.
  public static func Show(game: GameInstance, text: String, seconds: Float, sound: Bool, over: Bool) -> Void {
    let toast = new UIInGameNotificationEvent();
    toast.m_notificationType = UIInGameNotificationType.GenericNotification;
    toast.m_title = text;
    toast.m_overrideCurrentNotification = over;
    toast.m_tandemSeconds = seconds;
    toast.m_tandemSound = sound;
    GameInstance.GetUISystem(game).QueueEvent(toast);
  }

  // Its reason is over.
  public static func Hide(game: GameInstance) -> Void {
    GameInstance.GetUISystem(game).QueueEvent(new UIInGameNotificationRemoveEvent());
  }
}

// How long ours is up (0: a notification of the game's), and with its sound.
@addField(UIInGameNotificationEvent)
public let m_tandemSeconds: Float;

@addField(UIInGameNotificationEvent)
public let m_tandemSound: Bool;

// Never merged into another of its type, as the game's are.
public class TandemToastData extends UIInGameNotificationViewData {
  public func CanMerge(data: ref<GenericNotificationViewData>) -> Bool {
    return false;
  }
}

// The game's own, but for the sound (it plays one for each) and the time (5 s
// for each).
@wrapMethod(UIInGameNotificationQueue)
protected cb func OnUINotification(evt: ref<UIInGameNotificationEvent>) -> Bool {
  if evt.m_tandemSeconds <= 0.0 {
    return wrappedMethod(evt);
  }
  this.AdjustScreenPosition();
  let data = new TandemToastData();
  data.title = evt.m_title;
  data.notificationType = evt.m_notificationType;
  if evt.m_tandemSound {
    data.soundEvent = n"QuestSuccessPopup";
    data.soundAction = n"OnOpen";
  }
  let shown: gameuiGenericNotificationData;
  shown.time = evt.m_tandemSeconds;
  shown.widgetLibraryItemName = n"ingame_popups_side";
  shown.notificationData = data;
  if evt.m_overrideCurrentNotification {
    this.RemoveNotification(evt);
  }
  this.AddNewNotificationData(shown);
  return true;
}

// The side notification's line was made for a few words: one longer than that
// goes on below (SetNotificationData, which has the text, cannot be wrapped:
// redscript does not find it by its signature).
@wrapMethod(GenericNotificationController)
protected cb func OnInitialize() -> Bool {
  let result = wrappedMethod();
  if IsDefined(this as UIInGameNotification) {
    let title = inkWidgetRef.Get(this.m_titleRef) as inkText;
    if IsDefined(title) {
      title.SetWrapping(true, 760.0);
    }
  }
  return result;
}
