// CI's look at the bench library: every native it has, one a line
// ("NAME<TAB>SIGNATURE"), then a session through its C interface: we host, a
// partner joins, both know each other (bench/check.py reads the lines).

#include <cstdint>
#include <cstdio>
#include <cstring>
#include <dlfcn.h>
#include <map>
#include <string>
#include <vector>

int main(int argc, char **argv) {
  void *library = argc > 1 ? dlopen(argv[1], RTLD_NOW | RTLD_LOCAL) : nullptr;
  if (!library) {
    std::fprintf(stderr, "bench: %s\n", argc > 1 ? dlerror() : "usage: LIBRARY");
    return 2;
  }
  const auto open = reinterpret_cast<std::uint32_t (*)()>(dlsym(library, "bench_open"));
  const auto name = reinterpret_cast<const char *(*)(std::uint32_t)>(dlsym(library, "bench_name"));
  const auto signature =
      reinterpret_cast<const char *(*)(std::uint32_t)>(dlsym(library, "bench_signature"));
  const auto call =
      reinterpret_cast<int (*)(std::uint32_t, const std::uint8_t *, std::size_t,
                               const std::uint8_t **, std::size_t *)>(dlsym(library, "bench_call"));
  if (!open || !name || !signature || !call) {
    std::fprintf(stderr, "bench: its interface is not there\n");
    return 2;
  }
  std::map<std::string, std::uint32_t> natives;
  for (std::uint32_t i = 0, n = open(); i < n; ++i) {
    natives[name(i)] = i;
    std::printf("%s\t%s\n", name(i), signature(i));
  }

  bool failed = false;
  const auto ask = [&](const char *what, std::vector<std::uint8_t> in) {
    const std::uint8_t *out{};
    std::size_t size{};
    const auto it = natives.find(what);
    if (it == natives.end() || call(it->second, in.data(), in.size(), &out, &size) != 0) {
      std::fprintf(stderr, "bench: %s: %.*s\n", what, static_cast<int>(size),
                   reinterpret_cast<const char *>(out));
      failed = true;
      return std::uint32_t{0};
    }
    std::uint32_t value{};
    std::memcpy(&value, out, size < 4 ? size : 4);
    return value;
  };
  const auto word = [](auto value) {
    std::vector<std::uint8_t> bytes(sizeof value);
    std::memcpy(bytes.data(), &value, sizeof value);
    return bytes;
  };
  ask("TandemBench.Role", word(std::int32_t{1}));
  ask("TandemNative.Start", word(std::int32_t{1}));
  std::vector<std::uint8_t> partner = word(std::uint32_t{4});
  for (const char c : {'P', 'a', 'n', 'a'})
    partner.push_back(static_cast<std::uint8_t>(c));
  partner.push_back(0); // (a guest)
  ask("TandemBench.Partner", partner);
  for (int frame = 0; frame < 60 && !failed; ++frame)
    ask("TandemBench.Frame", word(16.f));
  const auto partnerId = ask("TandemBench.PartnerId", word(std::uint32_t{0}));
  std::fprintf(stderr, "bench: %zu natives; our partner is player %u\n", natives.size(), partnerId);
  // (Not returned from: the net thread stands at its pass.)
  std::fflush(nullptr);
  std::_Exit(failed || partnerId != 2 ? 1 : 0);
}
