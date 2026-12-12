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
    {
      # The single definition of the nu-script builder: every module that needs
      # it takes `writeNuApplication` as a perSystem arg, package set included.
      _module.args.writeNuApplication =
        inputs.nuenv.lib.mkNushellScriptApplication pkgs.nushell pkgs.writeTextFile
          pkgs.lib;

      packages = import ../_lib/packages-for.nix inputs system {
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
        # nixpkgs with unfree allowed, for the packages that need it.
        pkgs-unfree = import inputs.nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };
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
      };
    };
}
