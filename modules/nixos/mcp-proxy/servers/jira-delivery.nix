let
  module =
    { config, pkgs, ... }:
    let
      rg = config.services.refguard-proxy.client;
      wrapper =
        pkgs.writeShellScriptBin "jira-mcp-delivery" # sh
          ''
            export JIRA_URL="$JIRA_DTS_URL"
            export JIRA_USERNAME="$JIRA_EMAIL"
            export CONFLUENCE_URL="$JIRA_DTS_URL/wiki"
            export CONFLUENCE_USERNAME="$JIRA_EMAIL"
            export CONFLUENCE_API_TOKEN="$JIRA_API_TOKEN"
            export TOOLSETS=all
            # Jira writes go through the refguard proxy; Confluence goes direct.
            export JIRA_HTTPS_PROXY="${rg.proxyUrl}"
            export REQUESTS_CA_BUNDLE="${rg.bundle}"
            exec ${pkgs.pkgs-mine.mcp-atlassian}/bin/mcp-atlassian --transport stdio "$@"
          '';
    in
    {
      services.mcp-proxy.headerRoutes.atlassian.delivery = "jira-d";
      services.mcp-proxy.servers.jira-d = {
        command = "${wrapper}/bin/jira-mcp-delivery";
        packages = [
          wrapper
          pkgs.pkgs-mine.mcp-atlassian
          pkgs.bashInteractive
        ];
        secretEnvVars = {
          JIRA_EMAIL = "jira/email";
          JIRA_API_TOKEN = "jira/api_token";
          JIRA_DTS_URL = "jira/dts_url";
        };
        inherit (rg) extraHosts volumes;
      };
    };
in
{
  flake.modules.nixos.agent-services = module;
}
