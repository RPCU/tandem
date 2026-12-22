#pragma once

// A native method of an object's class, called by its RTTI name with
// arguments its RTTI does not list. A native the game's scripts declare
// without parameters has none in RTTI (the scripts' bundle gives them), so
// Red::CallVirtual refuses it, every time (its count check: `prop velocity`
// on every push, no node touch ever read, 2026-12-05); its handler reads its
// parameters off the frame and writes its result all the same. Each argument
// goes on the frame as the VM's own param opcode, as RedLib's calls do.
// Used by nodeprops.cpp (the physics body's natives, research devices.md
// §13.220) and scenetest.cpp (the time system's SetPausedState, time.md
// §13.442). Read each handler before calling it this way: the arguments
// must be what it reads, in its order.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RedLib.hpp>

#include <cstddef>
#include <cstring>
#include <initializer_list>

namespace tandem::plugin::engine {

struct NativeArg {
  RED4ext::rtti::IType *type;
  void *value;
};

// `name` of `context`'s class called with `args`, its result written to
// `ret` (kNoResult: none). False: no such native, or more than 4 arguments.
inline bool CallNative(RED4ext::IScriptable *context, RED4ext::CName name, NativeArg ret,
                       std::initializer_list<NativeArg> args) {
  constexpr char kParamOp = 27, kParamEndOp = 38;
  constexpr std::size_t kMost = 4;
  if (!context || args.size() > kMost)
    return false;
  auto *func = Red::GetMemberFunction(context->GetType(), name);
  if (!func || !func->flags.isNative)
    return false;
  char code[kMost * (1 + 2 * sizeof(void *)) + 1];
  char *at = code;
  for (const auto &arg : args) {
    if (!arg.type || !arg.value)
      return false;
    *at++ = kParamOp;
    std::memcpy(at, &arg.type, sizeof(void *));
    at += sizeof(void *);
    std::memcpy(at, &arg.value, sizeof(void *));
    at += sizeof(void *);
  }
  *at = kParamEndOp;
  RED4ext::CStackFrame frame(nullptr, code);
  frame.func = func;
  return Red::Detail::CallFunctionWithFrame(func, context, &frame, ret.value, ret.type);
}

template <typename T> NativeArg ArgOf(T &value) { return {Red::ResolveType<T>(), &value}; }
inline constexpr NativeArg kNoResult{nullptr, nullptr};

} // namespace tandem::plugin::engine
