# The navigator agent doc's tool reference must match the one the locked
# browser-session-mcp input generates from its tool definitions. `just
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
            reference=${inputs.browser-session-mcp}/plugin/agents/tool-reference.md
            # Between the markers, after the blank line that opens the block.
            ${pkgs.gawk}/bin/awk '/<!-- tools:end -->/{f=0} f; /<!-- tools:start/{f=1}' "$doc" \
              | ${pkgs.gnused}/bin/sed '1{/^$/d}' > got
            if ! ${pkgs.diffutils}/bin/diff -u "$reference" got; then
              echo "The agent doc's tool reference is stale; run: just agent-doc"
              exit 1
            fi
            touch $out
          '';
    };
}
