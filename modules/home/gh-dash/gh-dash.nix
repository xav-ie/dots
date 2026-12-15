# gh-dash config. repoPaths maps the work GitHub org to ~/Work, and the org
# name comes from sops, so config.yml carries an @WORK_GITHUB_ORG@ token that
# sops renders at activation. Edits to config.yml need a rebuild.
let
  rendered =
    { config, ... }:
    {
      sops.secrets."work/github-org" = { };
      sops.templates."gh-dash/config.yml" = {
        owner = config.defaultUser;
        mode = "0400";
        content =
          builtins.replaceStrings [ "@WORK_GITHUB_ORG@" ] [ config.sops.placeholder."work/github-org" ]
            (builtins.readFile ./config.yml);
      };
    };
in
{
  flake.modules.nixos.linux = rendered;
  flake.modules.darwin.macos = rendered;

  flake.modules.homeManager.common =
    { config, osConfig, ... }:
    {
      config = {
        xdg.configFile."gh-dash/config.yml".source =
          config.lib.file.mkOutOfStoreSymlink
            osConfig.sops.templates."gh-dash/config.yml".path;
      };
    };
}
