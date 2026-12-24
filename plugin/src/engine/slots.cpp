// A slot added to a slot component while its entity is built (see
// slots.hpp; docs/research/engine/stealth.md §13.46).
//
// entSlotComponent as read in the 2.50 exe (RTTI: 0x1A0 bytes, `slots`
// +0x120, `fallbackSlots` +0x130; the rest is not RTTI):
//   +0x140  one binding (0x28 bytes) per slot, a DynArray built when the
//           component attaches to its skeleton (vtable +0x180, 0x140BEED68:
//           0x140405B6C sizes it to `slots`), emptied at its detach;
//   +0x150  the name index, a HashMap<CName, uint32 slot index> (RED4ext's
//           HashMap, hash = the name's high ^ low 32 bits), built once from
//           `slots` after the component is loaded (vtable +0x28, 0x1403F7810).
// GetSlotTransform (native 0x140CA2200 → 0x140CA22E4) and the mounting
// facility's slot lookups (0x140202734, ~60 callers) find a slot by the index
// only, so a slot appended to `slots` is never found (what the scripts saw);
// 0x14032A4D4 then reads `slots[i]` and, once attached, binding i. A slot is
// therefore added only before the attach (no bindings yet), to `slots` and
// to the index together; the attach then binds it with the others.
// The same on 2.51 (RTTI unchanged; vtable 0x14468CA50: +0x28 0x141732040
// builds the index at +0x150 by 0x140419350, the same hash and 0x18-byte
// nodes; +0x180 0x141730D10 → 0x141731850 sizes the bindings at +0x140,
// 0x28 each, to `slots`).
//
// A bike's back seat is given to a bike that is attached, and taken back
// (2.51; the same hashes on 2.50; research vehicles.md §13.469): 0x141731850
// binds slot i by calling 0x141730530(binding i, slot i, component), a
// function of those three alone, so one more slot needs one more binding and
// nothing done to the others. A seat's data (`slotData`) is read by three
// functions: the attach (0x1421E5F20) and the detach (0x1421E6080), which
// count its workspot's users, and the lookup by name (0x1421E62D0), which
// copies the entry out. Ours is answered at that lookup, and the list is left
// as the game made it: the counts stay even whatever becomes of the bike.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "slots.hpp"

#include <RED4ext/HashMap.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/ResourceReference.hpp>
#include <RED4ext/Scripting/Natives/Generated/Quaternion.hpp>
#include <RED4ext/Scripting/Natives/Generated/Vector3.hpp>
#include <RED4ext/Scripting/Natives/Generated/Vector4.hpp>
#include <RED4ext/Scripting/Natives/Generated/ent/IComponent.hpp>
#include <RED4ext/Scripting/Natives/Generated/ent/Slot.hpp>
#include <RED4ext/Scripting/Natives/Generated/ent/SlotComponent.hpp>

#include <atomic>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <format>
#include <optional>

namespace tandem::plugin::engine {
namespace {
// The game's hash of a CName key in its HashMaps (0x14038B480, 0x1401A7990).
struct NameHash {
  std::uint32_t operator()(const RED4ext::CName &name) const noexcept {
    return static_cast<std::uint32_t>(name.hash >> 32) ^ static_cast<std::uint32_t>(name.hash);
  }
};
using NameIndex = RED4ext::HashMap<RED4ext::CName, std::uint32_t, NameHash>;
// The game's nodes (0x1402B2BC8 allocates capacity * 0x1C: 0x18 per node,
// then 4 per bucket) and the map's size (+0x150 to the handle at +0x180).
static_assert(sizeof(NameIndex::Node) == 0x18);
static_assert(sizeof(NameIndex) == 0x30);

struct Bindings {
  void *entries;
  std::uint32_t capacity;
  std::uint32_t size;
};

constexpr std::uint32_t kComponentSize = 0x1A0;
constexpr std::uint32_t kSlotsAt = 0x120;
constexpr std::uint32_t kFallbackSlotsAt = 0x130;
constexpr std::size_t kBindingsAt = 0x140;
constexpr std::size_t kNameIndexAt = 0x150;
static_assert(__builtin_offsetof(RED4ext::ent::SlotComponent, slots) == kSlotsAt);
static_assert(__builtin_offsetof(RED4ext::ent::SlotComponent, fallbackSlots) == kFallbackSlotsAt);
static_assert(sizeof(RED4ext::ent::SlotComponent) == kComponentSize);
static_assert(sizeof(RED4ext::ent::Slot) == 0x30);

RED4ext::CClass *SlotComponentClass() {
  static RED4ext::CClass *const cls = [] {
    auto *rtti = RED4ext::CRTTISystem::Get();
    return rtti ? rtti->GetClass("entSlotComponent") : nullptr;
  }();
  return cls;
}

RED4ext::ent::SlotComponent *AsSlotComponent(RED4ext::ent::IComponent *component) {
  auto *cls = SlotComponentClass();
  if (!component || !cls || !FeatureIsOn(feature::kBodySlots))
    return nullptr;
  auto *type = component->GetType();
  if (!type || !type->IsA(cls))
    return nullptr;
  return reinterpret_cast<RED4ext::ent::SlotComponent *>(component);
}

NameIndex &IndexOf(RED4ext::ent::SlotComponent *component) {
  return *reinterpret_cast<NameIndex *>(reinterpret_cast<std::uint8_t *>(component) + kNameIndexAt);
}

const Bindings &BindingsOf(RED4ext::ent::SlotComponent *component) {
  return *reinterpret_cast<const Bindings *>(reinterpret_cast<std::uint8_t *>(component) +
                                             kBindingsAt);
}

// Why the component's name index is not the one measured ("": it is): every
// slot's name must lead to a slot of that name, the map's own fields must
// agree, and its allocator must be the game's. A component never loaded (a
// script's Clone: its properties copied, nothing built) has an empty index,
// with its allocator: `empty` says so, and the caller enters every slot.
std::string IndexFault(RED4ext::ent::SlotComponent *component, bool &empty) {
  const auto &slots = component->slots;
  auto &index = IndexOf(component);
  empty = false;
  if (!InGameImage(index.allocator))
    return "its name index has no allocator of the game's";
  if (index.capacity == 0 && index.size == 0 && !index.indexTable) {
    empty = true;
    return {};
  }
  if (slots.Size() == 0)
    return "it has no slots of its own";
  if (!index.indexTable || !index.nodeList.nodes || index.size > index.capacity ||
      index.size > slots.Size() || index.nodeList.stride != sizeof(NameIndex::Node) ||
      index.nodeList.capacity < index.capacity)
    return std::format("its name index is not laid out as measured (size {}, capacity {}, stride "
                       "{}, {} slots)",
                       index.size, index.capacity, index.nodeList.stride, slots.Size());
  for (std::uint32_t i = 0; i < slots.Size(); ++i) {
    const auto *found = index.Get(slots.Data()[i].slotName);
    if (!found || *found >= slots.Size() ||
        slots.Data()[*found].slotName != slots.Data()[i].slotName)
      return std::format("its name index does not lead to its slot {}",
                         slots.Data()[i].slotName.ToString());
  }
  return {};
}

bool Finite(const BodySlot &slot) {
  for (const float value : {slot.x, slot.y, slot.z, slot.i, slot.j, slot.k, slot.r})
    if (!std::isfinite(value))
      return false;
  return true;
}
} // namespace

bool CheckBodySlots() {
  bool ok = ClassSizeIs(feature::kBodySlots, "entSlotComponent", kComponentSize);
  ok = PropertyAt(feature::kBodySlots, "entSlotComponent", "slots", kSlotsAt) && ok;
  ok = PropertyAt(feature::kBodySlots, "entSlotComponent", "fallbackSlots", kFallbackSlotsAt) && ok;
  ok = ClassSizeIs(feature::kBodySlots, "entSlot", 0x30) && ok;
  ok = PropertyAt(feature::kBodySlots, "entSlot", "slotName", 0x00) && ok;
  ok = PropertyAt(feature::kBodySlots, "entSlot", "boneName", 0x08) && ok;
  ok = PropertyAt(feature::kBodySlots, "entSlot", "relativePosition", 0x10) && ok;
  ok = PropertyAt(feature::kBodySlots, "entSlot", "relativeRotation", 0x20) && ok;
  if (ok)
    FeatureOn(feature::kBodySlots);
  return ok;
}

std::string AddSlot(RED4ext::ent::IComponent *component, const BodySlot &slot) {
  if (!FeatureIsOn(feature::kBodySlots))
    return "the body slots feature is off";
  auto *slots = AsSlotComponent(component);
  if (!slots)
    return "not a slot component";
  if (slot.name == 0 || slot.bone == 0 || !Finite(slot))
    return "no slot to add (no name, no bone or a transform that is not finite)";
  // Attached: each slot has its binding, and one past them would be read.
  if (BindingsOf(slots).size != 0)
    return "its component is attached already";
  bool empty = false;
  if (auto fault = IndexFault(slots, empty); !fault.empty())
    return fault;
  const RED4ext::CName name(slot.name);
  auto &index = IndexOf(slots);
  // Never built: its slots first, as the game builds it (0x1403F7810: each
  // name once, the first slot of that name).
  if (empty)
    for (std::uint32_t i = 0; i < slots->slots.Size(); ++i)
      index.Insert(slots->slots.Data()[i].slotName, i);
  if (index.Get(name))
    return {};
  if (slots->slots.Size() >= 0xFFFF)
    return "it has too many slots";
  RED4ext::ent::Slot added{};
  added.slotName = name;
  added.boneName = RED4ext::CName(slot.bone);
  added.relativePosition.X = slot.x;
  added.relativePosition.Y = slot.y;
  added.relativePosition.Z = slot.z;
  added.relativeRotation.i = slot.i;
  added.relativeRotation.j = slot.j;
  added.relativeRotation.k = slot.k;
  added.relativeRotation.r = slot.r;
  const std::uint32_t at = slots->slots.Size();
  slots->slots.EmplaceBack(added);
  index.Insert(name, at);
  log::Debug("body slots: {} added on {} (slot {}, {} in its index{})", name.ToString(),
             added.boneName.ToString(), at, index.size, empty ? ", built" : "");
  return {};
}

// ---- a passenger's seat on a vehicle that has none (a bike's) ----

namespace {
constexpr std::uint32_t kSlotDataAt = 0x1A0;
// gameOccupantSlotData as measured (CheckBikeSeat compares each offset). Its
// workspot as a plain resource: the generated type wants the whole of the
// workspot's own to compile, and a reference is the same for any resource.
struct alignas(16) SeatData {
  RED4ext::CName slotName;               // +0x00
  RED4ext::CName syncAnimationTag;       // +0x08
  RED4ext::ResourceReference<> workspot; // +0x10
  std::uint8_t unk28[8];
  RED4ext::Vector4 exitOffset; // +0x30
  std::int32_t role;           // +0x40
  std::uint8_t unk44[12];
};
static_assert(sizeof(SeatData) == 0x50);
static_assert(__builtin_offsetof(SeatData, workspot) == 0x10);
static_assert(__builtin_offsetof(SeatData, exitOffset) == 0x30);
static_assert(__builtin_offsetof(SeatData, role) == 0x40);

RED4ext::DynArray<SeatData> &SeatsOf(RED4ext::ent::SlotComponent *component) {
  return *reinterpret_cast<RED4ext::DynArray<SeatData> *>(
      reinterpret_cast<std::uint8_t *>(component) + kSlotDataAt);
}

// The passenger's role by its name in the running game: the SDK's numbers
// and the scripts' differ by one.
std::optional<std::int32_t> PassengerRole() {
  auto *rtti = RED4ext::CRTTISystem::Get();
  auto *roles = rtti ? rtti->GetEnum("gameMountingSlotRole") : nullptr;
  if (!roles)
    return std::nullopt;
  const RED4ext::CName wanted("Passenger");
  for (std::uint32_t i = 0; i < roles->hashList.Size() && i < roles->valueList.Size(); ++i)
    if (roles->hashList[i] == wanted)
      return static_cast<std::int32_t>(roles->valueList[i]);
  return std::nullopt;
}
// `v` turned by a slot's rotation (none on the game's bikes; a mod's may
// have one).
RED4ext::Vector3 TurnedBy(const RED4ext::Quaternion &q, float x, float y, float z) {
  const float tx = 2.f * (q.j * z - q.k * y), ty = 2.f * (q.k * x - q.i * z),
              tz = 2.f * (q.i * y - q.j * x);
  return {x + q.r * tx + q.j * tz - q.k * ty, y + q.r * ty + q.k * tx - q.i * tz,
          z + q.r * tz + q.i * ty - q.j * tx};
}

// A slot's binding: the animated component it follows (a counted handle), and
// its bone there (-1: none).
struct Binding {
  void *animated;      // +0x00
  void *counted;       // +0x08
  std::int32_t bone;   // +0x10
  std::uint32_t unk14; // +0x14
  std::uint64_t boneName, unk20;
};
static_assert(sizeof(Binding) == 0x28);

constexpr std::uint32_t kBindSlot = 2666076295; // 0x141730530
constexpr std::uint32_t kSeatData = 2867207369; // 0x1421E62D0
using BindSlot = bool (*)(Binding *binding, const RED4ext::ent::Slot *slot,
                          RED4ext::ent::SlotComponent *component);
using GetSeatData = bool (*)(RED4ext::ent::SlotComponent *component, std::uint64_t name,
                             SeatData *out);
BindSlot g_bindSlot = nullptr;
GetSeatData g_originalSeatData = nullptr;
void *g_seatDataTarget = nullptr;
std::int32_t g_passengerRole = 0;
// The code both are (measured on 2.51), compared before anything is hooked.
struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex
  const char *what;
};
constexpr Code kCode[] = {
    // Its walk of `slotData` (+0x1A0, the count +0x1AC, 0x50 an entry), the
    // name in rdx, what it fills in r8; found, the entry copied out whole.
    {kSeatData, 0x00, "40534881eca00000008b81ac0100004c8bca488b91a0010000498bd8488d048048c1e004",
     "a seat's data by its name"},
    {kSeatData, 0x30, "4c3b0a0f84900000004883c250", "a seat's data by its name"},
    {kSeatData, 0xC9, "488bcbe80f000000b001", "a seat's data by its name"},
    // The binding in rcx, the slot in rdx, the component in r8; the binding
    // let go first, then a slot with no names left alone; the bone written.
    {kBindSlot, 0x00, "48895c241855564156488d6c24b94881ecb0000000498bd84c8bf2488bf1e8",
     "a slot's binding"},
    {kBindSlot, 0x23, "49833e00740749837e0800", "a slot's binding"},
    {kBindSlot, 0x167, "0f114610", "a slot's binding"},
};
int Nibble(char c) { return c >= 'a' ? c - 'a' + 10 : c - '0'; }
bool CodeMatches(const Code &code) {
  const auto base = CodeOf(FindAddress(feature::kBikeSeat, code.what, code.hash));
  if (!base)
    return false;
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + code.offset);
  for (std::size_t i = 0; code.bytes[2 * i]; ++i)
    if (at[i] !=
        static_cast<std::uint8_t>(Nibble(code.bytes[2 * i]) << 4 | Nibble(code.bytes[2 * i + 1]))) {
      FeatureOff(feature::kBikeSeat,
                 std::format("{} differs from 2.51 at +0x{:X}", code.what, code.offset + i));
      return false;
    }
  return true;
}
// The seat given, and the one it is like (0: none ever was).
std::atomic<std::uint64_t> g_backSeat{0}, g_backSeatLike{0};

// A seat's data asked for by name: for the back seat of a bike that has it,
// the rider's own, with the passenger's role. The game's answer for
// everything else, a car's real back seat included. Any thread (the engine's
// seven callers: the mounts and the workspots, whose updates may run beside
// the script tick): no lock, no log, no allocation of ours; it reads the
// component's name index, which GiveSeat fills last and TakeSeat empties
// first, both on the script tick.
// alone: nothing: only the seat GiveSeat gave is answered for, and only a
// session gives one.
bool DetourSeatData(RED4ext::ent::SlotComponent *component, std::uint64_t name, SeatData *out) {
  if (g_originalSeatData(component, name, out))
    return true;
  const auto ours = g_backSeat.load(std::memory_order_acquire);
  if (ours == 0 || name != ours || !component || !out || !IndexOf(component).Get(name) ||
      !g_originalSeatData(component, g_backSeatLike.load(std::memory_order_relaxed), out))
    return false;
  out->slotName = RED4ext::CName(name);
  out->role = g_passengerRole;
  return true;
}

// The three fields of a DynArray, its storage apart.
template <class T> struct Raw {
  T *entries;
  std::uint32_t capacity, size;
};
template <class T> Raw<T> &RawOf(RED4ext::DynArray<T> &array) {
  static_assert(sizeof(RED4ext::DynArray<T>) == sizeof(Raw<T>));
  return reinterpret_cast<Raw<T> &>(array);
}

// `array` (of plain values, moved as bytes) with room for one entry more. In a storage of its own
// when it must grow; the old one is left as it is, never freed: an update that runs beside the
// script tick (the workspots', the cameras') may be reading it. A few hundred bytes, once for a
// bike ridden in a session.
template <class T> void MakeRoom(RED4ext::DynArray<T> &array) {
  auto &raw = RawOf(array);
  if (raw.size < raw.capacity)
    return;
  RED4ext::DynArray<T> grown(array.GetAllocator());
  grown.Reserve(raw.size + 2);
  auto &fresh = RawOf(grown);
  std::memcpy(static_cast<void *>(fresh.entries), raw.entries, sizeof(T) * raw.size);
  raw.entries = fresh.entries;
  std::atomic_signal_fence(std::memory_order_seq_cst);
  raw.capacity = fresh.capacity;
  fresh = {};
}

// The name entered in the index, in the same way. In place: a node filled,
// then linked by one store. Grown: the nodes, the table, the capacity last;
// the game's lookup (0x1417317E0) loads the capacity, then the table, then
// the nodes, so it never reads past an end, and at worst misses once. (A
// node TakeSeat left unused is not on the free list: room is asked of it.)
void EnterName(NameIndex &index, RED4ext::CName name, std::uint32_t at) {
  if (index.size < index.capacity && index.nodeList.nextIdx != NameIndex::INVALID_INDEX) {
    index.Insert(name, at);
    return;
  }
  NameIndex grown(const_cast<RED4ext::Memory::IAllocator *>(index.GetAllocator()));
  grown.Reserve(index.capacity + 4);
  index.ForEach([&](const RED4ext::CName &key, std::uint32_t &value) { grown.Insert(key, value); });
  grown.Insert(name, at);
  index.nodeList = grown.nodeList;
  std::atomic_signal_fence(std::memory_order_seq_cst);
  index.indexTable = grown.indexTable;
  std::atomic_signal_fence(std::memory_order_seq_cst);
  index.capacity = grown.capacity;
  index.size = grown.size;
  grown.indexTable = nullptr;
  grown.capacity = grown.size = 0;
}

RED4ext::DynArray<Binding> &BindingArray(RED4ext::ent::SlotComponent *component) {
  return *reinterpret_cast<RED4ext::DynArray<Binding> *>(
      reinterpret_cast<std::uint8_t *>(component) + kBindingsAt);
}

RED4ext::ent::SlotComponent *AsSeats(RED4ext::ent::IComponent *component) {
  auto *slots = AsSlotComponent(component);
  auto *cls = RED4ext::CRTTISystem::Get()->GetClass("gameOccupantSlotComponent");
  return slots && cls && component->GetType()->IsA(cls) ? slots : nullptr;
}

// The slot's binding let go: what binding a slot with no names does.
void Unbind(Binding &binding, RED4ext::ent::SlotComponent *component) {
  const RED4ext::ent::Slot none{};
  g_bindSlot(&binding, &none, component);
}
} // namespace

bool CheckBikeSeat() {
  constexpr auto f = feature::kBikeSeat;
  bool ok = ClassSizeIs(f, "entSlotComponent", kComponentSize);
  ok = PropertyAt(f, "entSlotComponent", "slots", kSlotsAt) && ok;
  ok = ClassSizeIs(f, "gameOccupantSlotComponent", 0x1B0) && ok;
  ok = PropertyAt(f, "gameOccupantSlotComponent", "slotData", kSlotDataAt) && ok;
  ok = ClassSizeIs(f, "gameOccupantSlotData", 0x50) && ok;
  ok = PropertyAt(f, "gameOccupantSlotData", "slotName", 0x00) && ok;
  ok = PropertyAt(f, "gameOccupantSlotData", "syncAnimationTag", 0x08) && ok;
  ok = PropertyAt(f, "gameOccupantSlotData", "workSpotResource", 0x10) && ok;
  ok = PropertyAt(f, "gameOccupantSlotData", "exitOffsetFromSlot", 0x30) && ok;
  ok = PropertyAt(f, "gameOccupantSlotData", "role", 0x40) && ok;
  if (ok && !FeatureIsOn(feature::kBodySlots)) {
    FeatureOff(f, "a slot cannot be added to a body (body slots)");
    return false;
  }
  const auto role = PassengerRole();
  if (ok && !role) {
    FeatureOff(f, "gameMountingSlotRole has no Passenger");
    return false;
  }
  if (ok)
    g_passengerRole = *role;
  if (ok && !g_seatDataTarget) {
    FeatureOff(f, "a seat's data lookup is not hooked");
    return false;
  }
  if (ok)
    FeatureOn(f);
  return ok;
}

bool InstallBikeSeat(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  bool ok = true;
  for (const auto &code : kCode)
    ok = CodeMatches(code) && ok; // every mismatch named
  if (!ok)
    return false;
  g_bindSlot = Find<BindSlot>(feature::kBikeSeat, "a slot's binding", kBindSlot);
  g_seatDataTarget = Find<void *>(feature::kBikeSeat, "a seat's data by its name", kSeatData);
  if (!g_bindSlot || !g_seatDataTarget)
    return false;
  if (!sdk->hooking->Attach(handle, g_seatDataTarget, reinterpret_cast<void *>(&DetourSeatData),
                            reinterpret_cast<void **>(&g_originalSeatData))) {
    FeatureOff(feature::kBikeSeat, "could not hook a seat's data by its name");
    g_seatDataTarget = nullptr;
    return false;
  }
  return true;
}

void RemoveBikeSeat(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (g_seatDataTarget)
    sdk->hooking->Detach(handle, g_seatDataTarget);
  g_seatDataTarget = nullptr;
}

std::string GiveSeat(RED4ext::ent::IComponent *component, std::uint64_t name, std::uint64_t like,
                     float x, float y, float z) {
  if (!FeatureIsOn(feature::kBikeSeat))
    return "the bike seat feature is off";
  auto *slots = AsSeats(component);
  if (!slots)
    return "not a vehicle's seats";
  bool empty = false;
  if (auto fault = IndexFault(slots, empty); !fault.empty())
    return fault;
  const RED4ext::CName wanted(name), model(like);
  auto &index = IndexOf(slots);
  if (index.Get(wanted))
    return {};
  auto &bindings = BindingArray(slots);
  if (empty || slots->slots.Size() == 0 || BindingsOf(slots).size != slots->slots.Size())
    return "its seats are not attached";
  const auto *found = index.Get(model);
  const SeatData *data = nullptr;
  for (const auto &seat : SeatsOf(slots))
    if (seat.slotName == model)
      data = &seat;
  if (!found || !data)
    return "it has no driver's seat to copy";
  if (!data->workspot.token)
    return "its driver's seat has no workspot loaded with it";
  const auto place = slots->slots.Data()[*found];
  const auto bound = bindings.Data()[*found];
  if (!bound.animated || bound.bone < 0)
    return "its driver's seat follows no body";
  const auto off = TurnedBy(place.relativeRotation, x, y, z);
  if (!std::isfinite(off.X) || !std::isfinite(off.Y) || !std::isfinite(off.Z))
    return "no place for it";
  auto added = place;
  added.slotName = wanted;
  added.relativePosition.X += off.X;
  added.relativePosition.Y += off.Y;
  added.relativePosition.Z += off.Z;
  // Bound before anything of the bike changes: on the same body and bone as
  // the rider's seat, or not at all.
  Binding binding{.animated = nullptr, .counted = nullptr, .bone = -1};
  g_bindSlot(&binding, &added, slots);
  if (binding.animated != bound.animated || binding.bone != bound.bone || binding.bone < 0) {
    Unbind(binding, slots);
    return std::format("its place was bound to bone {}, the driver's to {}", binding.bone,
                       bound.bone);
  }
  g_backSeatLike.store(like, std::memory_order_relaxed);
  g_backSeat.store(name, std::memory_order_release);
  const std::uint32_t at = slots->slots.Size();
  MakeRoom(slots->slots);
  MakeRoom(bindings);
  // Its binding, its slot, and last its name: found only once whole.
  RawOf(bindings).entries[at] = binding;
  RawOf(slots->slots).entries[at] = added;
  std::atomic_signal_fence(std::memory_order_seq_cst);
  RawOf(bindings).size = at + 1;
  RawOf(slots->slots).size = at + 1;
  std::atomic_signal_fence(std::memory_order_seq_cst);
  EnterName(index, wanted, at);
  return {};
}

std::string TakeSeat(RED4ext::ent::IComponent *component, std::uint64_t name) {
  if (!FeatureIsOn(feature::kBikeSeat))
    return "the bike seat feature is off";
  auto *slots = AsSeats(component);
  if (!slots)
    return "not a vehicle's seats";
  const RED4ext::CName ours(name);
  auto &index = IndexOf(slots);
  const auto *at = index.Get(ours);
  if (!at)
    return {};
  const std::uint32_t last = slots->slots.Size() - 1;
  if (*at != last || slots->slots.Data()[last].slotName != ours)
    return "another slot was added after it";
  // (The index may then be below its capacity with no free node, where the
  // map's own Insert would write to none: the game adds nothing after the
  // load, and anything of ours must go through EnterName.)
  // Out of its chain and no more: put on the free list (HashMap::Remove), it
  // would lead a reader standing on it there.
  for (auto *link = &index.indexTable[NameHash{}(ours) % index.capacity];
       *link != NameIndex::INVALID_INDEX; link = &index.nodeList.nodes[*link].next)
    if (auto &node = index.nodeList.nodes[*link]; node.key == ours) {
      *link = node.next;
      --index.size;
      break;
    }
  std::atomic_signal_fence(std::memory_order_seq_cst);
  RawOf(slots->slots).size = last;
  auto &bindings = RawOf(BindingArray(slots));
  if (bindings.size == last + 1) { // (none once the bike is detached)
    bindings.size = last;
    Unbind(bindings.entries[last], slots);
  }
  return {};
}

std::string Rename(RED4ext::ent::IComponent *component, std::uint64_t name, std::uint64_t id) {
  if (!FeatureIsOn(feature::kBodySlots))
    return "the body slots feature is off";
  auto *slots = AsSlotComponent(component);
  if (!slots)
    return "not a slot component";
  if (name == 0 || id == 0)
    return "no name or no id";
  if (BindingsOf(slots).size != 0)
    return "its component is attached already";
  auto *type = component->GetType();
  auto *nameProperty = type ? type->GetProperty("name") : nullptr;
  auto *idProperty = type ? type->GetProperty("id") : nullptr;
  if (!nameProperty || !idProperty || !nameProperty->type || !idProperty->type ||
      nameProperty->type->GetSize() != sizeof(RED4ext::CName) || idProperty->type->GetSize() != 8)
    return "entIComponent's name or id is not as measured";
  const RED4ext::CName newName(name);
  nameProperty->SetValue(component, newName);
  idProperty->SetValue<std::uint64_t>(component, id);
  return {};
}
} // namespace tandem::plugin::engine
