{
  cargo,
  craneLib,
  meson,
  ninja,
  oo7,
  pam,
  pkg-config,
  rsync,
  rustc,
  stdenv,
  systemdLibs,
  zstd,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "oo7-pam";
  inherit (oo7) version src;

  # Reuse the workspace dependencies compiled once by oo7. The meson rule
  # passes --target-dir <meson build root>/src, so unpack the artifacts in
  # that same location before meson invokes cargo.
  inherit (oo7) cargoArtifacts;
  inherit (oo7) cargoVendorDir;
  CARGO_TARGET_DIR = "build/src";

  sourceRoot = "${finalAttrs.src.name}/pam";

  strictDeps = true;
  __structuredAttrs = true;
  separateDebugInfo = true;

  nativeBuildInputs = [
    pkg-config
    meson
    ninja
    rustc
    cargo
    zstd
    rsync
    craneLib.configureCargoCommonVarsHook
    craneLib.configureCargoVendoredDepsHook
    craneLib.inheritCargoArtifactsHook
    craneLib.removeReferencesToRustToolchainHook
    craneLib.removeReferencesToVendoredSourcesHook
  ];

  buildInputs = [
    pam
    systemdLibs
  ];

  meta = {
    inherit (oo7.meta) homepage changelog license platforms;
    description = "PAM module for the oo7 Secret Service";
  };
})
