# refguard: blocks repo, client and ambiguous references (bare #N, bare SHAs)
# from reaching readers who should not see them. The checker is a checkout at
# ~/Projects/refguard; its policy, which names what it guards, is per machine in
# ~/.config/refguard. Nothing here names it.
#
# Wires the same checker into:
#   * git, through config based hooks (hook.<name>.event), which run beside a
#     repo's own core.hooksPath (husky) instead of replacing it;
#   * Claude Code, through ~/.claude/hooks/refguard, which the managed
#     PreToolUse and SessionStart hooks in modules/claude/managed-settings.json call.
#
# Fails open with a warning while the checkout is missing, so a fresh machine
# (or a new job) can still commit.
{
  flake.modules.homeManager.common =
    { pkgs, ... }:
    let
      refguard = pkgs.writeShellScriptBin "refguard" ''
        src="''${REFGUARD_HOME:-$HOME/Projects/refguard}/bin/refguard.ts"
        if [ ! -f "$src" ]; then
          echo "refguard: $src missing, reference check skipped" >&2
          exit 0
        fi
        export REFGUARD_INTERNAL_CONTEXT="''${REFGUARD_INTERNAL_CONTEXT:-$HOME/Work/.internal/CLAUDE.md}"
        exec ${pkgs.nodejs}/bin/node "$src" "$@"
      '';
    in
    {
      home.packages = [ refguard ];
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
