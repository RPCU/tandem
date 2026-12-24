#include "host.hpp"
#include <algorithm>
#include <asm/prctl.h>
#include <csetjmp>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <map>
#include <string>
#include <strings.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <ucontext.h>
#include <unistd.h>
#include <vector>

bool g_verbose = false;

namespace {

struct Module {
  std::string name;
  u64 base = 0;
  u32 size = 0;
  u32 text = 0, textSize = 0;
  const u8 *tls = nullptr;
  u32 tlsSize = 0, tlsZero = 0, tlsIndex = 0;
};
std::vector<Module> g_modules;
u32 g_tlsCount = 0;

struct Import {
  std::string dll, name;
  u64 calls = 0;
};
std::vector<Import> g_missing;

constexpr std::size_t kThunks = 1 << 20;
u8 *g_code = nullptr;
std::size_t g_used = 0;

u8 *Code(std::size_t n) {
  if (!g_code)
    g_code = static_cast<u8 *>(mmap(nullptr, kThunks, PROT_READ | PROT_WRITE | PROT_EXEC,
                                    MAP_PRIVATE | MAP_ANONYMOUS, -1, 0));
  if (g_used + n > kThunks)
    abort();
  u8 *at = g_code + g_used;
  g_used += (n + 15) & ~std::size_t(15);
  return at;
}

thread_local sigjmp_buf *t_back = nullptr;
char g_fault[2048];

// An import nobody answers: said once, answered 0.
MS u64 Missing(u64 index, u64 from) {
  Import &i = g_missing[index];
  if (i.calls++ == 0 || g_verbose)
    fprintf(stderr, "[engine] no answer for %s!%s, asked from %llx\n", i.dll.c_str(),
            i.name.c_str(), (unsigned long long)from);
  return 0;
}

void *MissingThunk(const char *dll, const char *name) {
  g_missing.push_back({dll, name});
  u8 *start = Code(48), *p = start;
  const auto bytes = [&](std::initializer_list<int> list) {
    for (int b : list)
      *p++ = u8(b);
  };
  const auto quad = [&](u64 v) {
    memcpy(p, &v, 8);
    p += 8;
  };
  bytes({0x48, 0xb9}); // mov rcx, index
  quad(g_missing.size() - 1);
  bytes({0x48, 0x8b, 0x14, 0x24, 0x48, 0x83, 0xec, 0x28, 0x48, 0xb8}); // mov rdx,[rsp]; sub rsp
  quad(u64(&Missing));
  bytes({0xff, 0xd0, 0x48, 0x83, 0xc4, 0x28, 0xc3});
  return start;
}

const Module *Within(u64 va) {
  for (const Module &m : g_modules)
    if (va >= m.base + m.text && va < m.base + m.text + m.textSize)
      return &m;
  return nullptr;
}

void Fault(int sig, siginfo_t *info, void *context) {
  const auto *g = static_cast<ucontext_t *>(context)->uc_mcontext.gregs;
  int n = snprintf(g_fault, sizeof g_fault,
                   "signal %d at %llx, address %p\n  rax %llx rcx %llx rdx %llx rbx %llx rsi %llx "
                   "rdi %llx r8 %llx r9 %llx\n  called from:",
                   sig, g[REG_RIP], info->si_addr, g[REG_RAX], g[REG_RCX], g[REG_RDX], g[REG_RBX],
                   g[REG_RSI], g[REG_RDI], g[REG_R8], g[REG_R9]);
  const u64 *sp = reinterpret_cast<u64 *>(g[REG_RSP]);
  for (int i = 0, found = 0; i < 700 && found < 16 && n < 1900; ++i)
    if (const u64 v = sp[i]; Within(v - 6) && Within(v)) {
      const u8 *c = reinterpret_cast<const u8 *>(v);
      if (c[-5] == 0xe8 || c[-2] == 0xff || c[-3] == 0xff || c[-6] == 0xff) {
        n += snprintf(g_fault + n, sizeof g_fault - std::size_t(n), " %llx", (unsigned long long)v);
        ++found;
      }
    }
  if (t_back)
    siglongjmp(*t_back, 1);
  fprintf(stderr, "[engine] %s\n", g_fault);
  _exit(3);
}

void Handlers() {
  static bool done = false;
  if (done)
    return;
  done = true;
  stack_t stack{};
  stack.ss_size = 1 << 16;
  stack.ss_sp = malloc(stack.ss_size);
  sigaltstack(&stack, nullptr);
  struct sigaction action{};
  action.sa_sigaction = Fault;
  action.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_NODEFER;
  for (int s : {SIGSEGV, SIGILL, SIGBUS, SIGFPE, SIGTRAP})
    sigaction(s, &action, nullptr);
}

template <class T> T Get(const u8 *p) {
  T v;
  memcpy(&v, p, sizeof v);
  return v;
}

} // namespace

// Calls a Windows function: every argument in its integer and its float
// register both, the rest on the stack (rdi va, rsi args, rdx count, rcx out).
extern "C" void HostEnter(u64 va, const u64 *args, u64 n, u64 *out);
asm(R"(
.globl HostEnter
HostEnter:
  push %rbp
  mov %rsp, %rbp
  push %rbx
  push %r12
  mov %rdi, %rax
  mov %rcx, %rbx
  sub $176, %rsp
  xor %r10d, %r10d
1: cmp %rdx, %r10
  jae 2f
  mov (%rsi,%r10,8), %r11
  mov %r11, (%rsp,%r10,8)
  inc %r10
  jmp 1b
2: mov (%rsp), %rcx
  mov 8(%rsp), %rdx
  mov 16(%rsp), %r8
  mov 24(%rsp), %r9
  movq %rcx, %xmm0
  movq %rdx, %xmm1
  movq %r8, %xmm2
  movq %r9, %xmm3
  call *%rax
  mov %rax, (%rbx)
  movsd %xmm0, 8(%rbx)
  lea -16(%rbp), %rsp
  pop %r12
  pop %rbx
  pop %rbp
  ret
)");

// While a callback runs, a fault is that caller's own: jumping back over its
// frames (Python's) would only fail later and elsewhere.
extern "C" u64 HostAnswer(u64 *regs, u64 (*fn)(u64 *)) {
  sigjmp_buf *before = t_back;
  t_back = nullptr;
  const u64 answer = fn(regs);
  t_back = before;
  return answer;
}

// The engine calls back: r10 holds our function, which gets the registers.
extern "C" void HostBack();
asm(R"(
.globl HostBack
HostBack:
  push %rbp
  mov %rsp, %rbp
  push %rdi
  push %rsi
  sub $256, %rsp
  mov %rcx, 0(%rsp)
  mov %rdx, 8(%rsp)
  mov %r8, 16(%rsp)
  mov %r9, 24(%rsp)
  lea 48(%rbp), %rax
  mov %rax, 32(%rsp)
  movsd %xmm0, 40(%rsp)
  movsd %xmm1, 48(%rsp)
  movsd %xmm2, 56(%rsp)
  movsd %xmm3, 64(%rsp)
  movups %xmm6, 80(%rsp)
  movups %xmm7, 96(%rsp)
  movups %xmm8, 112(%rsp)
  movups %xmm9, 128(%rsp)
  movups %xmm10, 144(%rsp)
  movups %xmm11, 160(%rsp)
  movups %xmm12, 176(%rsp)
  movups %xmm13, 192(%rsp)
  movups %xmm14, 208(%rsp)
  movups %xmm15, 224(%rsp)
  mov %rsp, %rdi
  mov %r10, %rsi
  call HostAnswer
  movq %rax, %xmm0
  movups 80(%rsp), %xmm6
  movups 96(%rsp), %xmm7
  movups 112(%rsp), %xmm8
  movups 128(%rsp), %xmm9
  movups 144(%rsp), %xmm10
  movups 160(%rsp), %xmm11
  movups 176(%rsp), %xmm12
  movups 192(%rsp), %xmm13
  movups 208(%rsp), %xmm14
  movups 224(%rsp), %xmm15
  add $256, %rsp
  pop %rsi
  pop %rdi
  pop %rbp
  ret
)");

void HostThreadInit() {
  constexpr std::size_t kSlots = 1088;
  u8 *teb = static_cast<u8 *>(
      mmap(nullptr, 0x4000, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0));
  u64 *slots = static_cast<u64 *>(calloc(kSlots, 8));
  for (const Module &m : g_modules)
    if (m.tls) {
      const std::size_t size = (std::size_t(m.tlsSize) + m.tlsZero + 127) & ~std::size_t(63);
      u8 *data = static_cast<u8 *>(aligned_alloc(64, size));
      memset(data, 0, size);
      memcpy(data, m.tls, m.tlsSize);
      slots[m.tlsIndex] = u64(data);
    }
  const auto put = [&](std::size_t at, u64 v) { memcpy(teb + at, &v, 8); };
  const u64 sp = u64(__builtin_frame_address(0));
  put(0x08, (sp + 0x10000) & ~0xfffull);
  put(0x10, sp - (6 << 20));
  put(0x30, u64(teb));
  put(0x40, u64(getpid()));
  put(0x48, u64(syscall(SYS_gettid)));
  put(0x58, u64(slots));
  put(0x60, u64(teb + 0x2000));
  put(0x2010, g_modules.empty() ? 0 : g_modules.front().base);
  syscall(SYS_arch_prctl, ARCH_SET_GS, teb);
}

u64 HostModule(const char *name) {
  for (const Module &m : g_modules)
    if (strcasecmp(m.name.c_str(), name) == 0)
      return m.base;
  return 0;
}

extern "C" {

void host_option(const char *name, int value) {
  if (strcmp(name, "verbose") == 0)
    g_verbose = value != 0;
  if (strcmp(name, "threads") == 0)
    g_threads = value != 0;
}

const char *host_fault() { return g_fault; }

u64 host_export(u64 base, const char *name) {
  const u8 *b = reinterpret_cast<const u8 *>(base);
  const u8 *directory = b + Get<u32>(b + 0x3c) + 24 + 112;
  const u32 rva = Get<u32>(directory);
  if (!rva)
    return 0;
  const u8 *e = b + rva;
  const u32 n = Get<u32>(e + 24), functions = Get<u32>(e + 28), names = Get<u32>(e + 32),
            ordinals = Get<u32>(e + 36);
  for (u32 i = 0; i < n; ++i)
    if (strcmp(reinterpret_cast<const char *>(b + Get<u32>(b + names + 4 * i)), name) == 0)
      return base + Get<u32>(b + functions + 4 * Get<u16>(b + ordinals + 2 * i));
  return 0;
}

// Maps a file at its own base when that is free (the game's program always:
// its addresses are the address library's), else anywhere, relocated.
u64 host_map(const char *path) {
  const int fd = open(path, O_RDONLY | O_CLOEXEC);
  if (fd < 0)
    return 0;
  struct stat st{};
  fstat(fd, &st);
  const u8 *f = static_cast<const u8 *>(
      mmap(nullptr, std::size_t(st.st_size), PROT_READ, MAP_PRIVATE, fd, 0));
  if (f == MAP_FAILED || Get<u16>(f) != 0x5a4d) {
    close(fd);
    return 0;
  }
  const u32 pe = Get<u32>(f + 0x3c);
  const u8 *opt = f + pe + 24;
  const u16 sections = Get<u16>(f + pe + 6);
  const u8 *table = opt + Get<u16>(f + pe + 20);
  Module m;
  m.name = path;
  m.name = m.name.substr(m.name.find_last_of('/') + 1);
  m.size = Get<u32>(opt + 56);
  const u64 wanted = Get<u64>(opt + 24);
  void *at = mmap(reinterpret_cast<void *>(wanted), m.size, PROT_READ | PROT_WRITE,
                  MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE | MAP_FIXED_NOREPLACE, -1, 0);
  if (at == MAP_FAILED)
    at = mmap(nullptr, m.size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE,
              -1, 0);
  if (at == MAP_FAILED)
    return 0;
  m.base = u64(at);
  u8 *b = static_cast<u8 *>(at);
  memcpy(b, f, Get<u32>(opt + 60));
  for (int i = 0; i < sections; ++i) {
    const u8 *s = table + 40 * i;
    const u32 size = Get<u32>(s + 8), va = Get<u32>(s + 12), raw = Get<u32>(s + 16),
              from = Get<u32>(s + 20);
    memcpy(b + va, f + from, std::min(raw, std::max(size, raw)));
    if (Get<u32>(s + 36) & 0x20000000 && !m.textSize) {
      m.text = va;
      m.textSize = size;
    }
  }
  const auto directory = [&](int i) { return b + Get<u32>(opt + 112 + 8 * i); };
  const auto has = [&](int i) { return Get<u32>(opt + 112 + 8 * i) != 0; };
  if (m.base != wanted && has(5)) {
    const u64 delta = m.base - wanted;
    const u8 *p = directory(5), *end = p + Get<u32>(opt + 112 + 8 * 5 + 4);
    while (p < end && Get<u32>(p + 4)) {
      const u32 page = Get<u32>(p), n = (Get<u32>(p + 4) - 8) / 2;
      for (u32 i = 0; i < n; ++i)
        if (const u16 r = Get<u16>(p + 8 + 2 * i); r >> 12 == 10) {
          u8 *slot = b + page + (r & 0xfff);
          const u64 v = Get<u64>(slot) + delta;
          memcpy(slot, &v, 8);
        }
      p += Get<u32>(p + 4);
    }
  }
  if (has(1))
    for (const u8 *d = directory(1); Get<u32>(d + 12); d += 20) {
      const char *dll = reinterpret_cast<const char *>(b + Get<u32>(d + 12));
      const u32 names = Get<u32>(d) ? Get<u32>(d) : Get<u32>(d + 16);
      const u8 *n = b + names;
      u8 *slot = b + Get<u32>(d + 16);
      const u64 other = HostModule(dll);
      for (; Get<u64>(n); n += 8, slot += 8) {
        char ordinal[16];
        const char *name = ordinal;
        if (Get<u64>(n) >> 63)
          snprintf(ordinal, sizeof ordinal, "#%d", int(Get<u64>(n) & 0xffff));
        else
          name = reinterpret_cast<const char *>(b + Get<u64>(n) + 2);
        u64 to = u64(Win32(name));
        if (!to && other)
          to = host_export(other, name);
        if (!to)
          to = u64(MissingThunk(dll, name));
        memcpy(slot, &to, 8);
      }
    }
  if (has(9)) {
    const u8 *t = directory(9);
    m.tls = reinterpret_cast<const u8 *>(Get<u64>(t));
    m.tlsSize = u32(Get<u64>(t + 8) - Get<u64>(t));
    m.tlsZero = Get<u32>(t + 32);
    m.tlsIndex = g_tlsCount++;
    memcpy(reinterpret_cast<void *>(Get<u64>(t + 16)), &m.tlsIndex, 4);
  }
  mprotect(b + m.text, (m.textSize + 0xfffu) & ~0xfffu, PROT_READ | PROT_EXEC);
  munmap(const_cast<u8 *>(f), std::size_t(st.st_size));
  close(fd);
  g_modules.push_back(m);
  Handlers();
  HostThreadInit();
  return m.base;
}

int host_call(u64 va, const u64 *args, int n, u64 *out) {
  u64 padded[16]{};
  if (n > 16)
    return 2;
  memcpy(padded, args, std::size_t(n) * 8);
  sigjmp_buf here, *before = t_back;
  t_back = &here;
  int failed = 1;
  if (sigsetjmp(here, 1) == 0) {
    HostEnter(va, padded, 16, out);
    failed = 0;
  }
  t_back = before;
  return failed;
}

u64 host_callback(u64 (*fn)(u64 *)) {
  u8 *start = Code(32), *p = start;
  const auto quad = [&](u64 v) {
    memcpy(p, &v, 8);
    p += 8;
  };
  *p++ = 0x49; // mov r10, fn
  *p++ = 0xba;
  quad(u64(fn));
  *p++ = 0x48; // mov rax, HostBack
  *p++ = 0xb8;
  quad(u64(&HostBack));
  *p++ = 0xff; // jmp rax
  *p++ = 0xe0;
  return u64(start);
}
}
