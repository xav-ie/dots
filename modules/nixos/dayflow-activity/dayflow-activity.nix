{
  flake.modules.nixos.praesidium =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config) defaultUser;
      userHome = "/home/${defaultUser}";

      # Sends Home Assistant the current timeline card from Dayflow on nox or
      # dayflow-linux on praesidium, with each category's minutes on that
      # card's Dayflow day, picking between the machines by whose screen
      # changed, and copies praesidium's blocks into nox's Dayflow timeline
      # (see push.mts).
      pushActivity = pkgs.writeShellApplication {
        name = "dayflow-activity-push";
        runtimeInputs = with pkgs; [
          config.services.tailscale.package
          ffmpeg-headless
          openssh
        ];
        text = "exec ${lib.getExe pkgs.nodejs} --disable-warning=ExperimentalWarning ${./push.mts}";
      };
    in
    {
      systemd.services.dayflow-activity = {
        description = "Send Dayflow's current activity from nox and praesidium to Home Assistant";
        after = [ "home-assistant.service" ];
        environment = {
          PRAE_DB = "${userHome}/.local/share/dayflow/dayflow.db";
          PRAE_FRAMES = "${userHome}/.local/share/dayflow/frames";
          SSH_KEY = "${userHome}/.ssh/id_ed25519";
        };
        serviceConfig = {
          Type = "oneshot";
          User = defaultUser;
          StateDirectory = "dayflow-activity";
          ExecStart = lib.getExe pushActivity;
        };
      };

      systemd.timers.dayflow-activity = {
        wantedBy = [ "timers.target" ];
        timerConfig.OnCalendar = "*:0/2";
      };
    };
}
