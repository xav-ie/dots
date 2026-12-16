# ai-broker: holds the editor AI provider keys so no process of the user's ever can.
#
#   nvim ─ cursortab daemon ─http─▶ 127.0.0.1:<port> ─ caddy (DynamicUser) ─https─▶ provider
#                                   adds Authorization: Bearer <key>
#
# The keys live in the `ai-broker-env` sops secret (dotenv, root 0400; declared in
# modules/_lib/sops-common.nix). systemd reads it as root through EnvironmentFile
# before dropping to a throwaway uid, so the keys exist only in this service's
# memory: not in shell env, not in a file the user can read, not in the Nix store.
# Local processes can still *use* a provider through the broker, but only on the
# allowlisted paths below, and can never read the key itself.
#
# Clients point at the listener and send no key. cursortab's mercuryapi and
# sweepapi clients use a configured url only when it starts with http://127.0.0.1
# and derive the feedback/metrics path from it, hence one port per provider with
# paths mirroring the upstream ones. xnixvim pins these ports.
{
  flake.modules.nixos.linux =
    { lib, pkgs, ... }:
    let
      # name → listen port, key variable in ai-broker-env, and path → upstream origin.
      providers = {
        inception = {
          port = 8781;
          keyVar = "INCEPTION_API_KEY";
          routes = {
            "/feedback" = "https://api-feedback.inceptionlabs.ai";
            "/v1/edit/completions" = "https://api.inceptionlabs.ai";
          };
        };
        sweep = {
          port = 8782;
          keyVar = "SWEEPAPI_TOKEN";
          routes = {
            "/backend/next_edit_autocomplete" = "https://autocomplete.sweep.dev";
            "/backend/track_autocomplete_metrics" = "https://backend.app.sweep.dev";
          };
        };
      };

      # {env.X} is a runtime placeholder, so the key never enters the adapted config.
      mkRoute = keyVar: path: upstream: ''
        handle ${path} {
          reverse_proxy ${upstream} {
            header_up Host {upstream_hostport}
            header_up Authorization "Bearer {env.${keyVar}}"
          }
        }
      '';

      mkSite = p: ''
        http://127.0.0.1:${toString p.port} {
          log
        ${lib.concatStrings (lib.mapAttrsToList (mkRoute p.keyVar) p.routes)}
          handle {
            respond 404
          }
        }
      '';

      caddyfile = pkgs.writeText "ai-broker.Caddyfile" ''
        {
          admin off
          auto_https off
          persist_config off
        }
        ${lib.concatMapStrings mkSite (lib.attrValues providers)}
      '';

      keyVars = lib.mapAttrsToList (_: p: p.keyVar) providers;
    in
    {
      systemd.services.ai-broker = {
        description = "Local proxy that adds editor AI provider keys";
        wantedBy = [ "multi-user.target" ];
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        restartTriggers = [ caddyfile ];

        # An unset key would forward "Bearer " and fail as a confusing 401 upstream.
        script = ''
          for var in ${lib.concatStringsSep " " keyVars}; do
            if [ -z "''${!var:-}" ]; then
              echo "ai-broker: $var missing from /run/secrets/ai-broker-env" >&2
              exit 1
            fi
          done
          exec ${lib.getExe pkgs.caddy} run --adapter caddyfile --config ${caddyfile}
        '';

        environment = {
          HOME = "/var/lib/ai-broker";
          XDG_CONFIG_HOME = "/var/lib/ai-broker";
          XDG_DATA_HOME = "/var/lib/ai-broker";
        };

        serviceConfig = {
          CapabilityBoundingSet = "";
          DynamicUser = true;
          EnvironmentFile = "/run/secrets/ai-broker-env";
          LockPersonality = true;
          MemoryDenyWriteExecute = true;
          NoNewPrivileges = true;
          PrivateDevices = true;
          PrivateTmp = true;
          ProcSubset = "pid";
          ProtectClock = true;
          ProtectControlGroups = true;
          ProtectHome = true;
          ProtectHostname = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          ProtectProc = "invisible";
          ProtectSystem = "strict";
          Restart = "on-failure";
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
          ];
          RestrictNamespaces = true;
          RestrictRealtime = true;
          StateDirectory = "ai-broker";
          SystemCallArchitectures = "native";
          SystemCallFilter = [ "@system-service" ];
          UMask = "0077";
        };
      };
    };
}
