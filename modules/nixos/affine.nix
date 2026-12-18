# AFFiNE: self-hosted docs, whiteboards and databases for a handful of users.
#
# One quadlet pod: postgres (pgvector) and redis bound to the pod's loopback,
# a oneshot that runs AFFiNE's predeploy (prisma + data migrations, and the
# signing key in config/private.key on first boot), and the server. Traefik
# reaches the server on the podman bridge via its docker labels; nothing is
# published on a host port.
#
# Ingress is the Cloudflare tunnel (https://localhost:443, origin server name
# = the hostname) with an Access application covering the whole hostname, so
# only the people in its policy reach the server at all. Sign-in is AFFiNE's
# OIDC provider pointed at an Access "SaaS (OIDC)" application: Access is the
# only identity, accounts appear on first sign-in, and password signup stays
# off. Its redirect URL is https://<host>/oauth/callback.
#
# The free self-hosted plan allows 10 members per workspace.
#
# The server runs the upstream image with its web bundle replaced by the one
# built from the dots fork (inputs.affine, branch dots/<version>), which adds
# database relation properties. A quadlet .build unit layers the bundle over
# the upstream image pinned by digest; admin/ and mobile/ stay as shipped.
#
# Secrets (sops secrets/main.yaml), all from the Access OIDC application:
#   affine:
#     oidc_client_id:     <client id>
#     oidc_client_secret: <client secret>
#     oidc_issuer:        https://<team>.cloudflareaccess.com/cdn-cgi/access/sso/oidc/<client id>
#
# Backup: nightly restic to an R2 bucket. It takes a pg_dump of the database
# (the raw postgres dir is never consistent mid-write) plus storage/ (blobs)
# and config/ (the signing key; without it every session and link breaks),
# encrypted by restic. Its secrets, under affine/backup in the same file:
#     repository:        s3:https://<account id>.r2.cloudflarestorage.com/<bucket>
#     access_key_id:     <R2 API token access key id>
#     secret_access_key: <R2 API token secret access key>
#     password:          <restic repository password; also in the password manager>
#
# Restore: stop affine.service, `sudo restic-affine restore latest --target /`
# puts storage/, config/ and the dump back under /var/lib/affine, then
#   sudo podman exec -i affine-postgres pg_restore -U affine -d affine --clean --if-exists < /var/lib/affine/backup/affine.dump
# and start affine.service.
let
  module =
    {
      config,
      inputs,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.services.local-networking) baseDomain;
      inherit (config.virtualisation.quadlet) builds pods;
      subdomain = "affine";
      hostName = "${subdomain}.${baseDomain}";
      dataDir = "/var/lib/affine";
      placeholder = config.sops.placeholder;

      # The server image and the web bundle must come from the same release.
      version = "0.27.4";
      # Index digest of ghcr.io/toeverything/affine:${version}.
      upstreamDigest = "sha256:b649f5ce2384ffdf13c23bccf81d759e15973d59d0b0058af65d895a84373099";
      web =
        let
          # Static files, built only for x86_64-linux by the fork; an aarch64
          # host takes the same output.
          bundle = inputs.affine.packages.x86_64-linux.web;
        in
        assert lib.assertMsg (
          bundle.version == version
        ) "inputs.affine builds web ${bundle.version}, but the server image is ${version}";
        bundle;
      # The build context is the bundle itself, so it is not copied again.
      containerfile = pkgs.writeText "affine-Containerfile" ''
        FROM ghcr.io/toeverything/affine:${version}@${upstreamDigest}
        COPY . /app/static/
      '';
      image = builds.${subdomain}.ref;
      # Started and stopped with the rest of the agent role (agent-role.nix).
      roleTarget = "agent-role.target";

      # The pod resolves `localhost` to ::1 while these services bind IPv4, so
      # every in-pod address is spelled 127.0.0.1.
      appEnv = {
        AFFINE_SERVER_EXTERNAL_URL = "https://${hostName}";
        AFFINE_SERVER_HOST = hostName;
        AFFINE_SERVER_HTTPS = "true";
        DATABASE_URL = "postgresql://affine@127.0.0.1:5432/affine";
        DEPLOYMENT_TYPE = "selfhosted";
        REDIS_SERVER_HOST = "127.0.0.1";
      };
      appVolumes = [
        "${dataDir}/config:/root/.affine/config"
        "${dataDir}/storage:/root/.affine/storage"
        "${config.sops.templates."affine-config.json".path}:/root/.affine/config/config.json:ro"
      ];
      # The server needs no capabilities: it listens on 3010 and writes only to
      # its root-owned volumes.
      appHardening = {
        dropCapabilities = [ "ALL" ];
        noNewPrivileges = true;
      };
    in
    {
      services.local-networking.subdomains = [ subdomain ];

      sops.secrets = {
        "affine/backup/access_key_id" = { };
        "affine/backup/password" = { };
        "affine/backup/repository" = { };
        "affine/backup/secret_access_key" = { };
        "affine/oidc_client_id" = { };
        "affine/oidc_client_secret" = { };
        "affine/oidc_issuer" = { };
      };

      sops.templates."affine-config.json" = {
        mode = "0440";
        content = builtins.toJSON {
          auth = {
            allowSignup = false;
            allowSignupForOauth = true;
            # The invite anti-abuse quota sees a seat limit of 0 on this
            # self-hosted server and rejects every invite. Shadow mode only
            # logs its decisions; the plan's member limit still applies, and
            # Access already limits who can sign in.
            inviteQuotaShadowMode = true;
          };
          oauth."providers.oidc" = {
            args.scope = "openid email profile";
            clientId = placeholder."affine/oidc_client_id";
            clientSecret = placeholder."affine/oidc_client_secret";
            issuer = placeholder."affine/oidc_issuer";
          };
          server.name = "AFFiNE";
        };
        restartUnits = [ "affine.service" ];
      };

      sops.templates."affine-backup.env".content = ''
        AWS_ACCESS_KEY_ID=${placeholder."affine/backup/access_key_id"}
        AWS_SECRET_ACCESS_KEY=${placeholder."affine/backup/secret_access_key"}
      '';

      services.restic.backups.${subdomain} = {
        environmentFile = config.sops.templates."affine-backup.env".path;
        initialize = true;
        passwordFile = config.sops.secrets."affine/backup/password".path;
        paths = [
          "${dataDir}/backup"
          "${dataDir}/config"
          "${dataDir}/storage"
        ];
        pruneOpts = [
          "--keep-daily 7"
          "--keep-weekly 5"
          "--keep-monthly 12"
        ];
        repositoryFile = config.sops.secrets."affine/backup/repository".path;
        timerConfig = {
          OnCalendar = "04:00";
          Persistent = true;
          RandomizedDelaySec = "30m";
        };
        # Written whole, then renamed, so a failed dump never replaces the
        # last good one.
        backupPrepareCommand = ''
          set -euo pipefail
          ${lib.getExe config.virtualisation.podman.package} exec affine-postgres \
            pg_dump -U affine -Fc affine > ${dataDir}/backup/affine.dump.tmp
          mv -f ${dataDir}/backup/affine.dump.tmp ${dataDir}/backup/affine.dump
        '';
      };

      systemd.tmpfiles.rules = [
        "d ${dataDir} 0755 root root -"
        "d ${dataDir}/backup 0700 root root -"
        "d ${dataDir}/config 0700 root root -"
        # uid/gid 999 is postgres in pgvector/pgvector (Debian) and redis in
        # the official redis image.
        "d ${dataDir}/postgres 0700 999 999 -"
        "d ${dataDir}/redis 0700 999 999 -"
        "d ${dataDir}/storage 0700 root root -"
      ];

      # The container unit only names the build, so a new bundle alone would
      # rebuild the image without restarting the server onto it.
      systemd.services.${subdomain}.restartTriggers = [ web ];

      virtualisation.quadlet = {
        builds.${subdomain} = {
          buildConfig = {
            file = "${containerfile}";
            workdir = "${web}";
            tag = "localhost/affine:${version}-dots";
          };
          autoStart = roleTarget;
          unitConfig.PartOf = [ roleTarget ];
        };

        pods."${subdomain}-pod" = {
          podConfig = { };
          autoStart = roleTarget;
          unitConfig.PartOf = [ roleTarget ];
        };

        containers = {
          "${subdomain}-postgres" = {
            containerConfig = {
              # The database was created under trixie's glibc 2.41 collation; bookworm builds mismatch it.
              image = "docker.io/pgvector/pgvector:pg16-trixie@sha256:e6d8e5e37ceb25639628e11ca011b90ff6f2b7beb9c2698b2575f3b0038a4c30";
              pod = pods."${subdomain}-pod".ref;
              # Loopback only, so trust auth admits nothing outside the pod.
              exec = [
                "postgres"
                "-c"
                "listen_addresses=127.0.0.1"
              ];
              environments = {
                POSTGRES_DB = "affine";
                POSTGRES_HOST_AUTH_METHOD = "trust";
                POSTGRES_INITDB_ARGS = "--data-checksums";
                POSTGRES_USER = "affine";
              };
              volumes = [ "${dataDir}/postgres:/var/lib/postgresql/data" ];
            };
            serviceConfig.Restart = "always";
            autoStart = roleTarget;
            unitConfig.PartOf = [ roleTarget ];
          };

          "${subdomain}-redis" = {
            containerConfig = {
              image = "docker.io/library/redis:7.2";
              pod = pods."${subdomain}-pod".ref;
              exec = [
                "redis-server"
                "--bind"
                "127.0.0.1"
              ];
              volumes = [ "${dataDir}/redis:/data" ];
            };
            serviceConfig.Restart = "always";
            autoStart = roleTarget;
            unitConfig.PartOf = [ roleTarget ];
          };

          # Runs on every start, as upstream's compose does: migrations are
          # idempotent and an image bump needs them before the server starts.
          # Waits for postgres' TCP listener, which only opens once initdb's
          # temporary socket-only server has handed over. Node rather than a
          # shell loop: systemd would expand shell `$` variables in ExecStart.
          "${subdomain}-migrate" = {
            containerConfig = appHardening // {
              inherit image;
              pod = pods."${subdomain}-pod".ref;
              environments = appEnv;
              exec = [
                "node"
                "-e"
                ''
                  const net = require("net");
                  const { execFileSync } = require("child_process");
                  const up = (port) => new Promise((ok) => {
                    const s = net.connect(port, "127.0.0.1");
                    s.on("connect", () => { s.destroy(); ok(true); });
                    s.on("error", () => ok(false));
                  });
                  (async () => {
                    for (const port of [5432, 6379]) {
                      while (!(await up(port))) await new Promise((r) => setTimeout(r, 1000));
                    }
                    execFileSync("node", ["./scripts/self-host-predeploy.js"], { stdio: "inherit" });
                  })();
                ''
              ];
              volumes = appVolumes;
            };
            serviceConfig = {
              # quadlet-nix defaults Restart=always, which systemd rejects on a
              # oneshot.
              Restart = "on-failure";
              RestartSec = 5;
              RemainAfterExit = true;
              TimeoutStartSec = "10min";
              Type = "oneshot";
            };
            autoStart = roleTarget;
            unitConfig = {
              PartOf = [ roleTarget ];
              After = [
                "${subdomain}-postgres.service"
                "${subdomain}-redis.service"
              ];
              Requires = [
                "${subdomain}-postgres.service"
                "${subdomain}-redis.service"
              ];
            };
          };

          ${subdomain} = {
            containerConfig = appHardening // {
              inherit image;
              pod = pods."${subdomain}-pod".ref;
              environments = appEnv;
              volumes = appVolumes;
              labels = {
                "traefik.enable" = "true";
                "traefik.http.routers.${subdomain}-secure.entrypoints" = "websecure";
                "traefik.http.routers.${subdomain}-secure.rule" = "Host(`${hostName}`)";
                "traefik.http.routers.${subdomain}-secure.service" = "${subdomain}-svc";
                "traefik.http.routers.${subdomain}-secure.tls" = "true";
                "traefik.http.routers.${subdomain}-secure.tls.certResolver" = "cloudflare";
                "traefik.http.services.${subdomain}-svc.loadbalancer.server.port" = "3010";
              };
            };
            serviceConfig.Restart = "always";
            autoStart = roleTarget;
            unitConfig = {
              PartOf = [ roleTarget ];
              After = [ "${subdomain}-migrate.service" ];
              Requires = [ "${subdomain}-migrate.service" ];
            };
          };
        };
      };
    };
in
{
  flake.modules.nixos.agent-services = module;
}
