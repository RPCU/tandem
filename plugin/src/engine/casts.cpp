// Would a device action cast its doer? (casts.hpp; research/engine/story.md
// §13.65, read offline on 2.50.)
//
// Compiled script bytecode, as the game holds it once loaded, names what it
// calls: a final or static call by its function's address (CBaseFunction*),
// a virtual call by the function's short name (a CName, 64 bits). Either is
// an 8-byte value in the function's bytecode buffer
// (CBaseFunction::bytecode, a CCompiledCode at +0x78: its DataBuffer's data
// and size). Reading every 8-byte window of a buffer and matching it against
// the addresses and names we look for finds the calls without decoding the
// opcodes (an unrelated 8 bytes equal to one of a few dozen heap addresses
// or 64-bit name hashes does not happen in practice). Read-only: nothing is
// patched or called.
//
// Layout: the SDK's CBaseFunction and CClass (funcs +0x48, parent +0x10,
// listeners +0x1B0, eventTypeId +0x2C0) as generated for 2.x; checked at
// the first use against functions whose shape is known (Device's
// EnterWorkspot is scripted and has bytecode; WorkspotGameSystem's
// PlayInDevice is native and has none). A mismatch answers Unknown, and the
// script treats Unknown as "casts" (the host does it: nothing of the host's
// V is moved by a guess). The same on 2.51, read in the running game at its
// main menu (story.md §13.65): Device.EnterWorkspot's bytecode at +0x80/+0x88
// (203 bytes), Device's 113 listeners (their callback names its functions),
// an event class's eventTypeId at +0x2C0.
//
// The listeners' layout is checked too (story.md §13.270, read offline on the
// 2.51 exe): the engine's own code that fills them (kListenerCode: the native
// registration and the script loader, which makes each scripted `cb func` a
// listener of its class) at the offsets below, compared before anything is
// read; then Device's listeners themselves: a sane count, every event type
// below 2048 with its bit set in the class's `listening` mask (+0x1C0), and
// each scripted one named after one of Device's own event functions whose
// event class carries that type at +0x2C0.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../degradations.hpp"
#include "../log.hpp"
#include "access.hpp"
#include "casts.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/RTTITypes.hpp>
#include <RED4ext/Scripting/Functions.hpp>

#include <windows.h>

#include <cstddef>
#include <cstring>
#include <format>
#include <map>
#include <set>
#include <unordered_map>
#include <utility>
#include <vector>

namespace tandem::plugin::engine {
namespace {
using RED4ext::CBaseFunction;
using RED4ext::CClass;
using RED4ext::CName;

constexpr int kMaxDepth = 5;
constexpr std::size_t kMaxFunctions = 400;
constexpr std::uint32_t kMaxBytecode = 4u << 20;

// The fields read, as the SDK compiles them and as 2.51's code uses them.
static_assert(__builtin_offsetof(CClass, listeners) == 0x1B0);
static_assert(__builtin_offsetof(CClass, listening) == 0x1C0);
static_assert(__builtin_offsetof(CClass, eventTypeId) == 0x2C0);
static_assert(sizeof(CClass::Listener) == 0x28);
static_assert(__builtin_offsetof(CClass::Listener, callbackName) == 0x18);
static_assert(__builtin_offsetof(CClass::Listener, eventTypeId) == 0x20);
static_assert(__builtin_offsetof(CClass::Listener, isScripted) == 0x22);
static_assert(__builtin_offsetof(CBaseFunction, fullName) == 0x08);
static_assert(__builtin_offsetof(CBaseFunction, params) == 0x28);

// CClass::RegisterListener (a native listener) and the script loader's pass
// that makes each scripted event function a listener of its class.
constexpr std::uint32_t kRegisterListener = 3532535727, kScriptListeners = 3315405319;
// Event types: a 2048-bit mask per class; -1 is a class with none yet.
constexpr int kEventTypes = 2048;
static_assert(sizeof(CClass::listening) * 8 == kEventTypes);
constexpr std::uint32_t kMaxListeners = 4096;

// Stretches of code (no relative operands) as measured on 2.51.
struct Bytes {
  const char *what;
  std::uint32_t hash;
  std::size_t offset;
  const char *hex;
};
constexpr Bytes kListenerCode[] = {
    // movzx edi, word [r8+0x2C0]: the event class's type.
    {"RegisterListener (the event's type)", kRegisterListener, 0x14, "410fb7b8c0020000"},
    // lea rdx,[rsp+20h]; mov [rsp+38h],rbx; lea rcx,[rbp+1B0h];
    // mov [rsp+40h],di; mov byte [rsp+42h],0: a Listener on the stack (its
    // name +0x18, type +0x20, scripted +0x22) appended to listeners +0x1B0.
    {"RegisterListener (the listener)", kRegisterListener, 0x77,
     "488d54242048895c2438488d8db001000066897c2440c644244200"},
    // mov eax,[rdi+0A8h]; shr eax,3; test al,1: an event function (flags).
    {"the script listeners (an event function)", kScriptListeners, 0x283, "8b87a8000000c1e803a801"},
    // cmp dword [rdi+34h],1 … mov rax,[rdi+28h]: its one parameter.
    {"the script listeners (one parameter)", kScriptListeners, 0x294, "837f3401"},
    {"the script listeners (the parameter)", kScriptListeners, 0x29E, "488b4728"},
    // movzx r14d, word [rdx+2C0h]; mov rdi,[rdi+8]: the parameter's event
    // class's type, the function's full name.
    {"the script listeners (the type, the name)", kScriptListeners, 0x2DB,
     "440fb7b2c0020000488b7f08"},
    // lea rdx,[rsp+38h]; mov [rsp+48h],rbp; lea rcx,[r12+1B0h];
    // mov [rsp+38h],rdi; mov [rsp+50h],rdi; mov [rsp+58h],r14w;
    // mov byte [rsp+5Ah],1: the listener (scripted) appended to its class.
    {"the script listeners (the listener)", kScriptListeners, 0x364,
     "488d54243848896c2448498d8c24b001000048897c243848897c2450664489742458c644245a01"},
};

// A listener as the engine lays it out (the SDK's Listener holds a Callback,
// not to be copied).
struct RawListener {
  std::uint8_t callback[0x18];
  std::uint64_t callbackName;
  std::int16_t eventTypeId;
  std::uint8_t isScripted;
  std::uint8_t pad[5];
};
static_assert(sizeof(RawListener) == sizeof(CClass::Listener));
static_assert(__builtin_offsetof(RawListener, callbackName) ==
              __builtin_offsetof(CClass::Listener, callbackName));
static_assert(__builtin_offsetof(RawListener, eventTypeId) ==
              __builtin_offsetof(CClass::Listener, eventTypeId));
static_assert(__builtin_offsetof(RawListener, isScripted) ==
              __builtin_offsetof(CClass::Listener, isScripted));

struct Sinks {
  bool ready{}, ok{};
  std::set<std::uint64_t> names;           // CName hashes: virtual calls
  std::set<std::uintptr_t> functions;      // addresses: final and native calls
  std::map<std::uint64_t, CClass *> extra; // classes whose functions are followed too
};

Sinks &TheSinks() {
  static Sinks sinks;
  return sinks;
}

std::map<std::pair<std::uint64_t, std::uint64_t>, std::pair<Casts, std::string>> &Cache() {
  static std::map<std::pair<std::uint64_t, std::uint64_t>, std::pair<Casts, std::string>> cache;
  return cache;
}

CClass *ClassOf(std::uint64_t name) {
  if (name == 0)
    return nullptr;
  return RED4ext::CRTTISystem::Get()->GetClass(CName(name));
}

const std::uint8_t *Code(const CBaseFunction *function, std::uint32_t &size) {
  size = 0;
  if (!function || function->flags.isNative)
    return nullptr;
  const auto &buffer = function->bytecode.bytecode.buffer;
  if (!buffer.data || buffer.size == 0 || buffer.size > kMaxBytecode)
    return nullptr;
  size = buffer.size;
  return static_cast<const std::uint8_t *>(buffer.data);
}

const CClass *HandleInner(const RED4ext::CProperty *param) {
  if (!param || !param->type)
    return nullptr;
  const auto *type = param->type;
  const auto kind = type->GetType();
  if (kind == RED4ext::rtti::ERTTIType::Handle)
    type = static_cast<const RED4ext::CRTTIHandleType *>(type)->innerType;
  else if (kind == RED4ext::rtti::ERTTIType::WeakHandle)
    type = static_cast<const RED4ext::CRTTIWeakHandleType *>(type)->innerType;
  if (!type || type->GetType() != RED4ext::rtti::ERTTIType::Class)
    return nullptr;
  return static_cast<const CClass *>(type);
}

// No C++ objects with destructors in a __try function.
bool CopyOut(const void *from, void *to, std::size_t size) {
  __try {
    std::memcpy(to, from, size);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

bool Same(const Bytes &bytes) {
  const auto base = Resolve(bytes.hash);
  const std::size_t n = std::strlen(bytes.hex) / 2;
  if (!base || !InGameImage(base + bytes.offset + n - 1)) {
    log::Warn("casts: {} (hash {}) is not in this game", bytes.what, bytes.hash);
    return false;
  }
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + bytes.offset);
  for (std::size_t i = 0; i < n; ++i) {
    const int high = Nibble(bytes.hex[2 * i]), low = Nibble(bytes.hex[2 * i + 1]);
    if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      log::Warn("casts: {} differs from 2.51 at +0x{:X}", bytes.what, bytes.offset + i);
      return false;
    }
  }
  return true;
}

// Device's own listeners as 2.51 has them: a sane count; each event type in
// the class's mask; each scripted one named after one of its own event
// functions, whose one parameter's event class carries that type. `why` says
// what differs.
bool ListenersAsMeasured(const CClass *device, std::string &why) {
  const auto &array = device->listeners;
  const std::uint32_t size = array.Size(), capacity = array.Capacity();
  if (!array.Data() || size == 0 || size > capacity || size > kMaxListeners) {
    why = std::format("Device's listeners are not an array ({} of {})", size, capacity);
    return false;
  }
  std::vector<RawListener> listeners(size);
  if (!CopyOut(array.Data(), listeners.data(), size * sizeof(RawListener))) {
    why = "Device's listeners cannot be read";
    return false;
  }
  std::size_t matched = 0, unnamed = 0;
  for (const auto &listener : listeners) {
    const int type = listener.eventTypeId;
    if (type < 0 || type >= kEventTypes ||
        !((static_cast<std::uint8_t>(device->listening[type >> 3]) >> (type & 7)) & 1)) {
      why = std::format("a listener's event type {} is not in Device's mask", type);
      return false;
    }
    if (!listener.isScripted)
      continue;
    const CBaseFunction *callback = nullptr;
    for (const auto *function : device->funcs)
      if (function && function->fullName.hash == listener.callbackName)
        callback = function;
    if (!callback) {
      ++unnamed;
      continue;
    }
    const auto *event = callback->flags.isEvent && callback->params.Size() == 1
                            ? HandleInner(callback->params[0])
                            : nullptr;
    if (!event || event->eventTypeId != listener.eventTypeId) {
      why = std::format("Device's listener {} is not its event function's type",
                        callback->fullName.ToString());
      return false;
    }
    ++matched;
  }
  if (matched == 0) {
    why = "none of Device's listeners is one of its event functions";
    return false;
  }
  log::Info("casts: Device's {} listeners as on 2.51 ({} event functions, {} not found by name)",
            listeners.size(), matched, unnamed);
  return true;
}

// The workspot system's entry points and the device's helpers around them.
void Prepare() {
  auto &sinks = TheSinks();
  if (sinks.ready)
    return;
  sinks.ready = true;
  for (const char *name :
       {"PlayInDevice", "PlayInDeviceSimple", "EnterWorkspot", "EnterWorkspotWithIK"})
    sinks.names.insert(CName(name).hash);
  // The native class's RTTI name (gameWorkspotGameSystem); the script name
  // is only an alias, which GetClass does not resolve: with it alone this
  // never found the class (seen once the degradations registry showed it,
  // 2026-11-22).
  auto *workspots = RED4ext::CRTTISystem::Get()->GetClass("gameWorkspotGameSystem");
  if (!workspots)
    workspots = RED4ext::CRTTISystem::Get()->GetClass("WorkspotGameSystem");
  auto *device = RED4ext::CRTTISystem::Get()->GetClass("Device");
  auto *operations = RED4ext::CRTTISystem::Get()->GetClass("DeviceOperations");
  if (!workspots || !device) {
    log::Warn("casts: WorkspotGameSystem or Device is not in the RTTI: every interaction counts "
              "as casting its doer");
    Degradations::Get().Start("interaction casts",
                              "WorkspotGameSystem or Device is not in the RTTI: every "
                              "interaction counts as casting its doer");
    return;
  }
  const CBaseFunction *native = nullptr;
  for (const char *name : {"PlayInDevice", "PlayInDeviceSimple"})
    if (const auto *function = workspots->GetFunction(CName(name))) {
      sinks.functions.insert(reinterpret_cast<std::uintptr_t>(function));
      native = function;
    }
  for (const char *name : {"EnterWorkspot", "EnterWorkspotWithIK"})
    if (const auto *function = device->GetFunction(CName(name)))
      sinks.functions.insert(reinterpret_cast<std::uintptr_t>(function));
  if (operations)
    sinks.extra[CName("DeviceOperations").hash] = operations;
  // The shape we expect: a native without bytecode, a scripted one with.
  std::uint32_t size = 0;
  const auto *enter = device->GetFunction(CName("EnterWorkspot"));
  sinks.ok = native && native->flags.isNative && enter && !enter->flags.isNative &&
             Code(enter, size) != nullptr;
  // The listeners' layout: the engine's code that fills them first (every
  // mismatch named at once), then Device's own.
  bool code = true;
  for (const auto &bytes : kListenerCode)
    code = Same(bytes) && code;
  std::string why;
  if (sinks.ok && !code) {
    sinks.ok = false;
    why = "the engine's listener code differs from 2.51";
  } else if (sinks.ok && !ListenersAsMeasured(device, why))
    sinks.ok = false;
  if (!why.empty()) {
    log::Warn("casts: {}: every interaction counts as casting its doer", why);
    Degradations::Get().Start("interaction casts",
                              why + ": every interaction counts as casting its doer");
  } else if (sinks.ok)
    log::Info("casts: reading device callbacks (Device.EnterWorkspot: {} bytes of bytecode)", size);
  else {
    log::Warn("casts: the functions are not as measured on 2.50: every interaction counts as "
              "casting its doer");
    Degradations::Get().Start("interaction casts",
                              "the device functions are not as measured on 2.50: every "
                              "interaction counts as casting its doer");
  }
}

struct Index {
  std::unordered_map<std::uint64_t, std::vector<const CBaseFunction *>> byName;
  std::unordered_map<std::uintptr_t, const CBaseFunction *> byAddress;
};

void AddClass(Index &index, const CClass *cls) {
  for (; cls; cls = cls->parent)
    for (const auto *function : cls->funcs) {
      if (!function)
        continue;
      index.byName[function->shortName.hash].push_back(function);
      index.byAddress[reinterpret_cast<std::uintptr_t>(function)] = function;
    }
}

// The callbacks a class (and its parents) runs for an event of class `action`.
void Callbacks(const CClass *cls, const CClass *action, std::vector<const CBaseFunction *> &out) {
  for (const auto *c = cls; c; c = c->parent) {
    // By the listeners the engine dispatches events with (-1: an event class
    // no listener has asked for yet).
    for (const auto &listener : c->listeners)
      if (listener.eventTypeId == action->eventTypeId && action->eventTypeId >= 0)
        if (const auto *function = c->GetFunction(listener.callbackName))
          out.push_back(function);
    // And by their shape: an event callback taking exactly that class.
    for (const auto *function : c->funcs)
      if (function && function->flags.isEvent && function->params.Size() == 1 &&
          HandleInner(function->params[0]) == action)
        out.push_back(function);
  }
}

bool Scan(const CBaseFunction *root, const Index &index, std::string &why) {
  const auto &sinks = TheSinks();
  std::set<const CBaseFunction *> seen;
  std::vector<std::pair<const CBaseFunction *, std::string>> stack{
      {root, root->shortName.ToString()}};
  std::vector<int> depths{0};
  while (!stack.empty() && seen.size() < kMaxFunctions) {
    auto [function, path] = std::move(stack.back());
    const int depth = depths.back();
    stack.pop_back();
    depths.pop_back();
    if (!seen.insert(function).second)
      continue;
    std::uint32_t size = 0;
    const auto *code = Code(function, size);
    for (std::uint32_t i = 0; code && i + 8 <= size; ++i) {
      std::uint64_t value;
      std::memcpy(&value, code + i, sizeof value);
      if (sinks.names.contains(value) || sinks.functions.contains(value)) {
        why = path;
        return true;
      }
      if (depth >= kMaxDepth)
        continue;
      if (const auto it = index.byAddress.find(value); it != index.byAddress.end()) {
        stack.push_back({it->second, path + " > " + it->second->shortName.ToString()});
        depths.push_back(depth + 1);
      } else if (const auto named = index.byName.find(value); named != index.byName.end()) {
        for (const auto *callee : named->second) {
          stack.push_back({callee, path + " > " + callee->shortName.ToString()});
          depths.push_back(depth + 1);
        }
      }
    }
  }
  return false;
}
} // namespace

Casts ActionCastsDoer(std::uint64_t entityClass, std::uint64_t stateClass,
                      std::uint64_t actionClass, std::string &why) {
  const auto key = std::make_pair(entityClass, actionClass);
  auto &cache = Cache();
  if (const auto it = cache.find(key); it != cache.end()) {
    why = it->second.second;
    return it->second.first;
  }
  Prepare();
  auto answer = Casts::Unknown;
  const auto *entity = ClassOf(entityClass);
  const auto *state = ClassOf(stateClass);
  const auto *action = ClassOf(actionClass);
  if (!TheSinks().ok) {
    why = "layout not as measured";
  } else if (!entity || !action) {
    why = std::format("class {:#x} or {:#x} not in the RTTI", entityClass, actionClass);
  } else {
    Index index;
    AddClass(index, entity);
    AddClass(index, state);
    for (const auto &entry : TheSinks().extra)
      AddClass(index, entry.second);
    std::vector<const CBaseFunction *> roots;
    Callbacks(entity, action, roots);
    Callbacks(state, action, roots);
    // A subclass of the action may be handled by its parent's callback.
    if (roots.empty() && action->parent) {
      Callbacks(entity, action->parent, roots);
      Callbacks(state, action->parent, roots);
    }
    answer = Casts::No;
    why = roots.empty() ? "no callback for it" : std::format("{} callback(s), none", roots.size());
    for (const auto *root : roots)
      if (Scan(root, index, why)) {
        answer = Casts::Yes;
        break;
      }
  }
  log::Info("casts: {} on {}: {} ({})", CName(actionClass).ToString(),
            CName(entityClass).ToString(),
            answer == Casts::Yes  ? "casts its doer"
            : answer == Casts::No ? "does not cast its doer"
                                  : "unknown",
            why);
  cache[key] = {answer, why};
  return answer;
}
} // namespace tandem::plugin::engine
