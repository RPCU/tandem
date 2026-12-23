// The Windows calls the engine makes on the way to a running script.
#include "host.hpp"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cwchar>
#include <fcntl.h>
#include <malloc.h>
#include <map>
#include <pthread.h>
#include <signal.h>
#include <string>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>
#include <vector>
static thread_local u32 t_err;
static std::map<std::string, void *> F;
struct Reg {
  Reg(const char *n, void *f) { F[n] = f; }
};
#define W(ret, name, args)                                                                         \
  static MS ret name args;                                                                         \
  static Reg r_##name(#name, (void *)&name);                                                       \
  static MS ret name args
W(u32, GetLastError, ()) { return t_err; }
W(void, SetLastError, (u32 e)) { t_err = e; }
W(u32, GetCurrentThreadId, ()) { return syscall(SYS_gettid); }
W(u32, GetCurrentProcessId, ()) { return getpid(); }
W(u64, GetCurrentProcess, ()) { return ~0ull; }
W(u64, GetCurrentThread, ()) { return ~1ull; }
W(i32, QueryPerformanceCounter, (i64 * p)) {
  timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  *p = t.tv_sec * 10000000ll + t.tv_nsec / 100;
  return 1;
}
W(i32, QueryPerformanceFrequency, (i64 * p)) {
  *p = 10000000;
  return 1;
}
W(void, GetSystemTimeAsFileTime, (u64 * p)) {
  timespec t;
  clock_gettime(CLOCK_REALTIME, &t);
  *p = t.tv_sec * 10000000ull + t.tv_nsec / 100 + 116444736000000000ull;
}
W(void, GetSystemTimePreciseAsFileTime, (u64 * p)) { GetSystemTimeAsFileTime(p); }
W(u32, GetTickCount, ()) {
  timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec * 1000 + t.tv_nsec / 1000000;
}
W(u64, GetTickCount64, ()) {
  timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec * 1000 + t.tv_nsec / 1000000;
}
W(u32, timeGetTime, ()) { return GetTickCount(); }
// critical sections and slim locks: recursive or not, this host runs one engine thread unless told
// otherwise
struct CS {
  pthread_mutex_t *m;
};
W(void, InitializeCriticalSection, (CS * c)) {
  memset((void *)c, 0, 40);
  c->m = (pthread_mutex_t *)malloc(sizeof(pthread_mutex_t));
  pthread_mutexattr_t a;
  pthread_mutexattr_init(&a);
  pthread_mutexattr_settype(&a, PTHREAD_MUTEX_RECURSIVE);
  pthread_mutex_init(c->m, &a);
}
W(i32, InitializeCriticalSectionAndSpinCount, (CS * c, u32)) {
  InitializeCriticalSection(c);
  return 1;
}
W(i32, InitializeCriticalSectionEx, (CS * c, u32, u32)) {
  InitializeCriticalSection(c);
  return 1;
}
W(void, EnterCriticalSection, (CS * c)) {
  if (!c->m)
    InitializeCriticalSection(c);
  pthread_mutex_lock(c->m);
}
W(void, LeaveCriticalSection, (CS * c)) { pthread_mutex_unlock(c->m); }
W(i32, TryEnterCriticalSection, (CS * c)) {
  if (!c->m)
    InitializeCriticalSection(c);
  return pthread_mutex_trylock(c->m) == 0;
}
W(void, DeleteCriticalSection, (CS * c)) {
  free(c->m);
  c->m = 0;
}
W(void, InitializeSRWLock, (i64 * l)) { *l = 0; }
W(void, AcquireSRWLockExclusive, (i64 * l)) {
  i64 z = 0;
  while (!__atomic_compare_exchange_n(l, &z, -1, false, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED)) {
    z = 0;
    sched_yield();
  }
}
W(void, ReleaseSRWLockExclusive, (i64 * l)) { __atomic_store_n(l, 0, __ATOMIC_RELEASE); }
W(u8, TryAcquireSRWLockExclusive, (i64 * l)) {
  i64 z = 0;
  return __atomic_compare_exchange_n(l, &z, -1, false, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED);
}
W(void, AcquireSRWLockShared, (i64 * l)) {
  for (;;) {
    i64 v = __atomic_load_n(l, __ATOMIC_RELAXED);
    if (v >= 0 &&
        __atomic_compare_exchange_n(l, &v, v + 1, false, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED))
      return;
    sched_yield();
  }
}
W(void, ReleaseSRWLockShared, (i64 * l)) { __atomic_fetch_sub(l, 1, __ATOMIC_RELEASE); }
W(void, InitializeConditionVariable, (u64 * c)) { *c = 0; }
W(void, WakeConditionVariable, (u64 *)) {}
W(void, WakeAllConditionVariable, (u64 *)) {}
W(i32, SleepConditionVariableCS, (u64 *, CS *c, u32)) {
  LeaveCriticalSection(c);
  usleep(200);
  EnterCriticalSection(c);
  return 1;
}
W(i32, SleepConditionVariableSRW, (u64 *, i64 *l, u32, u32 sh)) {
  if (sh) {
    ReleaseSRWLockShared(l);
    usleep(200);
    AcquireSRWLockShared(l);
  } else {
    ReleaseSRWLockExclusive(l);
    usleep(200);
    AcquireSRWLockExclusive(l);
  }
  return 1;
}
// TLS, FLS
static u32 g_tls = 1;
static thread_local u64 t_tls[1088];
W(u32, TlsAlloc, ()) { return g_tls++; }
W(u64, TlsGetValue, (u32 i)) {
  t_err = 0;
  return t_tls[i];
}
W(i32, TlsSetValue, (u32 i, u64 v)) {
  t_tls[i] = v;
  return 1;
}
W(i32, TlsFree, (u32)) { return 1; }
W(u32, FlsAlloc, (u64)) { return g_tls++; }
W(u64, FlsGetValue, (u32 i)) {
  t_err = 0;
  return t_tls[i];
}
W(i32, FlsSetValue, (u32 i, u64 v)) {
  t_tls[i] = v;
  return 1;
}
W(i32, FlsFree, (u32)) { return 1; }
// memory
static std::map<u64, u64> g_res;
static pthread_mutex_t g_rm = PTHREAD_MUTEX_INITIALIZER;
static int Prot(u32 p) {
  switch (p & 0xff) {
  case 1:
    return PROT_NONE;
  case 2:
    return PROT_READ;
  case 4:
  case 8:
    return PROT_READ | PROT_WRITE;
  case 0x10:
    return PROT_EXEC;
  case 0x20:
    return PROT_READ | PROT_EXEC;
  default:
    return PROT_READ | PROT_WRITE | PROT_EXEC;
  }
}
W(void *, VirtualAlloc, (void *a, u64 n, u32 t, u32 p)) {
  n = (n + 0xfff) & ~0xfffull;
  if (a && (t & 0x1000) && !(t & 0x2000)) {
    mprotect((void *)((u64)a & ~0xfffull), n + ((u64)a & 0xfff), Prot(p));
    return a;
  }
  u8 *m;
  u64 sz = n + 0x10000;
  if (a) {
    m = (u8 *)mmap(a, n, (t & 0x1000) ? Prot(p) : PROT_NONE,
                   MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE | MAP_FIXED_NOREPLACE, -1, 0);
    if (m == MAP_FAILED)
      return 0;
  } else {
    m = (u8 *)mmap(0, sz, (t & 0x1000) ? Prot(p) : PROT_NONE,
                   MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (m == MAP_FAILED) {
      t_err = 8;
      return 0;
    }
    u8 *al = (u8 *)(((u64)m + 0xffff) & ~0xffffull);
    if (al > m)
      munmap(m, al - m);
    if (al + n < m + sz)
      munmap(al + n, m + sz - al - n);
    m = al;
  }
  pthread_mutex_lock(&g_rm);
  g_res[(u64)m] = n;
  pthread_mutex_unlock(&g_rm);
  return m;
}
W(void *, VirtualAllocEx, (u64, void *a, u64 n, u32 t, u32 p)) { return VirtualAlloc(a, n, t, p); }
W(i32, VirtualFree, (void *a, u64 n, u32 t)) {
  if (t & 0x8000) {
    pthread_mutex_lock(&g_rm);
    auto i = g_res.find((u64)a);
    if (i != g_res.end()) {
      munmap(a, i->second);
      g_res.erase(i);
    }
    pthread_mutex_unlock(&g_rm);
  } else {
    madvise(a, n, MADV_DONTNEED);
    mprotect(a, (n + 0xfff) & ~0xfffull, PROT_NONE);
  }
  return 1;
}
W(i32, VirtualProtect, (void *a, u64 n, u32 p, u32 *o)) {
  if (o)
    *o = 4;
  u64 b = (u64)a & ~0xfffull;
  mprotect((void *)b, ((u64)a + n - b + 0xfff) & ~0xfffull, Prot(p));
  return 1;
}
W(u64, VirtualQuery, (void *a, u64 *i, u64)) {
  memset(i, 0, 48);
  i[0] = (u64)a & ~0xfffull;
  i[1] = i[0];
  ((u32 *)i)[4] = 4;
  i[3] = 0x1000;
  ((u32 *)i)[8] = 0x1000;
  ((u32 *)i)[9] = 4;
  return 48;
}
W(u64, GetProcessHeap, ()) { return 0x1111; }
W(u64, HeapCreate, (u32, u64, u64)) { return 0x1112; }
W(i32, HeapDestroy, (u64)) { return 1; }
W(void *, HeapAlloc, (u64, u32 f, u64 n)) {
  void *p = aligned_alloc(16, (n + 31) & ~15ull);
  if (f & 8)
    memset(p, 0, n);
  return p;
}
W(i32, HeapFree, (u64, u32, void *p)) {
  free(p);
  return 1;
}
W(u64, HeapSize, (u64, u32, void *p)) { return malloc_usable_size(p); }
W(void *, HeapReAlloc, (u64, u32 f, void *p, u64 n)) {
  u64 o = malloc_usable_size(p);
  p = realloc(p, n + 16);
  if ((f & 8) && n > o)
    memset((u8 *)p + o, 0, n - o);
  return p;
}
W(void *, LocalAlloc, (u32 f, u64 n)) { return HeapAlloc(0, f & 0x40 ? 8 : 0, n); }
W(u64, LocalFree, (void *p)) {
  free(p);
  return 0;
}
W(i32, GlobalMemoryStatusEx, (u64 * m)) {
  ((u32 *)m)[1] = 50;
  m[1] = 16ull << 30;
  m[2] = 8ull << 30;
  m[3] = 32ull << 30;
  m[4] = 16ull << 30;
  m[5] = 1ull << 47;
  m[6] = 1ull << 46;
  m[7] = 0;
  return 1;
}
W(void, GetSystemInfo, (u8 * s)) {
  memset(s, 0, 48);
  *(u16 *)s = 9;
  *(u32 *)(s + 4) = 0x1000;
  *(u64 *)(s + 8) = 0x10000;
  *(u64 *)(s + 16) = 0x7ffffffeffffull;
  *(u64 *)(s + 24) = 0xff;
  *(u32 *)(s + 32) = 8;
  *(u32 *)(s + 36) = 8664;
  *(u32 *)(s + 40) = 0x10000;
  *(u16 *)(s + 44) = 6;
}
W(void, GetNativeSystemInfo, (u8 * s)) { GetSystemInfo(s); }
W(i32, GetProcessAffinityMask, (u64, u64 *a, u64 *b)) {
  *a = *b = 0xff;
  return 1;
}
W(i32, IsProcessorFeaturePresent, (u32 f)) { return f == 10 || f == 6 || f == 17 || f == 2; }
W(i32, IsDebuggerPresent, ()) { return 0; }
W(void, InitializeSListHead, (u64 * h)) { h[0] = h[1] = 0; }
W(void *, EncodePointer, (void *p)) { return p; }
W(void *, DecodePointer, (void *p)) { return p; }
// strings, locale
W(i32, MultiByteToWideChar, (u32, u32, const char *s, i32 n, u16 *d, i32 dn)) {
  if (n < 0)
    n = strlen(s) + 1;
  if (!dn)
    return n;
  int i = 0;
  for (; i < n && i < dn; i++)
    d[i] = (u8)s[i];
  return i;
}
W(i32, WideCharToMultiByte, (u32, u32, const u16 *s, i32 n, char *d, i32 dn, u64, u64)) {
  if (n < 0) {
    n = 0;
    while (s[n])
      n++;
    n++;
  }
  if (!dn)
    return n;
  int i = 0;
  for (; i < n && i < dn; i++)
    d[i] = s[i] < 128 ? s[i] : '?';
  return i;
}
W(u32, GetACP, ()) { return 1252; }
W(i32, GetCPInfo, (u32, u8 *i)) {
  memset(i, 0, 20);
  *(u32 *)i = 1;
  i[4] = '?';
  return 1;
}
W(i32, IsValidCodePage, (u32)) { return 1; }
W(u32, GetOEMCP, ()) { return 437; }
W(i32, GetStringTypeW, (u32, const u16 *s, i32 n, u16 *o)) {
  for (int i = 0; i < n; i++) {
    u16 c = s[i], t = 0;
    if (c >= 'A' && c <= 'Z')
      t |= 0x101;
    if (c >= 'a' && c <= 'z')
      t |= 0x102;
    if (c >= '0' && c <= '9')
      t |= 0x84;
    if (c == ' ' || (c >= 9 && c <= 13))
      t |= 8;
    o[i] = t;
  }
  return 1;
}
W(i32, LCMapStringEx, (u64, u32, const u16 *s, i32 n, u16 *d, i32 dn, u64, u64, u64)) {
  if (n < 0) {
    n = 0;
    while (s[n])
      n++;
    n++;
  }
  if (dn)
    for (int i = 0; i < n && i < dn; i++)
      d[i] = s[i];
  return n;
}
W(i32, LCMapStringW, (u32, u32, const u16 *s, i32 n, u16 *d, i32 dn)) {
  return LCMapStringEx(0, 0, s, n, d, dn, 0, 0, 0);
}
static u16 g_empty[4], *g_cmd;
static char g_acmd[] = "Cyberpunk2077.exe";
W(u16 *, GetCommandLineW, ()) {
  if (!g_cmd) {
    g_cmd = (u16 *)calloc(64, 2);
    for (int i = 0; g_acmd[i]; i++)
      g_cmd[i] = g_acmd[i];
  }
  return g_cmd;
}
W(char *, GetCommandLineA, ()) { return g_acmd; }
W(u16 *, GetEnvironmentStringsW, ()) { return g_empty; }
W(i32, FreeEnvironmentStringsW, (u16 *)) { return 1; }
W(u32, GetEnvironmentVariableW, (u16 *, u16 *, u32)) { return 0; }
W(u32, GetEnvironmentVariableA, (u16 *, u16 *, u32)) { return 0; }
W(void, GetStartupInfoW, (void *p)) { memset(p, 0, 104); }
W(u64, GetStdHandle, (u32 n)) { return n == 0xfffffff5 ? 1 : n == 0xfffffff4 ? 2 : 0; }
W(u32, GetFileType, (u64)) { return 2; }
W(u32, GetModuleFileNameW, (u64, u16 *o, u32 n)) {
  const char *s = "C:\\game\\bin\\x64\\Cyberpunk2077.exe";
  u32 i = 0;
  for (; s[i] && i + 1 < n; i++)
    o[i] = s[i];
  o[i] = 0;
  return i;
}
W(u32, GetModuleFileNameA, (u64, char *o, u32 n)) {
  snprintf(o, n, "C:\\game\\bin\\x64\\Cyberpunk2077.exe");
  return strlen(o);
}
W(u64, GetModuleHandleW, (u16 * n)) { return n ? 0x2222 : 0x140000000ull; }
W(u64, GetModuleHandleA, (char *n)) {
  u64 b = n ? HostModule(n) : 0x140000000ull;
  return b ? b : 0x2222;
}
W(i32, GetModuleHandleExW, (u32, u16 *n, u64 *h)) {
  *h = n ? 0x2222 : 0x140000000ull;
  return 1;
}
W(void *, GetProcAddress, (u64 m, const char *n)) {
  if ((u64)n < 65536)
    return 0;
  if (m > 65536)
    return (void *)host_export(m, n);
  auto i = F.find(n);
  if (g_verbose || i == F.end())
    fprintf(stderr, "[host] GetProcAddress %s %s\n", n, i == F.end() ? "-" : "ok");
  return i == F.end() ? 0 : i->second;
}
static std::string Narrow(const u16 *w) {
  std::string s;
  for (; *w; w++)
    s += char(*w);
  auto i = s.find_last_of("\\\\/");
  return i == s.npos ? s : s.substr(i + 1);
}
W(u64, LoadLibraryExW, (u16 * n, u64, u32)) {
  u64 b = HostModule(Narrow(n).c_str());
  return b ? b : 0x2222;
}
W(u64, LoadLibraryW, (u16 * n)) { return LoadLibraryExW(n, 0, 0); }
W(i32, FreeLibrary, (u64)) { return 1; }
W(void, Sleep, (u32 ms)) { usleep(ms ? ms * 1000 : 0); }
W(i32, SwitchToThread, ()) {
  sched_yield();
  return 1;
}
// events and semaphores: polled
struct Obj {
  int kind;
  pthread_mutex_t m;
  pthread_cond_t c;
  i64 n;
  bool manual;
  void *ret;
};
static Obj *Mk(int k, i64 n, bool man) {
  auto *o = new Obj{};
  o->kind = k;
  pthread_mutex_init(&o->m, 0);
  pthread_cond_init(&o->c, 0);
  o->n = n;
  o->manual = man;
  return o;
}
W(Obj *, CreateEventW, (u64, i32 man, i32 s, u64)) { return Mk(1, s, man); }
W(Obj *, CreateEventA, (u64, i32 man, i32 s, u64)) { return Mk(1, s, man); }
W(Obj *, CreateEventExW, (u64, u64, u32 f, u32)) { return Mk(1, (f >> 1) & 1, f & 1); }
W(Obj *, CreateEventExA, (u64, u64, u32 f, u32)) { return Mk(1, (f >> 1) & 1, f & 1); }
W(i32, SetEvent, (Obj * o)) {
  pthread_mutex_lock(&o->m);
  o->n = 1;
  pthread_cond_broadcast(&o->c);
  pthread_mutex_unlock(&o->m);
  return 1;
}
W(i32, ResetEvent, (Obj * o)) {
  o->n = 0;
  return 1;
}
W(Obj *, CreateSemaphoreW, (u64, i32 n, i32, u64)) { return Mk(2, n, 0); }
W(Obj *, CreateSemaphoreA, (u64, i32 n, i32, u64)) { return Mk(2, n, 0); }
W(Obj *, CreateSemaphoreExW, (u64, i32 n, i32, u64, u32, u32)) { return Mk(2, n, 0); }
W(i32, ReleaseSemaphore, (Obj * o, i32 k, i32 *p)) {
  pthread_mutex_lock(&o->m);
  if (p)
    *p = o->n;
  o->n += k;
  pthread_cond_broadcast(&o->c);
  pthread_mutex_unlock(&o->m);
  return 1;
}
W(Obj *, CreateMutexW, (u64, i32, u64)) { return Mk(3, 1, 0); }
W(i32, ReleaseMutex, (Obj *)) { return 1; }
W(u32, WaitForSingleObject, (Obj * o, u32 ms)) {
  if ((u64)o > 0xffff000000000000ull || !o)
    return 0;
  if (o->kind == 3)
    return 0;
  timespec t;
  clock_gettime(CLOCK_REALTIME, &t);
  u64 ns = t.tv_nsec + (ms == ~0u ? 3600000ull : ms) * 1000000ull;
  t.tv_sec += ns / 1000000000;
  t.tv_nsec = ns % 1000000000;
  pthread_mutex_lock(&o->m);
  int r = 0;
  while (!o->n && !r)
    r = pthread_cond_timedwait(&o->c, &o->m, &t);
  u32 res = o->n ? 0 : 0x102;
  if (o->n && o->kind <= 2 && !o->manual)
    o->n--;
  pthread_mutex_unlock(&o->m);
  return res;
}
W(u32, WaitForSingleObjectEx, (Obj * o, u32 ms, i32)) { return WaitForSingleObject(o, ms); }
W(i32, CloseHandle, (u64)) { return 1; }
struct Start {
  MS u32 (*f)(void *);
  void *a;
  Obj *o;
};
bool g_threads = false;
static void *Run(void *p) {
  auto *s = (Start *)p;
  HostThreadInit();
  u32 r = s->f(s->a);
  SetEvent(s->o);
  return (void *)(u64)r;
}
W(Obj *, CreateThread, (u64, u64 st, MS u32 (*f)(void *), void *a, u32 fl, u32 *id)) {
  auto *o = Mk(4, 0, true);
  if (id)
    *id = 77;
  if (!g_threads) {
    fprintf(stderr, "[host] thread at %p not started\n", (void *)f);
    return o;
  }
  auto *s = new Start{f, a, o};
  pthread_t t;
  pthread_attr_t at;
  pthread_attr_init(&at);
  pthread_attr_setstacksize(&at, 8 << 20);
  pthread_create(&t, &at, Run, s);
  pthread_detach(t);
  return o;
}
W(u32, ResumeThread, (u64)) { return 1; }
W(i32, SetThreadPriority, (u64, i32)) { return 1; }
W(i32, SetThreadDescription, (u64, u16 *)) { return 0; }
W(u64, SetThreadAffinityMask, (u64, u64)) { return 0xff; }
W(void *, AddVectoredExceptionHandler, (u32, void *f)) { return f; }
W(void *, SetUnhandledExceptionFilter, (void *)) { return 0; }
W(i64, UnhandledExceptionFilter, (void *)) { return 1; }
W(void, RaiseException, (u32 c, u32, u32, u64 *)) {
  fprintf(stderr, "[host] RaiseException %x\n", c);
  raise(SIGTRAP);
}
W(void, ExitProcess, (u32 c)) {
  fprintf(stderr, "[host] ExitProcess %u\n", c);
  raise(SIGTRAP);
}
W(i32, TerminateProcess, (u64, u32 c)) {
  fprintf(stderr, "[host] TerminateProcess %x\n", c);
  raise(SIGTRAP);
  return 1;
}
W(void, OutputDebugStringA, (const char *s)) { fprintf(stderr, "[game] %s", s); }
W(void, OutputDebugStringW, (const u16 *s)) {
  fputs("[game] ", stderr);
  for (; *s; s++)
    fputc(*s, stderr);
}
W(void, DebugBreak, ()) { raise(SIGTRAP); }
// files: X:\... is the path as given with / (the host is given Linux paths)
static std::string Path(const u16 *w) {
  std::string s;
  for (; *w; w++)
    s += *w == '\\' ? '/' : char(*w);
  if (s.rfind("//?/", 0) == 0)
    s = s.substr(4);
  if (s.size() > 1 && s[1] == ':')
    s = s.substr(2);
  return s;
}
struct Fh {
  int fd;
};
W(u64, CreateFileW, (const u16 *n, u32 acc, u32, u64, u32, u32, u64)) {
  auto p = Path(n);
  int fd = (acc & 0x40000000) ? -1 : open(p.c_str(), O_RDONLY);
  if (g_verbose || fd < 0)
    fprintf(stderr, "[host] open %s: %d\n", p.c_str(), fd);
  if (fd < 0) {
    t_err = 2;
    return ~0ull;
  }
  return fd;
}
W(i32, GetFileSizeEx, (u64 h, i64 *s)) {
  struct stat st;
  if (fstat(h, &st))
    return 0;
  *s = st.st_size;
  return 1;
}
W(u32, GetFileSize, (u64 h, u32 *hi)) {
  struct stat st;
  fstat(h, &st);
  if (hi)
    *hi = st.st_size >> 32;
  return st.st_size;
}
W(i32, ReadFile, (u64 h, void *b, u32 n, u32 *g, u64 *ov)) {
  i64 r = ov ? pread(h, b, n, ov[2]) : read(h, b, n);
  if (g)
    *g = r < 0 ? 0 : r;
  if (ov) {
    ov[0] = 0;
    ov[1] = r < 0 ? 0 : r;
  }
  return r >= 0;
}
W(i32, WriteFile, (u64 h, const void *b, u32 n, u32 *g, u64 *)) {
  i64 r = h == 1 || h == 2 ? write(h, b, n) : n;
  if (g)
    *g = r;
  return 1;
}
W(i32, SetFilePointerEx, (u64 h, i64 o, i64 *n, u32 m)) {
  i64 r = lseek(h, o, m);
  if (n)
    *n = r;
  return r >= 0;
}
W(u32, SetFilePointer, (u64 h, i32 o, i32 *hi, u32 m)) {
  i64 r = lseek(h, hi ? ((i64)*hi << 32 | (u32)o) : o, m);
  if (hi)
    *hi = r >> 32;
  return r;
}
W(u32, GetFileAttributesW, (const u16 *n)) {
  struct stat st;
  if (stat(Path(n).c_str(), &st)) {
    t_err = 2;
    return ~0u;
  }
  return S_ISDIR(st.st_mode) ? 0x10 : 0x80;
}
W(i32, GetFileAttributesExW, (const u16 *n, u32, u32 *d)) {
  struct stat st;
  if (stat(Path(n).c_str(), &st)) {
    t_err = 2;
    return 0;
  }
  memset(d, 0, 36);
  d[0] = S_ISDIR(st.st_mode) ? 0x10 : 0x80;
  d[7] = st.st_size >> 32;
  d[8] = st.st_size;
  return 1;
}
W(i32, GetFileInformationByHandle, (u64 h, u32 *d)) {
  struct stat st;
  if (fstat(h, &st))
    return 0;
  memset(d, 0, 52);
  d[8] = st.st_size >> 32;
  d[9] = st.st_size;
  return 1;
}
W(i32, PathFileExistsW, (const u16 *n)) { return access(Path(n).c_str(), 0) == 0; }
W(i32, GetOverlappedResult, (u64, u64 *ov, u32 *g, i32)) {
  *g = ov[1];
  return 1;
}
void *Win32(const char *n) {
  auto i = F.find(n);
  return i == F.end() ? nullptr : i->second;
}
// libraries ask for each other by name (PhysX's own delay loading)
static u64 ByName(const char *n) {
  std::string s = n;
  auto i = s.find_last_of("\\/");
  u64 b = HostModule((i == s.npos ? s : s.substr(i + 1)).c_str());
  return b;
}
W(u64, LoadLibraryA, (const char *n)) {
  u64 b = ByName(n);
  if (!b)
    fprintf(stderr, "[engine] library %s asked for: not mapped\n", n);
  return b;
}
W(u64, LoadLibraryExA, (const char *n, u64, u32)) { return LoadLibraryA(n); }
struct Link {
  Link *next;
};
static i64 g_list; // one lock for every interlocked list
W(Link *, InterlockedPushEntrySList, (Link * *h, Link *e)) {
  AcquireSRWLockExclusive(&g_list);
  Link *o = *h;
  e->next = o;
  *h = e;
  ReleaseSRWLockExclusive(&g_list);
  return o;
}
W(Link *, InterlockedPopEntrySList, (Link * *h)) {
  AcquireSRWLockExclusive(&g_list);
  Link *o = *h;
  if (o)
    *h = o->next;
  ReleaseSRWLockExclusive(&g_list);
  return o;
}
W(Link *, InterlockedFlushSList, (Link * *h)) {
  AcquireSRWLockExclusive(&g_list);
  Link *o = *h;
  *h = nullptr;
  ReleaseSRWLockExclusive(&g_list);
  return o;
}
W(i32, GetThreadPriority, (u64)) { return 0; }
W(i32, GetConsoleMode, (u64, u32 *)) { return 0; }
W(u32, GetConsoleCP, ()) { return 437; }
W(u64, VerSetConditionMask, (u64 m, u32, u8)) { return m; }
W(i32, VerifyVersionInfoW, (void *, u32, u64)) { return 1; }
extern "C" void host_import(const char *name, u64 fn) { F[name] = (void *)fn; }
W(u8, SystemFunction036, (void *p, u32 n)) {
  memset(p, 0x5a, n);
  return 1;
} // rand_s: the same numbers at every run
W(i32, InitOnceExecuteOnce, (i64 * o, MS i32 (*f)(void *, void *, void **), void *p, void **x)) {
  if (!*o) {
    *o = 2;
    return f(o, p, x);
  }
  return 1;
}
W(void, FlushProcessWriteBuffers, ()) { __sync_synchronize(); }
W(u32, GetCurrentProcessorNumber, ()) { return 0; }
W(void, GlobalMemoryStatus, (u64 * m)) {
  memset(m, 0, 56);
  ((u32 *)m)[0] = 56;
  m[1] = 16ull << 30;
  m[2] = 8ull << 30;
}
