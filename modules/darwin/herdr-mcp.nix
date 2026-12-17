# herdr-mcp: serves this Mac's herdr to executor as streamable HTTP
# (http://<nox tailnet IP>:<port>/mcp), the same way as dayflow-mcp. Bound to
# the tailnet address only; KeepAlive retries the bind until tailscaled is up.
_: {
  flake.modules.darwin.macos =
    { config, pkgs, ... }:
    let
      home = "/Users/${config.defaultUser}";
      host = "100.100.88.109";
      port = 38991;
      server = pkgs.writers.writePython3Bin "herdr-mcp" {
        libraries = [ pkgs.python3Packages.mcp ];
        flakeIgnore = [
          "E501"
          "W503"
        ];
      } (builtins.readFile ../nixos/mcp-proxy/servers/herdr/server.py);
    in
    {
      launchd.user.agents.herdr-mcp.serviceConfig = {
        ProgramArguments = [
          "${pkgs.mcp-proxy}/bin/mcp-proxy"
          "--host"
          host
          "--port"
          (toString port)
          "--stateless"
          "--pass-environment"
          "${server}/bin/herdr-mcp"
        ];
        EnvironmentVariables = {
          HERDR_HOME = home;
          HERDR_SOCKET_PATH = "${home}/.config/herdr/herdr.sock";
        };
        RunAtLoad = true;
        KeepAlive = true;
        ThrottleInterval = 30;
        StandardOutPath = "/tmp/herdr-mcp.out.log";
        StandardErrorPath = "/tmp/herdr-mcp.err.log";
      };
    };
}
