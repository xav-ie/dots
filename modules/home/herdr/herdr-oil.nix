# Edit workspaces and tabs as a YAML outline in $EDITOR, the way oil.nvim edits
# a directory (github:xav-ie/herdr-oil); bound to prefix+shift+o in config.toml.
# Declared on every host that runs a herdr server, so it works inside
# `herdr --remote praesidium` too.
{
  flake.modules.homeManager.common =
    { pkgs, ... }:
    let
      oil = pkgs.herdr-oil;
    in
    {
      # Fields copied from herdr-plugin.toml; a mismatch only shows as wrong
      # metadata in `herdr plugin list`, since herdr re-reads the manifest at run
      # time.
      programs.herdr.plugins = [
        {
          plugin_id = "xav-ie.herdr-oil";
          name = "Herdr Oil";
          inherit (oil) version;
          min_herdr_version = "0.9.5";
          description = "Reorganize workspaces and tabs by editing an outline in $EDITOR: move, reorder, rename, create and close.";
          manifest_path = "${oil}/${oil.pluginRoot}/herdr-plugin.toml";
          plugin_root = "${oil}/${oil.pluginRoot}";
          enabled = true;
          platforms = [
            "linux"
            "macos"
          ];
          source.kind = "local";
        }
      ];
    };
}
