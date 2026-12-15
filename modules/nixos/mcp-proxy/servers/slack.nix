{
  flake.modules.nixos.praesidium =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      rg = config.services.refguard-proxy.client;
      # One server per workspace; `slack-b` reads only.
      workspaces = {
        slack.writes = true;
        slack-b.writes = false;
      };
      dataDir = name: "/var/lib/${name}-mcp";
    in
    {
      systemd.tmpfiles.rules = lib.mapAttrsToList (
        name: _: "d ${dataDir name} 0700 root root -"
      ) workspaces;

      services.mcp-proxy.servers = lib.mapAttrs (
        name: ws:
        let
          dir = dataDir name;
        in
        {
          command = "${pkgs.pkgs-mine.slack-mcp-server}/bin/slack-mcp-server";
          packages = [ pkgs.pkgs-mine.slack-mcp-server ];
          secretEnvVars = {
            SLACK_MCP_XOXC_TOKEN = "${name}/xoxc_token";
            SLACK_MCP_XOXD_TOKEN = "${name}/xoxd_token";
          };
          envVars =
            lib.optionalAttrs ws.writes {
              SLACK_MCP_ADD_MESSAGE_TOOL = "true";
              SLACK_MCP_EDIT_MESSAGE_TOOL = "true";
              SLACK_MCP_MARK_TOOL = "true";
              SLACK_MCP_REACTION_TOOL = "true";
            }
            // {
              SLACK_MCP_ATTACHMENT_TOOL = "true";
              SLACK_MCP_CHANNELS_CACHE = "${dir}/channels.cache";
              SLACK_MCP_USERS_CACHE = "${dir}/users.cache";
              # Posts go through the refguard proxy, which checks them first.
              SLACK_MCP_PROXY = rg.proxyUrl;
              SLACK_MCP_SERVER_CA = rg.ca;
            };
          inherit (rg) extraHosts;
          volumes = [ "${dir}:${dir}" ] ++ rg.volumes;
        }
      ) workspaces;
    };
}
