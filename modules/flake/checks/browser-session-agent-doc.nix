# The navigator agent doc's shared guide (prose and generated tool reference)
# must match the one the locked browser-session-mcp input publishes. `just
# agent-doc` refreshes it (and `just update` runs that).
{ inputs, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      checks.browser-session-agent-doc =
        pkgs.runCommandLocal "browser-session-agent-doc-check" { } # sh
          ''
            doc=${inputs.self}/modules/claude/agents/browser-session-navigator.md
            guide=${inputs.browser-session-mcp}/plugin/agents/navigator-guide.md
            # Between the markers, inside the blank lines that set it off.
            ${pkgs.gawk}/bin/awk '/<!-- guide:end -->/{f=0} f; /<!-- guide:start/{f=1}' "$doc" \
              | ${pkgs.gnused}/bin/sed -e '1{/^$/d}' -e '$!b' -e '/^$/d' > got
            if ! ${pkgs.diffutils}/bin/diff -u "$guide" got; then
              echo "The agent doc's shared guide is stale; run: just agent-doc"
              exit 1
            fi
            touch $out
          '';
    };
}
