# Park a pane to free its memory and wake it later (github:xav-ie/herdr-park);
# prefix+shift+z parks the tab, prefix+shift+u lists. herdr plugins have no scheduler,
# so a timer wakes due panes.
{
  flake.modules.homeManager.common =
    { pkgs, ... }:
    let
      park = pkgs.herdr-park;
    in
    {
      home.packages = [ park ];

      programs.nushell.extraConfig = "use ${park}/${park.pluginRoot}/herdr-park-completions.nu *";

      programs.herdr.plugins = [
        {
          plugin_id = "xav-ie.herdr-park";
          name = "Herdr Park";
          inherit (park) version;
          min_herdr_version = "0.9.5";
          description = "Park a pane to free its memory and wake it later, on a timer or by hand, with its folder, screen and Claude session restored.";
          manifest_path = "${park}/${park.pluginRoot}/herdr-plugin.toml";
          plugin_root = "${park}/${park.pluginRoot}";
          enabled = true;
          platforms = [
            "linux"
            "macos"
          ];
          source.kind = "local";
        }
      ];

      services.scheduled.herdr-park-wake = {
        description = "Wake parked herdr panes that are due";
        command = "${pkgs.coreutils}/bin/env HERDR_BIN_PATH=${pkgs.herdr}/bin/herdr ${park}/bin/herdr-park wake-due";
        interval = 300;
      };
    };
}
