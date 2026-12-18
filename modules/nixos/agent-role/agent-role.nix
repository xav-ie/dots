# The agent role: every agent-services unit hangs off agent-role.target, and
# agent-role-guard starts or stops that target to match a lease object in R2,
# so exactly one host runs them. `agent-host` (packages/agent-host, run from
# nox) moves the lease. State follows through two restic repos in the same
# bucket, backed up only when something changed (agent-state).
let
  module =
    {
      config,
      lib,
      options,
      pkgs,
      ...
    }:
    let
      inherit (config) defaultUser;
      target = "agent-role.target";
      group = "flake.modules.nixos.agent-services";

      # Started by the target.
      started = [
        "executor-web"
        "executor-access-oauth"
        "snippet-mcp"
        "browser-session-pod"
        "protonmail-network"
        "podman-protonmail-bridge"
        "podman-mcp"
        "podman-browser-session"
        "podman-browser-session-chrome"
        "podman-embed-server"
        "podman-rcsd"
        "podman-rcsd-web"
      ];
      # Pulled in by other role units or by timers; the target only stops them.
      helpers = [
        "executor-refresh-tools"
        "browser-session-executor-refresh"
        "proton-dns-gate"
        "executor-backup"
        "browser-session-reaper"
        "restic-backups-affine"
      ];
      timers = [
        "executor-backup"
        "browser-session-reaper"
        "restic-backups-affine"
      ];
      # Tied in affine.nix through quadlet's autoStart and [Unit] PartOf.
      quadlet = [
        "affine-build"
        "affine-pod-pod"
        "affine-postgres"
        "affine-redis"
        "affine-migrate"
        "affine"
      ];
      ownTimers = [
        "agent-state-backup-core"
        "agent-state-backup-bulk"
        "agent-state-prune"
      ];
      units =
        map (s: "${s}.service") (started ++ helpers ++ quadlet)
        ++ map (t: "${t}.timer") (timers ++ ownTimers);
      # The guard and the backups it runs after stopping the target.
      exempt = [
        "agent-role-guard.service"
        "agent-role-guard.timer"
        "agent-state-backup-core.service"
        "agent-state-backup-bulk.service"
        "agent-state-prune.service"
      ];

      home = "/home/${defaultUser}";
      tiers = {
        core = {
          paths = [
            "${home}/.executor/v2/cli"
          ]
          ++ map (d: "/var/lib/${d}") [
            "executor-web"
            "affine"
            "rcsd"
            "tasks-mcp"
            "slack-mcp"
            "slack-b-mcp"
            "workspace-personal"
            "workspace-work"
            "ga4"
            "browser-session-mcp"
          ];
          excludes = [
            "${home}/.executor/v2/cli/diagnostics"
            "/var/lib/browser-session-mcp/screenshots"
            "/var/lib/browser-session-mcp/logs"
            "/var/lib/browser-session-mcp/reaped.log"
          ];
          keep = [
            "--keep-within"
            "2h"
            "--keep-within-hourly"
            "2d"
            "--keep-within-daily"
            "30d"
          ];
          schedule = "minutely";
        };
        bulk = {
          paths = [
            "/var/lib/chrome"
            "/var/lib/protonmail-bridge"
          ];
          excludes =
            map (c: "/var/lib/chrome/**/${c}") [
              "Cache"
              "Code Cache"
              "DawnGraphiteCache"
              "DawnWebGPUCache"
              "GPUCache"
              "GrShaderCache"
              "GraphiteDawnCache"
              "ShaderCache"
              "Service Worker/CacheStorage"
              "Service Worker/ScriptCache"
            ]
            ++ [
              "/var/lib/chrome/.cache"
              "/var/lib/chrome/component_crx_cache"
            ]
            ++ map (d: "/var/lib/protonmail-bridge/**/${d}") [
              "logs"
              "updates"
              "gluon"
            ];
          keep = [
            "--keep-within-hourly"
            "2d"
            "--keep-within-daily"
            "14d"
          ];
          schedule = "hourly";
        };
      };

      settings = pkgs.writeText "agent-state.json" (
        builtins.toJSON {
          host = config.networking.hostName;
          inherit target units;
          stateDir = "/var/lib/agent-state";
          prevDir = "/var/lib/agent-state-prev";
          snapshotDir = "/.snapshots";
          prefix = "agent-state";
          repositoryFile = config.sops.secrets."affine/backup/repository".path;
          passwordFile = config.sops.secrets."affine/backup/password".path;
          envFile = config.sops.templates."affine-backup.env".path;
          tiers = lib.mapAttrs (_: t: removeAttrs t [ "schedule" ]) tiers;
        }
      );

      script =
        name: runtimeInputs: files:
        pkgs.writeShellApplication {
          inherit name runtimeInputs;
          text = ''
            : "''${AGENT_STATE_CONFIG:=${settings}}"
          ''
          + lib.concatMapStrings builtins.readFile files;
        };

      agentState =
        script "agent-state"
          [
            pkgs.btrfs-progs
            pkgs.coreutils
            pkgs.findutils
            pkgs.jq
            pkgs.restic
            pkgs.util-linux
          ]
          [ ./host.sh ./agent-state.sh ];

      guard =
        script "agent-role-guard"
          [
            agentState
            pkgs.coreutils
            pkgs.curl
            pkgs.jq
          ]
          [ ./host.sh ./r2.sh ./agent-role-guard.sh ];

      # Every unit an agent-services module defines, by unit name.
      roleDefs = opt: lib.filter (d: lib.hasInfix group d.file) (opt.definitionsWithLocations or [ ]);
      definedNames = opt: lib.concatMap (d: lib.attrNames d.value) (roleDefs opt);
      quadletKinds = [
        "builds"
        "containers"
        "images"
        "kubes"
        "networks"
        "pods"
        "volumes"
      ];
      quadletObjects = lib.concatMap (
        kind: lib.attrValues (config.virtualisation.quadlet.${kind} or { })
      ) quadletKinds;
      quadletPartOf =
        name:
        lib.concatMap (o: lib.toList (o.unitConfig.PartOf or [ ])) (
          lib.filter (o: o._serviceName == name) quadletObjects
        );
      definedUnits = lib.unique (
        map (s: "${s}.service") (definedNames options.systemd.services)
        ++ map (t: "${t}.timer") (definedNames options.systemd.timers)
        ++ map (c: "podman-${c}.service") (definedNames options.virtualisation.oci-containers.containers)
        ++ lib.concatMap (b: [
          "restic-backups-${b}.service"
          "restic-backups-${b}.timer"
        ]) (definedNames options.services.restic.backups)
        ++ lib.concatMap (
          kind:
          map (n: "${config.virtualisation.quadlet.${kind}.${n}._serviceName}.service") (
            definedNames (options.virtualisation.quadlet.${kind} or { })
          )
        ) quadletKinds
      );
      tied =
        unit:
        let
          name = lib.removeSuffix ".service" (lib.removeSuffix ".timer" unit);
          u =
            if lib.hasSuffix ".timer" unit then
              config.systemd.timers.${name} or { }
            else
              config.systemd.services.${name} or { };
          partOf = (u.partOf or [ ]) ++ lib.toList (u.unitConfig.PartOf or [ ]) ++ quadletPartOf name;
        in
        lib.elem target partOf
        && !lib.any (t: lib.elem t (u.wantedBy or [ ])) [
          "default.target"
          "graphical.target"
          "multi-user.target"
          "timers.target"
        ];
      untied = lib.filter (u: !(lib.elem u exempt) && !(tied u)) (lib.unique (definedUnits ++ units));
    in
    {
      assertions = [
        {
          assertion = untied == [ ];
          message = "agent role: not tied to ${target} (add to agent-role.nix): ${lib.concatStringsSep ", " untied}";
        }
      ];

      systemd.targets.agent-role.description = "The agent services, on the host holding the lease";

      systemd.services =
        lib.genAttrs started (_: {
          wantedBy = lib.mkForce [ target ];
          partOf = [ target ];
        })
        // lib.genAttrs helpers (_: {
          partOf = [ target ];
        })
        // lib.mapAttrs' (
          tier: _:
          lib.nameValuePair "agent-state-backup-${tier}" {
            description = "Back up the agent role's ${tier} state to R2 if it changed";
            wants = [ "network-online.target" ];
            after = [ "network-online.target" ];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "${lib.getExe agentState} backup ${tier}";
              Nice = 10;
              IOSchedulingClass = "idle";
            };
          }
        ) tiers
        // {
          agent-state-prune = {
            description = "Apply the agent role's state retention in R2";
            wants = [ "network-online.target" ];
            after = [ "network-online.target" ];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = map (tier: "${lib.getExe agentState} prune ${tier}") (lib.attrNames tiers);
              Nice = 10;
              IOSchedulingClass = "idle";
            };
          };
          agent-role-guard = {
            description = "Start or stop the agent role to match the lease in R2";
            wants = [ "network-online.target" ];
            after = [
              "network-online.target"
              "sops-install-secrets.service"
            ];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = lib.getExe guard;
            };
          };
        };

      systemd.timers =
        lib.genAttrs timers (_: {
          wantedBy = lib.mkForce [ target ];
          partOf = [ target ];
        })
        // lib.mapAttrs' (
          tier: t:
          lib.nameValuePair "agent-state-backup-${tier}" {
            wantedBy = [ target ];
            partOf = [ target ];
            # Also a minute after the role starts here, so a new holder
            # snapshots its state right away.
            timerConfig = {
              OnCalendar = t.schedule;
              OnActiveSec = "1min";
            };
          }
        ) tiers
        // {
          agent-state-prune = {
            wantedBy = [ target ];
            partOf = [ target ];
            timerConfig = {
              OnCalendar = "daily";
              Persistent = true;
            };
          };
          agent-role-guard = {
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnBootSec = "0";
              OnUnitActiveSec = "2min";
            };
          };
        };

      systemd.tmpfiles.rules = [
        "d /var/lib/agent-state 0700 root root -"
        # A restore moves the replaced copy here; systemd-tmpfiles-clean
        # deletes it 14 days after the move.
        "d /var/lib/agent-state-prev 0700 root root 14d"
      ];

      environment.systemPackages = [ agentState ];

      # agent-host triggers the guard over ssh instead of waiting for its timer.
      security.polkit.extraConfig = ''
        polkit.addRule(function (action, subject) {
          if (action.id == "org.freedesktop.systemd1.manage-units" &&
              action.lookup("unit") == "agent-role-guard.service" &&
              action.lookup("verb") == "start" &&
              subject.user == "${defaultUser}") {
            return polkit.Result.YES;
          }
        });
      '';
    };
in
{
  flake.modules.nixos.agent-services = module;
}
