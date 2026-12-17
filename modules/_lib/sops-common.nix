{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = {
    environment = {
      # Changing this does not immediately update all shells.
      variables.SOPS_AGE_KEY_FILE = config.sops.age.keyFile;
      systemPackages = [ pkgs.sops ];
    };

    # Preserve SOPS_AGE_KEY_FILE when using sudo
    security.sudo.extraConfig = ''
      Defaults env_keep += "SOPS_AGE_KEY_FILE"
    '';

    sops = {
      defaultSopsFile = ../../secrets/main.yaml;
      # TODO: what does not adding to the cache do?
      # # The quoting prevents this from being added to the cache 🙈
      # defaultSopsFile = "/home/x/Projects/secrets/main.yaml";
      # # It is okay for this to not be in the store..., although I can't find
      # # the consequences of doing this
      # validateSopsFiles = !builtins.isString config.sops.defaultSopsFile;
      age = {
        # Do not auto-derive from ssh key, please.
        generateKey = false;
        keyFile = "/etc/age/keys.txt";
      };

      secrets."git/allowed_signers" = {
        owner = config.defaultUser;
        mode = "0444";
      };

      # Commit identity (address and signing key) for repos under ~/Work, so
      # changing jobs only touches sops. git includes it from config.work
      # (modules/home/git.nix), jj loads it from conf.d
      # (modules/home/jujutsu/jujutsu.nix) and gpg-unlock reads the key from
      # the git file (modules/home/gpg.nix).
      secrets."work/email" = { };
      secrets."work/signing-key" = { };
      templates."git/work-identity" = {
        owner = config.defaultUser;
        mode = "0400";
        content = ''
          [user]
            email = ${config.sops.placeholder."work/email"}
            signingKey = ${config.sops.placeholder."work/signing-key"}
        '';
      };
      templates."jj/work-identity.toml" = {
        owner = config.defaultUser;
        mode = "0400";
        content = ''
          [["--scope"]]
          "--when".repositories = ["~/Work/"]
          user.email = "${config.sops.placeholder."work/email"}"
          signing.key = "${config.sops.placeholder."work/signing-key"}"
        '';
      };

      # Slack MCP Server tokens (stealth mode)
      secrets."slack/xoxc_token" = {
        owner = config.defaultUser;
        mode = "0400";
      };
      secrets."slack/xoxd_token" = {
        owner = config.defaultUser;
        mode = "0400";
      };
      secrets."slack-b/xoxc_token" = {
        owner = config.defaultUser;
        mode = "0400";
      };
      secrets."slack-b/xoxd_token" = {
        owner = config.defaultUser;
        mode = "0400";
      };

      # Discord web user token
      # See: https://discordpy-self.readthedocs.io/en/latest/authenticating.html
      # For how to obtain
      secrets."discord/user_token" = {
        owner = config.defaultUser;
        mode = "0400";
      };

      # Google OAuth client (own GCP project, Tag Manager API enabled) plus a
      # refresh token for it — the self-hosted GTM MCP server trades the refresh
      # token for access tokens itself, so there is no browser flow at runtime.
      secrets."gtm/client_id" = {
        owner = config.defaultUser;
        mode = "0400";
      };
      secrets."gtm/client_secret" = {
        owner = config.defaultUser;
        mode = "0400";
      };
      secrets."gtm/refresh_token" = {
        owner = config.defaultUser;
        mode = "0400";
      };

      # Proton Mail Bridge SMTP creds (protonmail-mcp). Username is the Proton
      # address; password is Bridge's generated SMTP password, not the login one.
      secrets."proton/smtp_username" = {
        owner = config.defaultUser;
        mode = "0400";
      };
      secrets."proton/smtp_password" = {
        owner = config.defaultUser;
        mode = "0400";
      };

      # Jira/Confluence API token auth (mcp-atlassian)
      secrets."jira/email" = {
        owner = config.defaultUser;
        mode = "0400";
      };
      secrets."jira/api_token" = {
        owner = config.defaultUser;
        mode = "0400";
      };
      secrets."jira/dts_url" = {
        owner = config.defaultUser;
        mode = "0400";
      };
      secrets."jira/pts_url" = {
        owner = config.defaultUser;
        mode = "0400";
      };

      # Interactive-shell environment variables (formerly ~/.env), stored as a
      # single opaque multi-line dotenv blob so the variable *names* stay
      # encrypted too — sops leaves YAML keys in cleartext, so one secret per
      # var would leak the names. Decrypted to /run/secrets/shell-env (tmpfs);
      # zsh sources it under `set -a`, nushell loads it via `from env`.
      secrets."shell-env" = {
        owner = config.defaultUser;
        mode = "0400";
      };

      # Editor AI provider keys, dotenv like shell-env. On Linux only root reads it,
      # handing it to the ai-broker service (modules/nixos/ai-broker.nix), so the
      # user's shells skip it. darwin has no broker yet, so there the shells
      # source it as before.
      secrets."ai-broker-env" =
        if pkgs.stdenv.hostPlatform.isDarwin then
          {
            owner = config.defaultUser;
            mode = "0400";
          }
        else
          {
            mode = "0400";
            restartUnits = [ "ai-broker.service" ];
          };

      # Upstream account credentials (dotenv) for the private edit-broker
      # service (modules/{nixos,darwin}/edit-broker.nix). Root 0400: only the
      # service's start reads it, never the user's shells. Refresh with
      # `just edit-broker-signin`.
      secrets."edit-broker-env" = {
        mode = "0400";
      }
      // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        restartUnits = [ "edit-broker.service" ];
      };

      # Firefox per-profile link router rules (packages/firefox-router). One
      # opaque JSON blob because the match list names private clients; keeping
      # it in sops (not a committed rules.nix) keeps those out of the repo and
      # the world-readable Nix store. Decrypts to /run/secrets/firefox-router/rules.
      secrets."firefox-router/rules" = {
        owner = config.defaultUser;
        mode = "0400";
      };

      # osgrep indexing allowlist, {folders, worktrees, extraIgnore} as one
      # opaque JSON blob because the repo paths name private work projects.
      # packages/osgrep-indexed reads it at runtime via OSGREP_INDEX_CONFIG.
      secrets."osgrep/config" = {
        owner = config.defaultUser;
        mode = "0400";
      };

    };

    # Ensure that no one may read my key file
    system.activationScripts.preActivation =
      let
        rootGroup = if pkgs.stdenv.hostPlatform.isLinux then "root" else "wheel";
      in
      {
        text = # sh
          ''
            mkdir -p "${builtins.dirOf config.sops.age.keyFile}" || true
            touch ${config.sops.age.keyFile}
            chown -R root:${rootGroup} "${config.sops.age.keyFile}"
            chmod 0640 "${config.sops.age.keyFile}"
          '';
      };
  };
}
