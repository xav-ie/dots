# praesidium — desktop tower (x86_64-linux, Intel iGPU desktop + NVIDIA offload).
{ config, inputs, ... }:
let
  flakeModules = config.flake.modules;
in
{
  configurations.nixos.praesidium.module =
    { config, ... }:
    {
      imports = [
        flakeModules.nixos.common
        flakeModules.nixos.linux
        flakeModules.nixos.praesidium
        inputs.disko.nixosModules.disko
        inputs.hardware.nixosModules.common-cpu-intel
        inputs.hardware.nixosModules.common-gpu-nvidia
        inputs.hardware.nixosModules.common-pc-ssd
        inputs.virtual-headset.nixosModules.default
        inputs.home-manager.nixosModules.home-manager
        ./_praesidium-body.nix
        flakeModules.nixos.agent-services
      ];

      nixpkgs.hostPlatform = "x86_64-linux";

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        extraSpecialArgs = { inherit inputs; };
        users.${config.defaultUser} = {
          imports = [
            flakeModules.homeManager.common
            flakeModules.homeManager.linux
          ];
          # Pin to the home-manager release this host was first set up on.
          home.stateVersion = "23.11";
        };
      };
    };
}
