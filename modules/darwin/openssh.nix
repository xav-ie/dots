{
  flake.modules.darwin.macos =
    { config, lib, ... }:

    with lib;

    let
      cfg = config.services.openssh;
    in
    {
      options.services.openssh = {
        settings = mkOption {
          type = types.submodule {
            options = {
              AcceptEnv = mkOption {
                type = types.str;
                default = "";
                description = "Space-separated list of environment variable names to accept from SSH clients.";
                example = "COLORTERM TERM LANG LC_ALL";
              };
            };
          };
          default = { };
          description = "Configuration options for the SSH daemon.";
        };
      };

      config = mkIf (cfg.enable && cfg.settings.AcceptEnv != "") {
        # Write SSH server configuration to accept environment variables
        environment.etc."ssh/sshd_config.d/100-nix-darwin-accept-env.conf".text = ''
          # Managed by nix-darwin
          # Accept environment variables from SSH clients
          AcceptEnv ${cfg.settings.AcceptEnv}
        '';
      };
    };
}
