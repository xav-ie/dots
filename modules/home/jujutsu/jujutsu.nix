{
  flake.modules.homeManager.common =
    {
      config,
      gpgKeys,
      osConfig,
      pkgs,
      ...
    }:
    let
      delta-jj = pkgs.writeNuApplication {
        name = "delta-jj";
        runtimeInputs = [ pkgs.delta ];
        text = ./delta-jj.nu |> builtins.readFile;
      };
    in
    {
      config = {
        programs.jjui = {
          enable = true;
        };

        # The ~/Work scope (address and signing key) comes from sops
        # (jj/work-identity.toml in modules/_lib/sops-common.nix) so it stays
        # out of this repo. jj loads conf.d/*.toml after config.toml.
        # NB: --when.repositories only applies inside an active jj repo.
        xdg.configFile."jj/conf.d/work-identity.toml".source =
          config.lib.file.mkOutOfStoreSymlink
            osConfig.sops.templates."jj/work-identity.toml".path;

        programs.jujutsu = {
          enable = true;
          settings = {
            "$schema" = "https://jj-vcs.github.io/jj/latest/config-schema.json";
            # https://jj-vcs.github.io/jj/latest/config/#commit-signing
            signing = {
              behavior = "own";
              backend = "gpg";
              key = gpgKeys.personal.id;
            };
            ui = {
              show-cryptographic-signatures = true;

              diff-formatter = "${delta-jj}/bin/delta-jj";
            };
            user = {
              name = "Xavier Ruiz";
              inherit (gpgKeys.personal) email;
            };

            # TODO:
            # - pager
            # - diff editor
            # - rebase stuff
          };
        };
      };
    };
}
