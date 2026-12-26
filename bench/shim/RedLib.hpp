#pragma once

// RED4ext.SDK and RedLib as the plugin's sources need them, on Linux: the
// value types, and the RTTI macros turned into a table of natives the script
// VM calls (bench/src/bench.cpp, docs/architecture/script-bench.md). Written
// from what plugin/src uses, no code of either library. An engine call has
// no body here: it is a missing symbol, stubbed by name (bench/stubs.py).

#include <bit>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <deque>
#include <functional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <tuple>
#include <type_traits>
#include <utility>
#include <vector>

namespace bench {
// The names the scripts and the plugin gave this process: a CName and a
// TweakDBID are numbers in C++ and text in the VM.
std::uint64_t NameHash(std::string_view name); // FNV-1a 64, "" and "None": 0
std::uint64_t RecordId(std::string_view name); // CRC-32 and the length
std::uint64_t PathHash(std::string_view path); // FNV-1a 64 of a depot path
const char *NameOf(std::uint64_t hash);        // "<CName:HEX>" when unknown
const char *RecordOf(std::uint64_t id);        // "<TDBID:HEX>" when unknown

struct EngineCall : std::runtime_error {
  using std::runtime_error::runtime_error;
};
} // namespace bench

namespace RED4ext {
struct CBaseFunction;
}
namespace bench {
// The scripts' static functions, as the VM named them (bench_scripts).
std::deque<RED4ext::CBaseFunction> &ScriptFunctions();
} // namespace bench

namespace RED4ext {
struct CName {
  std::uint64_t hash{};
  constexpr CName() = default;
  constexpr CName(std::uint64_t value) : hash(value) {}
  CName(const char *name) : hash(bench::NameHash(name ? name : "")) {}
  const char *ToString() const { return bench::NameOf(hash); }
  bool IsNone() const { return hash == 0; }
  operator std::uint64_t() const { return hash; }
  friend bool operator==(const CName &a, const CName &b) { return a.hash == b.hash; }
};

struct CBaseFunction {
  CName fullName, shortName;
};

struct TweakDBID {
  union {
    std::uint64_t value;
    struct {
      std::uint32_t hash;
      std::uint8_t length;
    } name;
  };
  constexpr TweakDBID() : value(0) {}
  constexpr TweakDBID(std::uint64_t id) : value(id) {}
  TweakDBID(const char *name) : value(bench::RecordId(name)) {}
  TweakDBID(std::string_view name) : value(bench::RecordId(name)) {}
  bool IsValid() const { return value != 0; }
  friend bool operator==(const TweakDBID &a, const TweakDBID &b) { return a.value == b.value; }
};

struct ResourcePath {
  std::uint64_t hash{};
  constexpr ResourcePath() = default;
  constexpr ResourcePath(std::uint64_t value) : hash(value) {}
  ResourcePath(const char *path) : hash(bench::PathHash(path)) {}
  bool IsEmpty() const { return hash == 0; }
};

// Neither here: what asks them whether a file or a record exists takes yes.
struct ResourceDepot {
  static ResourceDepot *Get() { return nullptr; }
  bool ResourceExists(ResourcePath) const { return true; }
};
struct CClass;
struct TweakRecord {
  CClass *GetType() const { return nullptr; }
};
struct TweakDB {
  static TweakDB *Get() { return nullptr; }
  TweakRecord *GetRecord(TweakDBID) const { return nullptr; }
};

struct CRUID {
  std::int64_t unk00{};
};
struct NodeRef {
  std::uint64_t hash{};
};

struct CString {
  std::string text;
  CString() = default;
  CString(const char *value) : text(value ? value : "") {}
  const char *c_str() const { return text.c_str(); }
  std::uint32_t Length() const { return static_cast<std::uint32_t>(text.size()); }
};

template <class T> struct DynArray {
  // (deque<bool>: a vector<bool>'s elements are no references.)
  std::conditional_t<std::is_same_v<T, bool>, std::deque<T>, std::vector<T>> items;
  DynArray() = default;
  DynArray(std::initializer_list<T> list) : items(list) {}
  std::uint32_t Size() const { return static_cast<std::uint32_t>(items.size()); }
  std::uint32_t size() const { return Size(); }
  bool IsEmpty() const { return items.empty(); }
  bool empty() const { return items.empty(); }
  T &operator[](std::size_t i) { return items.at(i); }
  const T &operator[](std::size_t i) const { return items.at(i); }
  auto begin() { return items.begin(); }
  auto end() { return items.end(); }
  auto begin() const { return items.begin(); }
  auto end() const { return items.end(); }
  template <class... A> void EmplaceBack(A &&...args) {
    items.push_back(T(std::forward<A>(args)...));
  }
  void PushBack(T value) { items.push_back(std::move(value)); }
  void Reserve(std::uint32_t) {}
  void Clear() { items.clear(); }
};

struct Vector2 {
  float X{}, Y{};
};
struct Vector3 {
  float X{}, Y{}, Z{};
};
struct alignas(16) Vector4 {
  float X{}, Y{}, Z{}, W{};
};
struct alignas(16) Quaternion {
  float i{}, j{}, k{}, r{1.f};
};

// The engine's own type system is not here: what a native reads of it is an
// engine call.
struct CClass;

namespace rtti {
enum class ERTTIType { Class, ResourceAsyncReference, Other };
struct IType {
  ERTTIType GetType() const { return ERTTIType::Other; }
  CName GetName() const { return {}; }
};
} // namespace rtti
struct CProperty {
  rtti::IType *type{};
  std::uint32_t valueOffset{};
  template <class T> T *GetValuePtr(void *) const { throw bench::EngineCall("CProperty"); }
  template <class T> T GetValue(void *) const { throw bench::EngineCall("CProperty"); }
  template <class T> void SetValue(void *, T) const { throw bench::EngineCall("CProperty"); }
};
struct IScriptable;
struct CClass : rtti::IType {
  CProperty *GetProperty(CName) const { return nullptr; }
  bool IsA(const CClass *) const { return false; }
  std::uint32_t GetSize() const { return 0; }
  IScriptable *CreateInstance(bool = false) const { throw bench::EngineCall("CreateInstance"); }
};
struct LocalizationString {
  std::uint64_t unk00{};
  CString unk08;
};
// A script object the VM handed over: its number there, its class and, an
// entity, its id. Nothing of the engine's object is behind it.
struct IScriptable {
  std::uint64_t benchObject{};
  std::uint64_t benchEntity{};
  std::string benchClass;
  CClass *GetType() const {
    static CClass s_none;
    return &s_none;
  }
};
struct ISerializable : IScriptable {};
struct CResource : ISerializable {
  ResourcePath path;
};

namespace ent {
struct EntityID {
  std::uint64_t hash{};
  constexpr EntityID() = default;
  constexpr EntityID(std::uint64_t value) : hash(value) {}
  bool IsDefined() const { return hash != 0; }
  friend bool operator==(const EntityID &a, const EntityID &b) { return a.hash == b.hash; }
};
struct IComponent : IScriptable {
  CName name;
};
struct IPlacedComponent : IComponent {};
} // namespace ent
namespace game::ui {
struct ICharacterCustomizationState : IScriptable {};
} // namespace game::ui
namespace game::mappins {
struct IMappin : IScriptable {};
} // namespace game::mappins

template <class T> struct Handle {
  T *instance{};
  void *refCount{}; // (the engine's: its size alone counts here)
  Handle() = default;
  explicit Handle(T *object) : instance(object) {}
  T *GetPtr() const { return instance; }
  T *operator->() const { return instance; }
  explicit operator bool() const { return instance != nullptr; }
};
template <class T> struct WeakHandle {
  T *instance{};
  void *refCount{};
  WeakHandle() = default;
  WeakHandle(const Handle<T> &handle) : instance(handle.instance) {}
  Handle<T> Lock() const { return Handle<T>(instance); }
  bool Expired() const { return instance == nullptr; }
};

namespace ent {
struct Entity : IScriptable {
  EntityID entityID;
  DynArray<Handle<IComponent>> components;
};
} // namespace ent

struct CRTTISystem {
  static CRTTISystem *Get() {
    static CRTTISystem s_empty;
    return &s_empty;
  }
  void GetGlobalFunctions(DynArray<CBaseFunction *> &out) const {
    for (auto &function : bench::ScriptFunctions())
      out.PushBack(&function);
  }
  CClass *GetClass(CName) const { return nullptr; }
};
template <class T = IScriptable> struct ResourceAsyncReference {
  ResourcePath path;
};

namespace v1 {
using PluginHandle = void *;
struct Logger {
  void Info(PluginHandle, const char *message) const;
  void Warn(PluginHandle, const char *message) const;
  void Error(PluginHandle, const char *message) const;
};
struct Sdk;
} // namespace v1
} // namespace RED4ext

namespace Red {
using RED4ext::CBaseFunction;
using RED4ext::CClass;
using RED4ext::CName;
using RED4ext::CProperty;
using RED4ext::CRTTISystem;
using RED4ext::ResourceAsyncReference;
namespace rtti = RED4ext::rtti;
using RED4ext::CResource;
using RED4ext::CRUID;
using RED4ext::CString;
using RED4ext::DynArray;
using RED4ext::Handle;
using RED4ext::IScriptable;
using RED4ext::ISerializable;
using RED4ext::NodeRef;
using RED4ext::Quaternion;
using RED4ext::ResourcePath;
using RED4ext::TweakDBID;
using RED4ext::Vector2;
using RED4ext::Vector3;
using RED4ext::Vector4;
using RED4ext::WeakHandle;
using EntityID = RED4ext::ent::EntityID;
namespace ent = RED4ext::ent;
namespace game = RED4ext::game;

inline CClass *GetClass(CName) { return nullptr; }
} // namespace Red

namespace bench {
// The VM and the plugin exchange bytes: numbers little-endian, texts and
// arrays with a 32-bit count, a struct its fields in the declaration's order.
struct Reader {
  const std::uint8_t *at{}, *end{};
  void Take(void *out, std::size_t size) {
    if (static_cast<std::size_t>(end - at) < size)
      throw std::runtime_error("bench: an argument is missing or of another type");
    std::memcpy(out, at, size);
    at += size;
  }
  template <class T> T Raw() {
    T value{};
    Take(&value, sizeof value);
    return value;
  }
  std::string Text() {
    std::string text(Raw<std::uint32_t>(), '\0');
    Take(text.data(), text.size());
    return text;
  }
};
struct Writer {
  std::vector<std::uint8_t> bytes;
  void Put(const void *from, std::size_t size) {
    const auto *p = static_cast<const std::uint8_t *>(from);
    bytes.insert(bytes.end(), p, p + size);
  }
  template <class T> void Raw(T value) { Put(&value, sizeof value); }
  void Text(std::string_view text) {
    Raw(static_cast<std::uint32_t>(text.size()));
    Put(text.data(), text.size());
  }
};

// An object handed over, by its number in the VM (kept: a handle's address
// stays the same from call to call).
RED4ext::IScriptable *ObjectOf(std::uint64_t object, std::uint64_t entity, std::string type);

struct Field {
  std::string name, type;
  std::function<void(void *, Reader &)> read;
  std::function<void(const void *, Writer &)> write;
};
template <class T> std::vector<Field> &FieldsOf() {
  static std::vector<Field> fields;
  return fields;
}
template <class T> std::string &StructName() {
  static std::string name;
  return name;
}

template <class T> struct Codec { // a struct of ours (RTTI_PROPERTY)
  static std::string Name() { return StructName<T>(); }
  static T Read(Reader &in) {
    T value{};
    for (const auto &field : FieldsOf<T>())
      field.read(&value, in);
    return value;
  }
  static void Write(Writer &out, const T &value) {
    for (const auto &field : FieldsOf<T>())
      field.write(&value, out);
  }
};
#define BENCH_RAW(TYPE, NAME)                                                                      \
  template <> struct Codec<TYPE> {                                                                 \
    static std::string Name() { return NAME; }                                                     \
    static TYPE Read(Reader &in) { return in.Raw<TYPE>(); }                                        \
    static void Write(Writer &out, const TYPE &value) { out.Raw(value); }                          \
  };
BENCH_RAW(std::int8_t, "Int8")
BENCH_RAW(std::int16_t, "Int16")
BENCH_RAW(std::int32_t, "Int32")
BENCH_RAW(std::int64_t, "Int64")
BENCH_RAW(std::uint8_t, "Uint8")
BENCH_RAW(std::uint16_t, "Uint16")
BENCH_RAW(std::uint32_t, "Uint32")
BENCH_RAW(std::uint64_t, "Uint64")
BENCH_RAW(float, "Float")
BENCH_RAW(double, "Double")
#undef BENCH_RAW
template <> struct Codec<bool> {
  static std::string Name() { return "Bool"; }
  static bool Read(Reader &in) { return in.Raw<std::uint8_t>() != 0; }
  static void Write(Writer &out, bool value) { out.Raw<std::uint8_t>(value ? 1 : 0); }
};
template <> struct Codec<RED4ext::CString> {
  static std::string Name() { return "String"; }
  static RED4ext::CString Read(Reader &in) { return {in.Text().c_str()}; }
  static void Write(Writer &out, const RED4ext::CString &value) { out.Text(value.text); }
};
template <> struct Codec<RED4ext::CName> {
  static std::string Name() { return "CName"; }
  static RED4ext::CName Read(Reader &in) { return {NameHash(in.Text())}; }
  static void Write(Writer &out, const RED4ext::CName &value) { out.Text(NameOf(value.hash)); }
};
template <> struct Codec<RED4ext::TweakDBID> {
  static std::string Name() { return "TweakDBID"; }
  static RED4ext::TweakDBID Read(Reader &in) { return {RecordId(in.Text())}; }
  static void Write(Writer &out, const RED4ext::TweakDBID &value) {
    out.Text(RecordOf(value.value));
  }
};
template <> struct Codec<RED4ext::ResourcePath> {
  static std::string Name() { return "ResRef"; }
  static RED4ext::ResourcePath Read(Reader &in) { return {PathHash(in.Text())}; }
  static void Write(Writer &, const RED4ext::ResourcePath &) {
    throw EngineCall("a resource path returned to the scripts");
  }
};
template <> struct Codec<RED4ext::CRUID> {
  static std::string Name() { return "CRUID"; }
  static RED4ext::CRUID Read(Reader &in) { return {in.Raw<std::int64_t>()}; }
  static void Write(Writer &out, const RED4ext::CRUID &value) { out.Raw(value.unk00); }
};
template <> struct Codec<RED4ext::NodeRef> {
  static std::string Name() { return "NodeRef"; }
  static RED4ext::NodeRef Read(Reader &in) { return {in.Raw<std::uint64_t>()}; }
  static void Write(Writer &out, const RED4ext::NodeRef &value) { out.Raw(value.hash); }
};
template <> struct Codec<RED4ext::ent::EntityID> {
  static std::string Name() { return "EntityID"; }
  static RED4ext::ent::EntityID Read(Reader &in) { return {in.Raw<std::uint64_t>()}; }
  static void Write(Writer &out, const RED4ext::ent::EntityID &value) { out.Raw(value.hash); }
};
template <> struct Codec<RED4ext::Vector4> {
  static std::string Name() { return "Vector4"; }
  static RED4ext::Vector4 Read(Reader &in) {
    RED4ext::Vector4 v;
    in.Take(&v, 16);
    return v;
  }
  static void Write(Writer &out, const RED4ext::Vector4 &value) { out.Put(&value, 16); }
};
template <> struct Codec<RED4ext::Quaternion> {
  static std::string Name() { return "Quaternion"; }
  static RED4ext::Quaternion Read(Reader &in) {
    RED4ext::Quaternion q;
    in.Take(&q, 16);
    return q;
  }
  static void Write(Writer &out, const RED4ext::Quaternion &value) { out.Put(&value, 16); }
};
template <class T> struct Codec<RED4ext::DynArray<T>> {
  static std::string Name() { return "array<" + Codec<T>::Name() + ">"; }
  static RED4ext::DynArray<T> Read(Reader &in) {
    RED4ext::DynArray<T> out;
    for (auto n = in.Raw<std::uint32_t>(); n > 0; --n)
      out.items.push_back(Codec<T>::Read(in));
    return out;
  }
  static void Write(Writer &out, const RED4ext::DynArray<T> &value) {
    out.Raw(value.Size());
    for (const auto &item : value.items)
      Codec<T>::Write(out, item);
  }
};
template <class T> struct Codec<RED4ext::Handle<T>> {
  static std::string Name() { return "ref"; }
  static RED4ext::Handle<T> Read(Reader &in) {
    const auto object = in.Raw<std::uint64_t>();
    const auto entity = in.Raw<std::uint64_t>();
    auto type = in.Text();
    return RED4ext::Handle<T>(object ? static_cast<T *>(ObjectOf(object, entity, std::move(type)))
                                     : nullptr);
  }
  static void Write(Writer &out, const RED4ext::Handle<T> &value) {
    out.Raw(value.instance ? value.instance->benchObject : std::uint64_t{0});
    out.Raw(value.instance ? value.instance->benchEntity : std::uint64_t{0});
    out.Text("");
  }
};

// A script's static function called from C++: the VM runs it (false: not
// there, or it failed). `values`: how many `in` holds, one more than its
// parameters when the first is where its answer goes.
bool CallScript(const std::string &name, const Writer &in, std::uint32_t values,
                std::vector<std::uint8_t> &answer);

struct Native {
  std::string name;      // "Class.Method"
  std::string signature; // "(Bool,Float)->Int32", as the .reds declares it
  std::function<void(Reader &, Writer &)> call;
};
std::vector<Native> &Natives();

template <class R, class... A> struct Bind {
  static void Add(std::string name, R (*function)(A...)) {
    std::string signature = "(";
    ((signature += Codec<std::remove_cvref_t<A>>::Name() + ","), ...);
    if constexpr (sizeof...(A) > 0)
      signature.pop_back();
    signature += ")->";
    if constexpr (std::is_void_v<R>)
      signature += "Void";
    else
      signature += Codec<std::remove_cvref_t<R>>::Name();
    Natives().push_back(
        {std::move(name), std::move(signature), [function](Reader &in, Writer &out) {
           // (Braces: the arguments are read in order.)
           std::tuple<std::remove_cvref_t<A>...> args{Codec<std::remove_cvref_t<A>>::Read(in)...};
           if constexpr (std::is_void_v<R>)
             std::apply(function, args);
           else
             Codec<std::remove_cvref_t<R>>::Write(out, std::apply(function, args));
         }});
  }
};

template <class T> struct Class {
  std::string name;
  template <class M> void Property(const char *field, M T::*member) {
    FieldsOf<T>().push_back(
        {field, Codec<M>::Name(),
         [member](void *to, Reader &in) { static_cast<T *>(to)->*member = Codec<M>::Read(in); },
         [member](const void *from, Writer &out) {
           Codec<M>::Write(out, static_cast<const T *>(from)->*member);
         }});
  }
  template <class R, class... A> void Method(const char *method, R (*function)(A...)) {
    Bind<R, A...>::Add(name + "." + method, function);
  }
};

// The classes of a file register in the order they are written; a struct a
// native takes is described before the class that takes it, or in another
// file: signatures are made once all have run (Describe).
std::vector<std::function<void()>> &Describers(bool natives);
} // namespace bench

namespace Red {
// A method the engine gives an entity (Dispose, HideIrreversibly): the test's
// world does it (VmLive in tests/scripts/World.reds).
template <class T> bool CallVirtual(T *object, const char *name) {
  bench::Writer in;
  bench::Codec<Handle<T>>::Write(in, Handle<T>(object));
  std::vector<std::uint8_t> answer;
  return bench::CallScript(std::string("VmLive::") + name, in, 1, answer);
}
template <class T, class... A> bool CallVirtual(T *, const char *name, A &&...) {
  throw bench::EngineCall(std::string("Red::CallVirtual ") + name);
}

template <class First, class... A>
bool CallFunction(CBaseFunction *function, First &first, A &&...rest) {
  bench::Writer in;
  bench::Codec<std::remove_cvref_t<First>>::Write(in, first);
  (bench::Codec<std::remove_cvref_t<A>>::Write(in, rest), ...);
  std::vector<std::uint8_t> answer;
  if (!function || !bench::CallScript(function->fullName.ToString(), in, 1 + sizeof...(A), answer))
    return false;
  if (!answer.empty()) {
    bench::Reader out{answer.data(), answer.data() + answer.size()};
    first = bench::Codec<std::remove_cvref_t<First>>::Read(out);
  }
  return true;
}
} // namespace Red

#define BENCH_JOIN2(a, b) a##b
#define BENCH_JOIN(a, b) BENCH_JOIN2(a, b)
#define RTTI_IMPL_TYPEINFO(T)
#define RTTI_IMPL_ALLOCATOR()
#define RTTI_FWD_CONSTRUCTOR()
#define RTTI_MAP_TYPE_NAME(T, NAME)
#define RTTI_PROPERTY(field) bench_class.Property(#field, &Self::field)
#define RTTI_METHOD(method) bench_class.Method(#method, &Self::method)
#define RTTI_DEFINE_CLASS(T, NAME, ...)                                                            \
  namespace {                                                                                      \
  struct BENCH_JOIN(BenchClass, __LINE__) {                                                        \
    using Self = T;                                                                                \
    static void Describe() {                                                                       \
      bench::Class<T> bench_class{NAME};                                                           \
      __VA_ARGS__;                                                                                 \
    }                                                                                              \
    BENCH_JOIN(BenchClass, __LINE__)() {                                                           \
      bench::StructName<T>() = NAME;                                                               \
      bench::Describers(std::is_base_of_v<RED4ext::IScriptable, T>).push_back(&Describe);          \
    }                                                                                              \
  } BENCH_JOIN(g_benchClass, __LINE__);                                                            \
  }
