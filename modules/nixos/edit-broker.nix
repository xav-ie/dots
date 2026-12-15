# edit-broker: the private edit-prediction service behind cursortab's
# `editbroker` provider. nvim talks to it over a unix socket; the broker holds
# the upstream account credentials and speaks to its cloud exactly the way the
# editor it presents itself as does.
#
#   nvim ─ cursortab server ─unix socket─▶ edit-broker (editbroker user) ─https─▶ upstream cloud
#                                          /run/edit-broker/edit-broker.sock, 0660
#
# The credentials live in the `edit-broker-env` sops secret (dotenv, root
# 0400; declared in modules/_lib/sops-common.nix). systemd reads it as root
# through EnvironmentFile before dropping to the editbroker user, so the
# credentials exist only in this service's memory: not in shell env, not in a
# file the user can read, not in the Nix store.
#
# Access is filesystem-only: the broker binds the socket and chmods it 0660
# group editbroker, so only members of that group may connect — no tokens in
# the user session. `just edit-broker-signin` refreshes the credentials in
# sops.
{
  flake.modules.nixos.linux =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      users.users.editbroker = {
        isSystemUser = true;
        group = "editbroker";
      };
      users.groups.editbroker = { };
      # nvim (and anything else of the user's) reaches the socket through the
      # group; the credentials never leave the service.
      users.users.${config.defaultUser}.extraGroups = [ "editbroker" ];

      systemd.services.edit-broker = {
        description = "Private edit-prediction broker for cursortab";
        wantedBy = [ "multi-user.target" ];
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];

        # An unset credential would fail as a confusing 401 upstream.
        script = ''
          for var in ZED_USER_ID ZED_ACCESS_TOKEN; do
            if [ -z "''${!var:-}" ]; then
              echo "edit-broker: $var missing from /run/secrets/edit-broker-env" >&2
              exit 1
            fi
          done
          exec ${lib.getExe pkgs.pkgs-mine.edit-broker} serve
        '';

        environment = {
          # Deterministic state (the system_id file) regardless of uid.
          EDIT_BROKER_STATE_DIR = "/var/lib/edit-broker";
        };

        serviceConfig = {
          User = "editbroker";
          Group = "editbroker";
          CapabilityBoundingSet = "";
          EnvironmentFile = "/run/secrets/edit-broker-env";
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
          RuntimeDirectory = "edit-broker";
          StateDirectory = "edit-broker";
          SystemCallArchitectures = "native";
          SystemCallFilter = [ "@system-service" ];
          UMask = "0077";
        };
      };
    };
}
