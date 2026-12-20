# redscript's scc (the script compiler the game runs, engine/tools/scc.exe) built
# for Linux, so `task scripts:check` compiles our scripts without the game.
# Two versions: 1.0.5 (`redscript`), what tandem's release zip ships and what
# players now install, and 0.5.32 (`redscript05`), the one before the 1.0
# rewrite, which a player may still run; our scripts compile on both. Each
# version's Windows release zip holds the scc.exe/scc_lib.dll built from
# the same tag.
{
  lib,
  rustPlatform,
  fetchFromGitHub,
  version ? "1.0.5",
}:

let
  releases = {
    "1.0.5" = {
      # v1.0.5 (an annotated tag; this is its commit)
      rev = "efe3dbc809b25d637f03be4a92d19e5c0265a56a";
      hash = "sha256-gy9rvWRyA6qztRWZh1jeWiskk7S9hPAIMRgf6ntgPyA=";
      cargoHash = "sha256-ndJLeA8zbVFc5BeECTponc70xIcg9E5ky09QFh6Rtxg=";
    };
    "0.5.32" = {
      # v0.5.32 (an annotated tag; this is its commit)
      rev = "f73003ac55fe41c10a9eecd61352343a3741ddd5";
      hash = "sha256-Two76KpmdHsOU9V03tC1LD3mE+V4wn1vCUARyES8fpI=";
      cargoHash = "sha256-k0gJpr3YaHMpd2v4CAOi+YiEUfovoiyEjmGyqTtv4Qk=";
    };
  };
  release = releases.${version};
in
rustPlatform.buildRustPackage {
  pname = "redscript-scc";
  inherit version;

  src = fetchFromGitHub {
    owner = "jac3km4";
    repo = "redscript";
    inherit (release) rev hash;
  };

  inherit (release) cargoHash;

  # 1.0's scc generates its C API bindings with bindgen (libclang).
  nativeBuildInputs = [ rustPlatform.bindgenHook ];

  # scc is a thin CLI that loads libscc_lib.so from its own directory.
  cargoBuildFlags = [
    "-p"
    "scc"
    "-p"
    "scc-lib"
  ];
  doCheck = false;

  # The workspace denies every warning; a newer rustc than upstream's must not
  # turn new lints into build failures.
  env.RUSTFLAGS = "--cap-lints warn";

  postInstall = ''
    mv "$out"/lib/libscc_lib.so "$out"/bin/
    rmdir "$out"/lib 2>/dev/null || true
  '';

  meta = {
    description = "redscript compiler (scc) ${version}, as installed in the game";
    homepage = "https://github.com/jac3km4/redscript";
    license = lib.licenses.mit;
    mainProgram = "scc";
  };
}
