# Injects the personal commit-signing identity as a `gpgKeys` module arg,
# shared by gpg, git and jujutsu. The work identity is not here: it comes from
# sops, see git/work-identity in modules/_lib/sops-common.nix.
{
  flake.modules.homeManager.common = {
    _module.args.gpgKeys = {
      personal = {
        email = "github@xav.ie";
        id = "5B9134A9E7E7F965";
      };
    };
  };
}
