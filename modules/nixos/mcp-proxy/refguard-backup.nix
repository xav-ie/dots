# refguard's policy (~/.config/refguard/policy.json) names clients and who can read what,
# so it lives on this machine only, never in a repo. Each time it changes, this seals it
# to the state backup key and uploads it to Google Drive with the other state backups
# (state-backup/state-backup.nix). policy.derived.json is not backed up: refguard derive
# rebuilds it.
#
# Restore: sudo state-backup-fetch <dir>, then
#   SOPS_AGE_KEY_FILE=<key> sops -d <dir>/secrets/refguard-policy.json | jq -r '."policy.json"'
# into ~/.config/refguard/policy.json.
{
  flake.modules.nixos.praesidium =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.stateBackup) stage seal;
      user = config.defaultUser;
      policy = "/home/${user}/.config/refguard/policy.json";

      backup = pkgs.writeShellApplication {
        name = "refguard-policy-backup";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          stamp=${stage}/refguard-policy.sha256
          [ -f ${policy} ] || exit 0
          sum=$(sha256sum ${policy} | cut -d' ' -f1)
          [ "$sum" != "$(cat "$stamp" 2>/dev/null || true)" ] || exit 0
          tmp=$(mktemp -d)
          trap 'rm -rf "$tmp"' EXIT
          cp ${policy} "$tmp/policy.json"
          ${lib.getExe seal} "$tmp" refguard-policy.json
          echo "$sum" > "$stamp"
          echo "wrote ${stage}/secrets/refguard-policy.json"
        '';
      };
    in
    {
      systemd.services.refguard-policy-backup = {
        description = "Back up the refguard policy for upload to Google Drive";
        onSuccess = [ "state-backup-upload.service" ];
        serviceConfig = {
          Type = "oneshot";
          User = "root";
          ExecStart = lib.getExe backup;
        };
      };

      # Runs on every save; the checksum skips saves that changed nothing.
      systemd.paths.refguard-policy-backup = {
        wantedBy = [ "paths.target" ];
        pathConfig.PathChanged = policy;
      };

      systemd.services.state-backup-upload.after = [ "refguard-policy-backup.service" ];
    };
}
