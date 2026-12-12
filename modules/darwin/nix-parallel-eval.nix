{ inputs, ... }:
{
  flake.modules.darwin.macos =
    { pkgs, ... }:
    let
      src = inputs.nix-src;
      srcPkgs = import src.inputs.nixpkgs {
        inherit (pkgs.stdenv.hostPlatform) system;
        overlays = [ src.overlays.internal ];
      };
      # libgit2's checkout::icase tests fail on APFS.
      components = srcPkgs.nixComponents2.overrideScope (
        _: _: { libgit2 = srcPkgs.nixDependencies2.libgit2.overrideAttrs { doCheck = false; }; }
      );
    in
    {
      nix.package = components.nix-cli;
      nix.settings.eval-cores = 0;
    };
}
