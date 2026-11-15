# managed-settings.json plus MCP allowlist entries for the context-mode plugin
# and each mod's tools, and the mods marketplace source (allowManagedHooksOnly
# runs a plugin's hooks module only when managed settings name its
# marketplace's source). A plugin server can only be allowlisted by its exact
# command (names may not contain the ":" in "plugin:context-mode:context-mode"),
# and that command embeds the installed plugin version, so derive it from the
# pinned marketplace input.
{
  homeDirectory,
  inputs,
  pkgs,
}:
let
  src = inputs.claude-marketplace-context-mode;
  inherit (builtins.fromJSON (builtins.readFile "${src}/.claude-plugin/plugin.json")) version;
  base = builtins.fromJSON (builtins.readFile ./managed-settings.json);
  mods = (builtins.fromJSON (builtins.readFile ./mods/.claude-plugin/marketplace.json)).plugins;
in
pkgs.writeText "managed-settings.json" (
  builtins.toJSON (
    base
    // {
      allowedMcpServers =
        base.allowedMcpServers
        ++ [
          {
            serverCommand = [
              "node"
              "${homeDirectory}/.claude/plugins/cache/context-mode/context-mode/${version}/start.mjs"
            ];
          }
        ]
        # A mod's $.tool.register tools are served from a local MCP server at
        # http://127.0.0.1:<random port>/<plugin name>?v=<registration count>.
        ++ map (mod: { serverUrl = "http://127.0.0.1:*/${mod.name}?v=*"; }) mods;
      extraKnownMarketplaces.mods.source = {
        source = "directory";
        path = "${homeDirectory}/.claude/plugins/marketplaces/mods";
      };
    }
  )
)
