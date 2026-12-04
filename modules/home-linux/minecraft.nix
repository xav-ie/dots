{
  flake.modules.homeManager.linux = {
    programs.prismlauncher = {
      enable = true;
      settings = {
        Language = "en_US";
        ApplicationTheme = "system";
        IconTheme = "pe_colored";
        IgnoreJavaWizard = true;
        AutomaticJavaSwitch = true;
        # SDL inhibits the screensaver for as long as the game window is open, even idle in a menu,
        # which kept hypridle from ever locking. Keyboard and mouse input still keep the screen awake.
        # Prism stores Env as JSON in a Qt INI string, so it is quoted and escaped the way QSettings writes it.
        Env = ''"{\"SDL_VIDEO_ALLOW_SCREENSAVER\":\"1\"}"'';
        MinMemAlloc = 1024;
        MaxMemAlloc = 8192;
        # Render on the 3060 Ti through PRIME offload; the desktop runs on the iGPU.
        UseDiscreteGpu = true;
      };
    };
  };
}
