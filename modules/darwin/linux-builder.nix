# An aarch64-linux builder VM, so nox can build the NixOS VM that runs the
# agent services when praesidium is down. Pinned to a nixpkgs-unstable revision
# whose builder image the public cache holds: building our own would need a
# Linux builder first.
_: {
  flake.modules.darwin.macos =
    { pkgs, ... }:
    let
      nixpkgs = builtins.fetchTarball {
        url = "https://github.com/NixOS/nixpkgs/archive/1e69be93f90631933f1b6cb823bc985c152d2575.tar.gz";
        sha256 = "1l2gfhv0j1fcfld8yclkp2qcq177v03li37rljv1gww4gyz4zk0w";
      };
    in
    {
      nix.linux-builder = {
        enable = true;
        package = (import nixpkgs { inherit (pkgs.stdenv.hostPlatform) system; }).darwin.linux-builder;
      };
    };
}
