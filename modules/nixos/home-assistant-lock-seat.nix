{
  flake.modules.nixos.praesidium =
    {
      config,
      pkgs,
      ...
    }:
    let
      # Home Assistant runs as `hass` with a read-only filesystem and no way
      # into the Hyprland session, so it only writes a request ("lock" or
      # "screen") here and a path unit in the user's session acts on it.
      requestDir = "/run/hass-seat";
      request = "${requestDir}/request";

      hyprctl = "${config.programs.hyprland.package}/bin/hyprctl";

      handleRequest = pkgs.writeShellScript "hass-seat-request" ''
        PATH=${
          pkgs.lib.makeBinPath [
            pkgs.coreutils
            pkgs.jq
            pkgs.procps
            pkgs.systemd
          ]
        }

        dpms() {
          ${hyprctl} dispatch "hl.dsp.dpms({ action = \"$1\" })"
        }

        screen_on() {
          ${hyprctl} -j monitors | jq -e 'all(.dpmsStatus)' >/dev/null
        }

        # hypridle spawns hyprlock asynchronously; wait for it so the screen
        # comes back on to the lock screen, not the desktop.
        lock_and_wake() {
          loginctl lock-session
          for _ in $(seq 20); do
            pidof hyprlock >/dev/null && break
            sleep 0.1
          done
          dpms on
        }

        # "lock": lock and turn the screen on. "screen" (the lights were
        # already off): turn a locked, lit screen off, a dark one back on.
        if [ "$(cat ${request})" != screen ]; then
          lock_and_wake
        elif screen_on && pidof hyprlock >/dev/null; then
          dpms off
        else
          lock_and_wake
        fi
      '';
    in
    {
      services.home-assistant.config.shell_command = {
        lock_praesidium = "echo lock > ${request}";
        toggle_praesidium_screen = "echo screen > ${request}";
      };

      systemd = {
        services.home-assistant.serviceConfig.ReadWritePaths = [ requestDir ];

        # Created up front and world-readable: HA's umask would make it 0600,
        # and the user's service needs to read it.
        tmpfiles.rules = [
          "d ${requestDir} 0755 hass hass"
          "f ${request} 0644 hass hass"
        ];

        user = {
          paths.hass-lock-seat = {
            description = "Act on Home Assistant's seat requests";
            wantedBy = [ "graphical-session.target" ];
            partOf = [ "graphical-session.target" ];
            unitConfig.ConditionUser = config.defaultUser;
            # Watch the directory so a request file recreated 0600 still triggers.
            pathConfig.PathChanged = requestDir;
          };

          services.hass-lock-seat = {
            description = "Lock the seat or toggle its displays";
            unitConfig.ConditionUser = config.defaultUser;
            serviceConfig = {
              Type = "oneshot";
              ExecStart = handleRequest;
            };
          };
        };
      };
    };
}
