let
  module =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Home Assistant's and executor's backups (home-assistant-backup.nix,
      # executor.nix) write their sops files to /var/lib/state-backups/secrets, never to
      # the dots repo: each version was a whole new 5 to 10 MB ciphertext
      # there, and history grew by it every time. This uploads that folder
      # to Google Drive after each backup. The newest copy of each file is
      # at gdrive:dots-state/secrets; a file it replaces moves to
      # gdrive:dots-state-history/<UTC time>/secrets, kept 90 days.
      #
      # rclone signs in through an OAuth client of my own (rclone's shared
      # one is rate limited for new sign-ins), a Desktop app client in a
      # Google Cloud project with the Drive API on and its consent screen
      # published (a test app's tokens expire in 7 days). It asks only for
      # the drive.file scope: rclone sees just the files it made. The
      # client and its token are this machine's own, in /var/lib/state-backups/rclone.conf
      # (root only), never in the repo: signin.sh beside this file writes
      # it, and a new machine signs in again.
      #
      # Everything uploaded is sops encrypted to a key of the backups' own
      # (any age key; age-keygen makes one), never the admin key: it is in
      # secrets/main.yaml as state-backup/age-key, which sops-nix puts in
      # /run/secrets, and in the password manager for a restore anywhere
      # else. sops encrypts to the key's public half, derived from it each
      # run.
      #
      # Restore: sudo state-backup-fetch <dir> downloads the newest copies
      # to <dir>/secrets; hass-unpack-state and executor-unpack-state take
      # <dir> (or /var/lib/state-backups, for this machine's own last backup),
      # and the key in STATE_BACKUP_KEY (a file), or by default this
      # machine's copy.
      stage = "/var/lib/state-backups";
      remote = "gdrive:dots-state";
      history = "gdrive:dots-state-history";
      rcloneConf = "${stage}/rclone.conf";
      keyFile = config.sops.secrets."state-backup/age-key".path;

      # state-backup-seal <state dir> <name>: every file under <state dir>
      # as one JSON leaf per path (its path the key), encrypted to the
      # backup key into ${stage}/secrets/<name>, replacing it in one rename.
      seal = pkgs.writeShellApplication {
        name = "state-backup-seal";
        runtimeInputs = [
          pkgs.age
          pkgs.coreutils
          pkgs.findutils
          pkgs.jq
          pkgs.sops
        ];
        text = ''
          src=$1
          out=${stage}/secrets/$2
          doc=$(mktemp)
          trap 'rm -f "$doc" "$doc.new" "$out.tmp"' EXIT
          printf '{}\n' > "$doc"
          find "$src" -type f | LC_ALL=C sort | while IFS= read -r p; do
            k=''${p#"$src"/}
            jq --arg k "$k" --rawfile v "$p" '.[$k] = $v' "$doc" > "$doc.new"
            mv "$doc.new" "$doc"
          done
          sops -e --age "$(age-keygen -y ${keyFile})" --input-type json --output-type json "$doc" > "$out.tmp"
          mv -f "$out.tmp" "$out"
        '';
      };

      # rclone saves each refreshed access token back to its config.
      withRclone =
        name: text:
        pkgs.writeShellApplication {
          inherit name;
          runtimeInputs = [
            pkgs.coreutils
            pkgs.rclone
          ];
          text = ''
            if [ ! -f ${rcloneConf} ]; then
              echo "not signed in to Google Drive: run signin.sh from modules/nixos/state-backup in dots" >&2
              exit 1
            fi
            export RCLONE_CONFIG=${rcloneConf}
            ${text}
          '';
        };

      upload = withRclone "state-backup-upload" ''
        [ -d ${stage}/secrets ] || exit 0
        rclone copy ${stage}/secrets ${remote}/secrets --checksum \
          --backup-dir "${history}/$(date -u +%Y-%m-%dT%H%M%SZ)/secrets"
        rclone mkdir ${history}
        rclone delete ${history} --min-age 90d
        rclone rmdirs ${history} --leave-root
      '';

      fetch = withRclone "state-backup-fetch" ''
        if [ "$#" -ne 1 ]; then
          echo "usage: state-backup-fetch <dir>" >&2
          exit 2
        fi
        mkdir -p "$1/secrets"
        rclone copy ${remote}/secrets "$1/secrets" --checksum
        echo "fetched the newest state backups into $1/secrets"
      '';
    in
    {
      options.stateBackup = {
        stage = lib.mkOption {
          type = lib.types.str;
          default = stage;
          readOnly = true;
          description = "Where the state backups stage their sops files for upload";
        };
        keyFile = lib.mkOption {
          type = lib.types.str;
          default = keyFile;
          readOnly = true;
          description = "This machine's copy of the state backups' private key";
        };
        seal = lib.mkOption {
          type = lib.types.package;
          default = seal;
          readOnly = true;
          description = "state-backup-seal, which encrypts a state dir into the stage";
        };
      };

      config = {
        sops.secrets."state-backup/age-key" = { };
        systemd.tmpfiles.rules = [
          "d ${stage} 0700 root root -"
          "d ${stage}/secrets 0700 root root -"
        ];

        environment.systemPackages = [ fetch ];

        systemd.services.state-backup-upload = {
          description = "Upload the Home Assistant and executor state backups to Google Drive";
          wants = [ "network-online.target" ];
          # Both backups start the upload when they finish; ordered after
          # both, it waits for the other one still writing.
          after = [
            "network-online.target"
            "hass-backup.service"
            "executor-backup.service"
          ];
          serviceConfig = {
            Type = "oneshot";
            User = "root";
            ExecStart = lib.getExe upload;
          };
        };
      };
    };
in
{
  flake.modules.nixos.praesidium = module;
  flake.modules.nixos.service-host = module;
}
