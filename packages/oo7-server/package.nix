{
  lib,
  cargo,
  craneLib,
  meson,
  ninja,
  oo7,
  pkg-config,
  rsync,
  rustc,
  stdenv,
  systemdLibs,
  zstd,
  useWrappedDaemon ? true,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "oo7-server";
  inherit (oo7) version src;

  # Reuse the workspace dependencies compiled once by oo7. The meson rule
  # passes --target-dir <meson build root>/src, so unpack the artifacts in
  # that same location before meson invokes cargo.
  inherit (oo7) cargoArtifacts;
  inherit (oo7) cargoVendorDir;
  CARGO_TARGET_DIR = "build/src";

  sourceRoot = "${finalAttrs.src.name}/server";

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

  buildInputs = [systemdLibs];

  postFixup = lib.optionalString useWrappedDaemon ''
    substituteInPlace "$out/share/systemd/user/oo7-daemon.service" \
      --replace-fail "$out/libexec/oo7-daemon" "/run/wrappers/bin/oo7-daemon"
  '';

  meta = {
    inherit (oo7.meta) homepage changelog license platforms;
    description = "Secret Service D-Bus daemon (oo7 implementation)";
  };
})
