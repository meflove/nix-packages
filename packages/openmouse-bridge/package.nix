{
  lib,
  fetchFromGitHub,
  fetchzip,
  buildNpmPackage,
  craneLib,
  makeWrapper,
  makeDesktopItem,
  copyDesktopItems,
  writeShellScript,
  writeText,
  coreutils,
  nodejs,
  # build deps
  pkg-config,
  clang,
  cmake,
  # deps
  alsa-lib,
  fontconfig,
  freetype,
  libGL,
  libx11,
  libxcb,
  libxkbcommon,
  openssl,
  udev,
  vulkan-loader,
  wayland,
}: let
  src = fetchFromGitHub {
    owner = "OpenMouse-Project";
    repo = "OpenMouse-Bridge";
    rev = "9e6476d156b51306ab625a04da95be455f780ca9";
    hash = "sha256-gwqckRJpSP9dDLN75IctyzA6jgQ5v7pal1DWz/4lwlo=";
  };

  pname = "openmouse-bridge";
  cargoToml = lib.importTOML "${src.outPath}/Cargo.toml";
  version = "${cargoToml.package.version}-${lib.substring 0 7 src.rev}";

  # native-hid depends on the OpenMouse protocol packages through git commits
  # that the lockfile resolves to git+ssh URLs, which a sandboxed npm cannot
  # fetch. Build the two repositories from their pinned commits instead and
  # place the compiled packages into the helper's node_modules below.
  #
  # These revisions mirror native-hid/package-lock.json in the Bridge source;
  # bump all three together when updating the package.
  mouseProtocol = buildNpmPackage {
    pname = "openmouse-mouse-protocol";
    version = "0.1.0";

    src = fetchFromGitHub {
      owner = "OpenMouse-Project";
      repo = "mouse-protocol";
      rev = "3a5c64f671698edab63410d72632bd6b6f449c98";
      hash = "sha256-BU5bu3RcgRbo7XVWIHCOntInnhhFpnawJ8HdQVfwu4w=";
    };

    npmDepsHash = "sha256-GmrM4/iDrdqMcj/j2nZW5Plj/UEspVph7BocXeqv1PU=";

    # Only the compiled package is consumed as a library.
    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp -r package.json dist "$out/"
      runHook postInstall
    '';

    doCheck = false;
  };

  keyboardProtocol = buildNpmPackage {
    pname = "openmouse-keyboard-protocol";
    version = "0.1.0";

    src = fetchFromGitHub {
      owner = "OpenMouse-Project";
      repo = "keyboard-protocol";
      rev = "f19be1478ef083f2f961fec934518cc2ff8b71ce";
      hash = "sha256-g8Qot6wheiIic9wc9nRlfdSeHI7uXgwu5kz8S6GGXLg=";
    };

    npmDepsHash = "sha256-s6UL7veYZlLvvPKvm7DwlWLZFXcKhDmL6pP5/XclCDE=";

    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp -r package.json dist "$out/"
      runHook postInstall
    '';

    doCheck = false;
  };

  # node-hid ships its N-API binding as a prebuild inside the npm tarball, and
  # pkg-prebuilds is its only runtime dependency; both can be unpacked straight
  # from the registry, avoiding npm's install-script shebang handling.
  nodeHid = fetchzip {
    url = "https://registry.npmjs.org/node-hid/-/node-hid-3.4.0.tgz";
    hash = "sha256-BgDcnObm8SOtXsRaTJn4UeQhcgFSe/EKVbdA+oPNaK4=";
  };

  pkgPrebuilds = fetchzip {
    url = "https://registry.npmjs.org/pkg-prebuilds/-/pkg-prebuilds-1.1.0.tgz";
    hash = "sha256-+5gJGJMNV1kmZV9Fh9EPzT8l8OMd5o4s/qNi+TOKEOk=";
  };

  # Upstream ships this helper next to the udev rule; its commands must resolve
  # without a shell PATH, so provide coreutils explicitly.
  udevHelper = writeShellScript "openmouse-bridge-is-mouse" ''
    export PATH="${lib.makeBinPath [coreutils]}"
    ${builtins.readFile ./is-mouse.sh}
  '';

  udevRules = writeText "69-openmouse-bridge.rules" ''
    # OpenMouse Bridge: let the signed-in user reach mice over hidraw.
    # Every hidraw node of a USB device with a mouse interface (a mouse or its
    # receiver), including the vendor interface its settings go through.
    SUBSYSTEM=="hidraw", SUBSYSTEMS=="usb", PROGRAM="${udevHelper} %S%p", TAG+="uaccess"
    # The button listener presses keys and side buttons through a virtual keyboard and mouse.
    KERNEL=="uinput", MODE="0660", TAG+="uaccess", OPTIONS+="static_node=uinput"
  '';

  # Wayland, X11/xcb, xkbcommon, GL and the Vulkan loader are opened with
  # dlopen by GPUI and its callers, so their directories must be on the loader
  # search path at runtime.
  runtimeLibs = [
    alsa-lib
    fontconfig
    freetype
    libGL
    libx11
    libxcb
    libxkbcommon
    vulkan-loader
    wayland
  ];

  cargoVendorDir = craneLib.vendorCargoDeps {inherit src;};

  # gpui-pre-platform (a registry crate) calls APIs from the path-patched
  # gpui-pre-linux crate. buildDepsOnly stubs out all Rust sources, which
  # leaves gpui_linux without those symbols, so keep the real sources of the
  # two path-patched gpui crates. Only these files are in the filtered input,
  # keeping the dependency cache valid across unrelated source changes.
  gpuiPatchSrc = lib.cleanSourceWith {
    name = "openmouse-gpui-patches";
    inherit src;
    filter = path: _type: let
      rel = lib.removePrefix "${src}/" (toString path);
    in
      rel
      == ""
      || rel == "vendor"
      || lib.hasPrefix "vendor/gpui-pre-" rel;
  };

  commonArgs = {
    inherit pname src version cargoVendorDir;

    strictDeps = true;

    nativeBuildInputs = [
      pkg-config
      clang
      cmake
    ];

    buildInputs = [
      alsa-lib
      fontconfig
      freetype
      libGL
      libx11
      libxcb
      libxkbcommon
      openssl
      udev
      vulkan-loader
      wayland
    ];

    # Upstream CI runs `cargo test` on a full Ubuntu image; compiling every
    # test target here would double the build for no packaging signal.
    doCheck = false;

    # Keep crate source paths embedded in panic messages out of the Nix store,
    # so the output does not retain a runtime reference to the vendor tree.
    RUSTFLAGS = "--remap-path-prefix=${cargoVendorDir}=/cargo-vendor";
  };

  # GPUI's dependency graph takes over ten minutes on a 12-core machine, which
  # exceeds Tangled's 15 minute CI limit; building it separately lets the
  # dependency artifacts be cached across revisions as long as Cargo.lock and
  # the manifests stay unchanged.
  cargoArtifacts = craneLib.buildDepsOnly (commonArgs
    // {
      dummySrc = craneLib.mkDummySrc {
        inherit src;
        extraDummyScript = ''
          rm -rf $out/vendor/gpui-pre-linux $out/vendor/gpui-pre-apple
          mkdir -p $out/vendor
          cp -r ${gpuiPatchSrc}/vendor/. $out/vendor/
          chmod -R u+w $out/vendor
        '';
      };
      buildPhaseCargoCommand = "cargoWithProfile build --locked --offline";
    });
in
  craneLib.buildPackage (commonArgs
    // {
      inherit cargoArtifacts;

      nativeBuildInputs =
        commonArgs.nativeBuildInputs
        ++ [
          makeWrapper
          copyDesktopItems
        ];

      desktopItems = [
        (makeDesktopItem {
          name = "io.openmouse.bridge";
          desktopName = "OpenMouse Bridge";
          comment = "Local companion for the OpenMouse control panel";
          exec = "openmouse-bridge";
          icon = "io.openmouse.bridge";
          terminal = false;
          type = "Application";
          categories = ["Settings" "HardwareSettings" "Utility"];
          keywords = ["mouse" "DPI" "polling" "gaming" "OpenMouse"];
          startupWMClass = "openmouse-bridge";
        })
      ];

      # The binary finds the helper at ../native-hid relative to itself, so keep
      # both together in libexec and expose a wrapper in bin. The wrapper also
      # supplies the dlopen-only libraries and the Node.js runtime the helper
      # falls back to.
      postInstall = ''
        mkdir -p "$out/libexec/openmouse-bridge"
        mv "$out/bin/openmouse-bridge" "$out/libexec/openmouse-bridge/openmouse-bridge"

        cp -r ${src}/native-hid "$out/libexec/openmouse-bridge/native-hid"
        # Store paths are read-only; make the copied helper tree writable before
        # adding its node_modules.
        chmod -R u+w "$out/libexec/openmouse-bridge/native-hid"
        helperModules="$out/libexec/openmouse-bridge/native-hid/node_modules"
        mkdir -p "$helperModules/@openmouse"
        cp -r ${mouseProtocol} "$helperModules/@openmouse/protocol"
        cp -r ${keyboardProtocol} "$helperModules/@openmouse/keyboard-protocol"
        cp -r ${nodeHid} "$helperModules/node-hid"
        cp -r ${pkgPrebuilds} "$helperModules/pkg-prebuilds"
        test -f "$helperModules/node-hid/prebuilds/HID-linux-x64/node-napi-v4.node"
        # Copied store paths are read-only; crane's vendored-source cleanup
        # rewrites files in place during fixup, so make the helper writable.
        chmod -R u+w "$out/libexec/openmouse-bridge/native-hid"

        mkdir -p "$out/libexec/openmouse-bridge/native-hid/node/bin"
        ln -s ${nodejs}/bin/node "$out/libexec/openmouse-bridge/native-hid/node/bin/node"

        # The in-app updater expects this license beside the executable; install
        # it for the Nix license path as well.
        install -Dm644 ${src}/assets/fonts/DM-Sans-OFL.txt \
          "$out/libexec/openmouse-bridge/DM-Sans-OFL.txt"
        install -Dm644 ${src}/assets/fonts/DM-Sans-OFL.txt \
          "$out/share/licenses/openmouse-bridge/DM-Sans-OFL.txt"

        install -Dm644 ${src}/assets/openmouse-app-icon.png \
          "$out/share/icons/hicolor/512x512/apps/io.openmouse.bridge.png"
        install -Dm644 ${src}/packaging/linux/io.openmouse.bridge.appdata.xml \
          "$out/share/metainfo/io.openmouse.bridge.appdata.xml"

        install -Dm755 ${udevHelper} "$out/lib/udev/openmouse-bridge-is-mouse"
        install -Dm644 ${udevRules} "$out/lib/udev/rules.d/69-openmouse-bridge.rules"

        makeWrapper "$out/libexec/openmouse-bridge/openmouse-bridge" "$out/bin/openmouse-bridge" \
          --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibs}" \
          --prefix PATH : "${lib.makeBinPath [nodejs]}"
      '';

      meta = {
        description = "Local native HID and desktop companion for the OpenMouse control panel";
        homepage = "https://github.com/OpenMouse-Project/OpenMouse-Bridge";
        license = [
          lib.licenses.mit
          lib.licenses.agpl3Plus
          lib.licenses.ofl
        ];
        platforms = lib.platforms.linux;
        mainProgram = "openmouse-bridge";
      };
    })
