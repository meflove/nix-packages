{self, ...}: {
  flake.nixosModules.openmouse-bridge = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.services.openmouse-bridge;
  in {
    options.services.openmouse-bridge = {
      enable = lib.mkEnableOption ''
        OpenMouse Bridge: the tray companion that connects the OpenMouse
        control panel to supported mice, applies device settings and shows
        battery status
      '';

      package = lib.mkOption {
        type = lib.types.package;
        default = self.packages.${pkgs.stdenv.hostPlatform.system}.openmouse-bridge;
        defaultText = lib.literalExpression "self.packages.\${pkgs.stdenv.hostPlatform.system}.openmouse-bridge";
        description = ''
          Package providing the `openmouse-bridge` tray companion and its
          native-hid helper.
        '';
      };

      user = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "angeldust";
        description = ''
          Run the user service only for this user (systemd `ConditionUser`).
          When null, every logged-in user starts their own Bridge. Use it on
          a multi-user machine; Bridge binds a fixed loopback port, so only
          one user can run it at a time.
        '';
      };
    };

    config = lib.mkIf cfg.enable {
      environment.systemPackages = [cfg.package];

      # The shipped rule grants the signed-in user's `uaccess` ACL on every
      # hidraw node of a USB device that has a mouse interface, plus /dev/uinput
      # for the side-button listener. Without it mice are root-only.
      services.udev.packages = [cfg.package];

      # /dev/uinput only exists once the module is loaded (button assignments).
      boot.kernelModules = ["uinput"];

      systemd.user.services.openmouse-bridge = {
        description = "OpenMouse Bridge — tray companion for the OpenMouse control panel";

        wantedBy = ["graphical-session.target"];
        after = ["graphical-session.target"];

        unitConfig =
          {
            # Stop with the session instead of lingering until logout.
            PartOf = ["graphical-session.target"];
          }
          // lib.optionalAttrs (cfg.user != null) {
            ConditionUser = cfg.user;
          };

        # coreutils for the config seed below.
        path = [pkgs.coreutils];

        # The systemd unit owns launch-at-login. Bridge would otherwise manage
        # its own store-path-bound XDG autostart entry: drop a stale one (from
        # runs before the module was enabled) and seed the persisted "already
        # configured" flag when there is no config yet, so the app leaves
        # autostart alone. ProjectDirs folds "OpenMouse Bridge" to
        # `openmousebridge`.
        preStart = ''
          rm -f "''${XDG_CONFIG_HOME:-$HOME/.config}/autostart/io.openmouse.bridge.desktop"

          config="''${OPENMOUSE_BRIDGE_CONFIG:-''${XDG_CONFIG_HOME:-$HOME/.config}/openmousebridge/config.json}"
          if [ ! -e "$config" ]; then
            mkdir -p "$(dirname "$config")"
            printf '%s\n' '{"autostartConfigured": true}' > "$config"
          fi
        '';

        serviceConfig = {
          ExecStart = "${cfg.package}/bin/openmouse-bridge";
          Restart = "on-failure";
          RestartSec = 5;
        };
      };
    };
  };
}
