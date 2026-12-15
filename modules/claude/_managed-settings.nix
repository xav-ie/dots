# managed-settings.json plus MCP allowlist entries for the context-mode plugin
# and each mod's tools, and the source of every managedHooks marketplace
# (allowManagedHooksOnly runs a plugin's hooks module only when managed settings
# name its marketplace's source). A plugin server can only be allowlisted by its
# exact command (names may not contain the ":" in
# "plugin:context-mode:context-mode"), and that command embeds the installed
# plugin version, so derive it from the pinned marketplace input's plugin.json.
{
  homeDirectory,
  inputs,
  lib,
  marketplaces,
  pkgs,
}:
let
  contextMode = builtins.fromJSON (
    builtins.readFile "${inputs.claude-marketplace-context-mode}/plugins/claude-code/.claude-plugin/plugin.json"
  );
  contextModeServer = contextMode.mcpServers.context-mode;
  base = builtins.fromJSON (builtins.readFile ./managed-settings.json);
  modMarketplaces = lib.filterAttrs (_: marketplace: marketplace.managedHooks) marketplaces;
  mods = lib.concatMap (
    marketplace:
    (builtins.fromJSON (builtins.readFile "${marketplace.src}/.claude-plugin/marketplace.json")).plugins
  ) (lib.attrValues modMarketplaces);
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
              contextModeServer.command
            ]
            ++ map (lib.replaceStrings
              [ "\${CLAUDE_PLUGIN_ROOT}" ]
              [ "${homeDirectory}/.claude/plugins/cache/context-mode/context-mode/${contextMode.version}" ]
            ) contextModeServer.args;
          }
        ]
        # A mod's $.tool.register tools are served from a local MCP server at
        # http://127.0.0.1:<random port>/<plugin name>?v=<registration count>.
        ++ map (mod: { serverUrl = "http://127.0.0.1:*/${mod.name}?v=*"; }) mods;
      # The directory sources knownMarketplacesJson writes in claude.nix; a
      # managed hooks module loads only in place from one.
      extraKnownMarketplaces = lib.mapAttrs (name: _: {
        source = {
          source = "directory";
          path = "${homeDirectory}/.claude/plugins/marketplaces/${name}";
        };
      }) modMarketplaces;
    }
  )
)
