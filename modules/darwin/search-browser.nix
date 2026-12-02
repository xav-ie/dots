# Search browser (searchbrowser.app), installed into /Applications/Nix Apps.
{
  flake.modules.darwin.macos =
    { inputs, pkgs, ... }:
    {
      environment.systemPackages = [
        (pkgs.callPackage ./_search-browser/package.nix { src = inputs.search-browser-src; })
      ];
    };
}
