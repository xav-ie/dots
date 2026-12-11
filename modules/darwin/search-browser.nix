# Search browser (searchbrowser.app), installed into /Applications/Nix Apps.
{
  flake.modules.darwin.macos =
    { inputs, pkgs, ... }:
    let
      search = pkgs.callPackage ./_search-browser/package.nix { src = inputs.search-browser-src; };
    in
    {
      environment.systemPackages = [ search ];
      # Ad-hoc signed, so there's no cert to anchor a designated requirement.
      security.tcc.apps = [
        {
          bundleId = "com.officecommun.search";
          appPath = "${search}/Applications/Search.app";
          pin = "cdhash";
          services = [
            "Camera"
            "Microphone"
            "ScreenCapture"
          ];
        }
      ];
    };
}
