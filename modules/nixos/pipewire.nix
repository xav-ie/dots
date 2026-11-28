{
  flake.modules.nixos.linux = {
    config = {
      security.rtkit.enable = true;

      services.pipewire = {
        enable = true;
        alsa.enable = true;
        alsa.support32Bit = true;
        pulse.enable = true;
        jack.enable = true;
      };

      # System users such as greetd's greeter get a user manager too, but no
      # sound, and wireplumber can't save state in their /var/empty home.
      systemd.user =
        let
          humansOnly.unitConfig.ConditionUser = "!@system";
        in
        {
          services = {
            pipewire = humansOnly;
            pipewire-pulse = humansOnly;
            wireplumber = humansOnly;
          };
          sockets = {
            pipewire = humansOnly;
            pipewire-pulse = humansOnly;
          };
        };
    };
  };
}
