{
  # Lingering starts the user manager at boot and keeps it after logout, so the
  # Rex server below stays up while logged out.
  flake.modules.nixos.linux =
    { config, ... }:
    {
      users.users.${config.defaultUser}.linger = true;
    };

  flake.modules.homeManager.linux =
    { inputs, ... }:
    let
      # Rex's module warns on every build to run `loginctl enable-linger`, as it
      # can't see the NixOS setting above; this copy turns off only that
      # unconditional warning. If Rex rewrites the line, the replace misses and
      # the warning returns; nothing breaks.
      rexModule =
        "${inputs.rex}/home-manager-module.nix"
        |> builtins.readFile
        |> builtins.replaceStrings [ "      warnings = [\n" ] [ "      warnings = lib.optionals false [\n" ]
        |> builtins.toFile "rex-home-manager-module.nix";
    in
    {
      # Personal Rex server as a systemd user service, reachable from clients
      # over SSH (rex -S ssh://praesidium). Switches never restart it;
      # `systemctl --user restart rex` picks up a new build.
      imports = [ (import rexModule inputs.rex) ];

      config.services.rex.enable = true;
    };
}
