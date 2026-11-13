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
        MinMemAlloc = 1024;
        MaxMemAlloc = 8192;
      };
    };
  };
}
