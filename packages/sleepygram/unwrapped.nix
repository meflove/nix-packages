{
  lib,
  ada,
  boost,
  cmake,
  cmark-gfm,
  fetchFromGitHub,
  ffmpeg_6,
  gobject-introspection,
  hunspell,
  kdePackages,
  libavif,
  libjxl,
  lz4,
  microsoft-gsl,
  minizip-ng-compat,
  ninja,
  openal-soft,
  pango,
  pkg-config,
  protobuf,
  python3,
  range-v3,
  rnnoise,
  stdenv,
  tdlib,
  tg_owt,
  tl-expected,
  tlottie,
  wallet-engine,
  xxhash,
  isDebug ? false,
}: let
  # SleepyGram's CI runs Telegram/build/sync_ayu_submodules.py after checkout:
  # it merges these upstream desktop-app commits into the AyuGram submodule
  # forks pinned by the repository. The patches below carry the AyuGram side
  # of that merge (`git diff <merge-base> <Ayugram commit>`).
  lib_ui_src = fetchFromGitHub {
    owner = "desktop-app";
    repo = "lib_ui";
    rev = "caaa3f1eb20bab7ef838c6aea35db2397e8f3f07";
    hash = "sha256-og0aT9lbGbWFDEYlwx35waIWrkT3zglsePRp+oBtdz8=";
  };
  codegen_src = fetchFromGitHub {
    owner = "desktop-app";
    repo = "codegen";
    rev = "dbd1d53137cd581cfdbeebe93bcaf54abf55ec74";
    hash = "sha256-0A62uJSgpBJmi0Z83nTW75aNBBgxfNNae61/JNhtmmo=";
  };
in
  stdenv.mkDerivation (finalAttrs: {
    pname = "sleepygram-unwrapped";
    version = "7.5.2";
    src = fetchFromGitHub {
      owner = "slpkbt";
      repo = "SleepyGram";
      rev = "v${finalAttrs.version}";

      fetchSubmodules = true;
      hash = "sha256-W8yQIl6kDxwbFPSUPK0WGUBsTW2x1Z1il0q4STyShDw=";
    };

    postPatch = ''
      rm -rf Telegram/lib_ui Telegram/codegen
      cp -r ${lib_ui_src} Telegram/lib_ui
      chmod -R u+w Telegram/lib_ui
      patch -p1 -d Telegram/lib_ui < ${./patches/lib-ui-ayu.patch}
      cp -r ${codegen_src} Telegram/codegen
      chmod -R u+w Telegram/codegen
      patch -p1 -d Telegram/codegen < ${./patches/codegen-ayu.patch}
    '';

    nativeBuildInputs = [
      pkg-config
      cmake
      ninja
      python3
      gobject-introspection
    ];
    buildInputs = [
      kdePackages.qtbase
      kdePackages.qtsvg
      lz4
      xxhash
      ffmpeg_6
      libavif
      libjxl
      openal-soft
      minizip-ng-compat
      range-v3
      tl-expected
      tlottie
      wallet-engine
      rnnoise
      tg_owt
      microsoft-gsl
      boost
      ada
      pango
      (tdlib.override {tde2eOnly = true;})
      protobuf
      kdePackages.qtwayland
      kdePackages.kcoreaddons
      hunspell
      kdePackages.qtshadertools
      cmark-gfm
    ];

    dontWrapQtApps = true;
    cmakeFlags = [
      (lib.cmakeBool "DESKTOP_APP_DISABLE_AUTOUPDATE" true)
      (lib.cmakeFeature "TDESKTOP_API_ID" "611335")
      (lib.cmakeFeature "TDESKTOP_API_HASH" "d524b414d21f4d37f08684c1df41ac9c")
      (lib.cmakeFeature "CMAKE_BUILD_TYPE" (
        if isDebug
        then "Debug"
        else "Release"
      ))
    ];

    meta = with lib; {
      mainProgram = "SleepyGram";
      platforms = with platforms; builtins.filter (x: x != darwin) all;
      description = "Telegram Desktop fork with privacy controls, anti-recall and a local archive";
      homepage = "https://github.com/slpkbt/SleepyGram";
      license = licenses.gpl3Only;
      downloadPage = "https://github.com/slpkbt/SleepyGram/releases/tag/v${version}";
      changelog = "https://github.com/slpkbt/SleepyGram/releases/tag/v${version}";
    };
  })
