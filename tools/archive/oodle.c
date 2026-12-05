// Decompresses the game's Kraken blocks with the game's own Oodle library
// (bin/x64/oo2ext_7_win64.dll, copied read-only from the game machine), for
// tools/archive/rdar.py. A Windows program run under Wine: the library is
// the game's, never shipped or copied into this repository.
//
// Protocol on stdin/stdout, binary, one request after another until EOF:
//   in:  u32 compressed size, u32 decompressed size, the compressed bytes
//   out: i32 bytes written (negative: failed), then that many bytes
//
// Built by nix with mingw-w64 (nix/oodle-loader.nix, `nix-build -A oodleLoader`);
// tools/archive/with-oodle.sh builds it and runs it under nixpkgs' Wine.

#include <fcntl.h>
#include <io.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <windows.h>

typedef intptr_t(__stdcall *Decompress)(const void *compressed, intptr_t compressedSize, void *raw,
                                        intptr_t rawSize, int fuzzSafe, int checkCrc, int verbosity,
                                        void *base, intptr_t baseSize, void *callback,
                                        void *userData, void *scratch, intptr_t scratchSize,
                                        int threadPhase);

static int ReadAll(void *to, size_t size) { return fread(to, 1, size, stdin) == size; }

int main(int argc, char **argv) {
  if (argc < 2) {
    fprintf(stderr, "usage: oodle.exe PATH\\oo2ext_7_win64.dll\n");
    return 2;
  }
  HMODULE library = LoadLibraryA(argv[1]);
  if (!library) {
    fprintf(stderr, "oodle: cannot load %s (%lu)\n", argv[1], GetLastError());
    return 1;
  }
  Decompress decompress = (Decompress)GetProcAddress(library, "OodleLZ_Decompress");
  if (!decompress) {
    fprintf(stderr, "oodle: no OodleLZ_Decompress in %s\n", argv[1]);
    return 1;
  }
  _setmode(_fileno(stdin), _O_BINARY);
  _setmode(_fileno(stdout), _O_BINARY);
  for (;;) {
    uint32_t sizes[2];
    if (!ReadAll(sizes, sizeof sizes))
      return 0;
    void *in = malloc(sizes[0] ? sizes[0] : 1);
    void *out = malloc(sizes[1] ? sizes[1] : 1);
    if (!in || !out || !ReadAll(in, sizes[0]))
      return 1;
    int32_t written =
        (int32_t)decompress(in, sizes[0], out, sizes[1], 1, 0, 0, NULL, 0, NULL, NULL, NULL, 0, 3);
    fwrite(&written, sizeof written, 1, stdout);
    if (written > 0)
      fwrite(out, 1, (size_t)written, stdout);
    fflush(stdout);
    free(in);
    free(out);
  }
}
