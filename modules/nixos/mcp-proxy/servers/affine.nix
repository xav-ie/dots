# AFFiNE workspaces, docs and databases for Executor. Signs in with email and
# password, since the AFFiNE accounts otherwise only have OIDC. The hostname
# resolves to the host's traefik, which serves AFFiNE without the Cloudflare
# Access check that guards the public route.
let
  module =
    { config, pkgs, ... }:
    let
      inherit (config.services.local-networking) baseDomain;
      hostName = "affine.${baseDomain}";
    in
    {
      sops.secrets = {
        "affine/mcp_email" = { };
        "affine/mcp_password" = { };
      };

      services.mcp-proxy.servers.affine = {
        command = "${pkgs.pkgs-mine.affine-mcp}/bin/affine-mcp";
        args = [ ];
        packages = [ pkgs.pkgs-mine.affine-mcp ];
        envVars.AFFINE_BASE_URL = "https://${hostName}";
        extraHosts = [ "${hostName}:host-gateway" ];
        secretEnvVars = {
          AFFINE_EMAIL = "affine/mcp_email";
          AFFINE_PASSWORD = "affine/mcp_password";
        };
      };
    };
in
{
  flake.modules.nixos.agent-services = module;
}
