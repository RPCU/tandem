"""The tests' small fake world for the game's own VM: what redscript-vm answers
for the game's natives (nix/redscript-vm.patch, world.rs), answered here in
their place. An object is known by its address, a scene's thing by a name:
"player", "GetStatPoolsSystem", "system:<name>", "record:<TweakDBID>".

A native a script subclass of the tests declares again (a fake) runs the
fake's method: the engine calls a final native directly, so its handler asks."""

import math
import struct
import zlib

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

        def native_set(g, a):  # a Variant: its type's address in the low bits' place, its value
            of(a[0])[text(a[1])] = self.variant(a[2])

        self.answers |= {
            "TandemVmPlace": place,
            "TandemVmRemove": remove,
            "TandemVmTag": tag,
            "TandemVmSetNative": native_set,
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
            "TDBID.ToStringDEBUG": lambda this, a: self.read(self.string(f"<TDBID:{u64(a[0]):x}>"), 0x20),
        }
        for name in ("DelayEvent", "DelayCallback", "DelayEventNextFrame", "DelayCallbackNextFrame"):
            games[f"DelaySystem.{name}"] = lambda this, a: bytes(8)
        for name, answer in games.items():
            owner, _, short = name.rpartition(".")
            for f in self.natives_named(owner, short):
                self.replace(f, answer)
        self.getters()
        self.fakes()

    # what the answers are made of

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
        """An engine array of ours: never freed by the engine."""
        room = self.buffer(size * len(items) + 16)
        self.write(room, b"".join(items))
        self.write(room + (size * len(items) + 7 & ~7), struct.pack("<Q", self.never_freed()))
        return struct.pack("<QII", room, len(items), len(items)) if items else self.no_items()

    def no_items(self) -> bytes:
        cell = self.buffer(16)
        self.write(cell, struct.pack("<Q", self.never_freed()))
        return struct.pack("<QII", cell, 0, 0)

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
            fake = self.fake_of(this, short, f)
            answer = self.replaced.get(f)
            if not fake and not answer:
                return self.call(self.originals[f], regs[0], regs[1], regs[2], regs[3])
            kinds = [self.u64(p) for p in self.entries(f + 0x28)]
            args = []
            for kind in kinds:
                if self.virtual(kind, 0x20) & 0xFF == 15:
                    inner = self.u64(kind + 0x10)
                    args.append(self.take_ref(frame, self.name_of(inner), self.virtual(inner, 0x10) & 0xFFFFFFFF))
                else:
                    args.append(self.take(frame, self.virtual(kind, 0x10) & 0xFFFFFFFF))
            self.taken(frame)
            if fake:
                said = self.run_typed(fake, list(zip([self.u64(p) for p in self.entries(fake + 0x28)], args)), this)
            else:
                said = answer(this, args)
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
        """Every native a class of the tests declares again."""
        self._fakes = {}
        for cls in self.classes("Vm").values():
            mine = {self.u64(m + 0x10) for m in self.entries(cls + 0x48)}
            base = self.u64(cls + 0x10)
            while base:
                for m in self.entries(base + 0x48):
                    if self.u32(m + 0xA8) & 1 and self.u64(m + 0x10) in mine:
                        self.replace(m, None)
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
                    self.replace(f, system(self.words(self.u64(f + 0x10)), self.u64(kind + 0x10)))
        for f in self.functions(self.cls("TweakDBInterface")).values():
            if self.words(self.u64(f + 0x10)).endswith("Record") and self.u32(f + 0x34) == 1:
                self.replace(f, lambda this, a: self.named(f"record:<TDBID:{self.u64_of(a[0]):x}>"))

    def handle(self, obj: int) -> bytes:
        """A strong handle to an object made here: its count is never let go."""
        count = self.buffer(16)
        self.write(count, struct.pack("<II", 1 << 20, 1 << 20))
        return struct.pack("<QQ", obj, count)
