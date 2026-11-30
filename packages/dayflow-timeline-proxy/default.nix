{ writers }:
# Sits between Dayflow and the Claude CLI on its timeline calls (see
# proxy.py): the model writes only new detail lines, the stored ones are put
# back, and the call runs at low effort. The claude wrapper in
# modules/claude/claude.nix hands it calls named dayflow-timeline on darwin.
writers.writePython3Bin "dayflow-timeline-proxy" { flakeIgnore = [ "E501" ]; } (
  builtins.readFile ./proxy.py
)
