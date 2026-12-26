{
  lib,
  fetchFromGitHub,
  pkg-config,
  craneLib,
}: let
  src = fetchFromGitHub {
    owner = "linux-credentials";
    repo = "oo7";
    rev = "be38822ac08b6fd64c60de1f61dc7921490f2fff";
    hash = "sha256-c8/j3o1iFB7Tc2+Miw8ybB7OVriyJipRO3a0/FESEHg=";
  };

  pname = "oo7";
  cargoToml = lib.importTOML "${src.outPath}/Cargo.toml";
  version = "${cargoToml.workspace.package.version}-${lib.substring 0 7 src.rev}";

  cargoVendorDir = craneLib.vendorCargoDeps {inherit src;};

  commonArgs = {
    inherit pname src version cargoVendorDir;

    strictDeps = true;

    nativeBuildInputs = [pkg-config];

    doCheck = false;
  };

  # The four oo7 packages share a workspace and Cargo.lock; building the
  # dependency graph once keeps the per-package builds fast enough for CI.
  cargoArtifacts = craneLib.buildDepsOnly (commonArgs
    // {
      buildPhaseCargoCommand = "cargoWithProfile build --locked --offline";
    });
in
  craneLib.buildPackage (commonArgs
    // {
      inherit cargoArtifacts;

      cargoExtraArgs = "--locked --offline -p oo7-cli";

      passthru = {
        inherit cargoArtifacts cargoVendorDir;
      };

      meta = {
        description = "James Bond went on a new mission as a Secret Service provider (CLI)";
        homepage = "https://github.com/linux-credentials/oo7";
        changelog = "https://github.com/linux-credentials/oo7/releases/tag/${cargoToml.workspace.package.version}";
        license = lib.licenses.mit;
        mainProgram = "oo7-cli";
        platforms = lib.platforms.linux;
      };
    })
