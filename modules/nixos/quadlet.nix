let
  module =
    { inputs, ... }:
    {
      imports = [
        inputs.quadlet-nix.nixosModules.quadlet
      ];
    };
in
{
  flake.modules.nixos.praesidium = module;
  flake.modules.nixos.service-host = module;
}
