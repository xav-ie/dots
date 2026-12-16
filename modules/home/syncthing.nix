{
  flake.modules.homeManager.common =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      home = config.home.homeDirectory;

      # syncthing --home="$HOME/Library/Application Support/Syncthing" device-id  # darwin
      # syncthing --home="$HOME/.local/state/syncthing" device-id                 # linux
      deviceIds = {
        nox = "NTG53RG-K4LNPFR-OX3IACD-BOF4AQL-PVNXJA5-C72S5JW-NRSIEOW-PL7HXQK";
        praesidium = "5QRVPW4-SFMRVU4-QGQ6DKS-CRTSATN-43B5PLA-4EHC54I-KIZLKC3-GE5NMA6";
      };

      peer = if pkgs.stdenv.hostPlatform.isDarwin then "praesidium" else "nox";

      # An empty ID is rejected by the config API, so declare nothing until both are set.
      paired = deviceIds.nox != "" && deviceIds.praesidium != "";

      versioning = {
        type = "trashcan";
        params.cleanoutDays = "365";
      };
    in
    {
      home.packages = [ config.services.syncthing.package ];

      services.syncthing = {
        enable = true;

        settings = lib.mkIf paired {
          devices.${peer} = {
            id = deviceIds.${peer};
            # Prefer the tailnet; "dynamic" keeps discovery/relays as fallback.
            addresses = [
              "tcp://${peer}.gecko-bonito.ts.net:22000"
              "dynamic"
            ];
          };

          # praesidium redials sleeping nox every 60s by default, and each miss
          # leaves several tailscaled log lines; nox dials back on waking, so
          # only praesidium waits longer between attempts.
          options = lib.mkIf (peer == "nox") { reconnectionIntervalS = 600; };

          folders."${home}/.claude/projects" = {
            id = "claude-projects";
            devices = [ peer ];
            inherit versioning;
          };

          # opencode session-db WAL replicas (modules/opencode/litestream.nix).
          # Per-host subdirectories: each machine writes only its own, so the
          # folder is conflict-free by construction.
          folders."${home}/.local/share/opencode/replicas" = {
            id = "opencode-replicas";
            devices = [ peer ];
            inherit versioning;
          };

          # refguard's policy names clients, so it stays out of this repo; edits
          # on either machine reach the other.
          folders."${home}/.config/refguard" = {
            id = "refguard";
            devices = [ peer ];
            inherit versioning;
          };
        };
      };

      # Only the $HOME-relative project names (claude-project-name) match
      # across machines. Folders still in Claude's path-encoded "-..." form are
      # from sessions outside $HOME (/tmp etc.) and mean nothing on the peer.
      home.file.".claude/projects/.stignore".text = ''
        /-*
      '';

      # Only the policy itself: policy.derived.json is rebuilt on each machine
      # (refguard derive), and dated backups stay local.
      home.file.".config/refguard/.stignore".text = ''
        !/policy.json
        *
      '';
    };
}
