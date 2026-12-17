# edit-broker on darwin: the launchd counterpart of modules/nixos/edit-broker.nix,
# serving cursortab's `editbroker` provider on the same socket path.
#
#   nvim ─ cursortab server ─unix socket─▶ edit-broker (_editbroker user) ─https─▶ upstream cloud
#                                          /run/edit-broker/edit-broker.sock, 0660
#
# launchd has no EnvironmentFile or RuntimeDirectory, so the daemon starts as
# root: it recreates the runtime dir (/var/run is wiped at boot), reads the
# root-only `edit-broker-env` sops secret, then drops to _editbroker with sudo,
# passing on only the credential variables. The credentials end up in the
# broker's memory alone, as on Linux.
#
# Access is filesystem-only: the socket is 0660 group _editbroker, and the
# default user is a member of that group. Group membership only applies to
# processes started after the next login.
{
  flake.modules.darwin.macos =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      user = "_editbroker";
      id = 450;
      runDir = "/run/edit-broker";
      stateDir = "/var/lib/edit-broker";
      envFile = config.sops.secrets."edit-broker-env".path;

      start = pkgs.writeShellScript "edit-broker-start" ''
        set -eu
        /usr/bin/install -d -m 0750 -o ${user} -g ${user} ${runDir}
        /usr/bin/install -d -m 0700 -o ${user} -g ${user} ${stateDir}

        # Read KEY=VALUE literally, like systemd's EnvironmentFile: the access
        # token is JSON, and sourcing the file would strip its quotes.
        while IFS= read -r line || [ -n "$line" ]; do
          case "$line" in "" | "#"*) continue ;; esac
          export "''${line%%=*}=''${line#*=}"
        done < ${envFile}
        # An unset credential would fail as a confusing 401 upstream.
        for var in ZED_USER_ID ZED_ACCESS_TOKEN; do
          if [ -z "''${!var:-}" ]; then
            echo "edit-broker: $var missing from ${envFile}" >&2
            exit 1
          fi
        done

        export EDIT_BROKER_STATE_DIR=${stateDir}
        exec /usr/bin/sudo -u ${user} -g ${user} \
          --preserve-env=ZED_USER_ID,ZED_ACCESS_TOKEN,EDIT_BROKER_STATE_DIR \
          ${lib.getExe pkgs.pkgs-mine.edit-broker} serve --socket ${runDir}/edit-broker.sock
      '';
    in
    {
      users.knownUsers = [ user ];
      users.knownGroups = [ user ];
      users.users.${user} = {
        uid = id;
        gid = id;
        description = "edit-broker service";
        home = "/var/empty";
        shell = "/usr/bin/false";
        isHidden = true;
        createHome = false;
      };
      users.groups.${user} = {
        gid = id;
        description = "edit-broker socket access";
        members = [ config.defaultUser ];
      };

      launchd.daemons.edit-broker.serviceConfig = {
        ProgramArguments = [ "${start}" ];
        RunAtLoad = true;
        KeepAlive = true;
        # Missing credentials exit 1; don't spin on them.
        ThrottleInterval = 30;
        StandardOutPath = "/var/log/edit-broker.log";
        StandardErrorPath = "/var/log/edit-broker.log";
      };
    };
}
