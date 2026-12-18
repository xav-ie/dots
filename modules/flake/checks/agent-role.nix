# agent-state, agent-role-guard and agent-host end to end against a fake
# R2/Cloudflare and a local restic repo (modules/nixos/agent-role/tests).
{ inputs, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      checks = lib.optionalAttrs pkgs.stdenv.isLinux {
        agent-role =
          pkgs.runCommandLocal "agent-role-check"
            {
              nativeBuildInputs = [
                pkgs.curl
                pkgs.jq
                pkgs.python3
                pkgs.restic
                pkgs.util-linux
              ];
            } # sh
            ''
              export HOME=$TMPDIR
              bash ${inputs.self}/modules/nixos/agent-role/tests/test.sh \
                ${inputs.self}/modules/nixos/agent-role ${inputs.self}/packages/agent-host
              touch $out
            '';
      };
    };
}
