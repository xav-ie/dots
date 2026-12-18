let
  module =
    {
      config,
      pkgs,
      ...
    }:
    let
      host = config.networking.hostName;
      secretName = "cloudflare/tunnels/${host}";
      unit = "cloudflared-tunnel-${host}";
      tokenFile = config.sops.secrets.${secretName}.path;
    in
    {
      config = {
        users.users.cloudflared = {
          isSystemUser = true;
          group = "cloudflared";
          home = "/var/lib/cloudflared";
          createHome = true;
        };
        users.groups.cloudflared = { };

        sops.secrets.${secretName} = {
          owner = "cloudflared";
          group = "cloudflared";
          restartUnits = [ "${unit}.service" ];
        };

        systemd.services.${unit} = {
          description = "Cloudflare Tunnel for ${host}";
          # cloudflared queries the system resolver at startup; gate on
          # dns-online.target (defined in dns-online.nix) so the lookup hits
          # a *responsive* resolver rather than racing the socket bind.
          after = [
            "network-online.target"
            "dns-online.target"
          ];
          wants = [
            "network-online.target"
            "dns-online.target"
          ];
          wantedBy = [ "multi-user.target" ];

          script = ''
            ${pkgs.cloudflared}/bin/cloudflared tunnel run --token "$(cat ${tokenFile})"
          '';

          serviceConfig = {
            Type = "simple";
            User = "cloudflared";
            Group = "cloudflared";
            Restart = "always";
            RestartSec = "5s";
            # Hardening
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
            PrivateDevices = true;
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectControlGroups = true;
            MemoryDenyWriteExecute = true;
            LockPersonality = true;
            RestrictRealtime = true;
          };
        };
      };
    };
in
{
  flake.modules.nixos.praesidium = module;
  flake.modules.nixos.service-host = module;
}
