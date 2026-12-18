# GitHub MCP server, run here rather than GitHub's hosted one so its API calls go
# through the refguard proxy (refguard-proxy.nix), which checks every write first.
let
  module =
    { config, pkgs, ... }:
    let
      rg = config.services.refguard-proxy.client;
      wrapper =
        pkgs.writeShellScriptBin "github-mcp" # sh
          ''
            export HTTPS_PROXY="${rg.proxyUrl}"
            export SSL_CERT_FILE="${rg.bundle}"
            exec ${pkgs.github-mcp-server}/bin/github-mcp-server stdio "$@"
          '';
    in
    {
      sops.secrets."github/mcp_token" = { };

      services.mcp-proxy.servers.github = {
        command = "${wrapper}/bin/github-mcp";
        packages = [
          wrapper
          pkgs.github-mcp-server
        ];
        secretEnvVars.GITHUB_PERSONAL_ACCESS_TOKEN = "github/mcp_token";
        inherit (rg) extraHosts volumes;
      };
    };
in
{
  flake.modules.nixos.agent-services = module;
}
