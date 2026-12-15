{ inputs, ... }:
{
  flake.modules.nixos.praesidium =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      dashboardDir = "/var/lib/home-dashboard";
      packagesDir = "/var/lib/hass-packages";
      integrationsDir = "/var/lib/hass-integrations";
      pkgs-hass = import inputs.nixpkgs-hass { inherit (pkgs.stdenv.hostPlatform) system; };
      home-assistant-custom = pkgs-hass.home-assistant.override {
        # ZHA's radio thread survives a setup cancelled mid-connect, and the
        # interpreter waited on it at exit, so stopping Home Assistant within
        # seconds of a start hung until systemd killed it 90 s later.
        packageOverrides = _: super: {
          bellows = super.bellows.overridePythonAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./bellows-daemon-thread.patch ];
          });
        };
        extraPackages =
          ps: with ps; [
            getmac
            spotifyaio
            govee-ble
          ];
      };
    in
    {
      options = {
        services.home-assistant.mediaDir = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          description = "The directory where media is stored";
          example = "/media";
          default = null;
        };
        services.home-assistant.subdomain = lib.mkOption {
          type = lib.types.str;
          description = "The subdomain for Home Assistant";
          example = "hass";
          default = "hass";
        };
      };

      config = {
        services.local-networking.proxies.home-assistant = {
          inherit (config.services.home-assistant) subdomain;
          port = 8123;
        };

        services = {
          home-assistant = {
            enable = true;
            package = home-assistant-custom;
            mediaDir = "/media/hass";
            # Per-segment colors, gradients and effects for the Aqara T1 strip over ZHA.
            customComponents = [
              (pkgs-hass.buildHomeAssistantComponent rec {
                owner = "absent42";
                domain = "aqara_advanced_lighting";
                version = "1.3.6";
                src = pkgs.fetchFromGitHub {
                  owner = "absent42";
                  repo = "Aqara-Advanced-Lighting";
                  tag = "v${version}";
                  hash = "sha256-Q4W0TXNbEY+uxwnzFbg/AhuvsW1NCSEC9oGhlEt1Nqo=";
                };
              })
              (pkgs-hass.buildHomeAssistantComponent rec {
                owner = "amosyuen";
                domain = "tplink_deco";
                version = "3.15.3";
                src = pkgs.fetchFromGitHub {
                  owner = "amosyuen";
                  repo = "ha-tplink-deco";
                  tag = "v${version}";
                  hash = "sha256-MNRFolbMx7o1jwmA9q0//JWLyEqClDozLbBGXmSS9F0=";
                };
                dependencies = [ home-assistant-custom.python3Packages.pycryptodome ];
              })
            ];
            customLovelaceModules = [ pkgs.home-assistant-custom-lovelace-modules.apexcharts-card ];

            config = {
              # You first need to make sure there is at least empty
              # automations.yaml in /var/lib/hass or this will not work. Same goes
              # for scripts.yaml, scenes.yaml and groups.yaml
              # Please see ../systemd.nix
              "automation ui" = "!include automations.yaml";
              "scene ui" = "!include scenes.yaml";
              "script ui" = "!include scripts.yaml";
              "group ui" = "!include groups.yaml";

              default_config = { };

              recorder.purge_keep_days = 365;

              # Custom dashboard from the home-dashboard repo; loader.js never
              # changes and imports the current dashboard past HA's caching.
              # HA caches /local responses for a month, 404s included, so bump
              # v if a client ever cached a missing loader.
              panel_custom = [
                {
                  name = "home-dashboard-panel";
                  url_path = "home-dashboard";
                  sidebar_title = "Home";
                  sidebar_icon = "mdi:view-dashboard-variant";
                  module_url = "/local/home-dashboard/loader.js?v=1";
                }
              ];

              # The home-dashboard repo's cards (calendar, tasks), loaded on
              # every page since customLovelaceModules owns the dashboard
              # resource list.
              frontend.extra_module_url = [ "/local/home-dashboard/cards.js?v=1" ];

              # Google Tasks with subtasks for the tasks card, from the
              # home-dashboard repo's custom_components.
              tasks_tree = { };

              http = {
                use_x_forwarded_for = true;
                trusted_proxies = [
                  "127.0.0.1"
                  "::1"
                ];
              };

              homeassistant =
                let
                  inherit (config.services.home-assistant) mediaDir;
                  isDefined = x: x != null;
                in
                {
                  temperature_unit = "C";
                  # Any core key (time_zone, latitude, ...) in YAML locks the
                  # home location and zone in the UI, so leave them to the UI.
                  time_zone = null;
                  media_dirs = lib.attrsets.optionalAttrs (isDefined mediaDir) { media = mediaDir; };
                  allowlist_external_dirs = lib.lists.optional (isDefined mediaDir) mediaDir;
                  # Personal YAML the UI cannot hold, deployed from the
                  # home-dashboard repo to packagesDir.
                  packages = "!include_dir_named packages";
                };
            };

            extraComponents =
              # default config
              [
                "assist_pipeline"
                "backup"
                "bluetooth"
                "cloud"
                "config"
                "conversation"
                "dhcp"
                "energy"
                "go2rtc"
                "history"
                "homeassistant_alerts"
                "image_upload"
                "logbook"
                "media_source"
                "mobile_app"
                "my"
                "ssdp"
                "stream"
                "sun"
                "usb"
                "webhook"
                "zeroconf"
              ]
              # my additions
              ++ [
                "apple_tv"
                "esphome"
                "google"
                "google_drive"
                "google_health"
                "google_tasks"
                "govee_light_local"
                # Connect ZBT-1 dongle (Zigbee/Thread radio + firmware updates)
                "homeassistant_sky_connect"
                "homekit"
                "homekit_controller"
                # Recommended for fast zlib compression
                # https://www.home-assistant.io/integrations/isal
                "isal"
                "matter"
                "mcp_server"
                "met"
                "music_assistant"
                "thread"
                "tplink"
                "wyoming"
                "xiaomi_aqara"
                "yolink"
                "zha"
              ];
          };

          matterjs-server.enable = true;
        };

        systemd = {
          # fix bug in ha not creating these files...
          tmpfiles.rules =
            let
              hassDir = config.services.home-assistant.configDir;
              inherit (config.services.home-assistant) mediaDir;
              isDefined = x: x != null;
            in
            lib.lists.optionals config.services.home-assistant.enable [
              "f ${hassDir}/automations.yaml 0755 hass hass"
              "f ${hassDir}/scenes.yaml      0755 hass hass"
              "f ${hassDir}/scripts.yaml     0755 hass hass"
              # "d /var/lib/hass/backups 0750 hass hass"
              # The home dashboard panel's files, personal YAML packages and
              # custom integrations, deployed straight from the home-dashboard
              # repo so edits need no rebuild; the hass dir links to them
              # because it is private to hass.
              "d ${dashboardDir} 0755 ${config.defaultUser} users"
              "d ${hassDir}/www 0755 hass hass"
              "L+ ${hassDir}/www/home-dashboard - - - - ${dashboardDir}"
              "d ${packagesDir} 0755 ${config.defaultUser} users"
              "L+ ${hassDir}/packages - - - - ${packagesDir}"
              "d ${integrationsDir} 0755 ${config.defaultUser} users"
              "d ${hassDir}/custom_components 0755 hass hass"
              "L+ ${hassDir}/custom_components/tasks_tree - - - - ${integrationsDir}/tasks_tree"
            ]
            # blegh... I guess this is how we must configure media dir
            ++ lib.lists.optional (isDefined mediaDir) "d ${mediaDir} 0750 hass hass";
        };

      };
    };
}
