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

      # Sends the newest timeline card from Dayflow on nox or dayflow-linux on
      # praesidium, with each category's minutes from both on that card's
      # Dayflow day (which starts at 4 AM), to Home Assistant whenever either
      # changes. nox's last answer is kept, so its minutes still count while
      # it sleeps.
      pushActivity = pkgs.writeShellApplication {
        name = "dayflow-activity-push";
        runtimeInputs = with pkgs; [
          coreutils
          curl
          jq
          openssh
          sqlite
          config.services.tailscale.package
        ];
        text = ''
          last="$STATE_DIRECTORY/last"
          nox="$STATE_DIRECTORY/nox"
          # Both queries return the newest card, then the minutes per category
          # on its day.
          if tailscale status --json | jq -e '.Peer[] | select(.HostName == "nox") | .Online' >/dev/null; then
            ssh -o BatchMode=yes -o IdentityAgent=none -o IdentitiesOnly=yes -o ConnectTimeout=10 \
              -i ${userHome}/.ssh/id_ed25519 nox \
              'sqlite3 -init /dev/null -readonly -json "$HOME/Library/Application Support/Dayflow/chunks.sqlite" "SELECT category, title, start_ts, end_ts, day FROM timeline_cards WHERE is_deleted = 0 ORDER BY end_ts DESC LIMIT 1; SELECT category, round(sum(end_ts - start_ts) / 60.0) AS minutes FROM timeline_cards WHERE is_deleted = 0 AND day = (SELECT day FROM timeline_cards WHERE is_deleted = 0 ORDER BY end_ts DESC LIMIT 1) GROUP BY category"' \
              >"$nox.new" && mv "$nox.new" "$nox"
          fi
          prae=""
          db=${userHome}/.local/share/dayflow/dayflow.db
          if [ -f "$db" ]; then
            done="WITH done AS (
              SELECT category, title, start_ts, end_ts,
                date(start_ts - 4 * 3600, 'unixepoch', 'localtime') AS day
              FROM blocks WHERE status = 'done' AND category != ''')"
            prae=$(sqlite3 -init /dev/null -readonly -json "$db" "
              $done SELECT * FROM done ORDER BY end_ts DESC LIMIT 1;
              $done SELECT category, round(sum(end_ts - start_ts) / 60.0) AS minutes
              FROM done WHERE day = (SELECT day FROM done ORDER BY end_ts DESC LIMIT 1)
              GROUP BY category") || prae=""
          fi
          card=$(
            { [ -f "$nox" ] && jq -s -c '{source: "nox", out: .}' "$nox"; printf '%s' "$prae" | jq -s -c '{source: "praesidium", out: .}'; } |
              jq -s -c '
                map({source, card: .out[0][0], totals: (.out[1] // [])} | select(.card))
                | (max_by(.card.end_ts) // empty) as $newest
                | $newest.card + {source: $newest.source, totals: (
                    map(select(.card.day == $newest.card.day) | .totals[])
                    | group_by(.category) | map({(.[0].category): (map(.minutes) | add)}) | add // {}
                  )}'
          ) || exit 0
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
        description = "Send Dayflow's current activity from nox and praesidium to Home Assistant";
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
