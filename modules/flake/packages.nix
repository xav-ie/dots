# Custom package set (`#packages.<system>.*`), built from ./../../packages.
{ inputs, ... }:
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      writeNuApplication,
      ...
    }:
    let
      # nixpkgs with unfree allowed, for the packages that need it.
      pkgs-unfree = import inputs.nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
    in
    {
      # The single definition of the nu-script builder: every module that needs
      # it takes `writeNuApplication` as a perSystem arg, package set included.
      _module.args.writeNuApplication =
        inputs.nuenv.lib.mkNushellScriptApplication pkgs.nushell pkgs.writeTextFile
          pkgs.lib;

      packages = import (inputs.self + "/packages") {
        # ags only builds on linux; null on darwin, where it is unused.
        agsPackages = inputs.ags.packages.${system} or null;
        # ags bundler that keeps each app's JavaScript in its own package; linux-only.
        ags-bundle = inputs.ags-bundle.packages.${system}.default or null;
        # virtual-headset mute CLI for the ags bar; linux-only.
        virtual-headset-ctl = inputs.virtual-headset.packages.${system}.virtual-headset-ctl or null;
        # virtual-headset AGS panel, opened from the bar's right-click; linux-only.
        virtual-headset-panel = inputs.virtual-headset.packages.${system}.virtual-headset-panel or null;
        # morrow calendar app; linux-only, null on darwin (no output there).
        morrow-pkg = inputs.morrow.packages.${system}.default or null;
        # browser-session-mcp (extracted to its own repo); linux-only.
        browser-session-mcp-pkg = inputs.browser-session-mcp.packages.${system}.default or null;
        # scribe dictation client (extracted to its own repo); linux-only.
        scribe-desktop-pkg = inputs.scribe-desktop.packages.${system}.default or null;
        sketchybar-icons-pkg = inputs.sketchybar-icons.packages.${system}.default or null;
        # virtual-headset's macOS agent (for sketchybar and skhd); used on darwin only.
        virtual-headset-pkg = inputs.virtual-headset.packages.${system}.virtual-headset or null;
        generate-kaomoji = inputs.generate-kaomoji.packages.${system}.default;
        # cloudflared and uair carry overrides from overlays/default.nix: the
        # cloudflared bump past the eMudhra certificate advisory, and PR#31's
        # newline-flushed `uairctl listen` for the AGS bar. The package-set pkgs
        # below has no overlays applied, so extend it with them and pull the
        # overridden builds out.
        inherit ((pkgs.extend (inputs.self.overlays |> builtins.attrValues |> lib.composeManyExtensions)))
          cloudflared
          uair
          ;
        # Use regular nixpkgs - most packages are writeNuApplication wrappers
        # that don't need bleeding-edge.
        inherit pkgs;
        # Compute platform from system string - avoids forcing pkgs.stdenv evaluation
        isDarwin = lib.hasSuffix "-darwin" system;
        isLinux = lib.hasSuffix "-linux" system;
        inherit pkgs-unfree;
        pkgs-bleeding = import (inputs.self + "/overlays/_bleeding.nix") {
          inherit (inputs) nixpkgs-bleeding;
          inherit system;
          overlays = [
            (_: bleedPrev: {
              pythonPackagesExtensions = bleedPrev.pythonPackagesExtensions ++ [
                (_: pyPrev: {
                  # fastmcp's pytest suite hangs in the sandbox on async tests.
                  # pytest-check-hook registers pytestCheckPhase unconditionally,
                  # so dontUsePytestCheck is the only way to skip it.
                  fastmcp = pyPrev.fastmcp.overridePythonAttrs (_: {
                    dontUsePytestCheck = true;
                  });
                })
              ];
            })
          ];
        };
        inherit writeNuApplication;
        inherit (inputs)
          bun-demincer-src
          executor-src
          mcp-atlassian-src
          protonmail-mcp-src
          rcsd-src
          rcsd-web-src
          simulstreaming-src
          workspace-mcp-src
          zerobrew-src
          ;
        bar-panels-src = inputs.bar-panels;
        screenshare-ui-src = inputs.screenshare-ui;
        slack-mcp-server-src = inputs.slack-mcp-server;
      };
    };
}
