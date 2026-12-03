{
  # Desktop voice satellite: wake word on the default PipeWire mic, replies and
  # timer alarms on the default speakers. Home Assistant adds it through the
  # ESPHome integration at 127.0.0.1:6053.
  flake.modules.nixos.praesidium =
    { config, pkgs, ... }:
    let
      # openWakeWord "Computah" v5 (github.com/xav-ie/computah-wakeword, published
      # at huggingface.co/xav-ie/computah, CC BY 4.0): no false wakes in 24 h of
      # benchmark audio at its manifest's 0.95 cutoff, none on "computer", and
      # 14 of 16 real held-out takes caught.
      computahFile =
        name: hash:
        pkgs.fetchurl {
          url = "https://huggingface.co/xav-ie/computah/resolve/7cf2661a6d336b3a5d82b314d847253715bcd99c/model/${name}";
          inherit hash;
        };
      # The satellite names the model after its .tflite and the active wake
      # word after its .json; the two must match or it is dropped.
      computah = pkgs.runCommand "wake-word-computah" { } ''
        mkdir $out
        cp ${computahFile "computah.tflite" "sha256-4zyjxHExpzFO2G//ZEcN4e0Vi23S/5ptUgoAu81pa+I="} $out/computah.tflite
        cp ${computahFile "computah.json" "sha256-ADnFGeL8jLML75fcbFkN+zjpJ+VWMP55MnV5xlhLnwU="} $out/computah.json
      '';
    in
    {
      # logind grants /dev/snd only to the active seat, so without the audio
      # group PipeWire (lingering) has no mic until a graphical login.
      users.users.${config.defaultUser}.extraGroups = [ "audio" ];

      systemd.user.services.linux-voice-assistant = {
        description = "Home Assistant voice satellite";
        wantedBy = [ "default.target" ];
        after = [ "pipewire-pulse.service" ];
        wants = [ "pipewire-pulse.service" ];
        # Its mic stream dies with PipeWire and never recovers, so restart along with it.
        partOf = [ "pipewire.service" ];
        unitConfig.ConditionUser = config.defaultUser;
        environment.PYTHONUNBUFFERED = "1";
        serviceConfig = {
          ExecStart = builtins.concatStringsSep " " [
            "${pkgs.pkgs-mine.linux-voice-assistant}/bin/linux-voice-assistant"
            "--name ${config.networking.hostName}"
            "--host 127.0.0.1"
            "--disable-peripheral-api"
            "--wake-word-dir ${computah}"
            "--wake-model computah"
            "--preferences-file %S/linux-voice-assistant/preferences.json"
            "--download-dir %S/linux-voice-assistant/local"
            # Speech as loud as the desktop at 50%, whatever the desktop volume.
            "--speech-level 0.5"
          ];
          StateDirectory = "linux-voice-assistant";
          Restart = "on-failure";
          # At startup PipeWire publishes the default source a few seconds late;
          # the 100ms default burns the start limit before it appears.
          RestartSec = 5;
        };
      };
    };
}
