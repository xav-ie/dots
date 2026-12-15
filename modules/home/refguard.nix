# refguard: blocks repo, client and ambiguous references (bare #N, bare SHAs)
# from reaching readers who should not see them. The checker is a checkout at
# ~/Projects/refguard; its policy, which names what it guards, is per machine in
# ~/.config/refguard. Nothing here names it.
#
# Wires the same checker into:
#   * git, through config based hooks (hook.<name>.event), which run beside a
#     repo's own core.hooksPath (husky) instead of replacing it;
#   * Claude Code, through ~/.claude/hooks/refguard, which the managed
#     PreToolUse and SessionStart hooks in modules/claude/managed-settings.json call;
#   * gh, on a host running the refguard proxy (services.refguard-proxy.host), by
#     wrapping it to send its API calls through the proxy. That covers gh however
#     it is run (scripts, other agents, by hand), not only what the Claude hook sees.
#     It fails closed: with the proxy down, gh cannot reach GitHub.
#   * Claude Code's Bash commands, on the same hosts: the SessionStart hook writes
#     HTTPS_PROXY and the proxy's CA into $CLAUDE_ENV_FILE, so curl, scripts and
#     any token an agent finds reach GitHub, Slack, Jira and Google only through the
#     proxy. Other hosts pass through it untouched; Claude's own connection is direct.
#
# Fails open with a warning while the checkout is missing, so a fresh machine
# (or a new job) can still commit.
{
  flake.modules.homeManager.common =
    {
      lib,
      osConfig,
      pkgs,
      ...
    }:
    let
      proxy = osConfig.services.refguard-proxy.host or null;
      refguard = pkgs.writeShellScriptBin "refguard" ''
        src="''${REFGUARD_HOME:-$HOME/Projects/refguard}/bin/refguard.ts"
        if [ ! -f "$src" ]; then
          echo "refguard: $src missing, reference check skipped" >&2
          exit 0
        fi
        export REFGUARD_INTERNAL_CONTEXT="''${REFGUARD_INTERNAL_CONTEXT:-$HOME/Work/.internal/CLAUDE.md}"
        ${lib.optionalString (proxy != null) ''
          export REFGUARD_SHELL_PROXY=${proxy.proxyUrl}
          export REFGUARD_SHELL_CA=${proxy.ca}
          export REFGUARD_SHELL_BUNDLE=${proxy.bundle}
        ''}
        exec ${pkgs.nodejs}/bin/node "$src" "$@"
      '';
    in
    {
      home.packages = [ refguard ];

      programs.gh.package = lib.mkIf (proxy != null) (
        pkgs.symlinkJoin {
          name = "gh-refguard";
          paths = [ pkgs.gh ];
          nativeBuildInputs = [ pkgs.makeWrapper ];
          postBuild = ''
            wrapProgram $out/bin/gh \
              --set HTTPS_PROXY ${proxy.proxyUrl} \
              --set SSL_CERT_FILE ${proxy.bundle}
          '';
          inherit (pkgs.gh) meta;
        }
      );
      home.file.".claude/hooks/refguard".source = "${refguard}/bin/refguard";

      programs.git.settings.hook = {
        refguard-commit-msg = {
          event = "commit-msg";
          command = "${refguard}/bin/refguard git-hook commit-msg";
        };
        refguard-pre-push = {
          event = "pre-push";
          command = "${refguard}/bin/refguard git-hook pre-push";
        };
      };
    };
}
