// The virtual clock of the fake game's runs (LD_PRELOAD): the real clock
// plus an offset kept in a shared file, which every sleep moves forward
// instead of waiting. A sleep asks tests/harness/fakegame.py, which lets the
// fake games live through that time before it answers: a wait costs its
// processes, not its seconds, and bash's SECONDS, date and Python agree.
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

static volatile int64_t *offset_ns; // on the shared file

__attribute__((constructor)) static void Start(void) {
  const char *path = getenv("FAKEGAME_CLOCK");
  if (!path)
    return;
  int fd = open(path, O_RDONLY | O_CLOEXEC);
  if (fd < 0)
    return;
  void *at = mmap(0, 8, PROT_READ, MAP_SHARED, fd, 0);
  close(fd);
  if (at != MAP_FAILED)
    offset_ns = at;
}

static int64_t Offset(void) { return offset_ns ? *offset_ns : 0; }

int clock_gettime(clockid_t id, struct timespec *t) {
  int status = (int)syscall(SYS_clock_gettime, id, t);
  if (status != 0 ||
      (id != CLOCK_REALTIME && id != CLOCK_REALTIME_COARSE && id != CLOCK_MONOTONIC &&
       id != CLOCK_MONOTONIC_COARSE && id != CLOCK_BOOTTIME && id != CLOCK_MONOTONIC_RAW))
    return status;
  int64_t ns = t->tv_nsec + Offset();
  t->tv_sec += ns / 1000000000;
  t->tv_nsec = ns % 1000000000;
  return 0;
}

int gettimeofday(struct timeval *restrict t, void *restrict zone) {
  (void)zone;
  struct timespec now;
  clock_gettime(CLOCK_REALTIME, &now);
  t->tv_sec = now.tv_sec;
  t->tv_usec = now.tv_nsec / 1000;
  return 0;
}

time_t time(time_t *t) {
  struct timespec now;
  clock_gettime(CLOCK_REALTIME, &now);
  if (t)
    *t = now.tv_sec;
  return now.tv_sec;
}

// The fake game lets ns pass, then answers; status 0 when it did.
static int Pass(int64_t ns) {
  const char *path = getenv("FAKEGAME_SOCKET");
  if (!offset_ns || !path)
    return -1;
  int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
  if (fd < 0)
    return -1;
  struct sockaddr_un to = {.sun_family = AF_UNIX};
  strncpy(to.sun_path + 1, path, sizeof to.sun_path - 2); // (an abstract name: no path is too long)
  char text[64];
  int n = snprintf(text, sizeof text, "sleep\037%lld\n", (long long)ns);
  int status = -1;
  if (connect(fd, (struct sockaddr *)&to, sizeof to) == 0 && write(fd, text, (size_t)n) == n &&
      read(fd, text, 1) == 1)
    status = 0;
  close(fd);
  return status;
}

int clock_nanosleep(clockid_t id, int flags, const struct timespec *want, struct timespec *left) {
  int64_t ns = want->tv_sec * 1000000000LL + want->tv_nsec;
  if (flags & TIMER_ABSTIME) {
    struct timespec now;
    clock_gettime(id, &now);
    ns -= now.tv_sec * 1000000000LL + now.tv_nsec;
  }
  if (ns <= 0)
    return 0;
  if (Pass(ns) == 0)
    return 0;
  return (int)-syscall(SYS_clock_nanosleep, id, flags, want, left);
}

int nanosleep(const struct timespec *want, struct timespec *left) {
  int status = clock_nanosleep(CLOCK_REALTIME, 0, want, left);
  if (status == 0)
    return 0;
  errno = status;
  return -1;
}
