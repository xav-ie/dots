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
      # card's Dayflow day (which starts at 4 AM), whenever either changes.
      # Both machines can cover the same minutes (praesidium locked while nox
      # is in use), so each minute counts once: a non-Idle card beats an Idle
      # one, and otherwise the later-started card wins. The current card is
      # the newest non-Idle one ending within 15 minutes of the newest, else
      # the newest. nox's last answer is kept, so its minutes still count
      # while it sleeps.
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
          # Both queries return every card on the machine's newest Dayflow day.
          if tailscale status --json | jq -e '.Peer[] | select(.HostName == "nox") | .Online' >/dev/null; then
            ssh -o BatchMode=yes -o IdentityAgent=none -o IdentitiesOnly=yes -o ConnectTimeout=10 \
              -i ${userHome}/.ssh/id_ed25519 nox \
              'sqlite3 -init /dev/null -readonly -json "$HOME/Library/Application Support/Dayflow/chunks.sqlite" "SELECT category, title, start_ts, end_ts, day FROM timeline_cards WHERE is_deleted = 0 AND day = (SELECT day FROM timeline_cards WHERE is_deleted = 0 ORDER BY end_ts DESC LIMIT 1) ORDER BY start_ts"' \
              >"$nox.new" && mv "$nox.new" "$nox"
          fi
          prae=""
          db=${userHome}/.local/share/dayflow/dayflow.db
          if [ -f "$db" ]; then
            prae=$(sqlite3 -init /dev/null -readonly -json "$db" "
              WITH done AS (
                SELECT category, title, start_ts, end_ts,
                  date(start_ts - 4 * 3600, 'unixepoch', 'localtime') AS day
                FROM blocks WHERE status = 'done' AND category != ''')
              SELECT * FROM done
              WHERE day = (SELECT day FROM done ORDER BY end_ts DESC LIMIT 1)
              ORDER BY start_ts") || prae=""
          fi
          card=$(
            { [ -f "$nox" ] && jq -s -c '{source: "nox", out: .}' "$nox"; printf '%s' "$prae" | jq -s -c '{source: "praesidium", out: .}'; } |
              jq -s -c '
                map(.source as $s | (.out[0] // []) | map(. + {source: $s})) | add // []
                | (max_by(.end_ts) // empty) as $newest
                | map(select(.day == $newest.day)) as $cards
                | ([$cards[] | select(.end_ts >= $newest.end_ts - 900 and .category != "Idle")]
                    | max_by(.end_ts)) as $active
                | ($active // $newest) + {totals: (
                    $cards
                    | sort_by([.category != "Idle", .start_ts])
                    | reduce .[] as $c ({}; reduce range($c.start_ts / 60 | floor; $c.end_ts / 60 | floor) as $m
                        (.; .[$m | tostring] = $c.category))
                    | [.[]] | group_by(.) | map({(.[0]): length}) | add // {}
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
