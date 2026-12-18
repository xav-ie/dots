# nox-vm — aarch64 NixOS VM on nox (vfkit, modules/darwin/nox-vm.nix), a
# standby holder of the agent role for when praesidium is down. Like the
# retired vps it imports the lean `base`, not the desktop `linux`, and has no
# home-manager.
{ config, inputs, ... }:
let
  flakeModules = config.flake.modules;
in
{
  configurations.nixos.nox-vm.module = {
    imports = [
      flakeModules.nixos.common
      flakeModules.nixos.base
      flakeModules.nixos.podman
      flakeModules.nixos.dns-online
      flakeModules.nixos.service-host
      flakeModules.nixos.agent-services
      inputs.disko.nixosModules.disko
      ./_nox-vm-body.nix
    ];

    nixpkgs.hostPlatform = "aarch64-linux";
  };
}
