{pkgs}: let
  version = "0.139.0";
  # Build identifier that upstream appends to the version in the download path
  build = "g4a988bb";

  src = pkgs.fetchurl {
    url = "https://content-download-egs.distro.on.epicgames.com/Builds/EGLv2/${version}%2B${build}/Linux/EpicGamesLauncher-x86_64.deb";
    hash = "sha256-9pkGu0u60zAeh328FZ4/CwfV0SvFeRVztNmXx9qByXM=";
  };
in
  pkgs.epic-games-launcher.overrideAttrs (old: {
    inherit src version;
    passthru =
      (old.passthru or {})
      // {
        inherit src;
        updateScript = ./update.sh;
      };
  })
