// The fake game's client (tests/harness/fakegame.py): sends its arguments
// and its parents' pids as one line to the server, prints the answer and
// exits with the status the answer begins with. By another name:
//   grep, sed, awk  says what is looked for (a story being learnt), then
//                   becomes the real one
// With FAKEGAME_IDLE it waits to be killed: the game's process, which only
// has to be there with its name and its environment.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

static int Parent(int pid) {
  char path[64], text[512];
  snprintf(path, sizeof path, "/proc/%d/stat", pid);
  FILE *f = fopen(path, "r");
  if (!f)
    return 0;
  size_t n = fread(text, 1, sizeof text - 1, f);
  fclose(f);
  text[n] = 0;
  char *end = strrchr(text, ')');
  int parent = 0;
  if (end)
    sscanf(end + 1, " %*c %d", &parent);
  return parent;
}

static int Ask(const char *verb, int argc, char **argv) {
  const char *path = getenv("FAKEGAME_SOCKET");
  if (!path)
    return 0;
  int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
  struct sockaddr_un to = {.sun_family = AF_UNIX};
  strncpy(to.sun_path + 1, path, sizeof to.sun_path - 2); // (an abstract name)
  if (fd < 0 || connect(fd, (struct sockaddr *)&to, sizeof to) != 0)
    return 0;
  FILE *f = fdopen(fd, "r+");
  int parent = getppid(), above = Parent(parent);
  fprintf(f, "%s\037%d\037%d\037%d", verb, parent, above, Parent(above));
  // (hook.sh: the log a helper reads, known before its pipe begins.)
  if (getenv("FAKEGAME_SOURCE") && strcmp(verb, "read") != 0)
    fprintf(f, "\037source=%s", getenv("FAKEGAME_SOURCE"));
  for (int i = 0; i < argc; i++) {
    fputc('\037', f);
    for (const char *c = argv[i]; *c; c++)
      fputc(*c == '\n' ? '\036' : *c, f);
  }
  fputc('\n', f);
  fflush(f);
  shutdown(fd, SHUT_WR);
  char line[65536];
  int status = 0;
  if (fgets(line, sizeof line, f))
    status = atoi(line);
  while (fgets(line, sizeof line, f))
    fputs(line, stdout);
  fflush(stdout);
  return status;
}

int main(int argc, char **argv) {
  if (getenv("FAKEGAME_IDLE")) {
    for (;;)
      pause();
  }
  const char *name = strrchr(argv[0], '/');
  name = name ? name + 1 : argv[0];
  if (strcmp(name, "grep") == 0 || strcmp(name, "sed") == 0 || strcmp(name, "awk") == 0) {
    if (!getenv("FAKEGAME_NOWISH") && getenv("FAKEGAME_LEARN"))
      Ask(name, argc - 1, argv + 1);
    char real[4096];
    snprintf(real, sizeof real, "%s/%s",
             getenv("FAKEGAME_REAL") ? getenv("FAKEGAME_REAL") : "/usr/bin", name);
    execv(real, argv);
    return 127;
  }
  return argc < 2 ? 2 : Ask(argv[1], argc - 2, argv + 2);
}
