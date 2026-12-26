{
  lib,
  callPackage,
  geoclue2,
  glib-networking,
  kdePackages,
  stdenv,
  tg_owt,
  webkitgtk_4_1,
  wrapGAppsHook3,
  isDebug ? false,
  pname ? "sleepygram",
  unwrapped ? callPackage ./unwrapped.nix {inherit stdenv isDebug tg_owt kdePackages;},
  withWebkit ? true,
}:
stdenv.mkDerivation (finalAttrs: {
  inherit pname;
  inherit (finalAttrs.unwrapped) version meta;
  inherit unwrapped;
  # src/version live in unwrapped.nix, so point nix-update there and track
  # GitHub releases (vX.Y.Z tags) instead of every branch commit.
  passthru =
    (finalAttrs.unwrapped.passthru or {})
    // {
      updateAttr = "unwrapped";
      updateVersion = "stable";
    };

  nativeBuildInputs =
    [kdePackages.wrapQtAppsHook]
    ++ lib.optionals withWebkit [wrapGAppsHook3];
  buildInputs =
    [
      kdePackages.qtbase
      kdePackages.qtimageformats
      kdePackages.qtsvg
      kdePackages.kimageformats
      kdePackages.qtwayland
    ]
    ++ lib.optionals withWebkit [glib-networking];

  qtWrapperArgs = lib.optionals withWebkit [
    "--prefix"
    "LD_LIBRARY_PATH"
    ":"
    (lib.makeLibraryPath [geoclue2 webkitgtk_4_1])
  ];

  installPhase = ''
    runHook preInstall
    cp -r "$unwrapped" "$out"
    runHook postInstall
  '';

  dontUnpack = true;
  dontWrapGApps = true;

  preFixup = lib.optionalString withWebkit ''
    qtWrapperArgs+=("''${gappsWrapperArgs[@]}")
  '';
  postFixup = ''
    substituteInPlace $out/share/dbus-1/services/* \
      --replace-fail "$unwrapped" "$out"
  '';
})
