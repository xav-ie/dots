# refguard proxy: an egress proxy that checks what MCP servers write to GitHub, Slack,
# Jira and Google before it leaves. The checker is the pinned refguard-src flake input;
# its policy, which names what it guards, is per machine in ~/.config/refguard.
#
# Servers opt in by routing through `client.proxyUrl` (HTTPS_PROXY or the server's own
# proxy setting) and trusting `client.bundle`; see servers/github.nix. If the service
# fails, the opted in servers fail with it instead of writing unchecked.
{ inputs, ... }:
let
  module =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      port = 8899;
      stateDir = "/var/lib/refguard-proxy";
      user = config.defaultUser;
    in
    {
      options.services.refguard-proxy.client = lib.mkOption {
        readOnly = true;
        description = "What an MCP server in the mcp container needs to send its traffic through refguard";
        default = {
          proxyUrl = "http://refguard-proxy:${toString port}";
          # The proxy's CA alone, and the system roots plus it.
          ca = "/etc/refguard/ca.pem";
          bundle = "/etc/refguard/bundle.pem";
          extraHosts = [ "refguard-proxy:host-gateway" ];
          volumes = [ "${stateDir}/public:/etc/refguard:ro" ];
        };
      };

      # The same for programs on this host: modules/home/refguard.nix wraps gh with it and
      # sends Claude Code's Bash commands through it.
      options.services.refguard-proxy.host = lib.mkOption {
        readOnly = true;
        description = "What a program on this host needs to send its traffic through refguard";
        default = {
          proxyUrl = "http://127.0.0.1:${toString port}";
          ca = "${stateDir}/public/ca.pem";
          bundle = "${stateDir}/public/bundle.pem";
        };
      };

      config = {
        systemd.services.refguard-proxy = {
          description = "refguard egress proxy for MCP servers";
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          environment = {
            REFGUARD_OPENSSL = "${pkgs.openssl}/bin/openssl";
            REFGUARD_SYSTEM_CA = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
          };
          serviceConfig = {
            User = user;
            StateDirectory = "refguard-proxy";
            StateDirectoryMode = "0755";
            # The CA key and leaf keys stay private; only public/ is mounted into the container.
            UMask = "0077";
            ExecStart = "${pkgs.nodejs}/bin/node ${inputs.refguard-src}/bin/refguard.ts proxy --state ${stateDir} --listen 0.0.0.0:${toString port}";
            Restart = "on-failure";
            RestartSec = 5;
          };
        };

        # The container mounts public/, so it must exist even before the proxy first runs
        # (a switch can start the container first). Wants, not Requires: other servers in
        # the container keep working if the proxy is down.
        systemd.tmpfiles.rules = [ "d ${stateDir}/public 0755 ${user} - -" ];
        systemd.services.podman-mcp = {
          wants = [ "refguard-proxy.service" ];
          after = [ "refguard-proxy.service" ];
        };

        # Reachable from containers on the default podman network only.
        networking.firewall.interfaces.podman0.allowedTCPPorts = [ port ];
      };
    };
in
{
  flake.modules.nixos.praesidium = module;
  flake.modules.nixos.service-host = module;
}
