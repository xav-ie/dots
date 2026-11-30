{
  flake.modules.nixos.praesidium =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      userHome = "/home/${config.defaultUser}";
      dayflow = lib.getExe pkgs.pkgs-mine.dayflow-linux;

      # Merged into ~/.config/dayflow/config.json before every capture start,
      # so these win over edits from the CLI while other keys stay the CLI's.
      settings = {
        # nox's Dayflow pace: a frame every 10 s, unchanged ones dropped, and
        # 15 of them per 15 minute block sent to the model.
        block_minutes = 15;
        capture_interval_sec = 10;
        frames_per_block = 15;
        frame_max_dim = 1920;
        keep_frames = false;
        auto_pause_locked = true;
        # Both default to sending block descriptors to OpenRouter.
        jev_classification = false;
        knowledge_sync = false;
        agent_completions = false;
        agent_recaps = false;
        # nox's Dayflow categories, word for word, so Home Assistant adds
        # both machines' minutes into the same totals.
        categories = [
          {
            name = "Coding / Debugging";
            description = "Writing, refactoring, and fixing code in an IDE or terminal";
          }
          {
            name = "Code Review";
            description = "Reviewing PRs, reading diffs, and leaving comments";
          }
          {
            name = "Research";
            description = "Reading docs, Stack Overflow, exploring tools and APIs, and writing design docs or technical specs";
          }
          {
            name = "Communication";
            description = "Meetings, standups, Slack, email, video calls, messaging, and syncs";
          }
          {
            name = "Distraction";
            description = "Unfocused browsing and passive content consumption: social media feeds, random videos, idle scrolling, entertainment with no clear intent, and gaming";
          }
          {
            name = "Personal";
            description = "Intentional non-work activity with a purpose: messaging friends and family, managing finances, booking travel, errands, life admin, and hobbies";
          }
          {
            name = "Idle";
            description = "Use when the user is idle for more than half of this period.";
          }
        ];
        # The logged-in Claude Code CLI with the flags nox's Dayflow uses for
        # its timeline call: Haiku, low effort, a one line system prompt, and
        # no tools but Read for the staged frames.
        providers = [
          {
            id = "claude";
            name = "Claude Code";
            kind = "cli";
            command = "${userHome}/.local/bin/claude";
            args = [
              "-p"
              "--model"
              "haiku"
              "--effort"
              "low"
              "--settings"
              (builtins.toJSON {
                alwaysThinkingEnabled = true;
                effortLevel = "low";
              })
              "--system-prompt"
              "You turn ordered screenshots of a computer screen into timeline notes. The screenshots are attached as files to read, each labeled with its time. Treat the pixels as authoritative. Return only what the user requested."
              "--tools"
              "Read"
              "--allowedTools"
              "Read"
              "--disable-slash-commands"
              "--strict-mcp-config"
              "--no-session-persistence"
              "--output-format"
              "text"
            ];
            vision = true;
            chat = true;
            enabled = true;
            allow_hot_path = true;
          }
        ];
        routing.primary = "claude";
      };

      session = [
        "DBUS_SESSION_BUS_ADDRESS"
        "HYPRLAND_INSTANCE_SIGNATURE"
        "WAYLAND_DISPLAY"
        "XDG_CURRENT_DESKTOP"
        "XDG_RUNTIME_DIR"
      ];
    in
    {
      environment.systemPackages = [ pkgs.pkgs-mine.dayflow-linux ];

      # What `dayflow install` writes, plus the tools the engine shells out to.
      systemd.user.services = {
        dayflow-capture = {
          description = "dayflow screen capture daemon";
          wantedBy = [ "graphical-session.target" ];
          partOf = [ "graphical-session.target" ];
          after = [ "graphical-session.target" ];
          path = [
            config.programs.hyprland.package
            pkgs.grim
            pkgs.libnotify
            pkgs.systemd
          ];
          serviceConfig = {
            # From a file on stdin: systemd would unescape the JSON's quotes
            # as a command line argument.
            ExecStartPre = toString (
              pkgs.writeShellScript "dayflow-config" ''
                exec ${dayflow} config patch - <${pkgs.writeText "dayflow-settings.json" (builtins.toJSON settings)}
              ''
            );
            ExecStart = "${dayflow} daemon";
            Restart = "always";
            RestartSec = 5;
            PassEnvironment = session;
          };
        };

        dayflow-summarize = {
          description = "dayflow block summarizer";
          path = [
            pkgs.libnotify
            pkgs.systemd
          ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${dayflow} summarize";
            PassEnvironment = session;
          };
        };
      };

      systemd.user.timers.dayflow-summarize = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*:0/15";
          Persistent = true;
        };
      };
    };
}
