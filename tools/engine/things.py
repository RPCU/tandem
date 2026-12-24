"""The scene's things for the game's own VM: inventories, attitudes, god modes,
input actions, journal entries, blackboards (as redscript-vm's things.rs and
blackboard.rs answer them), and the systems that find nothing in a scene."""

import struct

NONE = bytes(16)
NEUTRAL, PRESSED, RELEASED = "AIA_Neutral", "BUTTON_PRESSED", "BUTTON_RELEASED"
EMPTY_HANDED = ("TargetingSystem", "AINavigationSystem", "UISystem", "SenseManager", "VisionModeSystem",
                "IMountingFacility", "GamePersistencySystem", "PersistencySystem")  # fmt: skip


def games(self) -> dict:
    """name -> answer(this, args), for the natives the engine has."""
    u64 = self.u64_of
    i32 = lambda raw: struct.unpack_from("<i", raw)[0]  # noqa: E731
    f32 = lambda raw: struct.unpack_from("<f", raw)[0]  # noqa: E731
    boolean = lambda v: struct.pack("<?", bool(v))  # noqa: E731
    integer = lambda v: struct.pack("<i", v)  # noqa: E731
    thing = lambda at: self.things.setdefault(at, {})  # noqa: E731
    of = lambda raw: thing(u64(raw))  # noqa: E731

    def item(a):
        """The gameItemData a V or an NPC holds by that id: its handle."""
        for raw in of(a[0]).get("inventory", []):
            if of(raw)["id"][:16] == a[1][:16]:  # its running number too
                return raw
        return None

    def count(raw) -> int:
        return i32(of(raw)["quantity"]) if raw else 0

    def give(this, a):
        if raw := item(a):
            of(raw)["quantity"] = integer(count(raw) + max(0, i32(a[2])))
            return boolean(True)
        made = self.handle(self.create(self.cls("gameItemData")))
        of(made).update(id=a[1], quantity=integer(max(0, i32(a[2]))))
        of(a[0]).setdefault("inventory", []).append(made)
        return boolean(True)

    def take(this, a):
        raw = item(a)
        if not raw:
            return boolean(False)
        left = count(raw) - max(0, i32(a[2]))
        if left > 0:
            of(raw)["quantity"] = integer(left)
        else:
            of(a[0])["inventory"].remove(raw)
        return boolean(True)

    def list_items(this, a):
        held = [self.held(raw) for raw in of(a[0]).get("inventory", [])]
        self.after = [None, self.array(held, 16)]
        return boolean(True)

    gods = self.gods = {}

    def god(a):
        return gods.setdefault((u64(a[0]), i32(a[1])), [])

    def add_god(this, a):
        if u64(a[2]) not in god(a):
            god(a).append(u64(a[2]))
        return boolean(True)

    def remove_god(this, a):
        had = u64(a[2]) in god(a)
        if had:
            god(a).remove(u64(a[2]))
        return boolean(had)

    relations = self.relations = {}
    neutral = self.enum("EAIAttitude", NEUTRAL)
    group = lambda at: thing(at).get("group", bytes(8))  # noqa: E731

    def relate(this, a):
        relations[a[0][:8], a[1][:8]] = relations[a[1][:8], a[0][:8]] = a[2]

    def towards(this, a):
        return relations.get((group(this), group(u64(a[0]))), neutral)

    def set_group(this, a):
        thing(this)["group"] = a[0][:8]

    def action(a):
        return self.actions.get(bytes(a[0]), (bytes(8), bytes(4), bytes(4)))

    kind = lambda word: self.enum("gameinputActionType", word)  # noqa: E731
    answers = {
        "TransactionSystem.GiveItem": give,
        "TransactionSystem.RemoveItem": take,
        "TransactionSystem.HasItem": lambda this, a: boolean(count(item(a)) > 0),
        "TransactionSystem.GetItemQuantity": lambda this, a: integer(count(item(a))),
        "TransactionSystem.GetItemData": lambda this, a: self.held(item(a) or NONE),
        "TransactionSystem.GetItemInSlot": lambda this, a: self.held(of(a[0]).get(f"slot:{u64(a[1])}", NONE)),
        "TransactionSystem.GetItemList": list_items,
        "gameItemData.GetID": lambda this, a: thing(this).get("id", NONE),
        "gameItemData.GetQuantity": lambda this, a: thing(this).get("quantity", bytes(4)),
        "gameItemData.GetName": lambda this, a: thing(this).get("name", bytes(8)),
        "gameItemData.HasTag": lambda this, a: boolean(u64(a[0]) in thing(this).get("tags", [])),
        "GodModeSystem.AddGodMode": add_god,
        "GodModeSystem.RemoveGodMode": remove_god,
        "GodModeSystem.HasGodMode": lambda this, a: boolean(god(a)),
        "GodModeSystem.GetGodModeCount": lambda this, a: integer(len(god(a))),
        "GodModeSystem.EnableOverride": lambda this, a: boolean(True),
        "GodModeSystem.DisableOverride": lambda this, a: boolean(True),
        "GodModeSystem.ClearGodMode": lambda this, a: None,
        "AttitudeAgent.GetAttitudeGroup": lambda this, a: group(this),
        "AttitudeAgent.SetAttitudeGroup": set_group,
        "AttitudeAgent.SetAttitudeGroupUnsavable": set_group,
        "AttitudeAgent.GetAttitudeTowards": towards,
        "AttitudeAgent.SetAttitudeTowards": lambda this, a: relate(this, [group(this), group(u64(a[0])), a[1]]),
        "AttitudeSystem.SetAttitudeRelation": relate,
        "AttitudeSystem.GetAttitudeRelation": lambda this, a: relations.get((a[0][:8], a[1][:8]), neutral),
        "Entity.GetCurrentAppearanceName": lambda this, a: thing(this).get("appearance", bytes(8)),
        "Entity.ScheduleAppearanceChange": lambda this, a: thing(this).__setitem__("appearance", a[0][:8]),
        "Entity.PrefetchAppearanceChange": lambda this, a: None,
        "JournalManager.GetEntry": lambda this, a: self.named(f"journal:{u64(a[0].ljust(8, bytes(1))) & 0xFFFFFFFF}"),
        "JournalManager.GetEntryHash": lambda this, a: of(a[0]).get("hash", bytes(4)),
        "JournalManager.GetTrackedEntry": lambda this, a: self.named("journal:tracked"),
        "ListenerAction.GetName": lambda this, a: action(a)[0],
        "ListenerAction.GetType": lambda this, a: action(a)[1],
        "ListenerAction.GetValue": lambda this, a: action(a)[2],
        "ListenerAction.IsAction": lambda this, a: boolean(u64(action(a)[0]) and action(a)[0] == a[1][:8]),
        "ListenerAction.IsButtonJustPressed": lambda this, a: boolean(action(a)[1] == kind(PRESSED)),
        "ListenerAction.IsButtonJustReleased": lambda this, a: boolean(action(a)[1] == kind(RELEASED)),
        "GetLocalizedText": lambda this, a: self.raw_text(self.text(self.keep_raw(a[0]))),  # a text of its own
        "TimeSystem.GetActiveTimeDilation": lambda this, a: struct.pack(
            "<f", next((v for k, v in self.values.items() if k.startswith("dilation:")), 1.0)
        ),
        "JournalManager.GetEntryState": lambda this, a: of(a[0]).get("state", bytes(4)),
        "JournalManager.GetParentEntry": lambda this, a: self.held(of(a[0]).get("parent", NONE)),
        "JournalEntry.GetId": lambda this, a: self.journal_text(thing(this).get("id")),
        "TimeSystem.SetTimeDilation": lambda this, a: self.values.__setitem__(f"dilation:{u64(a[0])}", f32(a[1])),
        "TimeSystem.UnsetTimeDilation": lambda this, a: self.values.pop(f"dilation:{u64(a[0])}", None) and None,
    }
    for name in ("inkMenuScenario", "inkIWidgetController", "inkGameController"):
        answers[f"{name}.GetSystemRequestsHandler"] = lambda this, a: NONE
    for owner in EMPTY_HANDED:
        cls = self.cls(owner)
        for f in self.functions(cls).values() if cls else ():
            if self.u32(f + 0xA8) & 1:
                answers.setdefault(f"{owner}.{self.words(self.u64(f + 0x10))}", lambda this, a: bytes(1024))
    boards(self, answers)
    return answers


def boards(self, answers: dict):
    """A blackboard: one per definition, one per entity and definition; each
    value kept under its id, its type's default until set."""
    u64 = self.u64_of

    def board(key: str) -> bytes:
        if key not in self.objects:
            self.objects[key] = self.handle(self.create(self.cls("IBlackboard")))
        return self.named(key)

    def fields(obj: int):
        """(name, type, where) of each field of a script object."""
        cls = self.u64(obj + 0x30)
        while cls:
            for p in self.entries(cls + 0x28):
                holder = self.u64(obj + 0x38) if self.u32(p + 0x28) >> 21 & 1 else obj
                yield self.u64(p + 8), self.u64(p), holder + self.u32(p + 0x20)
            cls = self.u64(cls + 0x10)

    def definitions(this, a) -> bytes:
        """The boards' definitions, as the engine makes them at its start: an
        object each, and in it a different id per value."""
        if "definitions" not in self.objects:
            returns = self.u64(self.u64(self.natives_named("", "GetAllBlackboardDefs")[0] + 0x18))
            every = self.create(self.u64(returns + 0x10))
            self.objects["definitions"] = self.handle(every)
            for board_name, kind, at in fields(every):
                if self.virtual(kind, 0x20) & 0xFF != 9:
                    continue
                one = self.create(self.u64(kind + 0x10))
                self.write(at, self.handle(one))
                for _, value, place in fields(one):
                    self.write(place, struct.pack("<QQ", board_name, place)[: self.virtual(value, 0x10) & 0xFFFFFFFF])
        return self.named("definitions")

    answers["GetAllBlackboardDefs"] = definitions
    answers["BlackboardSystem.Get"] = lambda this, a: board(f"board:{u64(a[0])}")
    answers["BlackboardSystem.GetLocalInstanced"] = lambda this, a: board(f"board:{u64(a[1])}:{u64(a[0])}")
    cls = self.cls("IBlackboard")
    for f in self.functions(cls).values():
        name = self.words(self.u64(f + 0x10))
        if not self.u32(f + 0xA8) & 1:
            continue
        verb = name[:3]
        if verb == "Get":
            answers[f"IBlackboard.{name}"] = lambda this, a: self.things.get(this, {}).get(bytes(a[0]), bytes(1024))
        elif verb == "Set":
            answers[f"IBlackboard.{name}"] = lambda this, a: self.things.setdefault(this, {}).__setitem__(
                bytes(a[0]), self.held(a[1]) if len(a[1]) == 16 and u64(a[1][8:]) > 1 << 40 else a[1]
            )
        elif name.startswith("Register"):
            answers[f"IBlackboard.{name}"] = lambda this, a: self.handle(self.create(self.cls("CallbackHandle")))
        elif name != "Create":
            answers[f"IBlackboard.{name}"] = lambda this, a: None
