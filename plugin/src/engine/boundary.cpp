// The golden recorder's engine boundary (tandem.ini golden = on; docs/
// architecture/recordings.md, "Golden traces"): what the engine answered our
// scripts, for the redscript VM to answer them again offline
// (nix/redscript-vm.patch, golden.rs; tools/scripts-test.sh --golden).
//
// The hook point is the script VM's own call boundary: the two call opcodes
// (InvokeStatic 0x24, InvokeVirtual 0x25, the opcode handler table by
// address-library hash) and its entry from native code
// (CBaseFunction::ExecuteScripted). An entry is a call into one of our
// classes (Tandem*) from outside them on a thread running none of ours: the
// engine's callbacks, the tick (TandemTick.Call), a vanilla script's call
// of ours. Inside it, every call our functions make to the game's (not its
// value types', not a computing global) and to our natives is written with
// what it returned. Arguments are not (the VM computes them again); an
// entry's are, from native code.
//
// Off (golden = off), nothing is hooked. On, the hooks forward at once
// until ArmBoundary's layout check passes: TandemGoldenProbe's bytecode
// (scripts/tandem/Golden.reds) must hold the opcodes with the operands where
// the hooks read them (a function pointer, a CName, 4 bytes after the
// opcode), measured on 2.50 (2026-11-29, not yet run in game); on 2.51 the
// handlers (0x140405380, 0x140405220, read live) still read the callee at
// +4 and ExecuteScripted (0x14030C230) still takes (function, stack, out),
// read offline. Bounded:
// every entry is kept on its thread as it runs, then written when its path
// (the functions it called, in order) is new for its function, else at most
// once every 100 ms per function (the tick's at 60 Hz: one in six); a
// segment stops at 256 MB (said in it: a proof from it is refused). Each
// thread keeps its own entry; a finished one is written under one lock with
// no engine call inside. `golden cut` (tools/game.sh cmd, each scenario's
// start) closes the segment and opens the next.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "boundary.hpp"

#include "tandem/recorder.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/RTTITypes.hpp>
#include <RED4ext/Scripting/CProperty.hpp>
#include <RED4ext/Scripting/Functions.hpp>
#include <RED4ext/Scripting/IScriptable.hpp>
#include <RED4ext/Scripting/Stack.hpp>

#include <array>
#include <atomic>
#include <chrono>
#include <cstring>
#include <format>
#include <fstream>
#include <mutex>
#include <string>
#include <unordered_map>

namespace tandem::plugin::engine {
namespace {
// Address-library hashes (RED4ext.SDK's Detail/AddressHashes.hpp).
constexpr std::uint32_t kOpcodeHandlers = 0x39532858;
constexpr std::uint32_t kExecuteScripted = 0xE1F920D6;
constexpr std::uint8_t kInvokeStatic = 0x24, kInvokeVirtual = 0x25;
// Where the callee sits after the opcode: an exit offset and a line number
// (2 bytes each), then the function pointer or the CName (ArmBoundary checks).
constexpr std::size_t kOperand = 4;
constexpr std::uint64_t kMaxBytes = 256ull << 20;
constexpr std::uint64_t kEntryGapUs = 100'000;

static_assert(__builtin_offsetof(RED4ext::CStackFrame, code) == 0x00);
static_assert(__builtin_offsetof(RED4ext::CStackFrame, func) == 0x08);
static_assert(__builtin_offsetof(RED4ext::CBaseFunction, shortName) == 0x10);
static_assert(__builtin_offsetof(RED4ext::CBaseFunction, returnType) == 0x18);
static_assert(__builtin_offsetof(RED4ext::CBaseFunction, bytecode) == 0x78);
static_assert(__builtin_offsetof(RED4ext::CStack, args) == 0x30);

using Handler = void (*)(RED4ext::IScriptable *, RED4ext::CStackFrame *, void *, void *);
using ExecuteScripted = bool (*)(RED4ext::CBaseFunction *, RED4ext::CStack *, void *);
Handler g_invokeStatic = nullptr, g_invokeVirtual = nullptr;
ExecuteScripted g_executeScripted = nullptr;
void *g_staticTarget = nullptr, *g_virtualTarget = nullptr, *g_executeTarget = nullptr;

std::atomic_bool g_on{false};
bool g_armed = false; // the layout check passed (a cut turns it on again)
std::mutex g_lock;    // the file, the sampling and the status
std::ofstream g_out;
std::filesystem::path g_dir, g_path;
std::uint64_t g_bytes = 0, g_entries = 0, g_skipped = 0, g_seen = 0, g_formatUs = 0;
std::string g_status = "off";
std::unordered_map<std::uint64_t, std::uint64_t> g_lastEntry; // function name hash: when
std::unordered_map<std::uint64_t, bool> g_paths;              // function and path hashes: seen
std::unordered_map<const void *, std::uint32_t> g_objects;    // object: its id in the trace

std::uint64_t NowUs() {
  using namespace std::chrono;
  return duration_cast<microseconds>(steady_clock::now().time_since_epoch()).count();
}

const char *NameOf(RED4ext::CName name) {
  const char *text = name.ToString();
  return text ? text : "?";
}

// Ours: a class named Tandem* (the tests' TandemVm* are never in the game).
bool OursClass(const RED4ext::CClass *cls) {
  if (!cls)
    return false;
  const char *name = NameOf(cls->name);
  return std::strncmp(name, "Tandem", 6) == 0;
}

// Per thread: whether a function is ours, cached (no lock, no race).
struct Cache {
  std::array<const void *, 1024> keys{};
  std::array<std::uint8_t, 1024> ours{};
};
thread_local Cache t_cache;

bool Ours(RED4ext::CBaseFunction *fn) {
  if (!fn)
    return false;
  const auto slot = (reinterpret_cast<std::uintptr_t>(fn) >> 4) & 1023;
  if (t_cache.keys[slot] == fn)
    return t_cache.ours[slot] != 0;
  const bool ours = OursClass(fn->GetParent());
  t_cache.keys[slot] = fn;
  t_cache.ours[slot] = ours;
  return ours;
}

// The game's value types and pure helpers: computed again by the VM, never
// answered (golden.rs's pure_class and world_global: the same lists).
bool Boundary(RED4ext::CBaseFunction *fn) {
  auto *cls = fn->GetParent();
  if (!cls) {
    const char *name = NameOf(fn->shortName);
    for (const char *world : {"GetPlayer", "GetGameInstance", "GetAllBlackboardDefs",
                              "GetLocalizedText", "GetLocalizedTextByKey"})
      if (std::strcmp(name, world) == 0)
        return true;
    return false;
  }
  if (OursClass(cls))
    return fn->flags.isNative; // our natives: answered too
  const char *name = NameOf(cls->name);
  for (const char *pure : {"Vector2", "Vector3", "Vector4", "Quaternion", "EulerAngles", "EntityID",
                           "TDBID", "ItemID", "Transform", "WorldPosition", "WorldTransform",
                           "Matrix", "EngineTime", "GameTime", "MathHelper", "RandRange"})
    if (std::strcmp(name, pure) == 0)
      return false;
  return true;
}

std::string Qualified(RED4ext::CBaseFunction *fn) {
  auto *cls = fn->GetParent();
  std::string name = NameOf(fn->shortName);
  if (const auto semi = name.find(';'); semi != std::string::npos)
    name.resize(semi);
  return cls ? std::string(NameOf(cls->name)) + "." + name : name;
}

void Quote(std::string &out, std::string_view prefix, std::string_view text) {
  out += prefix;
  out += '"';
  for (const char c : text) {
    if (c == '"' || c == '\\')
      out += '\\';
    if (c == '\t')
      out += "\\t";
    else if (c == '\n')
      out += "\\n";
    else
      out += c;
  }
  out += '"';
}

// A value as golden.rs reads it. `g_lock` is not held: object ids under it.
void Describe(const RED4ext::rtti::IType *type, const void *value, std::string &out, int depth) {
  using RED4ext::rtti::ERTTIType;
  if (!type || !value) {
    out += "null";
    return;
  }
  switch (type->GetType()) {
  case ERTTIType::Name:
    Quote(out, "n", NameOf(*static_cast<const RED4ext::CName *>(value)));
    return;
  case ERTTIType::Fundamental: {
    const std::string_view name = NameOf(type->GetName());
    if (name == "Bool")
      out += *static_cast<const bool *>(value) ? "true" : "false";
    else if (name == "Float")
      out += std::format("{}", *static_cast<const float *>(value));
    else if (name == "Double")
      out += std::format("{}", *static_cast<const double *>(value));
    else if (name == "Int8")
      out += std::to_string(*static_cast<const std::int8_t *>(value));
    else if (name == "Int16")
      out += std::to_string(*static_cast<const std::int16_t *>(value));
    else if (name == "Int32")
      out += std::to_string(*static_cast<const std::int32_t *>(value));
    else if (name == "Int64")
      out += std::to_string(*static_cast<const std::int64_t *>(value));
    else if (name == "Uint8")
      out += std::to_string(*static_cast<const std::uint8_t *>(value));
    else if (name == "Uint16")
      out += std::to_string(*static_cast<const std::uint16_t *>(value));
    else if (name == "Uint32")
      out += std::to_string(*static_cast<const std::uint32_t *>(value));
    else if (name == "Uint64")
      out += std::to_string(*static_cast<const std::uint64_t *>(value));
    else
      out += "?";
    return;
  }
  case ERTTIType::Simple: {
    const std::string_view name = NameOf(type->GetName());
    if (name == "String") {
      Quote(out, "", static_cast<const RED4ext::CString *>(value)->c_str());
    } else if (name == "TweakDBID") {
      const auto id = *static_cast<const std::uint64_t *>(value) & 0xFF'FFFF'FFFFull;
      Quote(out, "t", std::format("#{:010x}", id));
    } else {
      out += "?";
    }
    return;
  }
  case ERTTIType::Enum: {
    std::int64_t v = 0;
    switch (type->GetSize()) {
    case 1:
      v = *static_cast<const std::int8_t *>(value);
      break;
    case 2:
      v = *static_cast<const std::int16_t *>(value);
      break;
    case 4:
      v = *static_cast<const std::int32_t *>(value);
      break;
    default:
      v = *static_cast<const std::int64_t *>(value);
    }
    out += std::to_string(v);
    return;
  }
  case ERTTIType::Handle:
  case ERTTIType::WeakHandle: {
    // {instance, refCount} (Memory/SharedPtr.hpp): a weak one only while
    // its object has a strong reference.
    struct Raw {
      RED4ext::IScriptable *instance;
      RED4ext::RefCnt *refCount;
    };
    static_assert(sizeof(Raw) == sizeof(RED4ext::Handle<RED4ext::IScriptable>));
    const auto *handle = static_cast<const Raw *>(value);
    RED4ext::IScriptable *object = handle->instance;
    if (object && type->GetType() == ERTTIType::WeakHandle &&
        (!handle->refCount || handle->refCount->strongRefs == 0))
      object = nullptr;
    if (!object) {
      out += "null";
      return;
    }
    std::uint32_t id;
    {
      std::lock_guard _(g_lock);
      const auto [it, fresh] =
          g_objects.try_emplace(object, static_cast<std::uint32_t>(g_objects.size() + 1));
      id = it->second;
    }
    auto *cls = object->GetType();
    out += std::format("@{}#{}", cls ? NameOf(cls->name) : "IScriptable", id);
    return;
  }
  case ERTTIType::Array: {
    const auto *array = static_cast<const RED4ext::CRTTIArrayType *>(type);
    const auto *inner = array->innerType;
    const auto *items = static_cast<const RED4ext::DynArray<std::uint8_t> *>(value);
    out += '[';
    const auto size = inner ? inner->GetSize() : 0;
    for (std::uint32_t i = 0; size && i < items->Size() && i < 16; ++i) {
      if (i)
        out += ", ";
      Describe(inner, items->Data() + std::size_t{i} * size, out, depth + 1);
    }
    out += ']';
    return;
  }
  case ERTTIType::Class: {
    if (depth >= 2) {
      out += "{}";
      return;
    }
    // A struct by value: its properties, its bases' too.
    out += '{';
    bool first = true;
    for (auto *cls = static_cast<const RED4ext::CClass *>(type); cls; cls = cls->parent)
      for (auto *prop : cls->props) {
        if (!prop || !prop->type)
          continue;
        if (!first)
          out += ", ";
        first = false;
        out += NameOf(prop->name);
        out += ": ";
        Describe(prop->type, static_cast<const std::uint8_t *>(value) + prop->valueOffset, out,
                 depth + 1);
      }
    out += '}';
    return;
  }
  default:
    out += "?";
  }
}

// ---- per thread: the entry being recorded ----
struct Thread {
  int depth = 0;         // our functions running on this thread
  bool sampled{};        // an entry is being kept
  std::string entry;     // its lines so far
  std::uint64_t key{};   // its function's name, hashed
  std::uint64_t path{};  // the functions it called, in order, hashed
  std::uint32_t calls{}; // (every 64th call's formatting is timed)
};
thread_local Thread t_thread;

void Begin(RED4ext::CBaseFunction *fn, RED4ext::CStack *stack) {
  auto &t = t_thread;
  t.entry.clear();
  t.sampled = true;
  const auto name = Qualified(fn);
  t.key = std::hash<std::string>{}(name);
  t.path = t.key;
  t.entry = "E\t" + name;
  if (stack && stack->args)
    for (std::uint32_t i = 0; i < stack->argsCount && i < 16; ++i) {
      t.entry += '\t';
      Describe(stack->args[i].type, stack->args[i].value, t.entry, 0);
    }
  t.entry += '\n';
}

void End() {
  auto &t = t_thread;
  if (!t.sampled)
    return;
  t.sampled = false;
  t.entry += "X\n";
  const auto now = NowUs();
  std::lock_guard _(g_lock);
  if (!g_on.load(std::memory_order_relaxed) || !g_out)
    return;
  // A path new for its function: written; else one every 100 ms.
  ++g_seen;
  auto &last = g_lastEntry[t.key];
  const bool fresh = g_paths.try_emplace(t.path * 1099511628211ull ^ t.key, true).second;
  if (!fresh && last && now - last < kEntryGapUs) {
    ++g_skipped;
    return;
  }
  last = now;
  g_out.write(t.entry.data(), static_cast<std::streamsize>(t.entry.size()));
  g_bytes += t.entry.size();
  ++g_entries;
  if (g_entries % 64 == 0)
    g_out.flush();
  if (g_bytes > kMaxBytes || !g_out) {
    g_on = false;
    g_status = std::format("stopped: {}", g_out ? "over 64 MB" : "could not write");
    g_out << "# " << g_status << '\n';
    g_out.flush();
  }
}

void Note(RED4ext::CBaseFunction *callee, void *out) {
  auto &t = t_thread;
  if (!t.sampled)
    return;
  t.path = (t.path ^ reinterpret_cast<std::uintptr_t>(callee)) * 1099511628211ull;
  const bool timed = (++t.calls & 63) == 0;
  const auto start = timed ? NowUs() : 0;
  t.entry += "C\t" + Qualified(callee) + '\t';
  if (out && callee->returnType && callee->returnType->type)
    Describe(callee->returnType->type, out, t.entry, 0);
  t.entry += '\n';
  if (timed) {
    std::lock_guard _(g_lock);
    g_formatUs += 64 * (NowUs() - start);
  }
}

// A call from script code: an entry (into ours from outside), a call within
// ours (counted), or one of our boundary calls (noted after it returns).
template <class Run>
void Around(RED4ext::CStackFrame *frame, RED4ext::CBaseFunction *callee, void *out, Run &&run) {
  auto &t = t_thread;
  const bool calleeOurs = Ours(callee);
  if (t.depth == 0) {
    if (!calleeOurs || Ours(frame->func)) {
      run();
      return;
    }
    Begin(callee, nullptr);
    ++t.depth;
    run();
    --t.depth;
    End();
    return;
  }
  if (calleeOurs && !callee->flags.isNative) {
    ++t.depth;
    run();
    --t.depth;
    return;
  }
  const bool noted = callee && Ours(frame->func) && Boundary(callee);
  run();
  if (noted)
    Note(callee, out);
}

// alone: nothing: installed for tandem.ini golden = on alone (tests), and it only
// writes down.
void DetourInvokeStatic(RED4ext::IScriptable *context, RED4ext::CStackFrame *frame, void *out,
                        void *type) {
  if (!g_on.load(std::memory_order_relaxed) || !frame || !frame->code) {
    g_invokeStatic(context, frame, out, type);
    return;
  }
  RED4ext::CBaseFunction *callee = nullptr;
  std::memcpy(&callee, frame->code + kOperand, sizeof callee);
  Around(frame, callee, out, [&] { g_invokeStatic(context, frame, out, type); });
}

// alone: as DetourInvokeStatic.
void DetourInvokeVirtual(RED4ext::IScriptable *context, RED4ext::CStackFrame *frame, void *out,
                         void *type) {
  if (!g_on.load(std::memory_order_relaxed) || !frame || !frame->code || !context) {
    g_invokeVirtual(context, frame, out, type);
    return;
  }
  RED4ext::CName name;
  std::memcpy(&name, frame->code + kOperand, sizeof name);
  auto *cls = context->GetType();
  RED4ext::CBaseFunction *callee = cls ? cls->GetFunction(name) : nullptr;
  if (!callee) {
    g_invokeVirtual(context, frame, out, type);
    return;
  }
  Around(frame, callee, out, [&] { g_invokeVirtual(context, frame, out, type); });
}

// alone: as DetourInvokeStatic.
bool DetourExecuteScripted(RED4ext::CBaseFunction *fn, RED4ext::CStack *stack, void *a3) {
  if (!g_on.load(std::memory_order_relaxed) || !Ours(fn))
    return g_executeScripted(fn, stack, a3);
  auto &t = t_thread;
  const bool entry = t.depth == 0;
  if (entry)
    Begin(fn, stack);
  ++t.depth;
  const bool done = g_executeScripted(fn, stack, a3);
  --t.depth;
  if (entry)
    End();
  return done;
}

// The probe's bytecode holds `opcode` with `expected` (8 bytes) kOperand
// bytes after it.
bool Holds(RED4ext::CBaseFunction *fn, std::uint8_t opcode, std::uint64_t expected) {
  const auto &buffer = fn->bytecode.bytecode.buffer;
  const auto *code = static_cast<const std::uint8_t *>(buffer.data);
  if (!code || buffer.size < 1 + kOperand + 8 || buffer.size > 1 << 16)
    return false;
  for (std::uint32_t i = 0; i + 1 + kOperand + 8 <= buffer.size; ++i) {
    if (code[i] != opcode)
      continue;
    std::uint64_t value;
    std::memcpy(&value, code + i + 1 + kOperand, sizeof value);
    if (value == expected)
      return true;
  }
  return false;
}

RED4ext::CBaseFunction *StaticOf(RED4ext::CClass *cls, const char *name) {
  for (auto *fn : cls->staticFuncs)
    if (fn && std::strcmp(NameOf(fn->shortName), name) == 0)
      return fn;
  return nullptr;
}
RED4ext::CBaseFunction *MemberOf(RED4ext::CClass *cls, const char *name) {
  for (auto *fn : cls->funcs)
    if (fn && std::strcmp(NameOf(fn->shortName), name) == 0)
      return fn;
  return nullptr;
}

void Stop(const std::string &why) {
  std::lock_guard _(g_lock);
  g_on = false;
  g_status = why;
  if (g_out) {
    g_out << "# " << why << '\n';
    g_out.flush();
  }
}

std::filesystem::path SegmentPath() {
  const auto now = std::chrono::duration_cast<std::chrono::seconds>(
                       std::chrono::system_clock::now().time_since_epoch())
                       .count();
  return g_dir / (record::SegmentName(now) + "-boundary.tbound");
}

// A segment's last line: what it saw, wrote, skipped, and what formatting
// the values cost (every 64th call timed). `g_lock` held.
void Summarize() {
  if (!g_out)
    return;
  g_out << std::format("# summary: {} entries seen, {} written, {} skipped (a path seen, within "
                       "100 ms); {} KB; formatting {} ms\n",
                       g_seen, g_entries, g_skipped, g_bytes >> 10, g_formatUs / 1000);
  g_out.flush();
}
} // namespace

bool InstallBoundary(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle,
                     std::filesystem::path file) {
  const auto table = Resolve(kOpcodeHandlers);
  const auto execute = Resolve(kExecuteScripted);
  g_path = std::move(file);
  g_dir = g_path.parent_path();
  std::error_code ec;
  std::filesystem::create_directories(g_path.parent_path(), ec);
  g_out.open(g_path, std::ios::trunc);
  if (!g_out) {
    log::Warn("golden: could not write {}: no engine-boundary trace", log::Shown(g_path));
    return false;
  }
  g_out << "# tandem golden boundary 1\n";
  if (!table || !execute) {
    Stop("off: the opcode table or ExecuteScripted is not in this game's address library");
    log::Warn("golden: {}", g_status);
    return false;
  }
  const auto *handlers = reinterpret_cast<Handler *>(table);
  g_staticTarget = reinterpret_cast<void *>(handlers[kInvokeStatic]);
  g_virtualTarget = reinterpret_cast<void *>(handlers[kInvokeVirtual]);
  g_executeTarget = reinterpret_cast<void *>(execute);
  if (!InGameImage(reinterpret_cast<std::uintptr_t>(g_staticTarget)) ||
      !InGameImage(reinterpret_cast<std::uintptr_t>(g_virtualTarget))) {
    Stop("off: the call opcodes' handlers are not in the game's image");
    log::Warn("golden: {}", g_status);
    g_staticTarget = g_virtualTarget = g_executeTarget = nullptr;
    return false;
  }
  const bool ok =
      sdk->hooking->Attach(handle, g_staticTarget, reinterpret_cast<void *>(&DetourInvokeStatic),
                           reinterpret_cast<void **>(&g_invokeStatic)) &&
      sdk->hooking->Attach(handle, g_virtualTarget, reinterpret_cast<void *>(&DetourInvokeVirtual),
                           reinterpret_cast<void **>(&g_invokeVirtual)) &&
      sdk->hooking->Attach(handle, g_executeTarget,
                           reinterpret_cast<void *>(&DetourExecuteScripted),
                           reinterpret_cast<void **>(&g_executeScripted));
  if (!ok) {
    Stop("off: could not hook the script VM's calls");
    log::Warn("golden: {}", g_status);
    return false;
  }
  {
    std::lock_guard _(g_lock);
    g_status = "hooked, waiting for the layout check";
  }
  log::Info("golden: the script VM's calls hooked (passive until checked): {}", log::Shown(g_path));
  return true;
}

bool ArmBoundary() {
  if (!g_invokeStatic || !g_invokeVirtual || !g_executeScripted)
    return false;
  auto *rtti = RED4ext::CRTTISystem::Get();
  auto *probe = rtti ? rtti->GetClass("TandemGoldenProbe") : nullptr;
  auto *viaStatic = probe ? StaticOf(probe, "ProbeStatic") : nullptr;
  auto *target = probe ? StaticOf(probe, "Target") : nullptr;
  auto *viaVirtual = probe ? MemberOf(probe, "ProbeVirtual") : nullptr;
  if (!viaStatic || !target || !viaVirtual) {
    Stop("off: TandemGoldenProbe (scripts/tandem/Golden.reds) is not in the scripts");
    log::Warn("golden: {}", g_status);
    return false;
  }
  if (!Holds(viaStatic, kInvokeStatic, reinterpret_cast<std::uint64_t>(target)) ||
      !Holds(viaVirtual, kInvokeVirtual, RED4ext::CName("Target2").hash)) {
    Stop("off: the call opcodes' operands are not where 2.51 has them (layout check)");
    log::Warn("golden: {}", g_status);
    return false;
  }
  {
    std::lock_guard _(g_lock);
    g_status = "armed";
    g_armed = true;
  }
  g_on = true;
  log::Info("golden: engine-boundary trace armed: {}", log::Shown(g_path));
  return true;
}

bool BoundaryArmed() { return g_on.load(); }

std::string CutBoundary() {
  std::lock_guard _(g_lock);
  if (!g_armed)
    return "golden: no engine-boundary trace (" + g_status + ")";
  Summarize();
  g_out.close();
  g_path = SegmentPath();
  g_out.open(g_path, std::ios::trunc);
  g_bytes = g_entries = g_skipped = g_seen = g_formatUs = 0;
  g_lastEntry.clear();
  g_paths.clear();
  g_objects.clear();
  if (!g_out) {
    g_on = false;
    g_status = "stopped: could not write " + log::Shown(g_path);
    return "golden: " + g_status;
  }
  g_out << "# tandem golden boundary 1\n";
  g_status = "armed";
  g_on = true;
  return "golden: a new engine-boundary segment, " + log::Shown(g_path);
}

std::string BoundaryStatus() {
  std::lock_guard _(g_lock);
  if (g_status == "armed")
    return std::format("armed: {} entries seen, {} written, {} KB, formatting {} ms ({})", g_seen,
                       g_entries, g_bytes >> 10, g_formatUs / 1000, log::Shown(g_path));
  return g_status;
}

void RemoveBoundary(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_on = false;
  for (auto *target : {g_staticTarget, g_virtualTarget, g_executeTarget})
    if (target)
      sdk->hooking->Detach(handle, target);
  std::lock_guard _(g_lock);
  Summarize();
}
} // namespace tandem::plugin::engine
