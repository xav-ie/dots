# refguard proxy on darwin: the launchd counterpart of
# modules/nixos/mcp-proxy/refguard-proxy.nix, for programs on this Mac only (no MCP
# container here). It sets services.refguard-proxy.host, so modules/home/refguard.nix
# wraps gh with it and sends Claude Code's Bash commands through it.
#
# A user agent, not a daemon: it reads the policy in ~/.config/refguard and keeps its
# CA key under ~/.local/state, both the user's. The CA is trusted only by the clients
# pointed at it (SSL_CERT_FILE and friends), never by the keychain. Apple's
# /usr/bin/python3 ignores SSL_CERT_FILE, so through the proxy its calls to the
# checked services fail instead of passing unchecked.
{ inputs, ... }:
{
  flake.modules.darwin.macos =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      port = 8899;
      home = "/Users/${config.defaultUser}";
      stateDir = "${home}/.local/state/refguard-proxy";
    in
    {
      options.services.refguard-proxy.host = lib.mkOption {
        readOnly = true;
        description = "What a program on this host needs to send its traffic through refguard";
        default = {
          proxyUrl = "http://127.0.0.1:${toString port}";
          ca = "${stateDir}/public/ca.pem";
          bundle = "${stateDir}/public/bundle.pem";
        };
      };

      config.launchd.user.agents.refguard-proxy.serviceConfig = {
        ProgramArguments = [
          "${pkgs.nodejs}/bin/node"
          "${inputs.refguard-src}/bin/refguard.ts"
          "proxy"
          "--state"
          stateDir
          "--listen"
          "127.0.0.1:${toString port}"
        ];
        EnvironmentVariables = {
          HOME = home;
          REFGUARD_OPENSSL = "${lib.getBin pkgs.openssl}/bin/openssl";
          REFGUARD_SYSTEM_CA = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        };
        # 0077: the CA key and leaf keys stay private.
        Umask = 63;
        RunAtLoad = true;
        KeepAlive = true;
        ThrottleInterval = 5;
        StandardOutPath = "${home}/Library/Logs/refguard-proxy.log";
        StandardErrorPath = "${home}/Library/Logs/refguard-proxy.log";
      };
    };
}
