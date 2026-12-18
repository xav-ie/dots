let
  module =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.services.local-networking) baseDomain caCertFile;
      cfg = config.services.mcp-proxy;
      subdomain = "mcp";
      fullHostName = "${subdomain}.${baseDomain}";
      containerPort = 18199;

      # Per-server resilience shim: runs the real backend, and if it exits non-zero
      # (e.g. an expired token) degrades to an empty MCP server instead of a dead
      # pipe — so one bad backend can't crash the whole single-process proxy. See
      # the file header for the failure mode this guards against.
      mcp-resilient = pkgs.writers.writePython3Bin "mcp-resilient" { } (
        builtins.readFile ./mcp-resilient.py
      );

      serverOpts = {
        options = {
          command = lib.mkOption {
            type = lib.types.str;
            description = "Command to start the MCP server";
          };
          args = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Arguments to pass to the command";
          };
          packages = lib.mkOption {
            type = lib.types.listOf lib.types.package;
            default = [ ];
            description = "Packages to include in the OCI image for this server";
          };
          extraHosts = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Extra --add-host entries for the container (e.g. 'hostname:host-gateway')";
          };
          secretEnvVars = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
            description = "Env vars from sops secrets (key = env var name, value = sops path)";
            example = {
              MY_TOKEN = "path/to/secret";
            };
          };
          envVars = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
            description = "Plain (non-secret) env vars for this server";
          };
          volumes = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Host volume mounts for this server (e.g. '/host/path:/container/path')";
          };
          lazy = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Stop the server after 10 idle minutes and start it again on the next request (mcp-resilient --lazy). Turn off for servers that keep work running between requests.";
          };
        };
      };

      allServers = cfg.servers;
      serverValues = allServers |> lib.attrValues;

      allPackages = serverValues |> lib.concatMap (s: s.packages) |> lib.unique;
      allExtraHosts = serverValues |> lib.concatMap (s: s.extraHosts) |> lib.unique;
      allSecretEnvVars = serverValues |> lib.foldl (a: s: a // s.secretEnvVars) { };
      allEnvVars = serverValues |> lib.foldl (a: s: a // s.envVars) { };

      # The merges above let the last server win when two set the same name
      # (both Slack servers set SLACK_MCP_XOXC_TOKEN). Each server's own vars
      # are also written as MCPENV_<SERVER>__<NAME>, and mcp-resilient
      # --env-prefix puts that server's values back under the plain names.
      # MCPENV_ must match ENV_PREFIX_ROOT in mcp-resilient.py.
      envPrefix = name: "MCPENV_${lib.toUpper (lib.replaceStrings [ "-" "." ] [ "_" "_" ] name)}__";
      allVolumes = serverValues |> lib.concatMap (s: s.volumes) |> lib.unique;

      combinedCACert = pkgs.runCommand "combined-ca-certs" { } ''
        mkdir -p $out/etc/ssl/certs
        cat ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt ${caCertFile} \
          > $out/etc/ssl/certs/ca-bundle.crt
      '';

      proxyServersConfig = pkgs.writeText "mcp-proxy-servers.json" (
        builtins.toJSON {
          mcpServers =
            allServers
            |> lib.mapAttrs (
              # Front every backend with the resilience shim so a single crashing
              # server degrades to empty instead of taking the whole proxy down.
              name: s: {
                command = "${mcp-resilient}/bin/mcp-resilient";
                args = [
                  "--env-prefix"
                  (envPrefix name)
                ]
                ++ lib.optional s.lazy "--lazy"
                ++ [ s.command ]
                ++ s.args;
              }
            );
        }
      );

      mcp-proxy-image = pkgs.dockerTools.buildLayeredImage {
        name = "localhost/mcp-proxy";
        tag = "latest";

        contents = [
          pkgs.mcp-proxy
          pkgs.coreutils
          mcp-resilient
          combinedCACert
        ]
        ++ allPackages;

        extraCommands = ''
          mkdir -p etc
          cp ${proxyServersConfig} etc/mcp-proxy-servers.json
        '';

        config = {
          Cmd = [
            "${pkgs.mcp-proxy}/bin/mcp-proxy"
            "--host"
            "0.0.0.0"
            "--port"
            (containerPort |> toString)
            "--pass-environment"
            # Clients must use /servers/<name>/mcp/ (streamable-http).
            # Stateless = no per-session state, so restarts are invisible.
            "--stateless"
            "--named-server-config"
            "/etc/mcp-proxy-servers.json"
          ];
          ExposedPorts."${containerPort |> toString}/tcp" = { };
          Env = [
            "HOME=/tmp"
            "SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt"
            "NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-bundle.crt"
            # Suppress fastmcp's ASCII server banner on every MCP startup.
            # mcp-proxy --pass-environment propagates these to all child
            # Python MCPs. The two names cover both fastmcp 2.x and 3.x —
            # each variant only honors its own variable.
            "FASTMCP_SHOW_SERVER_BANNER=false"
            "FASTMCP_SHOW_CLI_BANNER=false"
            "FASTMCP_CHECK_FOR_UPDATES=off"
          ];
        };
      };

      envFileContent =
        let
          secretLines =
            allSecretEnvVars
            |> lib.mapAttrsToList (name: sopsPath: "${name}=${config.sops.placeholder.${sopsPath}}");
          plainLines = allEnvVars |> lib.mapAttrsToList (name: value: "${name}=${value}");
          scopedLines =
            allServers
            |> lib.concatMapAttrs (
              server: s:
              lib.mapAttrs' (
                name: sopsPath: lib.nameValuePair "${envPrefix server}${name}" config.sops.placeholder.${sopsPath}
              ) s.secretEnvVars
              // lib.mapAttrs' (name: value: lib.nameValuePair "${envPrefix server}${name}" value) s.envVars
            )
            |> lib.mapAttrsToList (name: value: "${name}=${value}");
        in
        (secretLines ++ plainLines ++ scopedLines) |> lib.concatStringsSep "\n";
    in
    {
      options.services.mcp-proxy = {
        servers = lib.mkOption {
          type = lib.types.attrsOf (lib.types.submodule serverOpts);
          default = { };
          description = "MCP servers to run inside the containerized proxy";
        };
        headerRoutes = lib.mkOption {
          type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
          default = { };
          description = ''
            Virtual servers that pick a backend by the `Account` request header:
            /servers/<route>/ is rewritten to /servers/<server>/ for the matching
            header value. Lets executor hold one integration with one connection
            (header value) per backend. Header values match case-sensitively.
            No header matches no router → 404, rather than a silent default.
          '';
          example = {
            atlassian = {
              delivery = "jira-d";
              product = "jira-p";
            };
          };
        };
      };

      config = {
        # A route named like a real server would catch header-less requests and
        # bring back the silent default headerRoutes exists to prevent.
        assertions = [
          {
            assertion = lib.intersectLists (lib.attrNames cfg.headerRoutes) (lib.attrNames cfg.servers) == [ ];
            message = "services.mcp-proxy.headerRoutes names must not equal a server name";
          }
        ];

        services.local-networking.subdomains = [ subdomain ];

        sops.templates."mcp-proxy-env" = {
          content = envFileContent;
          mode = "0400";
          restartUnits = [ "podman-${subdomain}.service" ];
        };

        virtualisation.oci-containers.containers.${subdomain} = {
          autoStart = true;
          imageFile = mcp-proxy-image;
          image = "localhost/mcp-proxy:latest";
          volumes = allVolumes;
          environmentFiles = [
            config.sops.templates."mcp-proxy-env".path
          ];
          extraOptions = (allExtraHosts |> map (h: "--add-host=${h}")) ++ [
            # workspace-mcp salts its token store with the hostname
            "--hostname=${subdomain}"
          ];
          labels = {
            "traefik.enable" = "true";
            "traefik.http.routers.${subdomain}-secure.entrypoints" = "websecure";
            "traefik.http.routers.${subdomain}-secure.rule" = "Host(`${fullHostName}`)";
            "traefik.http.routers.${subdomain}-secure.tls" = "true";
            "traefik.http.routers.${subdomain}-secure.tls.certResolver" = "cloudflare";
            "traefik.http.routers.${subdomain}-secure.service" = "${subdomain}-svc";
            "traefik.http.services.${subdomain}-svc.loadbalancer.server.port" = containerPort |> toString;
          }
          // lib.concatMapAttrs (
            route: targets:
            lib.concatMapAttrs (
              value: server:
              let
                r = "${subdomain}-${route}-${value}";
              in
              {
                "traefik.http.routers.${r}.entrypoints" = "websecure";
                "traefik.http.routers.${r}.rule" =
                  "Host(`${fullHostName}`) && PathPrefix(`/servers/${route}/`) && Header(`Account`, `${value}`)";
                "traefik.http.routers.${r}.tls" = "true";
                "traefik.http.routers.${r}.tls.certResolver" = "cloudflare";
                "traefik.http.routers.${r}.service" = "${subdomain}-svc";
                "traefik.http.routers.${r}.middlewares" = r;
                "traefik.http.middlewares.${r}.replacepathregex.regex" = "^/servers/${route}/(.*)";
                "traefik.http.middlewares.${r}.replacepathregex.replacement" = "/servers/${server}/$1";
              }
            ) targets
          ) cfg.headerRoutes;
        };
      };
    };
in
{
  flake.modules.nixos.agent-services = module;
}
