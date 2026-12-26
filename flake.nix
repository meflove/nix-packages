{
  description = ''
    .__   __.  __  ___   ___
    |  \ |  | |  | \  \ /  /
    |   \|  | |  |  \  V  /
    |  . `  | |  |   >   <
    |  |\   | |  |  /  .  \
    |__| \__| |__| /__/ \__\

    .______      ___       ______  __  ___      ___       _______  _______      _______.
    |   _  \    /   \     /      ||  |/  /     /   \     /  _____||   ____|    /       |
    |  |_)  |  /  ^  \   |  ,----'|  '  /     /  ^  \   |  |  __  |  |__      |   (----`
    |   ___/  /  /_\  \  |  |     |    <     /  /_\  \  |  | |_ | |   __|      \   \
    |  |     /  _____  \ |  `----.|  .  \   /  _____  \ |  |__| | |  |____ .----)   |
    | _|    /__/     \__\ \______||__|\__\ /__/     \__\ \______| |_______||_______/
  '';

  inputs = {
    nixpkgs.follows = "nixpkgs-unstable";

    nixpkgs-unstable = {
      type = "github";
      owner = "nixos";
      repo = "nixpkgs";
      ref = "nixos-unstable";
    };

    nix-update = {
      type = "github";
      owner = "Mic92";
      repo = "nix-update";
      ref = "main";
    };

    pkgs-by-name = {
      type = "github";
      owner = "drupol";
      repo = "pkgs-by-name-for-flake-parts";
    };

    flake-parts = {
      type = "github";
      owner = "hercules-ci";
      repo = "flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    import-tree = {
      type = "github";
      owner = "vic";
      repo = "import-tree";
    };

    nur = {
      type = "github";
      owner = "nix-community";
      repo = "NUR";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    treefmt-nix = {
      type = "github";
      owner = "numtide";
      repo = "treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    bun2nix = {
      type = "github";
      owner = "nix-community";
      repo = "bun2nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    crane = {
      type = "github";
      owner = "ipetkov";
      repo = "crane";
    };

    tg_owt = {
      type = "github";
      owner = "ndfined-crp";
      repo = "tg_owt";
      # 0-unstable-2026-10-30 — rev pinned by SleepyGram v7.5.2 (Telegram/build/prepare/prepare.py)
      rev = "a4e731f9ca028d20ca8b109bd6b0d168650ba831";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ## opencode plugins
    oh-my-opencode-slim = {
      type = "github";
      owner = "alvinunreal";
      repo = "oh-my-opencode-slim";
      flake = false;
    };
    opencode-mem = {
      type = "github";
      owner = "tickernelz";
      repo = "opencode-mem";
      flake = false;
    };
    opencode-dynamic-context-pruning = {
      type = "github";
      owner = "Opencode-DCP";
      repo = "opencode-dynamic-context-pruning";
      flake = false;
    };
  };

  outputs = inputs: let
    lib = inputs.nixpkgs.lib;
  in
    inputs.flake-parts.lib.mkFlake
    {
      inherit
        inputs
        ;
    }
    {
      systems = [
        "x86_64-linux"
      ];

      imports = [
        inputs.pkgs-by-name.flakeModule
        inputs.treefmt-nix.flakeModule
        (inputs.import-tree.filter (lib.hasSuffix "default.nix") [
          ./modules
        ])
        ({self, ...}: {
          flake.overlays.default = _final: prev: {
            angeldust-pkgs = removeAttrs self.legacyPackages.${prev.stdenv.hostPlatform.system} ["default"];
          };
        })
        ({config, ...}: {
          options.flake.homeModules = lib.mkOption {
            type = lib.types.attrsOf lib.types.deferredModule;
            default = {};
            description = "Home Manager modules exported by this flake.";
          };

          config.flake.homeModules.default = {
            imports = builtins.attrValues (removeAttrs config.flake.homeModules ["default"]);
          };
        })
        # flake-parts defines flake.nixosModules itself; only aggregate default.
        ({config, ...}: {
          config.flake.nixosModules.default = {
            imports = builtins.attrValues (removeAttrs config.flake.nixosModules ["default"]);
          };
        })
      ];

      perSystem = {
        self',
        system,
        ...
      }: let
        pkgs = import inputs.nixpkgs {
          inherit system;
          config.allowUnfree = true;
          overlays = with inputs; [
            bun2nix.overlays.default
            (_final: _prev: {
              tg_owt = inputs.tg_owt.packages.${system}.default;
              craneLib = inputs.crane.mkLib _final;
            })
          ];
        };
      in {
        _module.args = {inherit pkgs;};

        pkgsDirectory = ./packages;
        pkgsNameSeparator = ".";
        packages = let
          updater = pkgs.callPackage ./updater.nix {
            inherit self' inputs;
          };
        in {
          inherit updater;
          default = updater;
        };

        treefmt = {
          programs = {
            # nix
            deadnix.enable = true;
            alejandra.enable = true;
            statix = {
              enable = true;
            };

            # md
            prettier = {
              enable = true;
              includes = ["*.md"];
              settings = {
                editorconfig = true;
              };
            };
          };
        };
      };
    };
}
