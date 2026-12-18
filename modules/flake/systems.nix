# Build systems and debug toggle.
{ inputs, ... }:
{
  debug = true;
  # aarch64-linux is nox-vm's alone; the rest come from the `systems` input.
  systems = import inputs.systems ++ [ "aarch64-linux" ];
}
