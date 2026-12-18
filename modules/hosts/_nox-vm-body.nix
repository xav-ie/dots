# nox-vm body — the machine config (imported by ./nox-vm.nix).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  vm = import ../_lib/nox-vm.nix;
  secretsExist = builtins.pathExists ../../secrets/nox-vm.yaml;
  userSecret = {
    owner = config.defaultUser;
    mode = "0400";
  };
in
{
  # ── Disk (declarative, applied by nixos-anywhere) ───────────────────────────
  # btrfs with @ and @home as subvolumes, so agent-state snapshots them into
  # /.snapshots like on praesidium. Swap is its own partition with a fresh
  # random key each boot, so swapped-out /run/secrets pages never hit disk in
  # cleartext.
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/vda";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "512M";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };
        swap = {
          size = "8G";
          content = {
            type = "swap";
            randomEncryption = true;
          };
        };
        root = {
          size = "100%";
          content = {
            type = "btrfs";
            extraArgs = [ "-f" ];
            subvolumes =
              let
                mountOptions = [
                  "compress=zstd"
                  "noatime"
                ];
              in
              {
                "@" = {
                  mountpoint = "/";
                  inherit mountOptions;
                };
                "@home" = {
                  mountpoint = "/home";
                  inherit mountOptions;
                };
                "@nix" = {
                  mountpoint = "/nix";
                  inherit mountOptions;
                };
                "@snapshots" = {
                  mountpoint = "/.snapshots";
                  inherit mountOptions;
                };
              };
          };
        };
      };
    };
  };

  # vfkit boots the disk through its EFI firmware, which falls back to
  # EFI/BOOT/BOOTAA64.EFI; the variable store is not relied on.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = false;
  boot.initrd.availableKernelModules = [
    "virtio_pci"
    "virtio_blk"
    "virtio_net"
    "virtio_console"
  ];
  # vfkit's virtio-serial console, logged to a file on nox.
  boot.kernelParams = [ "console=hvc0" ];

  # Compressed RAM swap ahead of the disk partition, and earlyoom so a runaway
  # Chrome or Executor gets killed instead of wedging the VM.
  zramSwap = {
    enable = true;
    memoryPercent = 25;
  };
  services.earlyoom.enable = true;
  # The guest clock stops while the Mac sleeps; R2 rejects requests signed
  # with a clock 15 minutes off, so resync within minutes of waking.
  services.timesyncd.settings.Time.PollIntervalMaxSec = 180;

  # ── Networking ──────────────────────────────────────────────────────────────
  # The web services come in through the Cloudflare tunnel (cloudflared dials
  # out to traefik on localhost). SSH is open on the vmnet NAT link too, which
  # only nox reaches, for the install and deploys before Tailscale is up.
  # traefik.nix opens 80/443 for praesidium's LAN; force them shut here.
  networking = {
    hostName = "nox-vm";
    useDHCP = lib.mkDefault true;
    firewall = {
      enable = true;
      allowedTCPPorts = lib.mkForce [ 22 ];
      # Containers reach traefik and refguard through their network's gateway,
      # and the MCP container also sits on the protonmail network (podman1).
      interfaces."podman+".allowedTCPPorts = [
        443
        8899
      ];
    };
  };

  # ── Users / SSH ─────────────────────────────────────────────────────────────
  users.users.${config.defaultUser} = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      vm.sshKey
      vm.builderKey
    ];
  };
  users.users.root.openssh.authorizedKeys.keys = [ vm.sshKey ];
  services.openssh = {
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };
  # The same key already logs in as root, so a password would guard nothing.
  security.sudo.wheelNeedsPassword = false;
  # nox builds aarch64-linux here, and deploys build here (--build-host).
  nix.settings.trusted-users = [ config.defaultUser ];

  # The tunnel has no dashboard routes; send every hostname DNS points at it to
  # traefik, which routes by Host like praesidium's tunnel entries do.
  systemd.services.cloudflared-tunnel-nox-vm.script =
    let
      ingress = pkgs.writeText "cloudflared-nox-vm-ingress.yml" ''
        ingress:
          - service: https://localhost:443
            originRequest:
              noTLSVerify: true
      '';
    in
    lib.mkForce ''
      TUNNEL_TOKEN="$(cat ${config.sops.secrets."cloudflare/tunnels/nox-vm".path})" \
        exec ${pkgs.cloudflared}/bin/cloudflared tunnel --no-autoupdate --config ${ingress} run
    '';

  # This VM holds account tokens and logged-in browser profiles, so a module
  # default or flake update that opens a web port must fail the build.
  assertions =
    let
      fw = config.networking.firewall;
      publicPort =
        p:
        builtins.elem p fw.allowedTCPPorts || lib.any (r: r.from <= p && p <= r.to) fw.allowedTCPPortRanges;
    in
    [
      {
        assertion =
          fw.enable
          && !lib.any publicPort [
            80
            443
          ];
        message = "nox-vm: ports 80/443 must stay closed (web goes through the Cloudflare tunnel).";
      }
      {
        assertion = !config.services.openssh.settings.PasswordAuthentication;
        message = "nox-vm: SSH password authentication must stay disabled (key-only).";
      }
    ];

  # ── Secrets (sops) ──────────────────────────────────────────────────────────
  # nox-vm.yaml is encrypted to this VM's host key + the admin key; the admin
  # master key never lands here. Modules declare most of their own secrets;
  # these are the ones only sops-common (the interactive hosts' `linux`)
  # declares.
  sops.defaultSopsFile =
    if secretsExist then ../../secrets/nox-vm.yaml else "/run/secrets-missing/nox-vm.yaml";
  sops.validateSopsFiles = secretsExist;
  warnings = lib.optional (
    !secretsExist
  ) "nox-vm: secrets/nox-vm.yaml does not exist yet; this system would boot without its secrets.";
  sops.secrets = {
    "tailscale/authkey" = { };
    # Dedicated age identity for snippets.age (snippet-mcp), so the admin key
    # stays off this VM.
    "snippets/age-key" = { };
    "slack/xoxc_token" = userSecret;
    "slack/xoxd_token" = userSecret;
    "slack-b/xoxc_token" = userSecret;
    "slack-b/xoxd_token" = userSecret;
    "discord/user_token" = userSecret;
    "gtm/client_id" = userSecret;
    "gtm/client_secret" = userSecret;
    "gtm/refresh_token" = userSecret;
    "proton/smtp_username" = userSecret;
    "proton/smtp_password" = userSecret;
    "jira/email" = userSecret;
    "jira/api_token" = userSecret;
    "jira/dts_url" = userSecret;
    "jira/pts_url" = userSecret;
    # Only the EXECUTOR_AUTH_TOKEN= line; executor, its OAuth gate,
    # snippet-mcp and browser-session read it from /run/secrets/shell-env.
    "shell-env" = userSecret;
  };
  services.tailscale.authKeyFile = config.sops.secrets."tailscale/authkey".path;
  services.snippet-mcp.ageKeyFile = config.sops.secrets."snippets/age-key".path;
  # snippet-mcp saves into the dots checkout it finds through nh (nh.nix sets
  # this on the desktop); clone dots here so saved snippets can be committed.
  programs.nh.flake = "/home/${config.defaultUser}/Projects/dots";
  # That clone, and deploys that evaluate here (git inputs with submodules).
  environment.systemPackages = [ pkgs.git ];

  # ── browser-session without a GPU ───────────────────────────────────────────
  # No NVIDIA device or Vulkan: Chromium falls back to software rendering.
  # Capped with podman's --memory: the container runs in its own machine.slice
  # scope, so a unit MemoryMax would not reach it.
  services.browser-session.chrome = {
    extraArgs = lib.mkForce [
      "--headless"
      "--ozone-platform=headless"
    ];
    environment = lib.mkForce { };
  };
  virtualisation.oci-containers.containers.browser-session-chrome.extraOptions = lib.mkForce [
    "--pod=${config.services.browser-session.pod}"
    "--pids-limit=16384"
    "--memory=2560m"
  ];

  # Chrome's image bakes in TZ and /etc/fonts (browser-session/chrome.nix); the
  # desktop `linux` set provides both on praesidium.
  time.timeZone = "America/New_York";
  fonts.enableDefaultPackages = true;

  system.stateVersion = "25.11";
}
