{
  lib,
  fetchzip,
  stdenvNoCC,
  # Can be overridden to alter the display name in steam
  # This could be useful if multiple versions should be installed together
  steamDisplayName ? "proton-LinUwUx",
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "proton";
  version = "GE-Proton11-17-LinUwUx-Rework";

  # Recent release tarballs wrap the tree in a ${version}/ directory, older ones did not.
  # stripRoot lets fetchzip flatten the single wrapper directory either way.
  src = fetchzip {
    url = "https://codeberg.org/xshaduwulfx/proton-linuwux/releases/download/${finalAttrs.version}/${finalAttrs.version}.tar.gz";
    stripRoot = true;
    hash = "sha256-bzfojEYiFAGh4kCRPGH7GGluPRK+zFKo9iB1DwXZ0R8=";
  };

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  passthru.updateVersion = "stable";

  outputs = [
    "out"
    "steamcompattool"
  ];

  # Upstream has shipped compatibilitytool.vdf naming an older release before
  # (11-8 still named 11-7), so its contents are not trusted. Generate the
  # manifest instead: it is derived from steamDisplayName and stays stable
  # across version bumps.
  compatibilityToolVdf = builtins.toFile "compatibilitytool.vdf" ''
    "compatibilitytools"
    {
      "compat_tools"
      {
        "${steamDisplayName}" // Internal name of this tool
        {
          "install_path" "."
          "display_name" "${steamDisplayName}"
          "from_oslist" "windows"
          "to_oslist" "linux"
        }
      }
    }
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out $steamcompattool
    ln -s $src/* $out
    ln -s $src/* $steamcompattool
    rm -f $out/compatibilitytool.vdf $steamcompattool/compatibilitytool.vdf
    install -m 0644 ${finalAttrs.compatibilityToolVdf} $out/compatibilitytool.vdf
    install -m 0644 ${finalAttrs.compatibilityToolVdf} $steamcompattool/compatibilitytool.vdf

    runHook postInstall
  '';

  meta = {
    description = ''
      Compatibility tool for Steam Play based on Wine and additional components.

      (This is intended for use in the `programs.steam.extraCompatPackages` option only.)
    '';
    homepage = "https://codeberg.org/xshaduwulfx/proton-linuwux";
    license = lib.licenses.mit;
    platforms = ["x86_64-linux"];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
})
