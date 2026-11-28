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

      # Sends Dayflow's newest timeline card from nox, with the minutes per
      # category on that card's Dayflow day, to Home Assistant whenever either
      # changes.
      pushActivity = pkgs.writeShellApplication {
        name = "dayflow-activity-push";
        runtimeInputs = with pkgs; [
          coreutils
          curl
          jq
          openssh
          config.services.tailscale.package
        ];
        text = ''
          # nox asleep or off the tailnet is routine; skip quietly.
          tailscale status --json | jq -e '.Peer[] | select(.HostName == "nox") | .Online' >/dev/null || exit 0
          last="$STATE_DIRECTORY/last"
          card=$(ssh -o BatchMode=yes -o IdentityAgent=none -o IdentitiesOnly=yes -o ConnectTimeout=10 \
            -i ${userHome}/.ssh/id_ed25519 nox \
            'sqlite3 -readonly -json "$HOME/Library/Application Support/Dayflow/chunks.sqlite" "SELECT id, category, title, start_ts, end_ts, day FROM timeline_cards WHERE is_deleted = 0 ORDER BY end_ts DESC LIMIT 1; SELECT category, round(sum(end_ts - start_ts) / 60.0) AS minutes FROM timeline_cards WHERE is_deleted = 0 AND day = (SELECT day FROM timeline_cards WHERE is_deleted = 0 ORDER BY end_ts DESC LIMIT 1) GROUP BY category"' |
            jq -s -c '(.[0][0] // empty) + {totals: ((.[1] // []) | map({(.category): .minutes}) | add // {})}') || exit 0
          [ -n "$card" ] || exit 0
          if [ -f "$last" ] && [ "$(cat "$last")" = "$card" ]; then
            exit 0
          fi
          curl -fsS -X POST -H 'Content-Type: application/json' -d "$card" \
            http://127.0.0.1:8123/api/webhook/dayflow-activity >/dev/null
          printf '%s' "$card" >"$last"
        '';
      };
    in
    {
      systemd.services.dayflow-activity = {
        description = "Send Dayflow's current activity from nox to Home Assistant";
        after = [ "home-assistant.service" ];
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
