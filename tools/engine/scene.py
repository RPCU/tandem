"""The tests' small fake world for the game's own VM: what redscript-vm answers
for the game's natives (nix/redscript-vm.patch, world.rs), answered here in
their place. An object is known by its address, a scene's thing by a name:
"player", "GetStatPoolsSystem", "system:<name>", "record:<TweakDBID>".

A native a script subclass of the tests declares again (a fake) runs the
fake's method: the engine calls a final native directly, so its handler asks."""

import math
import struct
import zlib

import things
from engine import fnv1a64

NONE = bytes(16)


def vector(x=0.0, y=0.0, z=0.0, w=1.0) -> bytes:
    return struct.pack("<4f", x, y, z, w)


def yaw(degrees: float) -> bytes:
    half = math.radians(degrees) / 2
    return struct.pack("<4f", 0, 0, math.sin(half), math.cos(half))


def rotate(turn: bytes, v) -> bytes:
    i, j, k, r = struct.unpack("<4f", turn)
    cross = lambda a, b: (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])  # noqa: E731
    t = cross((i, j, k), v)
    t2 = cross((i, j, k), t)
    return struct.pack("<4f", *(v[n] + 2 * (r * t[n] + t2[n]) for n in range(3)), 0)


def record_id(name: str) -> int:
    return zlib.crc32(name.encode()) | len(name) << 32 if name else 0


class Scene:
    """Mixed into the tests' runner: self.objects holds named handles."""

    def scene(self):
        self.things: dict[int, dict] = {}  # an object's address -> what its natives say
        self.placed: dict[int, bytes] = {}  # an entity's id -> its handle
        self.values: dict[str, float] = {}
        self.originals: dict[int, int] = {}
        self.action_size = self.virtual(self.cls("ListenerAction"), 0x10) & 0xFFFFFFFF
        self.replaced: dict[int, object] = {}
        text = lambda raw: self.text(self.keep_raw(raw))  # noqa: E731
        address = lambda raw: struct.unpack_from("<Q", raw)[0]  # noqa: E731
        u64 = address
        of = lambda raw: self.things.setdefault(address(raw), {})  # noqa: E731
        f32 = lambda raw: struct.unpack_from("<f", raw)[0]  # noqa: E731
        boolean = lambda v: struct.pack("<?", bool(v))  # noqa: E731

        def place(g, a):
            thing = of(a[0])
            thing |= {"id": a[1][:8], "position": a[2], "orientation": yaw(f32(a[3]))}
            self.placed[u64(a[1])] = self.held(a[0])

        def remove(g, a):
            self.placed.pop(u64(of(a[0]).get("id", bytes(8))), None)

        def tag(g, a):
            of(a[0]).setdefault("tags", []).append(u64(a[1]))

        def native_set(g, a):
            word = text(a[1])
            value = self.variant(a[2])
            if word == "inventory":  # an array of handles, ours to hold from now on
                data, _, size = struct.unpack("<QII", value[:16])
                value = [self.read(data + 16 * i, 16) for i in range(size)]
                for raw in value:  # given out as strong and as weak ones: never let go, as handle()'s
                    count = struct.unpack_from("<Q", raw, 8)[0]
                    self.write(count, struct.pack("<II", 1 << 20, 1 << 20))
            of(a[0])[f"slot:{record_id(word[5:])}" if word.startswith("slot:") else word] = value

        def native_get(g, a):  # a Variant, its value inside: a count, a flag, a handle
            value, kind = of(a[0]).get(text(a[1])), {"teleports": "Int32", "managed": "Bool"}.get(text(a[1]))
            if value is None or not kind:
                return bytes(24)
            return struct.pack("<Q", self.type(kind) | 1) + value.ljust(16, b"\0")

        def act(g, a):  # an action's struct: a mark of its own, told apart by it
            mark = struct.pack("<Q", 0xAC710000 + len(self.actions)).ljust(self.action_size, b"\0")
            self.actions[mark] = (a[0][:8], a[1][:4], a[2][:4])
            return mark

        self.answers |= {
            "TandemVmPlace": place,
            "TandemVmRemove": remove,
            "TandemVmTag": tag,
            "TandemVmSetNative": native_set,
            "TandemVmNative": native_get,
            "TandemVmAction": act,
            "TandemVmQueued": lambda g, a: self.array([self.held(e) for e in of(a[0]).get("queued", [])], 16),
            "TandemVmSetTime": lambda g, a: self.values.__setitem__("time", f32(a[0])),
            "TandemVmSetTimeExact": lambda g, a: self.values.__setitem__("time", struct.unpack_from("<d", a[0])[0]),
            "EntityID.FromHash": lambda g, a: a[0][:8],
            "EntityID.ToHash": lambda g, a: a[0][:8],
            "DynamicEntitySystem.GetEntity": lambda g, a: self.found(u64(a[0])),
            "DynamicEntitySystem.IsSpawned": lambda g, a: boolean(u64(a[0]) in self.placed),
            "DynamicEntitySystem.IsManaged": lambda g, a: boolean(
                u64(a[0]) in self.placed and self.things[address(self.placed[u64(a[0])])].get("managed") != b"\0"
            ),
            "DynamicEntitySystem.IsSpawning": lambda g, a: boolean(f"spawning:{u64(a[0])}" in self.objects),
            "DynamicEntitySystem.IsPopulated": lambda g, a: boolean(self.tagged(u64(a[0]))),
            "DynamicEntitySystem.GetTaggedID": lambda g, a: struct.pack("<Q", (self.tagged(u64(a[0])) or [0])[0]),
            "DynamicEntitySystem.GetTaggedIDs": lambda g, a: self.array(
                [struct.pack("<Q", h) for h in self.tagged(u64(a[0]))], 8
            ),
            "DynamicEntitySystem.GetTagged": lambda g, a: self.array(
                [self.held(self.placed[h]) for h in self.tagged(u64(a[0]))], 16
            ),
        }
        flat = struct.pack("<4f", 0, 0, 0, 1)
        say = lambda key, neutral: lambda this, a: self.things.get(this, {}).get(key, neutral)  # noqa: E731

        def turned(axis):
            return lambda this, a: rotate(self.things.get(this, {}).get("orientation", flat), axis)

        def pool(a):
            return f"pool:{u64(a[0])}:{struct.unpack_from('<I', a[1])[0]}"

        def teleport(this, a):
            thing = of(a[0])
            thing |= {"position": a[1], "orientation": yaw(struct.unpack_from("<3f", a[2])[2])}
            thing["teleports"] = struct.pack("<i", struct.unpack("<i", thing.get("teleports", bytes(4)))[0] + 1)

        def world_yaw(this, a):
            i, j, k, r = struct.unpack("<4f", self.things.get(this, {}).get("orientation", flat))
            return struct.pack("<f", math.degrees(math.atan2(2 * (r * k + i * j), 1 - 2 * (j * j + k * k))))

        def set_pool(this, a):
            self.values[pool(a)] = f32(a[2])

        games = {
            "Entity.GetEntityID": say("id", bytes(8)),
            "Entity.GetWorldPosition": say("position", vector()),
            "Entity.GetWorldOrientation": say("orientation", flat),
            "Entity.GetWorldYaw": world_yaw,
            "Entity.GetWorldForward": turned((0, 1, 0)),
            "Entity.GetWorldRight": turned((1, 0, 0)),
            "Entity.GetWorldUp": turned((0, 0, 1)),
            "Entity.IsAttached": lambda this, a: boolean(any(u64(h) == this for h in self.placed.values())),
            "Entity.QueueEvent": lambda this, a: self.things.setdefault(this, {})
            .setdefault("queued", [])
            .append(self.held(a[0])),
            "GameObject.GetGame": lambda this, a: bytes(8),
            "GetGameInstance": lambda this, a: bytes(8),
            "ScriptableSystem.GetGameInstance": lambda this, a: bytes(8),
            "IScriptableSystem.GetGameInstance": lambda this, a: bytes(8),
            "GameInstance.IsValid": lambda this, a: boolean(True),
            "GameInstance.FindEntityByID": lambda this, a: self.found(u64(a[1])),
            "PlayerSystem.GetLocalPlayerMainGameObject": lambda this, a: self.named("player"),
            "PlayerSystem.GetLocalPlayerControlledGameObject": lambda this, a: self.named("player"),
            "ScriptableSystemsContainer.Get": lambda this, a: self.named(f"system:{self.words(u64(a[0]))}"),
            "TeleportationFacility.Teleport": teleport,
            "gamePuppetBase.GetRecordID": say("record", bytes(8)),
            "VehicleObject.GetRecordID": say("record", bytes(8)),
            "TweakDBRecord.GetID": say("id", bytes(8)),
            "ItemObject.GetItemID": say("item", bytes(16)),
            "IComponent.GetName": say("name", bytes(8)),
            "GameInstance.GetEngineTime": lambda this, a: self.time(),
            "GameInstance.GetSimTime": lambda this, a: self.time(),
            "GameInstance.GetPlaythroughTime": lambda this, a: self.time(),
            "StatPoolsSystem.GetStatPoolValue": lambda this, a: struct.pack("<f", self.values.get(pool(a), 100.0)),
            "StatPoolsSystem.HasStatPoolValueReachedMin": lambda this, a: boolean(
                self.values.get(pool(a), 100.0) <= 0
            ),
            "StatPoolsSystem.RequestSettingStatPoolValue": set_pool,
            "StatPoolsSystem.RequestSettingStatPoolValueIgnoreChangeMode": set_pool,
            "StatPoolsSystem.RequestSettingStatPoolValueCustomLimit": set_pool,
            "StatPoolsSystem.RequestSettingStatPoolMinValue": lambda this, a: self.values.__setitem__(pool(a), 0.0),
            "StatsSystem.GetStatValue": lambda this, a: struct.pack("<f", 0.0),
            "CameraSystem.GetActiveCameraForward": lambda this, a: rotate(
                self.things.get(u64(self.objects.get("player", NONE)), {}).get("orientation", flat), (0, 1, 0)
            ),
            "CameraSystem.GetActiveCameraFOV": lambda this, a: struct.pack("<f", 60.0),
            "ScriptableSystem.QueueRequest": lambda this, a: None,
            "DelaySystem.CancelDelay": lambda this, a: None,
            "DelaySystem.CancelCallback": lambda this, a: None,
            "QuestsSystem.GetFact": lambda this, a: struct.pack("<i", int(self.values.get(f"fact:{u64(a[0])}", 0))),
            "QuestsSystem.SetFact": lambda this, a: self.values.__setitem__(
                f"fact:{u64(a[0])}", struct.unpack_from("<i", a[1])[0]
            ),
            "WorkspotGameSystem.IsActorInWorkspot": lambda this, a: boolean(of(a[0]).get("workspot", b"\0")[0]),
            "TimeSystem.IsTimeDilationActive": lambda this, a: boolean(False),
            "IMountingFacility.IsMountedToAnything": lambda this, a: boolean(False),
            "TargetingSystem.GetLookAtObject": lambda this, a: NONE,
            "GameObject.RegisterInputListener": lambda this, a: None,
            "GameObject.UnregisterInputListener": lambda this, a: None,
            "VehicleObject.GetLinearVelocity": say("velocity", vector(w=0.0)),
            # The game's ask TweakDB for the record's kind, and none is loaded. A
            # stack's id is seed 2; a unique item's gets a running counter each
            # time one is made, which == and the inventory compare (loot.md).
            "ItemID.FromTDBID": lambda this, a: a[0][:8] + struct.pack("<IHBB", 2, 0, 2, 0) if u64(a[0]) else NONE,
            "ItemID.CreateFromSeedWithOffset": self.unique_id,
            # A text widget lays its letters out by the fonts, and none is loaded.
            "inkTextWidget.SetText": lambda this, a: self.things.setdefault(this, {}).__setitem__(
                "text", self.text(self.keep_raw(a[0]))
            ),
            "inkTextWidget.GetText": lambda this, a: self.raw_text(
                self.things.get(this, {}).get("text", "")
            ),
            "TDBID.ToStringDEBUG": lambda this, a: self.raw_text(
                self.records.get(u64(a[0]), f"<TDBID:{u64(a[0]):x}>" if u64(a[0]) else "")
            ),
            "GetLocalizedTextByKey": lambda this, a: self.raw_text(self.words(u64(a[0]))),
            "inkIWidgetController.GetSystemRequestsHandler": lambda this, a: NONE,
        }
        handler = lambda this, a: self.held(self.read(this + 8, 16)) if this else NONE  # noqa: E731
        for name in ("RegisterCallback", "RegisterStaticCallback", "RegisterEvent"):
            games[f"CallbackSystem.{name}"] = lambda this, a: self.registered()
        for name in ("AddTarget", "RemoveTarget", "SetLifetime", "SetRunMode"):
            games[f"CallbackSystemHandler.{name}"] = handler
        for name in ("Unregister",):
            games[f"CallbackSystemHandler.{name}"] = lambda this, a: None
        for name in ("UnregisterCallback", "UnregisterStaticCallback", "DispatchEvent", "DispatchEventAs"):
            games[f"CallbackSystem.{name}"] = lambda this, a: None
        games["CallbackSystemHandler.IsRegistered"] = lambda this, a: boolean(True)
        for name in ("DelayEvent", "DelayCallback", "DelayEventNextFrame", "DelayCallbackNextFrame"):
            games[f"DelaySystem.{name}"] = lambda this, a: bytes(8)
        self.actions: dict[bytes, tuple] = {}
        games = things.games(self) | games
        for name, answer in games.items():
            owner, _, short = name.rpartition(".")
            for f in self.natives_named(owner, short):
                self.replace(f, answer)
        for cls in {base for c in self.classes("Vm").values() if (base := self.native_base(c))}:
            heavy = self.u32(cls + 0x68) > 0x60 or self.u32(cls + 0x70) & 1  # an abstract one makes nothing
            if self.scriptable(cls) and heavy and self.u64(cls + 0x18) not in self.classes_made:
                self.lighten(cls)
        for name in ("gameHitEvent", "gamedamageAttackData", "gameeventsHitEvent", "gameweaponObject", "vehicleBaseObject"):  # an attack asks the running game
            cls = self.cls(name)
            if cls and self.scriptable(cls) and cls not in self.light:
                self.lighten(cls)
        self.getters()
        self.fakes()

    # what the answers are made of

    def native_base(self, cls: int) -> int:
        while cls and not self.u32(cls + 0x70) & 2:
            cls = self.u64(cls + 0x10)
        return cls

    def enum(self, name: str, member: str) -> bytes:
        """A member's value, from the engine's own enumeration (4 bytes)."""
        t = self.type(name) if self.virtual(self.rtti, 0, fnv1a64(name)) else self.virtual(self.rtti, 0x110, fnv1a64(name))
        names, values = self.u64(t + 0x28), self.u64(t + 0x38)
        for i in range(self.u32(t + 0x34)):
            if self.u64(names + 8 * i) == fnv1a64(member):
                return struct.pack("<q", struct.unpack("<q", self.read(values + 8 * i, 8))[0])[:4]
        return bytes(4)

    def unique_id(self, this, a) -> bytes:
        self.numbered = getattr(self, "numbered", 0) + 1
        seed = struct.unpack("<I", a[1][:4])[0] + struct.unpack("<i", a[2][:4])[0]
        return a[0][:8] + struct.pack("<IHBB", seed, self.numbered, 1, 0)

    def journal_text(self, value) -> bytes:
        return self.raw_text(self.text(self.keep_raw(value))) if value else self.raw_text("")

    def raw_text(self, words: str) -> bytes:
        return self.read(self.string(words), 0x20)

    def registered(self) -> bytes:
        self.ints["registered"] = self.ints.get("registered", 0) + 1
        return self.handle(self.create(self.cls("CallbackSystemHandler")))

    def held(self, raw: bytes) -> bytes:
        """One more holder of an object."""
        if count := struct.unpack_from("<Q", raw, 8)[0]:
            self.write(count, struct.pack("<I", self.u32(count) + 1))
        return raw[:16]

    def named(self, key: str) -> bytes:
        return self.held(self.objects.get(key, NONE))

    def found(self, hash_: int) -> bytes:
        return self.held(self.placed.get(hash_, NONE))

    def tagged(self, name: int) -> list[int]:
        return [h for h, raw in self.placed.items() if name in self.things[self.u64_of(raw)].get("tags", [])]

    @staticmethod
    def u64_of(raw: bytes) -> int:
        return struct.unpack_from("<Q", raw)[0]

    def array(self, items: list[bytes], size: int) -> bytes:
        """An engine array, its room from the engine's own allocator: a script
        may add to it, and the engine lets it go."""
        table = self.name("Allocator")
        if not items:
            return struct.pack("<QQ", table, 0)
        cell, got = self.buffer(16), self.buffer(16)
        self.write(cell, struct.pack("<Q", table))
        wide = size * len(items) + 7 & ~7
        self.virtual(cell, 0x08, got, wide + 8, 16)
        room = self.u64(got)
        if not room:
            raise MemoryError("the engine gave no room for an array")
        self.write(room, b"".join(items).ljust(wide, b"\0") + struct.pack("<Q", table))
        return struct.pack("<QII", room, len(items), len(items))

    def variant(self, raw: bytes) -> bytes:
        """A Variant's value: its type at +0 (bit 0: held inside), then the value or where it is."""
        kind, value = struct.unpack_from("<QQ", raw)
        inline, kind = kind & 1, kind & ~7
        size = self.virtual(kind, 0x10) & 0xFFFFFFFF if kind else 0
        return raw[8 : 8 + size].ljust(size, b"\0") if inline else self.read(value, size) if value else bytes(16)

    def time(self) -> bytes:
        """An EngineTime of the scene's seconds, by the engine's own conversion."""
        if not hasattr(self, "_from_seconds"):
            self._from_seconds = self.function("FromFloat", "EngineTime")
        ticks = self.run(self._from_seconds, [("Float", struct.pack("<f", 1.0))], out=8)
        seconds = self.values.get("time", 0.0)
        as_double = struct.unpack("<d", ticks)[0]
        if 0.5 < as_double < 2:  # it keeps a double
            return struct.pack("<d", seconds)
        return struct.pack("<q", round(struct.unpack("<q", ticks)[0] * seconds))

    # standing in for the engine's natives

    def natives_named(self, owner: str, short: str) -> list[int]:
        try:
            table = self.functions(self.cls(owner)) if owner else self.functions()
        except KeyError:
            return []
        return [f for f in table.values() if self.u64(f + 0x10) == fnv1a64(short) and self.u32(f + 0xA8) & 1]

    def replace(self, f: int, answer):
        """answer(this, args) in place of a native's handler; or None for the
        engine's own once a fake was asked."""
        static = self.u32(f + 0xA8) >> 1 & 1
        at = f + (0xF8 if self.u64(f + 0xF0) > 0xFFFFFFFF else 0xF0)
        table = self.name("Opcodes" if static else "Natives")
        if f not in self.originals:
            self.originals[f] = self.u64(table + 8 * self.u32(at))
            self.write(at, struct.pack("<I", (self.static if static else self.handler)(self.door(f))))
        if answer:
            self.replaced[f] = answer

    def door(self, f: int):
        short = self.u64(f + 0x10)

        def native(regs):
            this, frame, out = regs[0], regs[1], regs[2]
            fake = 0 if self.u32(f + 0xA8) >> 1 & 1 else self.fake_of(this, short, f)  # a static one's `this` is its caller's
            answer = self.replaced.get(f)
            if not fake and not answer:
                return self.call(self.originals[f], regs[0], regs[1], regs[2], regs[3])
            args, places = self.arguments(frame, f)
            self.taken(frame)
            if fake:
                said = self.run_typed(fake, list(zip([self.u64(p) for p in self.entries(fake + 0x28)], args)), this)
            else:
                self.after = None
                said = answer(this, args)
            if self.tracing:
                owner = self.words(self.u64(self.u64(f + 0xF0) + 0x18)) + "." if self.u64(f + 0xF0) > 0xFFFFFFFF else ""
                how = " by a fake" if fake else ""
                self.trace(owner + self.words(short), f, args, said if isinstance(said, bytes) else None, how)
            self.give_back(places)
            returns = self.u64(f + 0x18)
            if out and returns and isinstance(said, bytes):
                size = self.virtual(self.u64(returns), 0x10) & 0xFFFFFFFF
                self.write(out, said[:size].ljust(size, b"\0"))
            return 0

        return native

    def fake_of(self, this: int, short: int, f: int) -> int:
        """The script method of that name in the object's own class, or 0."""
        if this < 0x10000:
            return 0
        cls = self.u64(this + 0x30)
        key = (cls, short)
        if key not in self._fakes:
            found = 0
            seen = cls
            while seen and not found and not self.u32(seen + 0x70) & 2:
                found = next(
                    (m for m in self.entries(seen + 0x48) if self.u64(m + 0x10) == short and not self.u32(m + 0xA8) & 1), 0
                )
                seen = self.u64(seen + 0x10)
            self._fakes[key] = found
        return self._fakes[key]

    def fakes(self):
        """Every native a class of the tests declares again; and every final
        script method, called as directly: the fake's body is laid over it
        (its return, parameters, locals and code), for every object: a test's
        objects of such a class are its fakes."""
        self._fakes = {}
        for cls in self.classes("Vm").values():
            mine = {self.u64(m + 0x10): m for m in self.entries(cls + 0x48)}
            base = self.u64(cls + 0x10)
            while base:
                for m in self.entries(base + 0x48):
                    fake = mine.get(self.u64(m + 0x10))
                    if not fake:
                        continue
                    flags = self.u32(m + 0xA8)
                    if flags & 1:
                        self.replace(m, None)
                    elif flags >> 2 & 1 and self.u32(m + 0x34) == self.u32(fake + 0x34):
                        self.write(m + 0x18, self.read(fake + 0x18, 0x90))
                        self.write(m + 0xAC, self.read(fake + 0xAC, 4))
                base = self.u64(base + 0x10)

    def getters(self):
        """A system the game always has: the scene's, else one of its class made
        once. A TweakDB record: the scene's, else none."""

        def system(short, kind):
            def answer(this, args):
                if short not in self.objects:
                    self.objects[short] = self.handle(self.create(kind))
                return self.named(short)

            return answer

        for f in self.functions(self.cls("GameInstance")).values():
            returns = self.u64(f + 0x18)
            if self.u32(f + 0xA8) & 1 and returns and self.words(self.u64(f + 0x10)).startswith("Get"):
                kind = self.u64(returns)
                if self.virtual(kind, 0x20) & 0xFF in (9, 10) and f not in self.replaced:
                    system_class = self.native_base(self.u64(kind + 0x10))
                    if self.scriptable(system_class) and system_class not in self.light:
                        self.lighten(system_class)
                    self.replace(f, system(self.words(self.u64(f + 0x10)), self.u64(kind + 0x10)))
        for f in self.functions(self.cls("TweakDBInterface")).values():
            if self.words(self.u64(f + 0x10)).endswith("Record") and self.u32(f + 0x34) == 1:
                self.replace(f, lambda this, a: self.named(f"record:<TDBID:{self.u64_of(a[0]):x}>"))

    def handle(self, obj: int) -> bytes:
        """A strong handle to an object made here: its count is never let go."""
        count = self.buffer(16)
        self.write(count, struct.pack("<II", 1 << 20, 1 << 20))
        raw = struct.pack("<QQ", obj, count)
        self.write(obj + 8, raw)  # its own weak reference: `this` in a script
        return raw
